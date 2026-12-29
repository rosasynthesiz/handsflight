using System;
using System.Globalization;
using System.Windows;
using System.Windows.Media;
using Microsoft.Win32;

namespace HandsFlight
{
    /// What the person asked Windows for, in the settings for ease of access.
    static class Comfort
    {
        public static bool ReduceMotion => !SystemParameters.ClientAreaAnimation;
        public static bool HighContrast => SystemParameters.HighContrast;

        /// Light or dark, as Windows shows programs. `taskbar`: as it shows the taskbar, which has its own switch.
        public static bool IsDark(bool taskbar = false)
        {
            var value = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", taskbar ? "SystemUsesLightTheme" : "AppsUseLightTheme", null);
            return value is int light && light == 0;
        }
    }

    /// Near-black, ivory and one accent. The accent always means "the hands are doing something".
    static class Ink
    {
        public static readonly Color Night = Color.FromRgb(18, 17, 15), Ivory = Color.FromRgb(246, 241, 231), Accent = Color.FromRgb(255, 165, 58);
        /// The accent, dark enough to be read as a thin mark on ivory.
        public static readonly Color AccentOnIvory = Color.FromRgb(168, 90, 0);

        public static Color Fade(Color c, double alpha) => Color.FromArgb((byte)Math.Round(Math.Max(0, Math.Min(1, alpha)) * c.A), c.R, c.G, c.B);
        public static Brush Paint(Color c, double alpha = 1) { var b = new SolidColorBrush(Fade(c, alpha)); b.Freeze(); return b; }
        public static Color Mix(Color a, Color b, double k) => Color.FromRgb((byte)(a.R + (b.R - a.R) * k), (byte)(a.G + (b.G - a.G) * k), (byte)(a.B + (b.B - a.B) * k));
    }

    /// The colours of the pill: dark, or the ones of a high contrast theme.
    readonly struct PillColours
    {
        public readonly Color Surface, Ink_, Accent, OnAccent;
        PillColours(Color surface, Color ink, Color accent, Color onAccent) { Surface = surface; Ink_ = ink; Accent = accent; OnAccent = onAccent; }
        public static PillColours Now => Comfort.HighContrast
            ? new(SystemColors.WindowColor, SystemColors.WindowTextColor, SystemColors.HighlightColor, SystemColors.HighlightTextColor)
            : new(Ink.Night, Ink.Ivory, Ink.Accent, Ink.Night);
    }

    static class Letters
    {
        public static readonly FontFamily Font = new("Segoe UI Variable Text, Segoe UI");
        public static readonly FontFamily Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets");

        public static FormattedText Lay(string text, TextSize size, double width, Color colour, FontWeight weight, int lines = 0, TextAlignment align = TextAlignment.Left)
        {
            var t = new FormattedText(text, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, new Typeface(Font, FontStyles.Normal, weight, FontStretches.Normal),
                size.Size, Ink.Paint(colour), 1.0)
            { LineHeight = size.Line, TextAlignment = align };
            if (width > 0) t.MaxTextWidth = width;
            if (lines > 0) { t.MaxLineCount = lines; t.Trimming = TextTrimming.CharacterEllipsis; }
            return t;
        }

        /// How long the text is in one line.
        public static double Width(string text, TextSize size) => Math.Ceiling(Lay(text, size, 0, Colors.Black, FontWeights.Normal).WidthIncludingTrailingWhitespace);

        /// How many lines the text needs at this width.
        public static int Lines(string text, TextSize size, double width, bool bold) =>
            text == "" ? 1 : Math.Max(1, (int)Math.Round(Lay(text, size, width, Colors.Black, bold ? FontWeights.SemiBold : FontWeights.Normal).Height / size.Line));
    }
}
