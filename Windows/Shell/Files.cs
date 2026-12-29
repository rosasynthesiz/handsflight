using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using System.Threading;

namespace HandsFlight
{
    /// The real names of the files that a window shows. Windows hides their endings, so a program can look like a letter.
    /// The Explorer tells what its rows stand for. For the windows for files of other programs the folder is looked up on the disk.
    sealed class Files
    {
        public const string Unknown = "?";

        readonly Lane<Folders> lane;
        public Files(string name) => lane = new Lane<Folders>(name, () => new Folders(), ApartmentState.STA);

        static bool IsExplorer(string type) => type is "CabinetWClass" or "ExploreWClass" or "Progman" or "WorkerW";

        /// Whether this person has set Windows so that one click opens a file, and pointing at it chooses it.
        public static bool OpenWithOneClick
        {
            get
            {
                // The sixth switch in there says "two clicks".
                const uint doubleClick = 0x80;
                var state = new byte[64];
                Native.SHGetSetSettings(state, doubleClick, false);
                return (state[0] & 0x20) == 0;
            }
        }

        public static double Reserve(IntPtr window, string type) => type == "#32770" && Folders.AddressBar(window) != IntPtr.Zero ? 0.04 : 0;

        /// Starts to read what the Explorer shows, beside the walk through its window, so that the names cost no time of their own.
        /// `chosen`: only what is chosen and what has the focus. False when this is no window of the Explorer.
        public bool Begin(IntPtr window, string type, double end, bool chosen = false)
        {
            return IsExplorer(type) && lane.Begin(f => f.Prepare(window, chosen, end - 0.002));
        }

        /// The name behind each row, by what the row shows and its number in the list. "?" for all that is not known in time: a drive can be slow.
        /// `begun`: the last `Begin` was for this very look.
        public string[] Names(IntPtr window, IReadOnlyList<(string shown, int index)> rows, double seconds, bool begun = false)
        {
            var found = new string?[rows.Count];
            var end = Clock.Now + seconds;
            lane.Run(seconds, f => { f.Read(window, rows, found, begun, end - 0.001); return true; }, out _);
            return found.Select(n => n ?? Unknown).ToArray();
        }
    }

    /// Reads folders. Belongs to one thread, because the Explorer answers some questions only to a thread with a single apartment.
    sealed class Folders
    {
        const uint Shown = 0, Parsing = 0x80028000;
        const uint IsFolder = 0x20000000, IsStream = 0x00400000;
        const int MostItems = 300, MostChosen = 20;

        IShellWindows? windows;
        readonly string[] desktops = { Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory) };
        /// What `Prepare` has read: the items by their place in the list, and which of them are chosen. No name: nobody knows it.
        readonly Dictionary<int, (string shown, string? name)> ready = new();
        readonly List<string?> picked = new();

        /// The first question takes several times as long as the next ones, so it is asked before anybody waits.
        public Folders() => Safely(() => { ViewIn(Native.FindWindowEx(IntPtr.Zero, IntPtr.Zero, "Progman", null), "Progman"); NewLink(); IsDangerous("a.exe"); });

        /// Whatever goes wrong with a folder costs only a name, never the map.
        static void Safely(Action act)
        {
            try { act(); }
            catch (Exception e) when (e is COMException or InvalidCastException or IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException or NotImplementedException) { }
        }

        public void Prepare(IntPtr window, bool chosen, double end)
        {
            ready.Clear();
            picked.Clear();
            Safely(() =>
            {
                if (ViewOf(window) is not { } view) return;
                void Add(int i) { if (!ready.ContainsKey(i)) ready[i] = view.GetItem(i, ref item1, out var o) == 0 && o is IShellItem item && Name(item, Shown) is var shown ? (shown, Told(PathsOf(item, shown))) : ("", null); }
                if (chosen)
                {
                    for (var at = -1; view.GetSelectedItem(at, out var next) == 0 && next > at; at = next)
                    {
                        // Too many to look at all of them.
                        if (picked.Count >= MostChosen || Clock.Now > end) { picked.Add(null); break; }
                        Add(next);
                        picked.Add(ready[next].name);
                    }
                    if (view.GetFocusedItem(out var focused) == 0 && focused >= 0) Add(focused);
                }
                else for (var at = -1; Clock.Now < end && view.GetVisibleItem(at, false, out var next) == 0 && next > at; at = next) Add(next);
            });
        }

