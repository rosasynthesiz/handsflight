using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;

namespace HandsFlight
{
    /// Finds the program that a person means, by the same rules as on the Mac.
    static class AppNames
    {
        static readonly Dictionary<string, string> shorts = new()
        {
            ["chrome"] = "Google Chrome", ["vscode"] = "Visual Studio Code", ["code"] = "Visual Studio Code", ["preferences"] = "Settings", ["systemsettings"] = "Settings", ["windowssettings"] = "Settings",
            ["edge"] = "Microsoft Edge", ["explorer"] = "File Explorer", ["files"] = "File Explorer", ["fileexplorer"] = "File Explorer", ["cmd"] = "Command Prompt", ["powershell"] = "Windows PowerShell",
            ["terminal"] = "Terminal", ["store"] = "Microsoft Store", ["teams"] = "Microsoft Teams",
        };
        static readonly HashSet<string> makers = new() { "google", "microsoft", "windows", "adobe", "apple" };

        public static string Normal(string name)
        {
            var s = string.Join(" ", name.ToLowerInvariant().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
            return s.EndsWith(".exe") ? s.Substring(0, s.Length - 4) : s;
        }

        /// Letters and digits only: "one note", "One-Note" and "OneNote" sound the same. Signs that belong to a letter stay, accents go.
        public static string Key(string name)
        {
            var s = new StringBuilder();
            var text = Normal(name).Normalize(NormalizationForm.FormKD);
            for (var i = 0; i < text.Length; i++)
            {
                var c = text[i];
                if (c is >= '\u0300' and <= '\u036F') continue;
                var kind = CharUnicodeInfo.GetUnicodeCategory(text, i);
                if (char.IsHighSurrogate(c)) { if (char.IsLetterOrDigit(text, i)) s.Append(c).Append(text[i + 1]); i++; continue; }
                if (char.IsLetter(c) || char.IsNumber(c) || kind is UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark) s.Append(c);
            }
            return s.ToString();
        }

        /// What people call a program for short: its first or its last words, also without the maker in front and the version behind.
        static List<string> Parts(string name)
        {
            var words = Normal(name).Split(' ');
            var last = Array.FindLastIndex(words, w => !w.All(c => char.IsNumber(c) || c == '.'));
            var bare = words.Take(Math.Max(last, 0) + 1).ToArray();
            var plain = makers.Contains(words[0]) ? bare.Skip(1).ToArray() : bare;
            var runs = new HashSet<string>();
            for (var n = 1; n <= words.Length; n++)
            {
                runs.Add(Key(string.Concat(words.Take(n))));
                runs.Add(Key(string.Concat(words.Skip(words.Length - n))));
                runs.Add(Key(string.Concat(bare.Skip(Math.Max(0, bare.Length - n)))));
                runs.Add(Key(string.Concat(plain.Take(n))));
            }
            return runs.Where(r => r.Any(char.IsLetter) && !makers.Contains(r)).OrderBy(r => r, StringComparer.Ordinal).ToList();
        }

        /// Every name that fits, by the first rule that fits any: the whole name, a common short name, a part of whole words, one small slip.
        /// A program that removes another one is meant only by its own name.
        public static List<int> Matches(string query, IList<string> names)
        {
            var q = Key(query);
            var none = new List<int>();
            if (q == "") return none;
            var all = names.Select(Key).ToList();
            foreach (var whole in new[] { q, shorts.TryGetValue(q, out var s) ? Key(s) : null })
            {
                if (whole == null) continue;
                var exact = Where(all, k => k == whole);
                if (exact.Count > 0) return exact;
            }
            var forms = names.Select((n, i) => Removes(all[i]) && !Removes(q) ? new List<string>() : new List<string> { all[i] }.Concat(Parts(n)).ToList()).ToList();
            var hits = Where(forms, f => f.Contains(q));
            if (hits.Count > 0 || q.Length < 6) return hits;
            // Short names have too many neighbours, another first letter is another word, and another number is another version.
            var slips = forms.Select(f => f.Where(x => x != "" && x[0] == q[0] && Digits(x) == Digits(q)).Select(x => Distance(x, q)).DefaultIfEmpty(int.MaxValue).Min()).ToList();
            var least = slips.DefaultIfEmpty(int.MaxValue).Min();
            return least > (q.Length >= 10 ? 2 : 1) ? none : Where(slips, x => x <= least + 1);
        }

        static List<int> Where<T>(List<T> all, Func<T, bool> fits) => Enumerable.Range(0, all.Count).Where(i => fits(all[i])).ToList();

        public static List<string> Nearest(string query, IList<string> names)
        {
            var q = Key(query);
            if (q == "") return new List<string>();
            var fits = new HashSet<int>(Matches(query, names));
            var near = new List<(double far, string name)>();
            for (var i = 0; i < names.Count; i++)
            {
                if (fits.Contains(i)) { near.Add((0, names[i])); continue; }
                var key = Key(names[i]);
                if (key == "" || Removes(key)) continue;
                var far = new[] { key }.Concat(Parts(names[i])).Min(f =>
                    Math.Min(f.Length, q.Length) >= 4 && (f.StartsWith(q, StringComparison.Ordinal) || q.StartsWith(f, StringComparison.Ordinal)) ? 0.1 : Distance(f, q) / (double)Math.Max(f.Length, q.Length));
                if (far <= 0.4) near.Add((far, names[i]));
            }
            return near.OrderBy(n => n.far).ThenBy(n => n.name, StringComparer.Ordinal).Select(n => n.name).Distinct().Take(3).ToList();
        }

        static bool Removes(string key) => key.Contains("uninstall");
        static string Digits(string s) => string.Concat(s.Where(char.IsNumber));

        static int Distance(string a, string b)
        {
            var row = Enumerable.Range(0, b.Length + 1).ToArray();
            for (var i = 0; i < a.Length; i++)
            {
                var diagonal = row[0];
                row[0] = i + 1;
                for (var j = 0; j < b.Length; j++)
                {
                    var above = row[j + 1];
                    row[j + 1] = Math.Min(Math.Min(above + 1, row[j] + 1), diagonal + (a[i] == b[j] ? 0 : 1));
                    diagonal = above;
                }
            }
            return row[b.Length];
        }
    }
}
