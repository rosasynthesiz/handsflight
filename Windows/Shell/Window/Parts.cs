using System;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace HandsFlight
{
    /// Colours of the setup window, in light and dark. A high contrast theme brings its own.
    sealed class Paper
    {
        public Color Ground, Raised, Well, Ink_, Quiet, Example, Line, Accent, ButtonInk, ButtonGround;
        public bool Dark, Contrast;

        public Paper(bool dark)
        {
            Contrast = Comfort.HighContrast;
            Dark = dark;
            if (Contrast)
            {
                Ground = Raised = Well = SystemColors.WindowColor;
                Ink_ = Quiet = Example = Line = SystemColors.WindowTextColor;
                Accent = SystemColors.HighlightColor;
                ButtonGround = SystemColors.HighlightColor;
                ButtonInk = SystemColors.HighlightTextColor;
                return;
            }
            Ink_ = dark ? Ink.Ivory : Ink.Night;
            Ground = dark ? Color.FromRgb(22, 21, 19) : Ink.Ivory;
            Raised = dark ? Color.FromRgb(34, 32, 30) : Color.FromRgb(255, 253, 249);
            Well = dark ? Color.FromRgb(12, 11, 10) : Color.FromRgb(230, 223, 211);
            Quiet = Ink.Fade(Ink_, 0.66);
            Example = Ink.Fade(Ink_, 0.6);
            Line = Ink.Fade(Ink_, 0.11);
            Accent = dark ? Ink.Accent : Ink.AccentOnIvory;
            ButtonGround = Ink_;
            ButtonInk = dark ? Ink.Night : Ink.Ivory;
        }
    }

    /// The few parts that the pages of Setup are made of.
    sealed class Parts
    {
        public readonly Paper Paper;
        public Parts(Paper paper) { Paper = paper; }

        public TextBlock Text(string words, TextSize size, Color? colour = null, FontWeight? weight = null) => new()
        {
            Text = words, FontFamily = Letters.Font, FontSize = size.Size, LineHeight = size.Line, LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
            Foreground = Ink.Paint(colour ?? Paper.Ink_), FontWeight = weight ?? FontWeights.Normal, TextWrapping = TextWrapping.Wrap,
        };

        public TextBlock Small(string words) => Text(words, TextSize.Small, Paper.Quiet);

        public TextBlock Header(string words)
        {
            var t = Text(words, TextSize.Large, weight: FontWeights.SemiBold);
            return t;
        }

        public static StackPanel Stack(double gap, params UIElement?[] children)
        {
            var s = new StackPanel();
            foreach (var c in children)
            {
                if (c == null) continue;
                if (s.Children.Count > 0 && c is FrameworkElement f) f.Margin = new Thickness(f.Margin.Left, f.Margin.Top + gap, f.Margin.Right, f.Margin.Bottom);
                s.Children.Add(c);
            }
            return s;
        }

        public static StackPanel Side(double gap, params UIElement?[] children)
        {
            var s = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var c in children)
            {
                if (c == null) continue;
                if (s.Children.Count > 0 && c is FrameworkElement f) f.Margin = new Thickness(gap, f.Margin.Top, f.Margin.Right, f.Margin.Bottom);
                s.Children.Add(c);
            }
            return s;
        }

        /// The first one takes the room that the others leave.
        public static DockPanel Fill(UIElement rest, params FrameworkElement?[] right)
        {
            var d = new DockPanel();
            for (var i = right.Length - 1; i >= 0; i--)
                if (right[i] is { } r)
                {
                    DockPanel.SetDock(r, Dock.Right);
                    r.Margin = new Thickness(16, r.Margin.Top, 0, r.Margin.Bottom);
                    d.Children.Add(r);
                }
            d.Children.Add(rest);
            return d;
        }

        /// The one raised sheet on a setup page.
        public Grid Card(UIElement content, bool chosen = false)
        {
            var back = new Border { CornerRadius = new CornerRadius(16), Background = Ink.Paint(Paper.Raised) };
            if (!Paper.Contrast) back.Effect = new DropShadowEffect { BlurRadius = 36, ShadowDepth = 8, Direction = 270, Opacity = Paper.Dark ? 0.35 : 0.09, Color = Colors.Black };
            var edge = new Border { CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(chosen ? 2 : 1), BorderBrush = Ink.Paint(chosen ? Paper.Accent : Paper.Line), IsHitTestVisible = false };
            var g = new Grid();
            // The shadow lies beside the words, else it would blur them.
            g.Children.Add(back);
            g.Children.Add(content);
            g.Children.Add(edge);
            return g;
        }

        public Border Rule(double left = 0) => new() { Height = 1, Background = Ink.Paint(Paper.Line), Margin = new Thickness(left, 0, 0, 0) };

        /// Label on the left, value on the right, a thin line between rows. It grows with a long value.
        public UIElement Row(string label, UIElement value, bool last = false)
        {
            var d = new DockPanel { MinHeight = 49, Margin = new Thickness(20, 0, 20, 0) };
            var name = Text(label, TextSize.Body, Paper.Quiet);
            name.Width = 110;
            name.Margin = new Thickness(0, 13, 16, 13);
            name.VerticalAlignment = VerticalAlignment.Top;
            d.Children.Add(name);
            if (value is FrameworkElement f) f.VerticalAlignment = VerticalAlignment.Center;
            d.Children.Add(value);
            return last ? d : Stack(0, d, Rule(20));
        }

        // MARK: things to press

        Style Ring(double radius)
        {
            var shape = new FrameworkElementFactory(typeof(Border));
            shape.SetValue(Border.BorderBrushProperty, Ink.Paint(Paper.Accent));
            shape.SetValue(Border.BorderThicknessProperty, new Thickness(2));
            shape.SetValue(Border.CornerRadiusProperty, new CornerRadius(radius));
            shape.SetValue(FrameworkElement.MarginProperty, new Thickness(-4));
            var style = new Style(typeof(Control));
            style.Setters.Add(new Setter(Control.TemplateProperty, new ControlTemplate(typeof(Control)) { VisualTree = shape }));
            return style;
        }

        /// Only what is given is drawn: no system chrome.
        T Plain<T>(T control, object content, string name, double radius) where T : ContentControl
        {
            var shape = new FrameworkElementFactory(typeof(Border));
            shape.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            shape.SetValue(Border.CornerRadiusProperty, new CornerRadius(radius));
            shape.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
            var inside = new FrameworkElementFactory(typeof(ContentPresenter));
            inside.SetValue(FrameworkElement.HorizontalAlignmentProperty, new TemplateBindingExtension(Control.HorizontalContentAlignmentProperty));
            inside.SetValue(FrameworkElement.VerticalAlignmentProperty, new TemplateBindingExtension(Control.VerticalContentAlignmentProperty));
            shape.AppendChild(inside);
            control.Template = new ControlTemplate(control.GetType()) { VisualTree = shape };
            control.Background = Brushes.Transparent;
            control.Padding = new Thickness(0);
            control.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            control.VerticalContentAlignment = VerticalAlignment.Center;
            control.FocusVisualStyle = Ring(radius);
            control.Content = content;
            AutomationProperties.SetName(control, name);
            control.IsEnabledChanged += (_, _) => control.Opacity = control.IsEnabled ? 1 : 0.35;
            return control;
        }

        public Button Press(object content, string name, Action act, double radius = 8)
        {
            var b = Plain(new Button(), content, name, radius);
            b.Click += (_, _) => act();
            b.PreviewMouseLeftButtonDown += (_, _) => b.Opacity = 0.8;
            b.PreviewMouseLeftButtonUp += (_, _) => b.Opacity = 1;
            b.MouseLeave += (_, _) => b.Opacity = b.IsEnabled ? 1 : 0.35;
            return b;
        }

        public Button Main(string words, Action act, string? name = null)
        {
            var t = Text(words, TextSize.Body, Paper.ButtonInk, FontWeights.SemiBold);
            t.HorizontalAlignment = HorizontalAlignment.Center;
            var b = Press(t, name ?? words, act, 19);
            b.Background = Ink.Paint(Paper.ButtonGround);
            b.Padding = new Thickness(20, 0, 20, 0);
            b.Height = 38;
            b.VerticalAlignment = VerticalAlignment.Center;
            return b;
        }

        public Button Quiet(string words, Action act, bool underlined = false, string? name = null, TextSize? size = null)
        {
            var t = Text(words, size ?? TextSize.Body, Paper.Quiet);
            if (underlined) t.TextDecorations = TextDecorations.Underline;
            var b = Press(t, name ?? words, act);
            b.VerticalAlignment = VerticalAlignment.Center;
            b.HorizontalAlignment = HorizontalAlignment.Left;
            return b;
        }

        /// One of a few answers. A screen reader hears which one is chosen.
        public RadioButton Choice(object content, string name, string group, bool chosen, Action pick, double radius)
        {
            var b = Plain(new RadioButton { GroupName = group, IsChecked = chosen }, content, name, radius);
            b.Click += (_, _) => pick();
            return b;
        }

        /// A few short answers in one line of text.
        public StackPanel Tabs(string group, string[] names, string? chosen, Action<string> pick)
        {
            var s = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var n in names)
            {
                var on = n == chosen;
                var t = Text(n, TextSize.Body, on ? Paper.Ink_ : Paper.Quiet, on ? FontWeights.SemiBold : FontWeights.Normal);
                var b = Choice(t, n, group, on, () => pick(n), 6);
                b.Margin = new Thickness(s.Children.Count > 0 ? 16 : 0, 0, 0, 0);
                s.Children.Add(b);
            }
            return s;
        }

        /// Without words it is the switch alone, for a row with more in it.
        public CheckBox Switch(UIElement? words, string name, bool on, Action<bool> set)
        {
            var knob = new Border { Width = 14, Height = 14, CornerRadius = new CornerRadius(7), Margin = new Thickness(3), Background = Ink.Paint(Paper.Contrast ? Paper.Ground : Ink.Ivory) };
            var track = new Border { Width = 36, Height = 20, CornerRadius = new CornerRadius(10), Child = knob, VerticalAlignment = VerticalAlignment.Center };
            void Draw(bool o)
            {
                track.Background = Ink.Paint(o ? Paper.Accent : Ink.Fade(Paper.Ink_, 0.3));
                knob.HorizontalAlignment = o ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            }
            Draw(on);
            var b = Plain(new CheckBox { IsChecked = on }, words == null ? track : Fill(words, track), name, 8);
            b.Click += (_, _) => { var now = b.IsChecked == true; Draw(now); set(now); };
            return b;
        }

        /// A text field with no box of its own. The example is shown while it is empty.
        public Grid Field(string label, string value, Action<string> changed, string example = "", TextSize? size = null, FontWeight? weight = null)
        {
            var s = size ?? TextSize.Body;
            var box = new TextBox
            {
                Text = value, Background = Brushes.Transparent, BorderThickness = new Thickness(0), Padding = new Thickness(0), Foreground = Ink.Paint(Paper.Ink_),
                CaretBrush = Ink.Paint(Paper.Ink_), FontFamily = Letters.Font, FontSize = s.Size, FontWeight = weight ?? FontWeights.Normal, VerticalAlignment = VerticalAlignment.Center,
            };
            AutomationProperties.SetName(box, label);
            var hint = Text(example, s, Paper.Example);
            hint.TextWrapping = TextWrapping.NoWrap;
            hint.TextTrimming = TextTrimming.CharacterEllipsis;
            hint.Margin = new Thickness(2, 0, 0, 0);
            hint.VerticalAlignment = VerticalAlignment.Center;
            hint.IsHitTestVisible = false;
            hint.Visibility = value == "" ? Visibility.Visible : Visibility.Collapsed;
            box.TextChanged += (_, _) => { hint.Visibility = box.Text == "" ? Visibility.Visible : Visibility.Collapsed; changed(box.Text); };
            var g = new Grid { MinWidth = 40, Background = Brushes.Transparent };
            g.Children.Add(hint);
            g.Children.Add(box);
            return g;
        }

        public ScrollViewer Scroll(UIElement content)
        {
            var s = new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false };
            ThinBars(s.Resources);
            return s;
        }

        /// A thin bar in the colours of the page.
        public void ThinBars(ResourceDictionary into)
        {
            var thumb = new FrameworkElementFactory(typeof(Border));
            thumb.SetValue(Border.BackgroundProperty, Ink.Paint(Ink.Fade(Paper.Ink_, 0.28)));
            thumb.SetValue(Border.CornerRadiusProperty, new CornerRadius(3));
            var style = new Style(typeof(Thumb));
            style.Setters.Add(new Setter(Control.TemplateProperty, new ControlTemplate(typeof(Thumb)) { VisualTree = thumb }));
            var track = new FrameworkElementFactory(typeof(ThinTrack), "PART_Track");
            var bar = new Style(typeof(ScrollBar));
            bar.Resources.Add(typeof(Thumb), style);
            bar.Setters.Add(new Setter(FrameworkElement.WidthProperty, 6.0));
            bar.Setters.Add(new Setter(FrameworkElement.MinWidthProperty, 6.0));
            bar.Setters.Add(new Setter(Control.TemplateProperty, new ControlTemplate(typeof(ScrollBar)) { VisualTree = track }));
            into.Add(typeof(ScrollBar), bar);
        }
    }

    /// The track of a vertical bar. It brings its own thumb.
    sealed class ThinTrack : Track
    {
        public ThinTrack() { IsDirectionReversed = true; Thumb = new Thumb(); }
    }
}