        public void Read(IntPtr window, IReadOnlyList<(string shown, int index)> rows, string?[] found, bool prepared, double end)
        {
            IFolderView2? view = null;
            string? folder = null;
            var asked = false;
            for (var i = 0; i < rows.Count && Clock.Now < end; i++)
            {
                var (shown, index) = rows[i];
                if (prepared && ready.TryGetValue(index, out var known) && known.shown == shown) { found[i] = known.name; continue; }
                var at = i;
                Safely(() =>
                {
                    if (!asked) { asked = true; view = ViewOf(window); if (view == null) folder = FolderOf(window); }
                    if (view != null) found[at] = ItemOf(view, index, shown, end) is { } item ? Told(PathsOf(item, shown)) : null;
                    else if (folder != null) found[at] = Told(Twins(folder, shown));
                });
            }
            // Return opens everything that is chosen, so the one that can start something counts.
            if (!prepared || picked.Count == 0 || rows.Count != 1 || Starts(found[0])) return;
            if (picked.Find(Starts) is { } worst) found[0] = worst;
            else if (picked.Contains(null)) found[0] = null;
        }

        // MARK: the Explorer

        IFolderView2? ViewOf(IntPtr window)
        {
            var type = Desk.ClassOf(window);
            if (type is not ("CabinetWClass" or "ExploreWClass" or "Progman" or "WorkerW")) return null;
            try { return ViewIn(window, type); }
            // The Explorer was started again since then.
            catch (Exception e) when (e is COMException or InvalidCastException && windows != null) { windows = null; return ViewIn(window, type); }
        }

        IFolderView2? ViewIn(IntPtr window, string type)
        {
            windows ??= (IShellWindows)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"))!)!;
            if (type is "Progman" or "WorkerW")
            {
                object here = 0, none = Type.Missing;
                Marshal.ThrowExceptionForHR(windows.FindWindowSW(ref here, ref none, 8, out _, 1, out var desktop));
                return Browser(desktop) is { } b && b.QueryActiveShellView(out var v) == 0 ? v as IFolderView2 : null;
            }
            // A window can have several tabs. The one that is seen is the first of them.
            var tab = Native.FindWindowEx(window, IntPtr.Zero, "ShellTabWindowClass", null);
            Marshal.ThrowExceptionForHR(windows.get_Count(out var count));
            for (var i = 0; i < count; i++)
                if (windows.Item(i, out var one) == 0 && Browser(one) is { } b && b.GetWindow(out var h) == 0 && (h == tab || h == window) && b.QueryActiveShellView(out var v) == 0) return v as IFolderView2;
            return null;
        }

        static IShellBrowser? Browser(object? window)
        {
            Guid top = new("4C96BE40-915C-11CF-99D3-00AA004AE837"), type = typeof(IShellBrowser).GUID;
            return window is IServices s && s.QueryService(ref top, ref type, out var b) == 0 ? b as IShellBrowser : null;
        }

        static Guid item1 = typeof(IShellItem).GUID;

        /// The number of a row is its place in the list. When the list has changed since then, it is looked for by what it shows.
        static IShellItem? ItemOf(IFolderView2 view, int index, string shown, double end)
        {
            IShellItem? At(int i) => view.GetItem(i, ref item1, out var o) == 0 && o is IShellItem item && Name(item, Shown) == shown ? item : null;
            if (index >= 0 && At(index) is { } found) return found;
            IShellItem? only = null;
            if (view.ItemCount(2, out var count) != 0 || count > MostItems) return null;
            for (var i = 0; i < count; i++)
            {
                if (Clock.Now > end) return null;
                if (At(i) is not { } same) continue;
                if (only != null) return null;
                only = same;
            }
            return only;
        }

        static string Name(IShellItem item, uint form)
        {
            if (item.GetDisplayName(form, out var p) != 0) return "";
            var s = Marshal.PtrToStringUni(p) ?? "";
            Marshal.FreeCoTaskMem(p);
            return s;
        }

        /// Where the item lies, and everything beside it that shows the same name. A folder has a `\` at its end.
        List<string> PathsOf(IShellItem item, string shown)
        {
            var path = Name(item, Parsing);
            // An archive is a folder for the Explorer, but on the disk it is a file.
            var isFolder = item.GetAttributes(IsFolder | IsStream, out var a) is 0 or 1 && (a & (IsFolder | IsStream)) == IsFolder;
            var cut = path.LastIndexOf('\\');
            // The Recycle Bin and other things that are only in the Explorer.
            if (path.StartsWith("::") || cut < 0) return isFolder ? new() { shown + "\\" } : new();
            if (cut == path.Length - 1) return new() { path };
            var all = new List<string> { isFolder ? path + "\\" : path };
            var folder = path.Substring(0, cut);
            // The desktop shows two folders as one.
            foreach (var place in desktops.Contains(folder, StringComparer.OrdinalIgnoreCase) ? desktops : new[] { folder })
                all.AddRange(Twins(place, shown).Where(t => !all.Contains(t, StringComparer.OrdinalIgnoreCase)));
            return all;
        }

