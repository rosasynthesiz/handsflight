using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace HandsFlight
{
    /// A calm ring round one control, in the accent. It breathes three times and then stands still.
    sealed class RingView : FrameworkElement
    {
        const double Breath = 1.4;
        public double Born = Clock.Now;
        public double? FrozenAt;
        public bool Breathes => FrozenAt == null && !Comfort.ReduceMotion && Clock.Now - Born < Breath * 3;

        protected override void OnRender(DrawingContext g)
        {
            var age = (FrozenAt ?? Clock.Now) - Born;
            var calm = Comfort.ReduceMotion || age > Breath * 3;
            var wave = calm ? 0 : (1 - Math.Cos(age / Breath * 2 * Math.PI)) / 2;
            var gap = 6 - 4 * wave;
            var box = new System.Windows.Rect(gap, gap, Math.Max(0, ActualWidth - 2 * gap), Math.Max(0, ActualHeight - 2 * gap));
            var r = Math.Min(12, Math.Min(box.Width, box.Height) / 2);
            // The dark line under the accent keeps the ring visible on yellow and white.
            g.DrawRoundedRectangle(null, new Pen(Ink.Paint(Ink.Night, 0.35), 5), box, r, r);
            g.DrawRoundedRectangle(null, new Pen(Ink.Paint(PillColours.Now.Accent), 2.5), box, r, r);
        }
    }

    /// Shows where a pointer action landed: the same ring as the pill's working mark, gone in under half a second.
    sealed class MarkerView : FrameworkElement
    {
        public const double Life = 0.42, Side = 56;
        public double Born = Clock.Now;
        public double? FrozenAt;

        protected override void OnRender(DrawingContext g)
        {
            var k = Math.Min(Math.Max(((FrozenAt ?? Clock.Now) - Born) / Life, 0), 1);
            var outward = Comfort.ReduceMotion ? 0.7 : 1 - Math.Pow(1 - k, 3);
            var centre = new Point(Side / 2, Side / 2);
            var alpha = 1 - k * k;
            var accent = PillColours.Now.Accent;
            var r = 5 + 15 * outward;
            g.DrawEllipse(null, new Pen(Ink.Paint(Ink.Night, 0.32 * alpha), 3.5), centre, r, r);
            g.DrawEllipse(null, new Pen(Ink.Paint(accent, alpha), 1.75), centre, r, r);
            g.DrawEllipse(Ink.Paint(accent, alpha), null, centre, 3.6 * (1 - k), 3.6 * (1 - k));
        }
    }

    /// Rings the place on the screen that a card is about. Clicks go through it. It goes away with the card; for a note also by
    /// itself after a while, because the page below may scroll.
    sealed class RingWindow
    {
        const double Life = 12;
        readonly Floating window = new(true);
        readonly RingView view = new();
        (string? card, Box? place) shown;
        double? going;

        public RingWindow() { window.Content = view; }

        public void Follow(PillState s)
        {
            if (shown.card == s.Card && Equals(shown.place, s.Place)) return;
            shown = (s.Card, s.Place);
            going = null;
            if (s.Place is not { } place) { window.Hide(); return; }
            var screen = Placement.Nearest(place.MidX, place.MidY, WindowNative.Displays());
            var box = place.Grown(Standing.RingRoom * screen.Scale);
            window.Width = box.W / screen.Scale;
            window.Height = box.H / screen.Scale;
            view.Born = Clock.Now;
            window.Show();
            window.MoveTo(box.X, box.Y);
            view.InvalidateVisual();
            if (s.Question == null) going = Clock.Now + Life;
        }

        public bool Waits => window.IsVisible;
        public void Tick()
        {
            if (view.Breathes) view.InvalidateVisual();
            if (going is { } g && Clock.Now >= g) { going = null; window.Hide(); }
        }
        public void Close() => window.Close();
    }

    sealed class MarkerWindow
    {
        readonly Floating window = new(true);
        readonly MarkerView view = new();
        readonly DispatcherTimer frames = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(16) };

        public MarkerWindow()
        {
            window.Width = window.Height = MarkerView.Side;
            window.Content = view;
            frames.Tick += (_, _) =>
            {
                if (Clock.Now - view.Born >= MarkerView.Life) Hide();
                else view.InvalidateVisual();
            };
        }

        public void Show(double x, double y)
        {
            var scale = Placement.Nearest(x, y, WindowNative.Displays()).Scale;
            view.Born = Clock.Now;
            window.Show();
            window.MoveTo(x - MarkerView.Side * scale / 2, y - MarkerView.Side * scale / 2);
            view.InvalidateVisual();
            frames.Start();
        }

        public void Hide()
        {
            frames.Stop();
            window.Hide();
        }

        public void Close() { Hide(); window.Close(); }
    }

    /// The typed request, for quiet places. Same slab as the pill.
    sealed class TypeView : Grid
    {
        public static readonly double Wide = PillLayout.PanelW, High = PillLayout.Row + PillLayout.Margin * 2;
        public readonly TextBox Field;
        /// The text, and whether the person pressed Return.
        public Action<string, bool> Submit = delegate { };
        public Action Cancel = delegate { };
        /// The same test as for the Yes button. The on-screen keyboard of Windows counts as the person, and input that a remote
        /// control makes up does not: it can ask for something, but not say yes to a question.
        public Func<bool> FromThePerson = WindowNative.FromThePerson;

        public TypeView(string text = "")
        {
            Width = Wide;
            Height = High;
            var colours = PillColours.Now;
            var slab = new Border
            {
                Width = PillLayout.Wide, Height = PillLayout.Row, CornerRadius = new CornerRadius(PillLayout.Radius), Background = Ink.Paint(colours.Surface),
                BorderBrush = Ink.Paint(colours.Ink_, Comfort.HighContrast ? 1 : 0.2), BorderThickness = new Thickness(1),
                Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 44, ShadowDepth = 10, Direction = 270, Opacity = 0.34, Color = Colors.Black },
            };
            var inside = new Grid { Width = PillLayout.Wide, Height = PillLayout.Row };
            var hint = new TextBlock
            {
                Text = "Type what you want done", Foreground = Ink.Paint(colours.Ink_, 0.66), FontFamily = Letters.Font, FontSize = TextSize.Body.Size,
                Margin = new Thickness(26, 0, 24, 0), VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false,
            };
            Field = new TextBox
            {
                Text = text, Foreground = Ink.Paint(colours.Ink_), CaretBrush = Ink.Paint(colours.Accent), Background = Brushes.Transparent, BorderThickness = new Thickness(0),
                FontFamily = Letters.Font, FontSize = TextSize.Body.Size, Margin = new Thickness(22, 0, 22, 0), VerticalAlignment = VerticalAlignment.Center, MaxLength = 2000,
            };
            System.Windows.Automation.AutomationProperties.SetName(Field, "Type what you want done");
            void Hint() => hint.Visibility = Field.Text == "" ? Visibility.Visible : Visibility.Collapsed;
            Field.TextChanged += (_, _) => Hint();
            Hint();
            Field.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape) { e.Handled = true; Cancel(); }
                if (e.Key != Key.Return) return;
                e.Handled = true;
                var t = Field.Text.Trim();
                if (t == "") Cancel(); else Submit(t, FromThePerson());
            };
            inside.Children.Add(hint);
            inside.Children.Add(Field);
            // The shadow lies beside the words, else it would blur them.
            Children.Add(slab);
            Children.Add(inside);
        }
    }

    /// Takes the keyboard while it is open.
    sealed class TypeWindow
    {
        Floating? window;
        public bool IsOpen => window != null;

        public void Open(double x, double y, Display on, Action<string, bool> submit)
        {
            Close();
            var view = new TypeView();
            var w = window = new Floating(false, takesKeys: true) { Width = TypeView.Wide, Height = TypeView.High, Content = view };
            view.Submit = (t, byHand) => { Close(); submit(t, byHand); };
            view.Cancel = Close;
            w.Show();
            // The lower edge of the field stands where the lower edge of the pill would.
            w.MoveTo(x - TypeView.Wide * on.Scale / 2, y - (TypeView.High - PillLayout.Margin) * on.Scale);
            Native.SetForegroundWindow(w.Handle);
            w.Activate();
            view.Field.Focus();
            w.Deactivated += (_, _) => { if (window == w) Close(); };
        }

        public void Close()
        {
            var w = window;
            window = null;
            w?.Close();
        }
    }
}
