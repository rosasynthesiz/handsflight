using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Xml;

namespace HandsFlight
{
    /// Programs of the Start menu. All of this runs on one thread, as the shell objects of Windows want it.
    sealed class Apps
    {
        sealed class App
        {
            public string Name = "", Id = "", Program = "", Path = "";
        }

        const string Folder = "shell:AppsFolder\\", ExplorerId = "Microsoft.Windows.Explorer";
        const double Fresh = 600, Patience = 6;

        readonly Hands hands;
        List<App> index = new();
        double indexed = double.NegativeInfinity;
        int order;

        public Apps(Hands hands) { this.hands = hands; }

        // MARK: finding

        List<App> All(bool again = false)
        {
            if (!again && Clock.Now - indexed < Fresh) return index;
            index = Installed();
            indexed = Clock.Now;
            return index;
        }

        /// Without ourselves: "HandsFlight, make it red" names nobody to work in.
        public List<string> Names() => All().Select(a => a.Name).Where(n => AppNames.Key(n) != "handsflight").Distinct().OrderBy(n => n, StringComparer.CurrentCulture).ToList();

        public Obj Find(string name)
        {
            var app = Pick(name, All());
            // Something may have been installed since the list was made.
            if (app == null && Clock.Now - indexed > 5) app = Pick(name, All(again: true));
            if (app != null) return new Obj { ["app"] = new Obj { ["name"] = app.Name, ["id"] = app.Id }.Put("program", app.Program) };
            return new Obj { ["near"] = AppNames.Nearest(name, All().Select(a => a.Name).ToList()) };
        }

        /// Two entries that fit may still be one program.
        static App? Pick(string name, List<App> apps)
        {
            var hits = AppNames.Matches(name, apps.Select(a => a.Name).ToList()).Select(i => apps[i]).ToList();
            if (hits.Count == 0) return null;
            var one = hits.Select(a => AppNames.Key(a.Name)).Distinct().Count() == 1 || hits.All(a => a.Path != "" && a.Path == hits[0].Path);
            return one ? hits[0] : null;
        }

        static List<App> Installed()
        {
            var all = new List<App>();
            var folderId = new Guid("1e87508d-89c2-42f0-8a7e-645a0f50ca58");
            var item = typeof(IShellItem2).GUID;
            if (SHGetKnownFolderItem(ref folderId, 0, IntPtr.Zero, ref item, out var folder) != 0) return all;
            Guid enumerate = new("94f60519-2850-4924-aa5a-d15e84868039"), kind = typeof(IEnumShellItems).GUID;
            if (folder.BindToHandler(IntPtr.Zero, ref enumerate, ref kind, out var list) != 0) return all;
            while (list.Next(1, out var i, out var n) == 0 && n == 1)
            {
                var app = new App { Name = Words.Clean(Display(i, 0)), Id = Display(i, unchecked((int)0x80018001)) };
                if (app.Name != "" && app.Id != "")
                {
                    app.Path = (Property(i, targetKey, 2) ?? "").ToLowerInvariant();
                    app.Program = app.Id == ExplorerId ? "explorer.exe" : app.Path.EndsWith(".exe") ? Path.GetFileName(app.Path) : StoreProgram(i, app);
                    all.Add(app);
                }
                Marshal.ReleaseComObject(i);
            }
            Marshal.ReleaseComObject(list);
            Marshal.ReleaseComObject(folder);
            return all;
        }

        /// An app of the Store tells its exe only in its own description.
        static string StoreProgram(IShellItem2 item, App app)
        {
            var bang = app.Id.LastIndexOf('!');
            var place = bang < 0 ? null : Property(item, packageKey, 15);
            if (place == null) return "";
            try
            {
                using var reader = XmlReader.Create(Path.Combine(place, "AppxManifest.xml"), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit });
                while (reader.ReadToFollowing("Application"))
                {
                    if (reader.GetAttribute("Id") != app.Id.Substring(bang + 1)) continue;
                    var exe = reader.GetAttribute("Executable") ?? "";
                    if (exe == "") return "";
                    app.Path = Path.Combine(place, exe).ToLowerInvariant();
                    return Path.GetFileName(app.Path);
                }
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or XmlException or ArgumentException) { }
            return "";
        }

        // MARK: running

        App? Known(string id) => All().Find(a => a.Id == id) ?? (Clock.Now - indexed > 5 ? All(again: true).Find(a => a.Id == id) : null);