        // MARK: windows for files

        /// The bar with the place, above the list. Its text ends with the folder: "Address: C:\Users\...".
        public static IntPtr AddressBar(IntPtr window)
        {
            var found = IntPtr.Zero;
            Native.EnumChildWindows(window, (h, _) =>
            {
                if (Desk.ClassOf(h) == "Breadcrumb Parent") found = Native.FindWindowEx(h, IntPtr.Zero, "ToolbarWindow32", null);
                return found == IntPtr.Zero;
            }, IntPtr.Zero);
            return found;
        }

        string? FolderOf(IntPtr window)
        {
            var bar = AddressBar(window);
            if (bar == IntPtr.Zero) return null;
            var s = new StringBuilder(1024);
            Native.InternalGetWindowText(bar, s, s.Capacity);
            return FolderIn(s.ToString(), known ??= KnownFolders());
        }

        Dictionary<string, string>? known;

        /// Some folders are shown by their name only.
        static Dictionary<string, string> KnownFolders()
        {
            var all = new Dictionary<string, string>();
            foreach (var id in new[] { "374DE290-123F-4565-9164-39C4925E467B", "FDD39AD0-238F-46AF-ADB4-6C85480369C7", "B4BFCC3A-DB2C-424C-B029-7FE99A87C641", "33E28130-4E1E-4676-835A-98395C3BC3BB", "18989B1D-99B5-455B-841C-AB7C74E4DDFC", "4BD8D571-6D19-48D3-BE97-422220080E43" })
            {
                var folder = new Guid(id);
                if (Native.SHGetKnownFolderItem(ref folder, 0, IntPtr.Zero, ref item1, out var o) == 0 && o is IShellItem item && Name(item, Shown) is { Length: > 0 } shown) all[shown] = Name(item, Parsing);
            }
            return all;
        }

        public static string? FolderIn(string address, Dictionary<string, string> known)
        {
            var drive = address.IndexOf(":\\", StringComparison.Ordinal);
            if (drive > 0) return address.Substring(drive - 1).TrimEnd('\\');
            var colon = address.IndexOf(':');
            return colon > 0 && known.TryGetValue(address.Substring(colon + 1).Trim(), out var path) ? path : null;
        }

        // MARK: the disk

        /// A place that answers at once, and that is no other computer.
        static bool IsHere(string path) => path.Length > 1 && path[1] == ':' && Native.GetDriveType(path.Substring(0, 2) + "\\") is 2 or 3 or 6;

        /// Everything in this folder that a list can show under this name, with or without its ending.
        public static List<string> Twins(string folder, string shown)
        {
            var all = new List<string>();
            if (!IsHere(folder) || shown == "") return all;
            try
            {
                foreach (var f in new DirectoryInfo(folder + "\\").EnumerateFileSystemInfos(shown + "*"))
                    if (string.Equals(f.Name, shown, StringComparison.OrdinalIgnoreCase) || string.Equals(Path.GetFileNameWithoutExtension(f.Name), shown, StringComparison.OrdinalIgnoreCase))
                        all.Add(folder.TrimEnd('\\') + "\\" + f.Name + ((f.Attributes & FileAttributes.Directory) != 0 ? "\\" : ""));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException or System.Security.SecurityException) { }
            return all;
        }

        /// Starts something when it is opened, as Windows sees it.
        public static bool IsDangerous(string path)
        {
            var end = path.EndsWith("\\") ? "" : path.Substring(path.LastIndexOf('.') is var dot and >= 0 ? dot : path.Length);
            return end.Length > 1 && (Native.AssocIsDangerous(end) || (Environment.GetEnvironmentVariable("PATHEXT") ?? "").Split(';').Contains(end, StringComparer.OrdinalIgnoreCase));
        }

        /// The same for a name as it is told. A shortcut always starts something.
        static bool Starts(string? name) => name != null && IsDangerous(name.Contains(" > ") ? name.Substring(0, name.IndexOf(" > ", StringComparison.Ordinal)) : name);

