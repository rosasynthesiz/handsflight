using System;
using System.Collections.Generic;
using System.Linq;

namespace HandsFlight
{
    /// A global shortcut, written the way it is stored and told to the core: "ctrl+alt+space".
    sealed class HotKey
    {
        public const int Alt = 1, Ctrl = 2, Shift = 4, Win = 8;

        public readonly int Modifiers, Vk;
        public readonly string Text;

        HotKey(int modifiers, int vk, string key)
        {
            Modifiers = modifiers;
            Vk = vk;
            Text = string.Join("+", Names(modifiers).Concat(new[] { key }));
        }

        static IEnumerable<string> Names(int m)
        {
            if ((m & Ctrl) != 0) yield return "ctrl";
            if ((m & Alt) != 0) yield return "alt";
            if ((m & Shift) != 0) yield return "shift";
            if ((m & Win) != 0) yield return "win";
        }

        static readonly Dictionary<string, int> keys = Build();

        static Dictionary<string, int> Build()
        {
            var d = new Dictionary<string, int>
            {
                ["space"] = 0x20, ["return"] = 0x0D, ["tab"] = 0x09, ["delete"] = 0x2E, ["backspace"] = 0x08, ["left"] = 0x25, ["up"] = 0x26, ["right"] = 0x27, ["down"] = 0x28,
                ["."] = 0xBE, [","] = 0xBC, ["-"] = 0xBD, ["="] = 0xBB, [";"] = 0xBA, ["/"] = 0xBF, ["`"] = 0xC0, ["["] = 0xDB, ["\\"] = 0xDC, ["]"] = 0xDD, ["'"] = 0xDE,
            };
            for (var c = 'a'; c <= 'z'; c++) d[c.ToString()] = char.ToUpperInvariant(c);
            for (var c = '0'; c <= '9'; c++) d[c.ToString()] = c;
            for (var i = 1; i <= 12; i++) d["f" + i] = 0x70 + i - 1;
            return d;
        }

        public static readonly HotKey ListenDefault = Parse("ctrl+alt+space")!, StopDefault = Parse("ctrl+alt+.")!, TypeDefault = Parse("ctrl+alt+t")!;

        /// They stay the same everywhere, so that what is written about them is true on every computer.
        public bool IsDefault => Text == ListenDefault.Text || Text == StopDefault.Text || Text == TypeDefault.Text;

        /// Null when a word is unknown, there is no key, or the shortcut would take a plain key away from other programs.
        public static HotKey? Parse(string text)
        {
            int m = 0, vk = 0;
            var key = "";
            foreach (var word in text.ToLowerInvariant().Split('+').Select(w => w.Trim()))
            {
                var mod = word switch { "ctrl" or "control" => Ctrl, "alt" or "option" => Alt, "shift" => Shift, "win" => Win, _ => 0 };
                if (mod != 0) m |= mod;
                else if (key == "" && keys.TryGetValue(word, out vk)) key = word;
                else return null;
            }
            return key != "" && (m & (Ctrl | Alt | Win)) != 0 ? new HotKey(m, vk, key) : null;
        }

        public static HotKey? Of(int vk, int modifiers)
        {
            var name = keys.FirstOrDefault(k => k.Value == vk).Key;
            return name == null ? null : Parse(string.Join("+", Names(modifiers).Concat(new[] { name })));
        }

        /// As menus show it: Ctrl+Alt+Space.
        public string Shown => string.Join("+", Text.Split('+').Select(w => char.ToUpperInvariant(w[0]) + w.Substring(1)));

        /// A global shortcut is taken away from all other programs. This one would stop copying, typing a letter or moving in a text.
        public bool IsNeededElsewhere
        {
            get
            {
                // The keys F1 to F12.
                if (Vk is >= 0x70 and <= 0x7B) return (Modifiers & Alt) != 0 && Vk == 0x73;
                if ((Modifiers & Win) != 0) return true;
                return (Modifiers & ~Shift) switch
                {
                    Ctrl => Vk != 0x20,
                    Alt => true,
                    Ctrl | Alt => Vk is 0x2E,
                    _ => false,
                };
            }
        }
    }
}
