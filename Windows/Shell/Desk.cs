using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;

namespace HandsFlight
{
    /// One window of the desktop, as it was when we looked.
    sealed class Win
    {
        public IntPtr Handle;
        public int Pid;
        public string Class = "", Title = "", Program = "";
        /// With the invisible border that Windows keeps around a window for the mouse.
        public Rect Frame;
        /// The part that is drawn.
        public Rect Drawn;
        /// Something behind it can shine through.
        public bool Glassy;
        public IntPtr Owner;
        /// Minimised or on another desktop. The person can still see it as a small preview.
        public bool Away;
    }

    /// Who is on the desktop: windows, their programs and titles. Nothing here asks another program, so nothing here can hang.
    static class Desk
    {
        public static readonly int OurPid = Native.GetCurrentProcessId();

        static readonly ConcurrentDictionary<int, (string path, double at)> paths = new();
        static readonly ConcurrentDictionary<string, string> names = new();

        public static string ClassOf(IntPtr window)
        {
            var s = new StringBuilder(256);
            Native.GetClassName(window, s, s.Capacity);
            return s.ToString();
        }

        public static string TitleOf(IntPtr window)
        {
            var s = new StringBuilder(512);
            Native.InternalGetWindowText(window, s, s.Capacity);
            return Words.Clean(s.ToString());
        }

        public static int PidOf(IntPtr window) { Native.GetWindowThreadProcessId(window, out var pid); return (int)pid; }

        /// The window in front, or zero. A menu or a list that has the focus counts for its window.
        public static IntPtr Front()
        {
            var w = Native.GetForegroundWindow();
            var root = w == IntPtr.Zero ? w : Native.GetAncestor(w, Native.GA_ROOT);
            return root == IntPtr.Zero ? w : root;
        }

        /// The window that gets the next key: the one in front, unless something outside of it has the focus. Zero while nobody can say.
        /// This asks only Windows, so a program that hangs holds nothing up.
        /// Whether the window with the keyboard has come to an end with the keys that it got. A program answers such a question between two
        /// messages: the first answer says that it is awake, the second that it has dealt with the key that waited then.
        public static bool TakesUp(int ms)
        {
            var info = new GUITHREADINFO { cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf<GUITHREADINFO>() };
            if (!Native.GetGUIThreadInfo(0, ref info)) return true;
            var window = info.hwndFocus != IntPtr.Zero ? info.hwndFocus : info.hwndActive;
            if (window == IntPtr.Zero || Native.IsHungAppWindow(window)) return true;
            for (var i = 0; i < 2; i++)
                if (Native.SendMessageTimeout(window, 0, IntPtr.Zero, IntPtr.Zero, Native.SMTO_ABORTIFHUNG, (uint)ms, out _) == IntPtr.Zero) return false;
            return true;
        }

        public static IntPtr TakesKeys()
        {
            var front = Front();
            var info = new GUITHREADINFO { cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf<GUITHREADINFO>() };
            if (front == IntPtr.Zero || !Native.GetGUIThreadInfo(0, ref info)) return IntPtr.Zero;
            var focus = info.hwndFocus != IntPtr.Zero ? info.hwndFocus : info.hwndActive != IntPtr.Zero ? info.hwndActive : front;
            return Native.GetAncestor(focus, Native.GA_ROOT) == front ? front : IntPtr.Zero;
        }

        /// The window that gets a press at this point. What lets clicks through, such as our own ring, is not in the way.
        public static IntPtr At(int x, int y)
        {
            var hit = Native.WindowFromPoint(new POINT { x = x, y = y });
            return hit == IntPtr.Zero ? hit : Native.GetAncestor(hit, Native.GA_ROOT);
        }

        public static bool IsAt(IntPtr window, int x, int y) => window != IntPtr.Zero && At(x, y) == window;

        /// An app from the Store lives in a frame that belongs to Windows. This is the process of the app itself.
        public static int RealPid(IntPtr window, string type)
        {
            var pid = PidOf(window);
            if (type != "ApplicationFrameWindow") return pid;
            var found = pid;
            Native.EnumChildWindows(window, (child, _) =>
            {
                if (ClassOf(child) != "Windows.UI.Core.CoreWindow") return true;
                found = PidOf(child);
                return false;
            }, IntPtr.Zero);
            return found;
        }

        /// The whole path of a program. Asked again after a while, because Windows gives the number of an ended process to a new one.
        public static string PathOf(int pid)
        {
            if (paths.TryGetValue(pid, out var known) && Clock.Now - known.at < 10) return known.path;
            var process = Native.OpenProcess(0x1000, false, (uint)pid);
            var path = "";
            if (process != IntPtr.Zero)
            {
                var s = new StringBuilder(1024);
                var n = (uint)s.Capacity;
                if (Native.QueryFullProcessImageName(process, 0, s, ref n)) path = s.ToString();
                Native.CloseHandle(process);
            }
            if (paths.Count > 1000) paths.Clear();
            paths[pid] = (path, Clock.Now);
            return path;
        }

        static readonly HashSet<string> taskbar = new()
        {
            "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "NotifyIconOverflowWindow", "TopLevelWindowForOverflowXamlIsland", "TaskListThumbnailWnd", "XamlExplorerHostIslandWindow",
            "MultitaskingViewFrame", "ForegroundStaging", "TaskSwitcherWnd", "TaskSwitcherOverlayWnd",
        };