        /// What is said of these places, which all show the same name: of the one that can start something, or nothing.
        public static string? Told(List<string> paths)
        {
            var path = paths.Count == 1 ? paths[0] : paths.Find(IsDangerous);
            if (path == null) return null;
            var name = NameIn(path);
            var isLink = path.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase);
            if (!isLink && !path.EndsWith(".url", StringComparison.OrdinalIgnoreCase)) return name;
            return IsHere(path) && Target(path, isLink) is { Length: > 0 } target ? name + " > " + target : null;
        }

        static string NameIn(string path) => path.LastIndexOf('\\', Math.Max(path.Length - 2, 0)) is var cut and >= 0 ? path.Substring(cut + 1) : path;

        /// What a shortcut starts, only read from its own file. Nothing is looked for at that place: it can be another computer.
        static string? Target(string path, bool isLink)
        {
            try
            {
                const int offline = 0x1000, onOpen = 0x40000, onRead = 0x400000;
                // Reading it would fetch it from somewhere else.
                if (((int)File.GetAttributes(path) & (offline | onOpen | onRead)) != 0) return null;
                var s = new StringBuilder(2048);
                if (!isLink)
                {
                    Native.GetPrivateProfileString("InternetShortcut", "URL", "", s, (uint)s.Capacity, path);
                    return Short(s.ToString());
                }
                var link = NewLink();
                const int readOnly = 0x40, asWritten = 4;
                ((IPersistFile)link).Load(path, readOnly);
                var facts = new byte[592];
                if (link.GetPath(s, s.Capacity, facts, asWritten) != 0) return null;
                var target = s.ToString().Trim('"');
                if (target == "") return null;
                if ((facts[0] & (int)FileAttributes.Directory) != 0) target = target.TrimEnd('\\') + "\\";
                return target.StartsWith("\\\\") ? Short(target) : Short(NameIn(target));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or COMException or InvalidCastException or ArgumentException) { return null; }
        }

        static IShellLink NewLink() => (IShellLink)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046"))!)!;

        /// The ending is what matters in a long one.
        static string Short(string s) => s.Length <= 300 ? s : s.Substring(0, 150) + "…" + s.Substring(s.Length - 149);

        // MARK: what we need of the shell

        [ComImport, Guid("85CB6900-4D95-11CF-960C-0080C7F4EE85"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
        interface IShellWindows
        {
            [PreserveSig] int get_Count(out int count);
            [PreserveSig] int Item([MarshalAs(UnmanagedType.Struct)] object index, [MarshalAs(UnmanagedType.IUnknown)] out object? window);
            void _NewEnum();
            void _Register();
            void _RegisterPending();
            void _Revoke();
            void _OnNavigate();
            void _OnActivated();
            [PreserveSig] int FindWindowSW([In] ref object place, [In] ref object root, int kind, out int window, int options, [MarshalAs(UnmanagedType.IUnknown)] out object? found);
        }

        [ComImport, Guid("6d5140c1-7436-11ce-8034-00aa006009fa"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IServices { [PreserveSig] int QueryService(ref Guid service, ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object? found); }

        [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IShellBrowser
        {
            [PreserveSig] int GetWindow(out IntPtr window);
            void _ContextSensitiveHelp();
            void _InsertMenus();
            void _SetMenu();
            void _RemoveMenus();
            void _SetStatusText();
            void _EnableModeless();
            void _TranslateAccelerator();
            void _BrowseObject();
            void _GetViewStateStream();
            void _GetControlWindow();
            void _SendControlMsg();
            [PreserveSig] int QueryActiveShellView([MarshalAs(UnmanagedType.IUnknown)] out object? view);
        }

        [ComImport, Guid("1af3a467-214f-4298-908e-06b03e0b39f9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IFolderView2
        {
            void _GetCurrentViewMode();
            void _SetCurrentViewMode();
            void _GetFolder();
            void _Item();
            [PreserveSig] int ItemCount(uint which, out int count);
            void _Items();
            void _GetSelectionMarkedItem();
            [PreserveSig] int GetFocusedItem(out int index);
            void _GetItemPosition();
            void _GetSpacing();
            void _GetDefaultSpacing();
            void _GetAutoArrange();
            void _SelectItem();
            void _SelectAndPositionItems();
            void _SetGroupBy();
            void _GetGroupBy();
            void _SetViewProperty();
            void _GetViewProperty();
            void _SetTileViewProperties();
            void _SetExtendedTileViewProperties();
            void _SetText();
            void _SetCurrentFolderFlags();
            void _GetCurrentFolderFlags();
            void _GetSortColumnCount();
            void _SetSortColumns();
            void _GetSortColumns();
            [PreserveSig] int GetItem(int index, ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object? item);
            [PreserveSig] int GetVisibleItem(int after, [MarshalAs(UnmanagedType.Bool)] bool backwards, out int index);
            [PreserveSig] int GetSelectedItem(int after, out int index);
        }

        [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IShellItem
        {
            void _BindToHandler();
            void _GetParent();
            [PreserveSig] int GetDisplayName(uint form, out IntPtr name);
            [PreserveSig] int GetAttributes(uint which, out uint found);
        }

        [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IShellLink { [PreserveSig] int GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int max, [Out, MarshalAs(UnmanagedType.LPArray)] byte[] facts, uint how); }
    }
}
