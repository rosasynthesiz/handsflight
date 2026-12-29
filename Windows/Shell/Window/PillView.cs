using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace HandsFlight
{
    /// The pill and the card that grows out of it. Drawing only: clicks are taken by a window that sits over `PillLayout` places.
    sealed class PillView : Grid
    {
        /// Growing takes as long as on the Mac.
        const double GrowTime = 0.34;

        readonly Border shadow = new() { HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top };
        readonly Face face;

        PillState state = new();
        MarkMotion motion = new();
        Func<double, double> level = _ => 0;
        public PillControl? Hovered, Pressed, Focused;
        /// Previews pass a fixed moment.
        public double? FrozenAt;
        Box from, to;
        double grownAt = -1;

        public PillView()
        {
            Width = PillLayout.PanelW;
            Height = PillLayout.PanelH;
            face = new Face(this);
            Children.Add(shadow);
            Children.Add(face);
            shadow.Effect = new DropShadowEffect { BlurRadius = 44, ShadowDepth = 10, Direction = 270, Opacity = 0.34, Color = Colors.Black };
        }

        public void Show(PillState next, MarkMotion moves, Func<double, double> voice)
        {
            var target = next.Mode == PillMode.Hidden ? default : PillLayout.Slab(next);
            if (!target.Equals(to))
            {
                from = to.W == 0 || Comfort.ReduceMotion ? target : Now(Clock.Now);
                to = target;
                grownAt = Clock.Now;
            }
            state = next;
            motion = moves;
            level = voice;
            Draw();
        }

        Box Now(double t)
        {
            var k = Math.Min(Math.Max((t - grownAt) / GrowTime, 0), 1);
            if (k >= 1 || FrozenAt != null) return to;
            var e = 1 - Math.Pow(1 - k, 3);
            double M(double a, double b) => a + (b - a) * e;
            return new Box(M(from.X, to.X), M(from.Y, to.Y), M(from.W, to.W), M(from.H, to.H));
        }

        /// Whether the picture still changes by itself.
        public bool Moves(double t)
        {
            if (state.Mode == PillMode.Hidden) return false;
            if (t - grownAt < GrowTime || t - grownAt < 0) return true;
            if (motion.Arrived(t) < 1 && !Comfort.ReduceMotion) return true;
            return state.Mode == PillMode.Hearing || (!Comfort.ReduceMotion && state.Mode is PillMode.Thinking or PillMode.Acting);
        }

        public void Draw()
        {
            var t = FrozenAt ?? Clock.Now;
            var slab = Now(t);
            shadow.Margin = new Thickness(slab.X, slab.Y, 0, 0);
            shadow.Width = slab.W;
            shadow.Height = slab.H;
            shadow.CornerRadius = new CornerRadius(Radius);
            shadow.Background = state.Mode == PillMode.Hidden ? null : Ink.Paint(PillColours.Now.Surface);
            face.InvalidateVisual();
        }

        double Radius => state.IsCompact ? PillLayout.CompactH / 2 : PillLayout.Radius;

        sealed class Face : FrameworkElement
        {
            readonly PillView v;
            public Face(PillView view) { v = view; }

            protected override void OnRender(DrawingContext g)
            {
                var s = v.state;
                if (s.Mode == PillMode.Hidden) return;
                var colours = PillColours.Now;
                var contrast = Comfort.HighContrast;
                var t = v.FrozenAt ?? Clock.Now;
                var ink = colours.Ink_;
                var words = Ink.Fade(ink, contrast ? 1 : 0.97);
                var quiet = Ink.Fade(ink, contrast ? 1 : 0.66);
                var slab = Of(v.Now(t));
                var radius = v.Radius;
                g.DrawRoundedRectangle(Ink.Paint(colours.Surface), null, slab, radius, radius);
                // A lit upper rim gives the slab thickness and keeps it visible on a black desktop.
                var rim = contrast ? (Brush)Ink.Paint(ink) : new LinearGradientBrush(Ink.Fade(Ink.Ivory, 0.30), Ink.Fade(Ink.Ivory, 0.10), 90);
                g.DrawRoundedRectangle(null, new Pen(rim, 1), Inset(slab, 0.5), radius - 0.5, radius - 0.5);
                Rim(g, slab, radius, t, colours);

                g.PushClip(new RectangleGeometry(slab, radius, radius));
                var bottom = PillLayout.PanelH - PillLayout.Margin;
                if (s.Question is { } q)
                {
                    var fit = PillLayout.QuestionFit(q.Text);
                    var top = bottom - PillLayout.RowHeight(s) - PillLayout.Button - PillLayout.QuestionHeight(q.Text);
                    Say(g, q.Text, fit.size, PillLayout.Margin + 22, top + PillLayout.QuestionTop, PillLayout.QuestionWidth, ink, FontWeights.SemiBold, fit.lines);
                }
                if (s.Note is { } n)
                {
                    var fit = PillLayout.NoteFit(n.Text);
                    var top = bottom - PillLayout.RowHeight(s) - PillLayout.NoteHeight(n.Text);
                    Say(g, n.Text, fit.size, PillLayout.Margin + 22, top + PillLayout.NoteTop, PillLayout.NoteWidth, ink, FontWeights.SemiBold, fit.lines);
                }
                if (!s.IsCompact) Row(g, s, s.LineIsQuiet ? quiet : words, quiet, t, bottom);
                g.Pop();

                Glyph(g, s, t, colours);
                foreach (var c in s.Controls)
                    if (c != PillControl.Grip) Control(g, s, c, colours, quiet);
            }

            static System.Windows.Rect Of(Box b) => new(b.X, b.Y, Math.Max(0, b.W), Math.Max(0, b.H));
            static System.Windows.Rect Inset(System.Windows.Rect r, double by) => new(r.X + by, r.Y + by, Math.Max(0, r.Width - 2 * by), Math.Max(0, r.Height - 2 * by));

            static void Say(DrawingContext g, string text, TextSize size, double x, double y, double width, Color colour, FontWeight weight, int lines) =>
                g.DrawText(Letters.Lay(text, size, width, colour, weight, lines), new Point(x, y));

            /// The bottom row: at most two lines, or more for a problem. Live words always end with the newest one.
            void Row(DrawingContext g, PillState s, Color colour, Color quiet, double t, double bottom)
            {
                var line = TextSize.Body.Line;
                var lines = PillLayout.Lines(s);
                var width = PillLayout.LineWidth(s);
                var y = bottom - PillLayout.Lift(s) - (PillLayout.Row - line) / 2 - lines * line;
                var x = PillLayout.Margin + PillLayout.Row;
                var live = s.Mode is PillMode.Hearing or PillMode.Thinking;
                if (s.Line != "")
                {
                    var text = Letters.Lay(s.Line, TextSize.Body, width, colour, FontWeights.Normal, live ? 0 : PillLayout.Most(s));
                    // Room below for letters that reach under the line, as in Tamil.
                    g.PushClip(new RectangleGeometry(new System.Windows.Rect(x - 5, y, width + 10, lines * line + 5)));
                    g.DrawText(text, new Point(x, y - Math.Max(0, text.Height - lines * line)));
                    g.Pop();
                }
                if (s.Question is { } q)
                {
                    var left = $"No in {Math.Max(0, (int)Math.Ceiling(q.Expires - t))} s";
                    var text = Letters.Lay(left, TextSize.Small, 0, quiet, FontWeights.Normal);
                    g.DrawText(text, new Point(x + width + PillLayout.TimeLeftWidth - text.WidthIncludingTrailingWhitespace, y + (lines - 1) * line + (line - TextSize.Small.Line) / 2));
                }
                else if (s.Watched)
                {
                    var mark = PillLayout.LiveMark(s);
                    var text = Letters.Lay("Live", TextSize.Small, 0, quiet, FontWeights.Normal);
                    var left = mark.Right - text.WidthIncludingTrailingWhitespace;
                    g.DrawText(text, new Point(left, mark.MidY - TextSize.Small.Line / 2));
                    g.DrawEllipse(Ink.Paint(PillColours.Now.Accent), null, new Point(left - 8, mark.MidY), 3, 3);
                }
                else if (s.Receipt != "")
                {
                    var text = Letters.Lay(s.Receipt, TextSize.Small, 0, quiet, FontWeights.Normal);
                    g.DrawText(text, new Point(x + width + PillLayout.ReceiptWidth(s.Receipt) - text.WidthIncludingTrailingWhitespace, y + (lines - 1) * line + (line - TextSize.Small.Line) / 2));
                }
            }

            /// The pill's edge says the same as the five marks, large enough to catch from the corner of an eye.
            void Rim(DrawingContext g, System.Windows.Rect slab, double radius, double t, PillColours colours)
            {
                var width = Comfort.HighContrast ? 3.5 : 1.5;
                var box = Inset(slab, width / 2);
                var r = radius - width / 2;
                switch (v.motion.Mode)
                {
                    case PillMode.Hearing: g.DrawRoundedRectangle(null, new Pen(Ink.Paint(colours.Ink_, 0.7 * v.level(t)), width), box, r, r); break;
                    case PillMode.Thinking when Comfort.ReduceMotion: g.DrawRoundedRectangle(null, new Pen(Ink.Paint(colours.Ink_, 0.45), width), box, r, r); break;
                    case PillMode.Thinking:
                        // Shorter and shorter strokes on top of each other: a soft tail with no seams.
                        var round = 2 * (box.Width + box.Height - 4 * r) + 2 * Math.PI * r;
                        var head = t / Marks.TurnTime / 1.4 % 1;
                        const int layers = 16;
                        for (var i = 0; i < layers; i++)
                        {
                            var length = 0.3 * Math.Pow(1 - (double)i / layers, 1.4) * round / width;
                            var pen = new Pen(Ink.Paint(colours.Ink_, 0.14), width)
                            { DashStyle = new DashStyle(new[] { length, round / width - length }, (length - head * round / width)), DashCap = PenLineCap.Round };
                            g.DrawRoundedRectangle(null, pen, box, r, r);
                        }
                        break;
                    case PillMode.Acting: g.DrawRoundedRectangle(null, new Pen(Ink.Paint(colours.Accent, 0.9), width), box, r, r); break;
                }
            }

            /// The five marks.
            void Glyph(DrawingContext g, PillState s, double t, PillColours colours)
            {
                var grip = PillLayout.Rect(PillControl.Grip, s);
                var side = s.IsCompact ? 22.0 : 28.0;
                var x = grip.MidX + (s.IsCompact ? 3 : 0);
                var y = grip.MidY;
                // The "!" belongs to the whole message, so it stands in the middle of its lines.
                if (s.Mode == PillMode.Problem && !s.IsCompact) y -= PillLayout.Lift(s) + TextSize.Body.Line / 2 * (PillLayout.Lines(s) - 1);
                DrawMarks(g, v.motion, t, v.level(t), x - side / 2, y - side / 2, side, colours.Ink_, colours.Accent);
                // No room for the word, but it always shows.
                if (s.IsCompact && s.Watched) g.DrawEllipse(Ink.Paint(colours.Accent), null, new Point(grip.MidX + 17, y - 11), 3, 3);
            }

            void Control(DrawingContext g, PillState s, PillControl c, PillColours colours, Color quiet)
            {
                var box = PillLayout.Rect(c, s);
                var r = Of(box);
                var centre = new Point(box.MidX, box.MidY);
                var lift = v.Hovered == c ? 0.10 : 0;
                var ink = colours.Ink_;
                var shrink = v.Pressed == c && !Comfort.ReduceMotion;
                if (shrink) g.PushTransform(new ScaleTransform(0.96, 0.96, centre.X, centre.Y));
                var slot = PillLayout.Radius - PillLayout.Inset;
                var outline = Comfort.HighContrast ? new Pen(Ink.Paint(ink), 1) : null;
                void Disc(double alpha) => g.DrawEllipse(Ink.Paint(ink, alpha + lift), outline, centre, box.W / 2, box.H / 2);
                void Icon(string glyph, double size, Color colour)
                {
                    var text = new FormattedText(glyph, System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(Letters.Icons, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal), size, Ink.Paint(colour), 1.0);
                    g.DrawText(text, new Point(centre.X - text.Width / 2, centre.Y - text.Height / 2));
                }
                void Label(string text, Color colour)
                {
                    var laid = Letters.Lay(text, TextSize.Body, 0, colour, FontWeights.SemiBold);
                    g.DrawText(laid, new Point(centre.X - laid.Width / 2, centre.Y - TextSize.Body.Line / 2));
                }
                switch (c)
                {
                    case PillControl.Fix:
                        g.DrawRoundedRectangle(Ink.Paint(colours.Accent, v.Hovered == c ? 1 : 0.94), null, r, box.H / 2, box.H / 2);
                        Label("Open Setup", colours.OnAccent);
                        break;
                    case PillControl.Stop:
                        Disc(0.14);
                        var side = s.IsCompact ? 10 : 11;
                        g.DrawRoundedRectangle(Ink.Paint(ink), null, new System.Windows.Rect(centre.X - side / 2.0, centre.Y - side / 2.0, side, side), 2.5, 2.5);
                        break;
                    case PillControl.Start: Disc(0.14); Icon("\uE720", s.IsCompact ? 14 : 16, ink); break;
                    case PillControl.Type: Disc(0.14); Icon("\uE765", s.IsCompact ? 14 : 16, ink); break;
                    case PillControl.Close: Disc(0.08); Icon("\uE8BB", 10, Ink.Fade(ink, 0.9)); break;
                    case PillControl.Resume:
                        Disc(0.14);
                        var triangle = new StreamGeometry();
                        using (var p = triangle.Open())
                        {
                            p.BeginFigure(new Point(centre.X - 4, centre.Y - 6.5), true, true);
                            p.LineTo(new Point(centre.X + 7, centre.Y), true, false);
                            p.LineTo(new Point(centre.X - 4, centre.Y + 6.5), true, false);
                        }
                        g.DrawGeometry(Ink.Paint(ink), null, triangle);
                        break;
                    case PillControl.Remember:
                        Disc(0.14);
                        var bookmark = new StreamGeometry();
                        using (var p = bookmark.Open())
                        {
                            p.BeginFigure(new Point(centre.X - 4.5, centre.Y - 6), false, true);
                            p.LineTo(new Point(centre.X + 4.5, centre.Y - 6), true, false);
                            p.LineTo(new Point(centre.X + 4.5, centre.Y + 6), true, false);
                            p.LineTo(new Point(centre.X, centre.Y + 2.5), true, false);
                            p.LineTo(new Point(centre.X - 4.5, centre.Y + 6), true, false);
                        }
                        g.DrawGeometry(null, new Pen(Ink.Paint(ink), 1.5) { LineJoin = PenLineJoin.Round }, bookmark);
                        break;
                    case PillControl.Yes:
                        g.DrawRoundedRectangle(Ink.Paint(colours.Accent, v.Hovered == c ? 1 : 0.94), null, r, slot, slot);
                        Label("Yes", colours.OnAccent);
                        break;
                    case PillControl.No:
                        g.DrawRoundedRectangle(Ink.Paint(ink, 0.10 + lift), outline, r, slot, slot);
                        Label("No", ink);
                        var esc = Letters.Lay("esc", TextSize.Small, 0, quiet, FontWeights.Normal);
                        g.DrawText(esc, new Point(r.Right - 14 - esc.Width, centre.Y - TextSize.Small.Line / 2));
                        break;
                }
                if (v.Focused == c) g.DrawRoundedRectangle(null, new Pen(Ink.Paint(ink), 2), Inset(r, -3), slot + 3, slot + 3);
                if (shrink) g.Pop();
            }
        }

        /// The five marks in a square: in the pill, on the icons and in Setup.
        public static void DrawMarks(DrawingContext g, MarkMotion motion, double t, double level, double x, double y, double side, Color ink, Color accent)
        {
            var k = side / Marks.BoxSide;
            g.PushTransform(new TranslateTransform(x, y));
            g.PushTransform(new ScaleTransform(k, k));
            var centre = new Point(Marks.BoxSide / 2, Marks.BoxSide / 2);
            if (motion.Mode == PillMode.Acting)
            {
                var ring = Comfort.ReduceMotion ? (radius: 11.0, alpha: 0.55) : Marks.Ring(Math.Max(0, t - motion.Beat));
                g.DrawEllipse(null, new Pen(Ink.Paint(accent, ring.alpha * motion.Arrived(t)), 1.6), centre, ring.radius, ring.radius);
            }
            foreach (var m in motion.At(t, level, Comfort.ReduceMotion))
            {
                g.PushTransform(new TranslateTransform(m.X, m.Y));
                g.PushTransform(new RotateTransform(m.Turn * 180 / Math.PI));
                var round = Math.Min(m.W, m.H) / 2;
                g.DrawRoundedRectangle(Ink.Paint(Ink.Mix(ink, accent, m.Warm), m.Alpha), null, new System.Windows.Rect(-m.W / 2, -m.H / 2, m.W, m.H), round, round);
                g.Pop();
                g.Pop();
            }
            g.Pop();
            g.Pop();
        }
    }
}