        /// The name of the exe in small letters. The Explorer is many things, so its name says which.
        public static string Program(string path, string type)
        {
            var exe = path == "" ? "" : Path.GetFileName(path).ToLowerInvariant();
            // A console window belongs to the program that runs in it. The rules have to know both: what is typed there can run, and some programs are private.
            if (type == "ConsoleWindowClass" && exe != "") return exe + "#console";
            if (exe != "explorer.exe") return exe;
            return type is "Progman" or "WorkerW" ? "explorer.exe#desktop" : taskbar.Contains(type) ? "explorer.exe#taskbar" : type == "#32770" ? "explorer.exe#dialog" : exe;
        }

        public static string ProgramOf(IntPtr window) { var type = ClassOf(window); return Program(PathOf(RealPid(window, type)), type); }

        /// The name that a person knows: the one in the Start menu, or the one that the program gives itself.
        public static string AppName(IntPtr window)
        {
            var type = ClassOf(window);
            var pid = RealPid(window, type);
            var path = PathOf(pid);
            switch (Program(path, type))
            {
                case "": return "";
                case "explorer.exe": case "explorer.exe#dialog": return "File Explorer";
                case "explorer.exe#desktop": return "Desktop";
                case "explorer.exe#taskbar": return "Taskbar";
            }
            return names.GetOrAdd(path, p =>
            {
                try
                {
                    var said = Words.Clean(FileVersionInfo.GetVersionInfo(p).FileDescription ?? "");
                    if (said != "" && !said.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return said;
                }
                catch (IOException) { }
                var name = Path.GetFileNameWithoutExtension(p);
                return name == "" ? "" : char.ToUpperInvariant(name[0]) + name.Substring(1);
            });
        }

        public static Rect DrawnFrame(IntPtr window) =>
            Native.DwmGetWindowAttribute(window, 9, out RECT r, 16) == 0 ? Rect.Of(r) : Native.GetWindowRect(window, out r) ? Rect.Of(r) : default;

        /// On the screen for the eye: not only marked as visible, but also not on another desktop.
        public static bool IsShown(IntPtr window) =>
            Native.IsWindowVisible(window) && !Native.IsIconic(window) && !(Native.DwmGetWindowAttribute(window, 14, out int cloaked, 4) == 0 && cloaked != 0);

        /// Whether a window asks something instead of being the main one, as far as Windows knows. In doubt it does.
        public static bool IsDialog(IntPtr window, string type)
        {
            if (type == "#32770") return true;
            var owner = Native.GetWindow(window, Native.GW_OWNER);
            // Main windows can have an owner too, but one that nobody sees.
            if (owner != IntPtr.Zero && (!Native.IsWindowEnabled(owner) || IsShown(owner) && Native.GetWindowRect(owner, out var r) && !Rect.Of(r).IsEmpty)) return true;
            // A question without an owner still keeps the other windows of its program from answering.
            var blocks = false;
            Native.EnumThreadWindows(Native.GetWindowThreadProcessId(window, out _), (h, _) => !(blocks = h != window && !Native.IsWindowEnabled(h) && IsShown(h)), IntPtr.Zero);
            return blocks;
        }

        static readonly HashSet<string> previews = new() { "TaskListThumbnailWnd", "XamlExplorerHostIslandWindow", "MultitaskingViewFrame", "ForegroundStaging", "TaskSwitcherWnd", "TaskSwitcherOverlayWnd" };

        /// Shows small pictures of other windows: the previews of the taskbar, Alt+Tab and the overview of all windows.
        public static bool ShowsPreviews(Win w) => w.Program == "explorer.exe#taskbar" && previews.Contains(w.Class);

        /// All windows on the screen, front first. Our own are left out. `away`: also those with a title that are open but not on the screen.
        public static List<Win> Shown(bool away = false)
        {
            var all = new List<Win>(32);
            Native.EnumWindows((h, _) =>
            {
                var gone = !IsShown(h);
                if (gone && !(away && Native.IsWindowVisible(h)) || !Native.GetWindowRect(h, out var r)) return true;
                var frame = Rect.Of(r);
                if (frame.IsEmpty) return true;
                var pid = PidOf(h);
                if (pid == OurPid) return true;
                var type = ClassOf(h);
                var title = TitleOf(h);
                if (gone && title == "") return true;
                const long layered = 0x80000, transparent = 0x20, unseen = 0x200000;
                var ex = (long)Native.GetWindowLongPtr(h, Native.GWL_EXSTYLE);
                all.Add(new Win
                {
                    Handle = h, Pid = pid, Class = type, Title = title, Away = gone, Program = Program(PathOf(RealPid(h, type)), type), Frame = frame, Drawn = DrawnFrame(h),
                    Glassy = (ex & (layered | transparent | unseen)) != 0, Owner = Native.GetWindow(h, Native.GW_OWNER),
                });
                return true;
            }, IntPtr.Zero);
            return all;
        }

        public static (Rect all, Rect work, bool main)? Screen(IntPtr monitor)
        {
            var info = new MONITORINFO { cbSize = 40 };
            return monitor != IntPtr.Zero && Native.GetMonitorInfo(monitor, ref info) ? (Rect.Of(info.rcMonitor), Rect.Of(info.rcWork), (info.dwFlags & 1) != 0) : null;
        }

        /// The whole desktop over all screens.
        public static Rect Everything => new(Native.GetSystemMetrics(76), Native.GetSystemMetrics(77), Native.GetSystemMetrics(78), Native.GetSystemMetrics(79));

        /// Keeps a window of ours out of every picture, our own and those of others.
        public static bool HideFromPictures(IntPtr ours) => Native.SetWindowDisplayAffinity(ours, 0x11);
    }
}
