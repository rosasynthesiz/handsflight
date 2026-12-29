using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace HandsFlight.Tests
{
    /// A plain window of ours over all screens. What the person has open lies behind it: it is in no picture and gets no click.
    /// It goes away at the first touch of a real mouse or keyboard.
    sealed class Cover : IDisposable
    {
        public static readonly Color Plain = Color.FromArgb(0x5B, 0x6B, 0x73);

        /// Where a window of ours may throw its shadow.
        const int Shadow = 70;

        sealed class Sheet : Form
        {
            public Sheet()
            {
                Text = TestWindow.Title + " backdrop";
                AutoScaleMode = AutoScaleMode.None;
                FormBorderStyle = FormBorderStyle.None;
                StartPosition = FormStartPosition.Manual;
                BackColor = Plain;
                TopMost = true;
                ShowInTaskbar = false;
                Bounds = SystemInformation.VirtualScreen;
            }
            protected override bool ShowWithoutActivation => true;
            /// Never in front as far as the keyboard goes, and not in Alt+Tab. On top from its birth: Windows did not always put it there later.
            protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8000000 | 0x80 | 8; return p; } }
        }

        readonly Sheet sheet;
        readonly Thread thread;
        readonly Native.HookProc onKey, onMouse;
        volatile string touched = "";
        public IntPtr Handle { get; private set; }

        /// What a person did with a real device, or nothing.
        public string Touched => touched;

        public Cover()
        {
            onKey = (code, w, l) => { if (code >= 0 && (Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(l).flags & 0x10) == 0) Leave("key"); return Native.CallNextHookEx(IntPtr.Zero, code, w, l); };
            onMouse = (code, w, l) => { if (code >= 0 && (Marshal.PtrToStructure<MSLLHOOKSTRUCT>(l).flags & 1) == 0) Leave("mouse"); return Native.CallNextHookEx(IntPtr.Zero, code, w, l); };
            using var ready = new ManualResetEventSlim();
            Sheet? made = null;
            thread = new Thread(() =>
            {
                made = new Sheet();
                made.Shown += (_, _) => ready.Set();
                Handle = made.Handle;
                var module = Native.GetModuleHandle(null);
                var hooks = new[] { Native.SetWindowsHookEx(13, onKey, module, 0), Native.SetWindowsHookEx(14, onMouse, module, 0) };
                if (hooks[0] == IntPtr.Zero || hooks[1] == IntPtr.Zero) touched = "no hooks";
                Application.Run(made);
                foreach (var h in hooks) Native.UnhookWindowsHookEx(h);
            }) { IsBackground = true, Name = "test.cover" };
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            if (!ready.Wait(5000)) throw new TimeoutException("the backdrop did not open");
            sheet = made!;
        }

        void Leave(string what)
        {
            if (touched != "") return;
            touched = what;
            sheet?.BeginInvoke(new Action(sheet.Hide));
        }

        public void Dispose()
        {
            try { sheet.BeginInvoke(new Action(sheet.Close)); } catch (InvalidOperationException) { }
            thread.Join(3000);
        }

        /// The windows above the backdrop, front first.
        public List<IntPtr> Above()
        {
            var all = new List<IntPtr>();
            for (var h = Win32.GetTopWindow(IntPtr.Zero); h != IntPtr.Zero && h != Handle; h = Native.GetWindow(h, 2))
                if (Desk.IsShown(h) && Native.GetWindowRect(h, out var r) && !HandsFlight.Rect.Of(r).IsEmpty) all.Add(h);
            return all;
        }

        /// How it stands, for the report.
        public string State
        {
            get
            {
                var now = IntPtr.Zero;
                sheet.Invoke(new Action(() => now = sheet.Handle));
                Native.GetWindowRect(now, out var r);
                using var p = new Bitmap(1, 1, PixelFormat.Format32bppRgb);
                using (var g = System.Drawing.Graphics.FromImage(p)) g.CopyFromScreen(sheet.Bounds.Right - 30, sheet.Bounds.Y + 5, 0, 0, new Size(1, 1), CopyPixelOperation.SourceCopy);
                return $"same handle {now == Handle}, visible {Native.IsWindowVisible(now)}, topmost {((long)Native.GetWindowLongPtr(now, Native.GWL_EXSTYLE) & 8) != 0}, {HandsFlight.Rect.Of(r)}, one pixel {p.GetPixel(0, 0).ToArgb() & 0xFFFFFF:X6}, screen {Screen.PrimaryScreen.Bounds} of {SystemInformation.VirtualScreen}";
            }
        }

        /// Above all others again. Our other windows have to be raised after it.
        public void Lift() => Win32.SetWindowPos(Handle, (IntPtr)(-1), 0, 0, 0, 0, 1 | 2 | 0x10);

        /// The windows above the backdrop that belong to none of these programs: only their size and kind, never what they are.
        public List<string> Strangers(ICollection<int> ours)
        {
            var all = new List<string>();
            foreach (var h in Above())
            {
                if (ours.Contains(Desk.PidOf(h)) || !Native.GetWindowRect(h, out var r)) continue;
                var ex = (long)Native.GetWindowLongPtr(h, Native.GWL_EXSTYLE);
                all.Add($"{HandsFlight.Rect.Of(r)}{((ex & 8) != 0 ? " topmost" : "")}{((ex & 0x80000) != 0 ? " layered" : "")}{((ex & 0x20) != 0 ? " lets clicks through" : "")}{((ex & 0x200000) != 0 ? " draws nothing itself" : "")}");
            }
            return all;
        }

        /// A picture of the main screen. Null when anything can be seen that is neither a window of ours nor the backdrop.
        public Bitmap? Photo(ICollection<int> ours, out string why)
        {
            why = "";
            var screen = Screen.PrimaryScreen.Bounds;
            var places = new List<HandsFlight.Rect>();
            foreach (var h in Above())
                if (ours.Contains(Desk.PidOf(h)) && Native.GetWindowRect(h, out var r)) places.Add(HandsFlight.Rect.Of(r).Grown(Shadow));
            if (Strangers(ours) is { Count: > 0 } others) { why = "not ours: " + string.Join(", ", others); return null; }
            var picture = new Bitmap(screen.Width, screen.Height, PixelFormat.Format32bppRgb);
            using (var g = System.Drawing.Graphics.FromImage(picture)) g.CopyFromScreen(screen.Location, Point.Empty, screen.Size, CopyPixelOperation.SourceCopy);
            var odd = Odd(picture, screen, places);
            if (odd == 0 && touched == "") return picture;
            why = touched != "" ? "somebody is here" : $"{odd} pixels beside our windows are not the backdrop";
            picture.Dispose();
            return null;
        }

        /// How many pixels outside these places do not have the colour of the backdrop.
        static unsafe int Odd(Bitmap picture, Rectangle screen, List<HandsFlight.Rect> places)
        {
            var d = picture.LockBits(new Rectangle(0, 0, picture.Width, picture.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            var plain = Plain.ToArgb() & 0xFFFFFF;
            var odd = 0;
            for (var y = 0; y < d.Height; y++)
            {
                var line = (int*)((byte*)d.Scan0 + y * d.Stride);
                for (var x = 0; x < d.Width; x++)
                {
                    if ((line[x] & 0xFFFFFF) == plain) continue;
                    var inside = false;
                    foreach (var p in places) if (p.Has(x + screen.X, y + screen.Y)) { inside = true; break; }
                    if (!inside) odd++;
                }
            }
            picture.UnlockBits(d);
            return odd;
        }

        /// How many pixels of this place are not the backdrop in a picture of the screen.
        public static int OddAt(HandsFlight.Rect at)
        {
            using var picture = new Bitmap(at.Width, at.Height, PixelFormat.Format32bppRgb);
            using (var g = System.Drawing.Graphics.FromImage(picture)) g.CopyFromScreen(at.X, at.Y, 0, 0, new Size(at.Width, at.Height), CopyPixelOperation.SourceCopy);
            return Odd(picture, new Rectangle(at.X, at.Y, at.Width, at.Height), new());
        }
    }
}
