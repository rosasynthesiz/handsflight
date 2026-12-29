using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;

namespace HandsFlight
{
    static class Words
    {
        public const int LabelLimit = 80;

        /// One line of plain text: no new lines, control or direction-override characters.
        /// The zero-width joiners stay, Indic scripts need them.
        public static string Clean(string? text)
        {
            if (string.IsNullOrEmpty(text)) return "";
            var s = new StringBuilder(text!.Length);
            var space = false;
            for (var i = 0; i < text.Length; i++)
            {
                var c = text[i];
                var kind = CharUnicodeInfo.GetUnicodeCategory(text, i);
                var gone = char.IsWhiteSpace(c) || kind is UnicodeCategory.Control or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator
                    || kind == UnicodeCategory.Format && c is not ('\u200C' or '\u200D');
                if (gone) { space = s.Length > 0; if (char.IsHighSurrogate(c)) i++; continue; }
                if (space) s.Append(' ');
                space = false;
                s.Append(c);
                if (char.IsHighSurrogate(c) && i + 1 < text.Length) s.Append(text[++i]);
            }
            return s.ToString();
        }

        /// The first 80 letters, where a letter with its signs counts as one.
        public static string Cut(string? text)
        {
            var clean = Clean(text);
            if (clean.Length <= LabelLimit) return clean;
            var starts = StringInfo.ParseCombiningCharacters(clean);
            return starts.Length <= LabelLimit ? clean : clean.Substring(0, starts[LabelLimit]).TrimEnd();
        }

        static readonly string[] secretParts =
        {
            "password", "passcode", "passphrase", "securetext", "secure text", "card number", "cardnumber", "credit card", "security code", "verification code", "auth code",
            "authentication code", "recovery code", "one time", "onetime", "two factor", "api key", "apikey", "secret key", "client secret", "access token", "private key", "recovery key",
            "கடவுச்சொல்", "கடவுக்குறியீ",
        };
        static readonly HashSet<string> secretWords = new() { "otp", "pin", "mpin", "2fa", "cvv", "cvc" };

        /// A field whose words say that it takes a secret, though the program does not mark it as one.
        public static bool SoundsSecret(params string[] texts)
        {
            var text = string.Join(" ", texts).ToLowerInvariant().Replace('-', ' ').Replace('_', ' ')
                // In India a "PIN code" is a postal code.
                .Replace("pin code", "");
            if (secretParts.Any(text.Contains)) return true;
            var word = new StringBuilder();
            foreach (var c in text + " ")
            {
                if (char.IsLetterOrDigit(c)) { word.Append(c); continue; }
                if (secretWords.Contains(word.ToString())) return true;
                word.Clear();
            }
            return false;
        }

        /// What a spoken number means on a slider. "80" on a 0...1 volume is 80 percent; on a 0...255 one it is 80.
        public static double? SliderValue(string text, double low, double high)
        {
            var t = text.Trim();
            var percent = t.EndsWith("%");
            if (percent) t = t.Substring(0, t.Length - 1).Trim();
            if (!double.TryParse(t, NumberStyles.Float, CultureInfo.InvariantCulture, out var n) || double.IsNaN(n) || double.IsInfinity(n)) return null;
            if (!percent && n >= low && n <= high) return n;
            return n is >= 0 and <= 100 ? low + (high - low) * n / 100 : null;
        }

        /// "Ctrl+Shift+W" of a menu, in small letters. Several ways are told one after the other; the first counts.
        public static string MenuKey(string? told)
        {
            var parts = Clean(told).Split(',')[0].ToLowerInvariant().Split(new[] { '+' }, StringSplitOptions.RemoveEmptyEntries).Select(p => p.Trim()).Where(p => p != "").ToList();
            if (parts.Count == 0 || parts.Any(p => p.Length > 12 || p.Contains(" "))) return "";
            string Short(string p) => p switch { "control" or "strg" => "ctrl", "umschalt" or "maj" => "shift", "windows" => "win", "del" or "entf" => "delete", _ => p };
            var key = Short(parts[parts.Count - 1]);
            var with = parts.Take(parts.Count - 1).Select(Short).ToList();
            // A single letter is an access key, not a shortcut. F5 and Delete are shortcuts alone.
            if (with.Count == 0 && key.Length == 1) return "";
            return string.Concat(new[] { "ctrl", "alt", "shift", "win" }.Where(with.Contains).Select(m => m + "+")) + key;
        }
    }
}