        static bool Belongs(IntPtr window, App app)
        {
            var type = Desk.ClassOf(window);
            // The desktop and the taskbar are the same program, but nobody means them.
            if (app.Id == ExplorerId) return type == "CabinetWClass";
            var pid = Desk.RealPid(window, type);
            var path = Desk.PathOf(pid).ToLowerInvariant();
            if (path != "" && path == app.Path && !path.EndsWith("\\explorer.exe")) return true;
            return string.Equals(IdOf(pid), app.Id, StringComparison.OrdinalIgnoreCase) || string.Equals(WindowId(window), app.Id, StringComparison.OrdinalIgnoreCase)
                // Some programs start through an updater, so the Start menu knows only that one.
                || path != "" && app.Path.EndsWith("\\update.exe") && AppNames.Key(Path.GetFileNameWithoutExtension(path)) == AppNames.Key(app.Name);
        }

        static List<IntPtr> Windows()
        {
            var all = new List<IntPtr>();
            Native.EnumWindows((h, _) =>
            {
                const long toolWindow = 0x80;
                var minimised = Native.IsIconic(h) && Native.IsWindowVisible(h);
                if ((minimised || Desk.IsShown(h)) && Desk.TitleOf(h) != "" && ((long)Native.GetWindowLongPtr(h, Native.GWL_EXSTYLE) & toolWindow) == 0 && Desk.PidOf(h) != Desk.OurPid) all.Add(h);
                return true;
            }, IntPtr.Zero);
            return all;
        }

        public bool IsFront(string id) => Desk.Front() is var w && w != IntPtr.Zero && Known(id) is { } app && Belongs(w, app);

        public void Activate(string id)
        {
            var app = Known(id) ?? throw new Refusal("This program is no longer there.");
            if (!Privacy.IsIn("open", app.Name)) throw new Refusal("In this test only its own programs are opened.");
            var mine = Interlocked.Increment(ref order);
            var open = Windows().Find(w => Belongs(w, app));
            if (open != IntPtr.Zero) { Raise(open); return; }
            if (!hands.Nudge()) throw new Refusal("Stopped.");
            Native.AllowSetForegroundWindow(-1);
            Run(Folder + app.Id);
            // Windows may open it behind the others when somebody works elsewhere meanwhile.
            ThreadPool.QueueUserWorkItem(_ =>
            {
                for (var end = Clock.Now + Patience; Clock.Now < end; Thread.Sleep(60))
                {
                    if (mine != Volatile.Read(ref order) || hands.Blocked) return;
                    if (Windows().Find(x => Belongs(x, app)) is var w && w == IntPtr.Zero) continue;
                    if (Desk.Front() != w) Raise(w);
                    return;
                }
            });
        }

        bool Raise(IntPtr window)
        {
            if (Native.IsIconic(window)) Native.ShowWindowAsync(window, 9);
            for (var i = 0; i < 3; i++)
            {
                if (!hands.Nudge()) return false;
                Native.SetForegroundWindow(window);
                for (var k = 0; k < 5; k++) { if (Desk.Front() == window) return true; Thread.Sleep(10); }
            }
            Native.SwitchToThisWindow(window, true);
            Thread.Sleep(30);
            return Desk.Front() == window;
        }

