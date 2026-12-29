using System;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HandsFlight
{
    /// The picture beside the clock: the same five marks as the pill, standing still. Its menu is built when it opens.
    /// It also has the three shortcuts, because both need a window that gets messages.
    sealed class Tray : IDisposable
    {
        const int Callback = 0x8001, HotKeyMessage = 0x312, ContextMenu = 0x7B, Select = 0x400, KeySelect = 0x401, SettingChange = 0x1A, Power = 0x218, PowerSetting = 0x8013;
        const int Add = 0, Modify = 1, Delete = 2, SetVersion = 4;
        const int NoRepeat = 0x4000, ListenId = 1, StopId = 2, NoId = 3, TypeId = 4;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct NotifyData
        {
            public int Size;
            public IntPtr Window;
            public int Id, Flags, Message;
            public IntPtr Icon;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
            public int State, StateMask;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
            public int Version;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
            public int InfoFlags;
            public Guid Item;
            public IntPtr BalloonIcon;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct IconInfo { public bool IsIcon; public int X, Y; public IntPtr Mask, Colour; }

        [StructLayout(LayoutKind.Sequential)]
        struct IconName { public int Size; public IntPtr Window; public int Id; public Guid Item; }

        [StructLayout(LayoutKind.Sequential)]
        struct Sides { public int Left, Top, Right, Bottom; }

        [DllImport("shell32", CharSet = CharSet.Unicode)] static extern bool Shell_NotifyIcon(int what, ref NotifyData data);
        [DllImport("user32", SetLastError = true)] static extern IntPtr RegisterPowerSettingNotification(IntPtr window, ref Guid setting, int flags);
        [DllImport("user32")] static extern bool UnregisterPowerSettingNotification(IntPtr handle);
        [DllImport("shell32")] static extern int Shell_NotifyIconGetRect(ref IconName name, out Sides sides);
        [DllImport("user32")] static extern IntPtr CreateIconIndirect(ref IconInfo info);
        [DllImport("user32")] static extern bool DestroyIcon(IntPtr icon);
        [DllImport("gdi32")] static extern IntPtr CreateBitmap(int w, int h, int planes, int bits, byte[] data);
        [DllImport("gdi32")] static extern bool DeleteObject(IntPtr o);

        public Func<(MenuState menu, string model, string ears)> Menu = () => (new MenuState(), "", "");
        public Action<MenuItem> Picked = delegate { };
        public Action ListenKey = delegate { }, TypeKey = delegate { }, StopKey = delegate { }, NoKey = delegate { }, ThemeChanged = delegate { };
        /// Whether the screen of this person is on. Told at the start, and with each change.
        public Action<bool> ScreenShines = delegate { };

        readonly HwndSource source;
        readonly uint taskbarBack;
        NotifyData data;
        IntPtr icon;
        (PillMode mode, string tip, bool dark)? shown;
        HotKey? listen, type, stop, wantedStop;
        /// Where the icon is, and whether its menu is open, for the thread that watches the person's hand.
        internal volatile Box[] IconArea = Array.Empty<Box>();
        volatile Box[] menuArea = Array.Empty<Box>();
        MenuWindow? menu;
        /// Esc: whether it should mean no, and whether Windows gave it to us. Whether the taskbar has taken the icon.
        bool wantsNo, no, isPut;
        static Guid screen = new("2b84c20e-ad23-4ddf-93db-05ffbd7efca5");
        readonly IntPtr power;

        public Tray()
        {
            // A window that is never shown, but is a real one, so that it hears when the taskbar starts again.
            source = new HwndSource(new HwndSourceParameters("HandsFlight") { Width = 0, Height = 0, WindowStyle = 0 });
            source.AddHook(Hook);
            taskbarBack = WindowNative.RegisterWindowMessage("TaskbarCreated");
            power = RegisterPowerSettingNotification(source.Handle, ref screen, 0);
            data = new NotifyData { Size = Marshal.SizeOf<NotifyData>(), Window = source.Handle, Id = 1, Message = Callback, Tip = "HandsFlight", Info = "", InfoTitle = "" };
        }

        internal IntPtr Handle => source.Handle;

        public void Show(PillMode mode, string title)
        {
            var dark = Comfort.IsDark(taskbar: true) || Comfort.HighContrast;
            if (shown is { } s && s.mode == mode && s.tip == title && s.dark == dark) return;
            var first = shown == null;
            shown = (mode, title, dark);
            var old = icon;
            icon = Icon(mode, Comfort.HighContrast ? System.Windows.SystemColors.WindowTextColor : dark ? Ink.Ivory : Ink.Night);
            data.Icon = icon;
            var tip = "HandsFlight: " + title;
            data.Tip = tip.Length > 127 ? tip.Substring(0, 127) : tip;
            // Message, icon, tip, and the tip also when the pointer rests there.
            data.Flags = 1 | 2 | 4 | 0x80;
            if (first) Put(); else Shell_NotifyIcon(Modify, ref data);
            if (old != IntPtr.Zero) DestroyIcon(old);
        }

        void Put()
        {
            data.Flags = 1 | 2 | 4 | 0x80;
            // Right after the start of Windows the taskbar may not listen yet.
            isPut = Shell_NotifyIcon(Add, ref data);
            data.Version = 4;
            Shell_NotifyIcon(SetVersion, ref data);
        }

        /// Asks the taskbar where the icon is now. It may wait for another program, so never from a hook.
        public void Locate()
        {
            var name = new IconName { Size = Marshal.SizeOf<IconName>(), Window = data.Window, Id = data.Id };
            IconArea = shown != null && Shell_NotifyIconGetRect(ref name, out var r) == 0
                ? new[] { new Box(r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top) } : Array.Empty<Box>();
        }

        /// A click here is for us. Only reads, and sends no message, so a hook may ask.
        public bool Covers(int x, int y)
        {
            foreach (var b in IconArea) if (b.Has(x, y)) return true;
            foreach (var b in menuArea) if (b.Has(x, y)) return true;
            return false;
        }

        /// Draws the marks at the size Windows wants for this corner.
        public static BitmapSource Picture(PillMode mode, Color ink, int side)
        {
            var hand = mode is PillMode.Hidden or PillMode.Off or PillMode.Rest or PillMode.Asking;
            var k = side / 18.0;
            var visual = new DrawingVisual();
            using (var g = visual.RenderOpen())
            {
                g.PushTransform(new ScaleTransform(k, k));
                g.PushOpacity(mode is PillMode.Hidden or PillMode.Off ? 0.55 : 1);
                // Waiting for an answer is the same hand on a tile in the accent, so it cannot be missed.
                var asking = mode == PillMode.Asking;
                var colour = asking ? Ink.Night : ink;
                if (asking) g.DrawRoundedRectangle(Ink.Paint(Ink.Accent), null, new System.Windows.Rect(0.5, 0.5, 17, 17), 5, 5);
                if (mode == PillMode.Acting) g.DrawEllipse(null, new Pen(Ink.Paint(colour), 1.5), new System.Windows.Point(9, 9), 7.5, 7.5);
                var room = asking ? 12.5 : 18.0;
                var scale = room / Marks.BoxSide;
                g.PushTransform(new TranslateTransform((18 - room) / 2, (18 - room) / 2));
                foreach (var m in Marks.Pose(hand ? PillMode.Asking : mode, level: 0.85, still: true))
                {
                    var shrink = mode == PillMode.Acting ? 0.9 : 1;
                    double w = Math.Max(m.W * scale, 1.7) * shrink, h = Math.Max(m.H * scale, 1.7) * shrink;
                    g.PushTransform(new TranslateTransform(m.X * scale, m.Y * scale));
                    g.PushTransform(new RotateTransform(m.Turn * 180 / Math.PI));
                    g.DrawRoundedRectangle(Ink.Paint(colour), null, new System.Windows.Rect(-w / 2, -h / 2, w, h), Math.Min(w, h) / 2, Math.Min(w, h) / 2);
                    g.Pop();
                    g.Pop();
                }
                g.Pop();
                g.Pop();
                g.Pop();
            }
            var bitmap = new RenderTargetBitmap(side, side, 96, 96, PixelFormats.Pbgra32);
            bitmap.Render(visual);
            return bitmap;
        }

        static IntPtr Icon(PillMode mode, Color ink)
        {
            var side = Math.Max(16, Native.GetSystemMetrics(49));
            var pixels = new byte[side * side * 4];
            new FormatConvertedBitmap(Picture(mode, ink, side), PixelFormats.Bgra32, null, 0).CopyPixels(pixels, side * 4, 0);
            var info = new IconInfo { IsIcon = true, Colour = CreateBitmap(side, side, 1, 32, pixels), Mask = CreateBitmap(side, side, 1, 1, new byte[(side + 15) / 16 * 2 * side]) };
            var made = CreateIconIndirect(ref info);
            DeleteObject(info.Colour);
            DeleteObject(info.Mask);
            return made;
        }

        /// The three shortcuts. Null takes one away, for example while it is recorded.
        public void Keys(HotKey? newListen, HotKey? newType, HotKey? newStop)
        {
            listen = Set(ListenId, listen, newListen);
            type = Set(TypeId, type, newType);
            stop = Set(StopId, stop, wantedStop = newStop);
        }

        /// The stop shortcut when another program has it.
        public HotKey? StopTaken => stop == null ? wantedStop : null;
        /// Asks Windows for a shortcut. Another one for tests, which may not take any.
        internal Func<IntPtr, int, uint, uint, bool> Register = WindowNative.RegisterHotKey;

        /// The other program may have let go of a shortcut meanwhile, and the taskbar may be there now.
        public void TryAgain()
        {
            if (StopTaken != null) stop = Set(StopId, null, wantedStop);
            if (wantsNo && !no) no = Register(source.Handle, NoId, NoRepeat, 0x1B);
            if (shown != null && !isPut) Put();
        }

        HotKey? Set(int id, HotKey? old, HotKey? next)
        {
            if (old != null && next != null && old.Text == next.Text) return old;
            if (old != null) WindowNative.UnregisterHotKey(source.Handle, id);
            return next != null && Register(source.Handle, id, (uint)(next.Modifiers | NoRepeat), (uint)next.Vk) ? next : null;
        }

        /// For the pictures, made where no shortcut can be held: the menu names them as if they were.
        internal void Named(HotKey l, HotKey t, HotKey s) => (listen, type, stop) = (l, t, s);

        /// True when another program has the shortcut.
        public bool Taken(HotKey k)
        {
            if (k.Text == listen?.Text || k.Text == type?.Text || k.Text == stop?.Text) return false;
            if (!WindowNative.RegisterHotKey(source.Handle, 9, (uint)k.Modifiers, (uint)k.Vk)) return true;
            WindowNative.UnregisterHotKey(source.Handle, 9);
            return false;
        }

        /// Esc means no, from anywhere, while a question is open.
        public void EscapeMeansNo(bool on)
        {
            if (on == wantsNo) return;
            wantsNo = on;
            if (on) no = Register(source.Handle, NoId, NoRepeat, 0x1B);
            else if (no) { WindowNative.UnregisterHotKey(source.Handle, NoId); no = false; }
        }

        IntPtr Hook(IntPtr window, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (message == Callback)
            {
                var what = (int)((long)lParam & 0xFFFF);
                // The pointer rests or clicks here, so the icon may have moved since we last asked.
                Locate();
                if (what is ContextMenu or Select or KeySelect)
                {
                    handled = true;
                    // With version 4 the place is in the first word of the message.
                    Open((short)((long)wParam & 0xFFFF), (short)(((long)wParam >> 16) & 0xFFFF), byKeys: what == KeySelect);
                }
            }
            else if (message == HotKeyMessage)
            {
                handled = true;
                var id = (int)wParam;
                if (id == ListenId) ListenKey(); else if (id == TypeId) TypeKey(); else if (id == StopId) StopKey(); else if (id == NoId)
                {
                    // While the menu is open, Esc only closes it.
                    if (menu != null) CloseMenu(); else NoKey();
                }
            }
            else if (message == SettingChange) ThemeChanged();
            // The setting, the length of its value, and the value: 0 is off, 1 is on, 2 is dimmed.
            else if (message == Power && (int)wParam == PowerSetting && Marshal.PtrToStructure<Guid>(lParam) == screen && Marshal.ReadInt32(lParam, 20) is var on && on < 2) ScreenShines(on == 1);
            else if ((uint)message == taskbarBack && shown != null) Put();
            return IntPtr.Zero;
        }

        /// `x` and `y` are where it was asked for, in physical pixels.
        internal void Open(int x, int y, bool byKeys = false)
        {
            CloseMenu();
            var (state, model, ears) = Menu();
            var at = new Box(x, y, 0, 0);
            foreach (var b in IconArea) if (b.Has(x, y)) at = b;
            var opened = new MenuWindow(Comfort.IsDark(), state.Title, MenuLine.Of(state, model, ears, listen, type, stop));
            opened.Chosen = i => Picked(i);
            opened.Gone = () => { menu = null; menuArea = Array.Empty<Box>(); };
            menu = opened;
            opened.Open(at, byKeys);
            if (menu == opened) menuArea = opened.Area;
        }

        internal void CloseMenu() => menu?.Shut();

        public void Dispose()
        {
            CloseMenu();
            Keys(null, null, null);
            EscapeMeansNo(false);
            if (power != IntPtr.Zero) UnregisterPowerSettingNotification(power);
            if (shown != null) Shell_NotifyIcon(Delete, ref data);
            if (icon != IntPtr.Zero) DestroyIcon(icon);
            source.Dispose();
        }
    }
}
