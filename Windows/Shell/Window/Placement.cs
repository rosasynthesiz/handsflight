using System;
using System.Collections.Generic;
using System.Linq;

namespace HandsFlight
{
    /// Where the person put the pill: the middle of its lower edge, counted from the lower middle of that screen, in units that do
    /// not depend on the scaling.
    sealed class PillPlace
    {
        public string Display = "";
        public double Dx, Up;
    }

    /// One screen, in physical pixels of the whole desktop.
    sealed class Display
    {
        public string Id = "";
        public Box Bounds, Work;
        /// 1 at 100 %, 1.5 at 150 %.
        public double Scale = 1;
    }

    static class Placement
    {
        public const double Gap = 20;

        /// The screen under the point, or the nearest one when it was dropped between two.
        public static Display Nearest(double x, double y, IReadOnlyList<Display> displays)
        {
            double Far(Display d)
            {
                var dx = Math.Max(Math.Max(d.Bounds.X - x, 0), x - d.Bounds.Right);
                var dy = Math.Max(Math.Max(d.Bounds.Y - y, 0), y - d.Bounds.Bottom);
                return dx * dx + dy * dy;
            }
            return displays.OrderBy(Far).First();
        }

        /// The top left corner of the tray menu: beside the icon, on the side away from the taskbar's edge, inside the work area.
        public static (double x, double y) Menu(Box icon, double width, double height, Display d)
        {
            var (w, b) = (d.Work, d.Bounds);
            // The edge the icon lies beyond; else, with a taskbar that hides itself or in its overflow, the nearest one.
            var side = icon.MidY >= w.Bottom ? 0 : icon.MidY < w.Y ? 1 : icon.MidX < w.X ? 2 : icon.MidX >= w.Right ? 3
                : new[] { b.Bottom - icon.MidY, icon.MidY - b.Y, icon.MidX - b.X, b.Right - icon.MidX }
                    .Select((far, i) => (far, i)).OrderBy(p => p.far).First().i;
            var (x, y) = side switch
            {
                0 => (icon.MidX - width / 2, icon.Y - height),
                1 => (icon.MidX - width / 2, icon.Bottom),
                2 => (icon.Right, icon.MidY - height / 2),
                _ => (icon.X - width, icon.MidY - height / 2),
            };
            return (Math.Max(w.X, Math.Min(x, w.Right - width)), Math.Max(w.Y, Math.Min(y, w.Bottom - height)));
        }

        /// The point is the middle of the lower edge of the pill. `displays[0]` is the main one. A screen that is gone falls back to
        /// it, and `place` stays saved for when it returns.
        public static (double x, double y, Display on) Anchor(PillPlace? place, IReadOnlyList<Display> displays, double width, double height)
        {
            var d = displays.FirstOrDefault(s => s.Id == place?.Display) ?? displays[0];
            var (x, y) = Clamp(d.Work.MidX + (place?.Dx ?? 0) * d.Scale, d.Work.Bottom - (place?.Up ?? Gap) * d.Scale, d, width, height);
            return (x, y, d);
        }

        /// Keeps the whole pill on the screen. `width` and `height` are without the scaling.
        public static (double x, double y) Clamp(double x, double y, Display d, double width, double height)
        {
            var v = d.Work;
            var half = (width / 2 + 6) * d.Scale;
            return (Math.Max(v.X + half, Math.Min(x, v.Right - half)), Math.Max(v.Y + (height + 6) * d.Scale, Math.Min(y, v.Bottom - 6 * d.Scale)));
        }

        public static Box Card(double x, double y, Display d, double width, double height) => new(x - width * d.Scale / 2, y - height * d.Scale, width * d.Scale, height * d.Scale);

        /// The nearest spot where the card leaves `place` free. A place that fills the screen is covered as little as possible.
        public static (double x, double y) Clear(Box place, double x, double y, Display d, double width, double height)
        {
            if (Card(x, y, d, width, height).Covered(place) <= 0) return (x, y);
            double w = width * d.Scale, h = height * d.Scale;
            var around = new[] { (x, place.Y), (x, place.Bottom + h), (place.X - w / 2, y), (place.Right + w / 2, y) };
            return around.Select(p => Clamp(p.Item1, p.Item2, d, width, height))
                .OrderBy(p => Card(p.x, p.y, d, width, height).Covered(place)).ThenBy(p => Math.Pow(p.x - x, 2) + Math.Pow(p.y - y, 2)).First();
        }

        public static PillPlace Remember(double x, double y, IReadOnlyList<Display> displays)
        {
            var d = Nearest(x, y, displays);
            return new PillPlace { Display = d.Id, Dx = (x - d.Work.MidX) / d.Scale, Up = (d.Work.Bottom - y) / d.Scale };
        }
    }

    /// Where the pill stands now: at its home, beside what its card asks about, or where the person pushed the open card.
    sealed class Standing
    {
        /// Between the card and the ring.
        const double Air = 8;
        /// Between the control and the edge of the ring.
        public const double RingRoom = 12;

        /// Lower middle of the pill, in physical pixels.
        public double X, Y;
        public Display? On;
        (string card, double x, double y)? pushed;

        public void Settle(PillState s, PillPlace? home, IReadOnlyList<Display> displays)
        {
            var height = PillLayout.Height(s);
            var (x, y, d) = Placement.Anchor(home, displays, PillLayout.Wide, height);
            if (s.Card != pushed?.card) pushed = null;
            (X, Y, On) = (x, y, d);
            if (pushed is { } p) { (X, Y, On) = (p.x, p.y, Placement.Nearest(p.x, p.y - 1, displays)); return; }
            if (s.Place is not { } place) return;
            var about = Placement.Nearest(place.MidX, place.MidY, displays);
            var ring = place.Grown((RingRoom + Air) * about.Scale);
            (X, Y) = Placement.Clear(ring, x, y, d, PillLayout.Wide, height);
        }

        public void Drag(double x, double y, IReadOnlyList<Display> displays) { X = x; Y = y; On = Placement.Nearest(x, y - 1, displays); }

        /// The new home, or null when only the open card was pushed aside.
        public PillPlace? Drop(PillState s, IReadOnlyList<Display> displays)
        {
            if (s.Card is not { } card) return Placement.Remember(X, Y, displays);
            pushed = (card, X, Y);
            return null;
        }
    }
}
