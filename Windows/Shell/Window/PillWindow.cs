using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace HandsFlight
{
    /// A window of ours that floats: on top, never in the taskbar or Alt+Tab, never taking the focus unless it says so,
    /// and in no picture of the screen.
    class Floating : Window
    {
        /// In pictures of the screen after all, see `--seen`.
        public static bool Seen;
        public IntPtr Handle { get; private set; }
        readonly int styles;

        public Floating(bool passesClicks, bool takesKeys = false)
        {
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            ShowActivated = takesKeys;
            Topmost = true;
            Title = "HandsFlight";
            WindowStartupLocation = WindowStartupLocation.Manual;
            styles = WindowNative.WsExToolWindow | (passesClicks ? WindowNative.WsExTransparent | WindowNative.WsExLayered : 0) | (takesKeys ? 0 : WindowNative.WsExNoActivate);
        }

        protected override void OnSourceInitialized(EventArgs e)
        {
            base.OnSourceInitialized(e);
            Handle = new WindowInteropHelper(this).Handle;
            SetStyles(styles);
            if (!Seen) Native.SetWindowDisplayAffinity(Handle, WindowNative.ExcludeFromCapture);
        }

        /// Lets the pointer through to the program below, or takes it again.
        public void LetThrough(bool on)
        {
            if (Handle == IntPtr.Zero) return;
            var now = (long)Native.GetWindowLongPtr(Handle, Native.GWL_EXSTYLE);
            WindowNative.SetWindowLongPtr(Handle, Native.GWL_EXSTYLE, (IntPtr)(on ? now | (uint)WindowNative.WsExTransparent : now & ~(long)WindowNative.WsExTransparent));
        }

        protected void SetStyles(int add)
        {
            var now = (long)Native.GetWindowLongPtr(Handle, Native.GWL_EXSTYLE);
            now = (now & ~(long)WindowNative.WsExNoActivate) | (uint)add;
            WindowNative.SetWindowLongPtr(Handle, Native.GWL_EXSTYLE, (IntPtr)now);
        }

        /// The top left corner, in physical pixels.
        public void MoveTo(double x, double y) =>
            WindowNative.SetWindowPos(Handle, WindowNative.TopMost, (int)Math.Round(x), (int)Math.Round(y), 0, 0, WindowNative.NoSize | WindowNative.NoActivate);
    }

    /// The buttons of the pill: see-through everywhere else, so that clicks reach the program below.
    sealed class HitWindow : Floating
    {
        const int MouseActivate = 0x21, WmKeyDown = 0x100, WmSysKeyDown = 0x104, WmMove = 0x200, LeftDown = 0x201, LeftUp = 0x202, WmLeave = 0x2A3, Activate_ = 0x06, CaptureLost = 0x215;

        readonly Canvas canvas = new() { Width = PillLayout.PanelW, Height = PillLayout.PanelH };
        readonly Dictionary<PillControl, Button> buttons = new();
        /// For screen readers: what needs the person is said once.
        readonly TextBlock live = new() { Opacity = 0, IsHitTestVisible = false };
        /// For screen readers: the drawn "Live" mark.
        readonly TextBlock mark = new() { Opacity = 0, IsHitTestVisible = false, Text = "Live", Visibility = Visibility.Collapsed };
        readonly PillModel model;
        readonly Action moveStart, takeKeys;
        readonly Action<double, double, bool> dragged;
        readonly Func<PillControl, bool> lingers;
        (double x, double y)? drag;
        PillControl? down;
        string? aimedAt;
        bool downWasPersons, tracking;
        public bool HasKeys { get; private set; }
        public bool Dragging => drag != null;

        public HitWindow(PillModel model, Action moveStart, Action<double, double, bool> dragged, Action takeKeys, Func<PillControl, bool> lingers) : base(false)
        {
            this.model = model;
            this.moveStart = moveStart;
            this.dragged = dragged;
            this.takeKeys = takeKeys;
            this.lingers = lingers;
            Width = PillLayout.PanelW;
            Height = PillLayout.PanelH;
            AutomationProperties.SetLiveSetting(live, AutomationLiveSetting.Assertive);
            canvas.Children.Add(live);
            AutomationProperties.SetName(mark, "The model sees the screen live");
            canvas.Children.Add(mark);
            var shape = new FrameworkElementFactory(typeof(Border));
            // Almost clear, so that it can be clicked and is not seen: the drawing is in the window below.
            shape.SetValue(Border.BackgroundProperty, new SolidColorBrush(Color.FromArgb(1, 0, 0, 0)));
            shape.SetValue(Border.CornerRadiusProperty, new CornerRadius(16));
            var template = new ControlTemplate(typeof(Button)) { VisualTree = shape };
            foreach (PillControl c in Enum.GetValues(typeof(PillControl)))
            {
                var control = c;
                var b = new Button { Template = template, Visibility = Visibility.Collapsed, FocusVisualStyle = null };
                // A screen reader presses here, without a click. Yes is not taken that way.
                b.Click += (_, _) => { if (ClickRule.MayBeInvoked(control)) model.Press(control); };
                buttons[c] = b;
                canvas.Children.Add(b);
            }
            Content = canvas;
        }

        protected override void OnSourceInitialized(EventArgs e)
        {
            base.OnSourceInitialized(e);
            HwndSource.FromHwnd(Handle)!.AddHook(Hook);
        }

        public void Say(string words)
        {
            live.Text = words;
            AutomationProperties.SetName(live, words);
            UIElementAutomationPeer.CreatePeerForElement(live)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        }

        public void Sync(PillState s)
        {
            mark.Visibility = s.Watched && !s.IsCompact ? Visibility.Visible : Visibility.Collapsed;
            if (mark.Visibility == Visibility.Visible)
            {
                var at = PillLayout.LiveMark(s);
                Canvas.SetLeft(mark, at.X);
                Canvas.SetTop(mark, at.Y);
                (mark.Width, mark.Height) = (at.W, at.H);
            }
            var shown = s.Controls;
            foreach (var pair in buttons)
            {
                var (c, b) = (pair.Key, pair.Value);
                if (!shown.Contains(c)) { b.Visibility = Visibility.Collapsed; continue; }
                var (name, help) = Named(c, s);
                if (name != AutomationProperties.GetName(b)) AutomationProperties.SetName(b, name);
                AutomationProperties.SetHelpText(b, help);
                b.ToolTip = help != "" ? help : name;
                var r = PillLayout.Rect(c, s);
                if (b.Visibility == Visibility.Visible && lingers(c)) continue;
                Canvas.SetLeft(b, r.X);
                Canvas.SetTop(b, r.Y);
                b.Width = r.W;
                b.Height = r.H;
                b.Visibility = Visibility.Visible;
            }
        }

        (string, string) Named(PillControl c, PillState s) => c switch
        {
            PillControl.Grip => s.HasMore ? ("Show what needs attention", "") : ("Move HandsFlight", "Drag to move"),
            PillControl.Resume => ("Resume", ""),
            PillControl.Remember => ("Remember this task", "Next time it runs at once, without a model"),
            PillControl.Stop => (s.StopEndsTask ? "Stop this task" : "Stop listening", ""),
            PillControl.Start => ("Start listening", ""),
            PillControl.Type => ("Type a request", ""),
            PillControl.Fix => ("Open Setup", "Opens the page that puts this right"),
            PillControl.Close => ("Close", ""),
            PillControl.Yes => ("Yes", model.Snapshot.Deaf ? "Click with the pointer" : $"Click with the pointer, or say \u201C{s.Question?.Say}\u201D"),
            _ => ("No", "Esc also means no"),
        };

        PillControl? At(IntPtr lParam)
        {
            var scale = VisualTreeHelper.GetDpi(this).DpiScaleX;
            var x = (short)((long)lParam & 0xFFFF) / scale;
            var y = (short)(((long)lParam >> 16) & 0xFFFF) / scale;
            foreach (var pair in buttons)
                if (pair.Value.Visibility == Visibility.Visible && new System.Windows.Rect(Canvas.GetLeft(pair.Value), Canvas.GetTop(pair.Value), pair.Value.Width, pair.Value.Height).Contains(x, y))
                    return pair.Key;
            return null;
        }

        static (double, double) Pointer() => Native.GetCursorPos(out var p) ? (p.x, p.y) : (0, 0);

        IntPtr Hook(IntPtr window, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            switch (message)
            {
                case MouseActivate:
                    if (HasKeys) break;
                    handled = true;
                    return (IntPtr)3;
                case WmMove:
                    handled = true;
                    if (!tracking)
                    {
                        var t = new WindowNative.TrackMouse { Size = System.Runtime.InteropServices.Marshal.SizeOf<WindowNative.TrackMouse>(), Flags = 2, Window = window };
                        tracking = WindowNative.TrackMouseEvent(ref t);
                    }
                    if (drag != null) { var (x, y) = Pointer(); dragged(x - drag.Value.x, y - drag.Value.y, false); }
                    else if (down == null) { var c = At(lParam); if (c != model.Hovered) model.Hover(c, Pointer()); }
                    break;
                case WmLeave:
                    tracking = false;
                    if (down == null && model.Hovered != null) model.Hover(null, Pointer());
                    break;
                case LeftDown:
                    handled = true;
                    if (At(lParam) is not { } pressed) break;
                    WindowNative.SetCapture(window);
                    down = model.Pressed = pressed;
                    aimedAt = model.Desk.Question?.Id;
                    downWasPersons = WindowNative.FromThePerson();
                    // Stop does not wait for the button to come up.
                    if (pressed == PillControl.Stop) model.StopButton();
                    if (pressed == PillControl.Grip) { drag = Pointer(); moveStart(); }
                    model.Changed();
                    break;
                case LeftUp:
                    handled = true;
                    var upWasPersons = WindowNative.FromThePerson();
                    var was = down;
                    var from = drag;
                    var inside = At(lParam) == was;
                    Forget();
                    WindowNative.ReleaseCapture();
                    if (was is not { } control) break;
                    if (control == PillControl.Grip)
                    {
                        var (x, y) = Pointer();
                        if (from is { } f && (f.x != x || f.y != y)) dragged(x - f.x, y - f.y, true);
                        else { takeKeys(); model.ReadAgain(); }
                    }
                    else if (control != PillControl.Stop && ClickRule.Counts(control, downWasPersons, upWasPersons, inside, aimedAt, model.Desk.Question?.Id))
                    {
                        if (control == PillControl.Yes) model.Answer(true, aimedAt!);
                        else model.Press(control);
                    }
                    aimedAt = null;
                    model.Changed();
                    break;
                case CaptureLost:
                    Forget();
                    break;
                case WmKeyDown:
                case WmSysKeyDown:
                    if (!HasKeys) break;
                    var shifted = (int)wParam;
                    handled = model.Key(shifted, WindowNative.FromThePerson());
                    if (handled) FocusButton();
                    model.Changed();
                    break;
                case Activate_:
                    if (((long)wParam & 0xFFFF) == 0) DropKeys();
                    break;
            }
            return IntPtr.Zero;
        }

        void Forget()
        {
            drag = null;
            down = null;
            model.Pressed = null;
        }

        /// Gives an open question the keyboard: Tab, Return and Esc.
        public void TakeKeys()
        {
            if (model.Desk.Question == null || HasKeys) return;
            model.FocusQuestion();
            HasKeys = true;
            SetStyles(WindowNative.WsExToolWindow);
            Native.SetForegroundWindow(Handle);
            Activate();
            FocusButton();
            model.Changed();
        }

        /// So that a screen reader says where the keyboard is.
        void FocusButton() { if (model.Focused is { } c) Keyboard.Focus(buttons[c]); }

        public void DropKeys()
        {
            if (!HasKeys) return;
            HasKeys = false;
            model.DropFocus();
            SetStyles(WindowNative.WsExToolWindow | WindowNative.WsExNoActivate);
            model.Changed();
        }
    }

    /// The pill on screen: one window that only draws and lets clicks through, and one above it with the buttons.
    sealed class PillWindow
    {
        /// When the pill moves by itself, the button under the pointer stays for this long. A press that was on its way would
        /// else go to the page below, perhaps to the very button that a question is about.
        const double Linger = 0.8;

        readonly PillModel model;
        readonly Store store;
        readonly Floating drawing = new(true);
        readonly PillView view = new();
        public readonly HitWindow Hits;
        readonly Standing stand = new();
        readonly Announcer announcer = new();
        (double x, double y) dragFrom;
        (PillControl control, double due)? lingering;
        bool rendering;
        /// Where the slab is on the screen, for the thread that watches the person's hand.
        volatile Box[] area = Array.Empty<Box>();

        public PillWindow(PillModel model, Store store)
        {
            this.model = model;
            this.store = store;
            drawing.Width = PillLayout.PanelW;
            drawing.Height = PillLayout.PanelH;
            drawing.Content = view;
            Hits = new HitWindow(model, () => dragFrom = (stand.X, stand.Y), Dragged, () => Hits!.TakeKeys(), Lingers);
            drawing.DpiChanged += (_, _) => Later();
            back.Tick += (_, _) => { back.Stop(); Hits.LetThrough(false); };
        }

        public bool Covers(int x, int y)
        {
            foreach (var b in area) if (b.Has(x, y)) return true;
            return false;
        }

        /// How long the buttons let the pointer through for one press: a press that has gone out arrives a moment later.
        const double Aside = 0.25;
        readonly DispatcherTimer back = new(DispatcherPriority.Send) { Interval = TimeSpan.FromSeconds(Aside) };

        /// Our buttons let the pointer through for a moment, so that what is pressed for the person arrives in the window below. For any thread.
        /// While the windows do not answer, nothing changes, and then the press is not sent.
        public void StepAside()
        {
            try
            {
                drawing.Dispatcher.Invoke(() =>
                {
                    if (Hits.Dragging) return;
                    Hits.LetThrough(true);
                    back.Stop();
                    back.Start();
                }, DispatcherPriority.Send, System.Threading.CancellationToken.None, TimeSpan.FromSeconds(0.3));
            }
            catch (Exception e) when (e is TimeoutException or OperationCanceledException) { }
        }

        void Later() => drawing.Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(Sync));

        /// Brings the windows in line with the model. Only shows, hides and moves; never takes the focus.
        public void Sync()
        {
            var s = model.State;
            if (s.Mode == PillMode.Hidden)
            {
                area = Array.Empty<Box>();
                Hits.DropKeys();
                Hits.Hide();
                drawing.Hide();
                return;
            }
            if (!drawing.IsVisible) drawing.Show();
            if (!Hits.IsVisible) Hits.Show();
            if (model.Desk.Question == null) Hits.DropKeys();
            Place();
            view.Hovered = model.Hovered;
            view.Pressed = model.Pressed;
            view.Focused = model.Focused;
            view.Show(s, model.Motion, model.Meter.Value);
            Hits.Sync(s);
            // The button that takes the place of another one is under the same pointer.
            if (model.Hovered is { } h && !s.Controls.Contains(h))
            {
                PillControl? swap = h == PillControl.Stop ? s.Controls.Contains(PillControl.Type) ? PillControl.Type : PillControl.Start
                    : h is PillControl.Start or PillControl.Type ? PillControl.Stop : null;
                model.Hover(swap is { } c && s.Controls.Contains(c) ? c : null);
            }
            Animate();
        }

        /// Says what needs the person, once.
        public void Announce(string? keys)
        {
            if (announcer.Next(model.State, keys) is { } words && Hits.IsVisible) Hits.Say(words);
        }

        void Animate()
        {
            var moves = view.Moves(Clock.Now);
            if (moves == rendering) return;
            rendering = moves;
            if (moves) CompositionTarget.Rendering += Frame; else CompositionTarget.Rendering -= Frame;
        }

        void Frame(object? sender, EventArgs e)
        {
            view.Draw();
            Animate();
        }

        /// The countdown of a question changes without a word from anybody.
        public void Tick()
        {
            if (model.State.Question != null) view.Draw();
            if (lingering is { } l && Clock.Now >= l.due) { Hits.Sync(model.State); lingering = null; }
        }

        bool Lingers(PillControl c)
        {
            if (c != model.Hovered || Hits.Dragging) return false;
            if (lingering is { } l && l.control == c) return Clock.Now < l.due;
            lingering = (c, Clock.Now + Linger);
            return true;
        }

        public bool Waits => model.State.Question != null || lingering != null;

        void Place()
        {
            if (!Hits.Dragging) stand.Settle(model.State, store.Place, WindowNative.Displays());
            Move();
        }

        void Move()
        {
            var scale = stand.On?.Scale ?? 1;
            var x = stand.X - PillLayout.PanelW * scale / 2;
            var y = stand.Y - (PillLayout.PanelH - PillLayout.Margin) * scale;
            drawing.MoveTo(x, y);
            Hits.MoveTo(x, y);
            var slab = PillLayout.Slab(model.State);
            area = new[] { new Box(x + slab.X * scale, y + slab.Y * scale, slab.W * scale, slab.H * scale) };
        }

        void Dragged(double dx, double dy, bool done)
        {
            var screens = WindowNative.Displays();
            stand.Drag(dragFrom.x + dx, dragFrom.y + dy, screens);
            Move();
            if (!done) return;
            if (stand.Drop(model.State, screens) is { } home) { store.Place = home; store.Save(); }
            Sync();
        }

        /// The place for a window that sits just above the pill: the middle of its lower edge, and the screen.
        public (double x, double y, Display on) Above()
        {
            var screens = WindowNative.Displays();
            stand.Settle(model.State, store.Place, screens);
            var on = stand.On ?? screens[0];
            var lift = model.State.Mode == PillMode.Hidden ? 0 : PillLayout.Height(model.State) + 10;
            return (stand.X, stand.Y - lift * on.Scale, on);
        }

        public void Close()
        {
            back.Stop();
            drawing.Close();
            Hits.Close();
        }
    }
}