        public bool OpenUrl(string url)
        {
            if (Privacy.Only != null) return false;
            // Only addresses: anything else that Windows can "open" could be a program.
            if (!Uri.TryCreate(url, UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https") || u.Host == "" || !hands.Nudge()) return false;
            Native.AllowSetForegroundWindow(-1);
            // A person with a browser in front means that one, not the one that links open in otherwise.
            return (BrowserInFront() is string browser && Run(browser, "\"" + u.AbsoluteUri + "\"")) || Run(u.AbsoluteUri);
        }

        /// Where the program of the window in front is, when it is a browser.
        static string? BrowserInFront()
        {
            var front = Desk.Front();
            if (front == IntPtr.Zero || !Browsers.Is(Desk.ProgramOf(front))) return null;
            var path = Desk.PathOf(Desk.RealPid(front, Desk.ClassOf(front)));
            return File.Exists(path) ? path : null;
        }

        /// The window whose program or title matches.
        public bool FocusWindow(string name)
        {
            var q = AppNames.Normal(name);
            if (q == "") return false;
            var windows = Windows().FindAll(w => Privacy.IsIn(Desk.ProgramOf(w), Desk.TitleOf(w)));
            var programs = windows.Select(Desk.AppName).ToList();
            var i = programs.FindIndex(p => AppNames.Normal(p) == q);
            if (i < 0) i = windows.FindIndex(w => Desk.TitleOf(w).IndexOf(q, StringComparison.CurrentCultureIgnoreCase) >= 0);
            if (i < 0 && AppNames.Matches(name, programs) is { Count: > 0 } hits && hits.Select(h => AppNames.Key(programs[h])).Distinct().Count() == 1) i = hits[0];
            return i >= 0 && Raise(windows[i]);
        }

        static bool Run(string what, string with = "")
        {
            try { using (Process.Start(new ProcessStartInfo(what, with) { UseShellExecute = true })) return true; }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or FileNotFoundException) { return false; }
        }

        // MARK: what Windows knows about an entry

        [StructLayout(LayoutKind.Sequential, Pack = 4)] struct KEY { public Guid set; public uint id; }
        static readonly Guid targetKey = new("b9b4b3fc-2b51-4a42-b5d8-324146afcf25"), packageKey = new("9f4c2855-9f79-4b39-a8d0-e1d42de1d5f3");

        static string Display(IShellItem2 item, int form)
        {
            if (item.GetDisplayName(form, out var p) != 0) return "";
            var s = Marshal.PtrToStringUni(p) ?? "";
            Marshal.FreeCoTaskMem(p);
            return s;
        }

        static string? Property(IShellItem2 item, Guid set, uint id)
        {
            var key = new KEY { set = set, id = id };
            if (item.GetString(ref key, out var p) != 0) return null;
            var s = Marshal.PtrToStringUni(p);
            Marshal.FreeCoTaskMem(p);
            return s;
        }

        /// The name under which Windows puts the windows of a program together on the taskbar.
        static string IdOf(int pid)
        {
            var process = Native.OpenProcess(0x1000, false, (uint)pid);
            if (process == IntPtr.Zero) return "";
            try
            {
                var s = new StringBuilder(256);
                var n = (uint)s.Capacity;
                return Native.GetApplicationUserModelId(process, ref n, s) == 0 ? s.ToString() : "";
            }
            finally { Native.CloseHandle(process); }
        }

        static string WindowId(IntPtr window)
        {
            var id = typeof(IPropertyStore).GUID;
            if (SHGetPropertyStoreForWindow(window, ref id, out var store) != 0) return "";
            var key = new KEY { set = packageKey, id = 5 };
            var hr = store.GetValue(ref key, out var v);
            var s = hr == 0 && v.type == 31 ? Marshal.PtrToStringUni(v.value) ?? "" : "";
            PropVariantClear(ref v);
            Marshal.ReleaseComObject(store);
            return s;
        }

        [StructLayout(LayoutKind.Sequential)] struct PROPVARIANT { public ushort type, a, b, c; public IntPtr value, more; }

        [DllImport("shell32")] static extern int SHGetKnownFolderItem(ref Guid id, uint flags, IntPtr token, ref Guid type, out IShellItem2 item);
        [DllImport("shell32")] static extern int SHGetPropertyStoreForWindow(IntPtr window, ref Guid type, out IPropertyStore store);
        [DllImport("ole32")] static extern int PropVariantClear(ref PROPVARIANT v);

        [ComImport, Guid("7e9fb0d3-919f-4307-ab2e-9b1860310c93"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IShellItem2
        {
            [PreserveSig] int BindToHandler(IntPtr context, ref Guid handler, ref Guid type, out IEnumShellItems list);
            void _GetParent();
            [PreserveSig] int GetDisplayName(int form, out IntPtr name);
            void _GetAttributes();
            void _Compare();
            void _GetPropertyStore();
            void _GetPropertyStoreWithCreateObject();
            void _GetPropertyStoreForKeys();
            void _GetPropertyDescriptionList();
            void _Update();
            void _GetProperty();
            void _GetCLSID();
            void _GetFileTime();
            void _GetInt32();
            [PreserveSig] int GetString(ref KEY key, out IntPtr s);
        }

        [ComImport, Guid("70629033-e363-4a28-a567-0db78006e6d7"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IEnumShellItems { [PreserveSig] int Next(uint count, out IShellItem2 item, out uint got); }

        [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropertyStore
        {
            void _GetCount();
            void _GetAt();
            [PreserveSig] int GetValue(ref KEY key, out PROPVARIANT v);
        }
    }
}
