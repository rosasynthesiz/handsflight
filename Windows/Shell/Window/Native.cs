using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace HandsFlight
{
    /// What the windows of the app need from Windows and the rest of the shell does not.
    static class WindowNative
    {
        public const int WsExTransparent = 0x20, WsExToolWindow = 0x80, WsExLayered = 0x80000, WsExNoActivate = 0x8000000;
        /// Not in our own pictures of the screen, and not in anybody else's.
        public const uint ExcludeFromCapture = 0x11;
        public static readonly IntPtr TopMost = (IntPtr)(-1);
        public const uint NoSize = 1, NoActivate = 0x10, ShowIt = 0x40;

        [DllImport("wtsapi32", SetLastError = true)] static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int what, out IntPtr info, out int size);
        [DllImport("wtsapi32")] static extern void WTSFreeMemory(IntPtr info);

        /// Whether the screen of this person is locked. False when Windows does not say.
        public static bool IsLocked()
        {
            if (!WTSQuerySessionInformationW(IntPtr.Zero, -1, 25, out var info, out var size)) return false;
            // The level, and from the eighth byte on the number of the session, its state, and 0 for locked.
            try { return size >= 20 && Marshal.ReadInt32(info) == 1 && Marshal.ReadInt32(info, 16) == 0; }
            finally { WTSFreeMemory(info); }
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct MessageSource { public int DeviceType, OriginId; }

        [StructLayout(LayoutKind.Sequential)]
        public struct TrackMouse { public int Size, Flags; public IntPtr Window; public int HoverTime; }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct MonitorInfo
        {
            public int Size;
            public RECT Monitor, Work;
            public int Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device;
        }

        delegate bool MonitorProc(IntPtr monitor, IntPtr dc, IntPtr rect, IntPtr lParam);

        [DllImport("user32", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr window, int index, IntPtr value);
        [DllImport("user32")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);
        [DllImport("user32")] public static extern bool GetCurrentInputMessageSource(out MessageSource source);
        [DllImport("user32")] public static extern IntPtr GetMessageExtraInfo();
        [DllImport("user32")] public static extern IntPtr SetCapture(IntPtr window);
        [DllImport("user32")] public static extern bool ReleaseCapture();
        [DllImport("user32")] public static extern bool TrackMouseEvent(ref TrackMouse t);
        [DllImport("user32")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonitorProc proc, IntPtr lParam);
        [DllImport("user32", CharSet = CharSet.Unicode, EntryPoint = "GetMonitorInfoW")] static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);
        [DllImport("shcore")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint RegisterWindowMessage(string name);
        [DllImport("user32")] public static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint vk);
        [DllImport("user32")] public static extern bool UnregisterHotKey(IntPtr window, int id);

        [DllImport("user32")] static extern bool GetWindowRect(IntPtr window, out RECT rect);
        [DllImport("user32")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
        static readonly uint us = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;

        /// These only read, and send no message, so a hook may ask them.
        public static bool HasKeyboard() => GetWindowThreadProcessId(GetForegroundWindow(), out var p) != 0 && p == us;
        public static bool IsIn(IntPtr window, int x, int y) => window != IntPtr.Zero && GetWindowRect(window, out var r) && x >= r.left && y >= r.top && x < r.right && y < r.bottom;

        public static bool IsFront(IntPtr window) => GetForegroundWindow() == window;
        public static Box? RectOf(IntPtr window) => window != IntPtr.Zero && GetWindowRect(window, out var r) ? new Box(r.left, r.top, r.right - r.left, r.bottom - r.top) : null;

        /// The screens, the main one first.
        public static List<Display> Displays()
        {
            var all = new List<Display>();
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (m, _, _, _) =>
            {
                var i = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
                if (!GetMonitorInfo(m, ref i)) return true;
                var scale = GetDpiForMonitor(m, 0, out var dpi, out _) == 0 && dpi > 0 ? dpi / 96.0 : 1;
                Box Of(RECT r) => new(r.left, r.top, r.right - r.left, r.bottom - r.top);
                var d = new Display { Id = i.Device, Bounds = Of(i.Monitor), Work = Of(i.Work), Scale = scale };
                if ((i.Flags & 1) != 0) all.Insert(0, d); else all.Add(d);
                return true;
            }, IntPtr.Zero);
            if (all.Count == 0) all.Add(new Display { Bounds = new Box(0, 0, 1920, 1080), Work = new Box(0, 0, 1920, 1040) });
            return all;
        }

        /// Whether the message that is being handled comes from the person's own hand. Only call it while handling one.
        public static bool FromThePerson() =>
            GetCurrentInputMessageSource(out var s) && ClickRule.IsPersons(s.OriginId, GetMessageExtraInfo() == Hands.Mark);
    }
}
