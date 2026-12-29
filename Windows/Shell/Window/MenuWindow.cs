using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace HandsFlight
{
    /// One row of the tray menu below its title, or a thin line between two groups.
    sealed class MenuLine
    {
        public MenuItem Item;
        public string Words = "", Key = "";
        /// A line, not a row.
        public bool Rule;
        /// What this row turns off is on now.
        public bool On;

        public static List<MenuLine> Of(MenuState menu, string model, string ears, HotKey? listen, HotKey? type, HotKey? stop)
        {
            var lines = new List<MenuLine>();
            foreach (var i in menu.Items)
            {
                if (i is MenuItem.Type or MenuItem.Quit) lines.Add(new MenuLine { Rule = true });
                if ((i == MenuItem.Model && model == "") || (i == MenuItem.Ears && ears == "")) continue;
                // Like those two, only once Setup is done.
                if (i == MenuItem.Jobs && model == "" && ears == "") continue;
                var key = i == MenuItem.Stop ? stop : i == MenuItem.Type ? type : i is MenuItem.Listen or MenuItem.Silence ? listen : null;
                var words = i == MenuItem.Model ? $"Model: {model}\u2026" : i == MenuItem.Ears ? $"Ears: {ears}\u2026" : MenuState.Words(i);
                lines.Add(new MenuLine { Item = i, Words = words, Key = key?.Shown ?? "", On = i == MenuItem.Silence });
            }
            return lines;
        }
    }

    /// Which row a key goes to. `at` is -1 while no row is picked.
    static class MenuKeys
    {
        public static int Step(int count, int at, int by) => at < 0 ? (by > 0 ? 0 : count - 1) : (at + by + count) % count;

        /// The next row that starts with the letter. When only one does, it is chosen at once.
        public static (int at, bool choose) Letter(IReadOnlyList<string> words, int at, char letter)
        {
            var found = Enumerable.Range(1, words.Count).Select(k => (Math.Max(at, -1) + k) % words.Count)
                .Where(i => words[i].Length > 0 && char.ToUpperInvariant(words[i][0]) == char.ToUpperInvariant(letter)).ToList();
            return found.Count == 0 ? (at, false) : (found[0], found.Count == 1);
        }
    }

    /// The rows of the menu, in the look of Setup.
    sealed class MenuView : Grid
    {
        /// Room around the card for its shadow.
        public const double Edge = 24;

        public sealed class Row : Button
        {
            internal readonly MenuItem Item;
            internal readonly string Words;
            readonly Border back = new() { CornerRadius = new CornerRadius(6), Padding = new Thickness(6, 6, 12, 7) };
            readonly TextBlock words, key;
            readonly Paper paper;

            internal Row(Parts parts, MenuLine line)
            {
                Item = line.Item;
                Words = line.Words;
                paper = parts.Paper;
                words = parts.Text(line.Words, TextSize.Body);
                words.TextWrapping = TextWrapping.NoWrap;
                words.TextTrimming = TextTrimming.CharacterEllipsis;
                words.MaxWidth = 340;
                key = parts.Small(line.Key);
                key.TextWrapping = TextWrapping.NoWrap;
                key.VerticalAlignment = VerticalAlignment.Center;
                key.Margin = new Thickness(line.Key == "" ? 0 : 28, 0, 0, 0);
                var g = new Grid();
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
                g.ColumnDefinitions.Add(new ColumnDefinition());
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                SetColumn(words, 1);
                SetColumn(key, 2);
                g.Children.Add(words);
                g.Children.Add(key);
                if (line.On)
                    g.Children.Add(new System.Windows.Shapes.Ellipse { Width = 6, Height = 6, Fill = Ink.Paint(paper.Accent), HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(4, 0, 0, 0) });
                back.Child = g;
                Content = back;
                Template = new ControlTemplate(typeof(Button)) { VisualTree = new FrameworkElementFactory(typeof(ContentPresenter)) };
                FocusVisualStyle = null;
                AutomationProperties.SetName(this, line.Words);
                AutomationProperties.SetAcceleratorKey(this, line.Key);
                if (line.On) AutomationProperties.SetItemStatus(this, "On");
                Soft(false);
            }

            /// The fill under the pointer, or under the keys.
            internal void Soft(bool on)
            {
                // A high contrast theme has its own pair of colours for what is picked.
                back.Background = !on ? Brushes.Transparent : paper.Contrast ? Ink.Paint(paper.Accent) : Ink.Paint(paper.Ink_, 0.08);
                words.Foreground = Ink.Paint(on && paper.Contrast ? paper.ButtonInk : paper.Ink_);
                key.Foreground = Ink.Paint(on && paper.Contrast ? paper.ButtonInk : paper.Quiet);
            }

            protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);

            sealed class Peer : ButtonAutomationPeer
            {
                public Peer(Button b) : base(b) { }
                protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.MenuItem;
                protected override string GetClassNameCore() => "MenuItem";
            }
        }

        sealed class Rows : StackPanel
        {
            protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);

            sealed class Peer : FrameworkElementAutomationPeer
            {
                public Peer(FrameworkElement e) : base(e) { }
                protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Menu;
                protected override string GetClassNameCore() => "Menu";
            }
        }

        public readonly List<Row> All = new();
        public Action<MenuItem> Chosen = delegate { };
        public Action Gone = delegate { };
        readonly Rows rows = new() { MinWidth = 248, Focusable = true, FocusVisualStyle = null };
        int at = -1;

        public MenuView(bool dark, string title, List<MenuLine> lines)
        {
            var parts = new Parts(new Paper(dark));
            var paper = parts.Paper;
            AutomationProperties.SetName(rows, "HandsFlight");
            KeyboardNavigation.SetTabNavigation(rows, KeyboardNavigationMode.Cycle);
            var first = parts.Small(title);
            first.Margin = new Thickness(24, 6, 12, 6);
            rows.Children.Add(first);
            rows.Children.Add(Rule(parts));
            foreach (var line in lines)
            {
                if (line.Rule) { rows.Children.Add(Rule(parts)); continue; }
                var row = new Row(parts, line);
                var i = All.Count;
                All.Add(row);
                // Stop does not wait for the button to come up, as on the pill.
                if (line.Item == MenuItem.Stop) row.PreviewMouseLeftButtonDown += (_, e) => { e.Handled = true; Chosen(MenuItem.Stop); };
                row.Click += (_, _) => Chosen(row.Item);
                row.MouseEnter += (_, _) => Pick(i);
                row.MouseLeave += (_, _) => row.Soft(false);
                row.GotKeyboardFocus += (_, _) => Pick(i);
                rows.Children.Add(row);
            }
            var back = new Border { CornerRadius = new CornerRadius(10), Background = Ink.Paint(paper.Raised) };
            if (!paper.Contrast) back.Effect = new DropShadowEffect { BlurRadius = 24, ShadowDepth = 6, Direction = 270, Opacity = paper.Dark ? 0.45 : 0.16, Color = Colors.Black };
            var card = new Border { CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1), BorderBrush = Ink.Paint(paper.Line), Padding = new Thickness(5), Child = rows };
            var sheet = new Grid { Margin = new Thickness(Edge) };
            // The shadow lies beside the words, else it would blur them.
            sheet.Children.Add(back);
            sheet.Children.Add(card);
            Children.Add(sheet);
            PreviewKeyDown += (_, e) => e.Handled = Key(e.Key);
            PreviewTextInput += (_, e) => { if (e.Text.Length == 1) e.Handled = Letter(e.Text[0]); };
        }

        static Border Rule(Parts parts)
        {
            var r = parts.Rule();
            r.Margin = new Thickness(6, 4, 6, 4);
            return r;
        }

        internal int Picked => at;
        internal void TakeKeys() => Keyboard.Focus(rows);

        internal void Pick(int i)
        {
            if (at >= 0) All[at].Soft(false);
            at = i;
            All[i].Soft(true);
            if (!All[i].IsKeyboardFocused) All[i].Focus();
        }

        internal bool Key(System.Windows.Input.Key key)
        {
            switch (key)
            {
                case System.Windows.Input.Key.Up: Pick(MenuKeys.Step(All.Count, at, -1)); return true;
                case System.Windows.Input.Key.Down: Pick(MenuKeys.Step(All.Count, at, 1)); return true;
                case System.Windows.Input.Key.Home: Pick(0); return true;
                case System.Windows.Input.Key.End: Pick(All.Count - 1); return true;
                case System.Windows.Input.Key.Enter: if (at >= 0) Chosen(All[at].Item); return true;
                case System.Windows.Input.Key.Escape: Gone(); return true;
                default: return false;
            }
        }

        internal bool Letter(char letter)
        {
            var (next, choose) = MenuKeys.Letter(All.ConvertAll(r => r.Words), at, letter);
            if (next < 0) return false;
            Pick(next);
            if (choose) Chosen(All[next].Item);
            return true;
        }
    }

    /// The menu of the tray icon: a small window of our own, in no picture of the screen, gone as soon as anything else is wanted.
    sealed class MenuWindow : Floating
    {
        readonly MenuView view;
        readonly DispatcherTimer watch = new() { Interval = TimeSpan.FromMilliseconds(100) };
        bool shut, front;
        int waited;

        /// Where the window is, in physical pixels, for the thread that watches the person's hand. Empty once it is gone.
        public Box[] Area { get; private set; } = Array.Empty<Box>();
        public Action<MenuItem> Chosen = delegate { };
        public Action Gone = delegate { };

        public MenuWindow(bool dark, string title, List<MenuLine> lines) : base(false, takesKeys: true)
        {
            view = new MenuView(dark, title, lines);
            view.Chosen = i => { Shut(); Chosen(i); };
            view.Gone = Shut;
            Content = view;
            view.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            Width = Math.Ceiling(view.DesiredSize.Width);
            Height = Math.Ceiling(view.DesiredSize.Height);
            Deactivated += (_, _) => Shut();
            // A click in the see-through room around the card is a click elsewhere.
            MouseDown += (_, e) => { if (ReferenceEquals(e.OriginalSource, view) || ReferenceEquals(e.OriginalSource, this)) Shut(); };
            // Another program coming in front, also when we never got to be there.
            watch.Tick += (_, _) =>
            {
                if (WindowNative.IsFront(Handle)) front = true;
                else if (front || ++waited > 5) Shut();
            };
        }

        /// `icon` is the icon, or the point that was clicked, in physical pixels.
        public void Open(Box icon, bool byKeys)
        {
            new System.Windows.Interop.WindowInteropHelper(this).EnsureHandle();
            var screen = Placement.Nearest(icon.MidX, icon.MidY, WindowNative.Displays());
            // First onto the right screen, so that it has that screen's size there.
            Put(icon, screen);
            if (!Comfort.ReduceMotion) view.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(120)));
            Show();
            Put(icon, screen);
            if (WindowNative.RectOf(Handle) is { } r) Area = new[] { r };
            Native.SetForegroundWindow(Handle);
            Activate();
            // Something else may have come in front while it opened.
            if (shut) return;
            if (byKeys) view.Pick(0); else view.TakeKeys();
            watch.Start();
        }

        void Put(Box icon, Display screen)
        {
            var size = WindowNative.RectOf(Handle) is { W: > 0 } r ? (w: r.W, h: r.H) : (w: Width * screen.Scale, h: Height * screen.Scale);
            var edge = MenuView.Edge * screen.Scale;
            var (x, y) = Placement.Menu(icon, size.w - 2 * edge, size.h - 2 * edge, screen);
            MoveTo(x - edge, y - edge);
        }

        public void Shut()
        {
            if (shut) return;
            shut = true;
            watch.Stop();
            Area = Array.Empty<Box>();
            Close();
            Gone();
        }
    }
}
