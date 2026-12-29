using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace HandsFlight
{
    /// One JSON object. `Put` leaves out what is false, empty or unknown, as the wire wants it; `Set` always writes.
    sealed class Obj : Dictionary<string, object?>
    {
        public Obj Set(string key, object? value) { this[key] = value; return this; }

        public Obj Put(string key, object? value)
        {
            if (value is null or false or "") return this;
            return Set(key, value);
        }

        public string Text(string key) => TryGetValue(key, out var v) && v is string s ? s : "";
        public bool Flag(string key) => TryGetValue(key, out var v) && v is true;
        public double? Number(string key) => TryGetValue(key, out var v) && v is double d ? d : null;
        public int Int(string key, int other = 0) => Number(key) is double d && d >= int.MinValue && d <= int.MaxValue ? (int)d : other;
        public List<object?> List(string key) => TryGetValue(key, out var v) && v is List<object?> l ? l : new List<object?>();

        public (int x, int y)? Point(string key)
        {
            var l = List(key);
            return l.Count == 2 && l[0] is double x && l[1] is double y && Math.Abs(x) < 1e6 && Math.Abs(y) < 1e6
                ? ((int)Math.Round(x), (int)Math.Round(y)) : null;
        }
    }

    static class Json
    {
        /// Deeper than any message of ours. A stack overflow would end the program without letting go of the keys.
        const int MaxDepth = 32;

        public static byte[] Bytes(Obj o)
        {
            var s = new StringBuilder(256);
            Write(s, o);
            return Encoding.UTF8.GetBytes(s.ToString());
        }

        public static Obj Read(byte[] utf8, int count)
        {
            var text = Encoding.UTF8.GetString(utf8, 0, count);
            var i = 0;
            var o = Value(text, ref i, 0) as Obj ?? throw new FormatException("not an object");
            Space(text, ref i);
            if (i != text.Length) throw new FormatException("something after the object");
            return o;
        }

        static void Write(StringBuilder s, object? v)
        {
            switch (v)
            {
                case null: s.Append("null"); break;
                case bool b: s.Append(b ? "true" : "false"); break;
                case string t: Quote(s, t); break;
                case int n: s.Append(n.ToString(CultureInfo.InvariantCulture)); break;
                case long n: s.Append(n.ToString(CultureInfo.InvariantCulture)); break;
                case uint n: s.Append(n.ToString(CultureInfo.InvariantCulture)); break;
                // JSON knows no NaN.
                case double d: s.Append(double.IsNaN(d) || double.IsInfinity(d) ? "0" : d.ToString("0.#######", CultureInfo.InvariantCulture)); break;
                case Rect r: s.Append('[').Append(r.X).Append(',').Append(r.Y).Append(',').Append(r.Width).Append(',').Append(r.Height).Append(']'); break;
                case Obj o:
                    s.Append('{');
                    var first = true;
                    foreach (var pair in o)
                    {
                        if (!first) s.Append(',');
                        first = false;
                        Quote(s, pair.Key);
                        s.Append(':');
                        Write(s, pair.Value);
                    }
                    s.Append('}');
                    break;
                case IEnumerable list:
                    s.Append('[');
                    var begin = true;
                    foreach (var item in list) { if (!begin) s.Append(','); begin = false; Write(s, item); }
                    s.Append(']');
                    break;
                default: throw new ArgumentException("no JSON for " + v.GetType().Name);
            }
        }

        static void Quote(StringBuilder s, string t)
        {
            s.Append('"');
            foreach (var c in t)
            {
                if (c is '"' or '\\') s.Append('\\').Append(c);
                else if (c < ' ') s.Append("\\u").Append(((int)c).ToString("x4"));
                else s.Append(c);
            }
            s.Append('"');
        }

        static void Space(string t, ref int i) { while (i < t.Length && t[i] is ' ' or '\t' or '\r' or '\n') i++; }

        static char Next(string t, ref int i)
        {
            Space(t, ref i);
            return i < t.Length ? t[i] : throw new FormatException("ends too early");
        }

        static void Expect(string t, ref int i, string word)
        {
            if (string.CompareOrdinal(t, i, word, 0, word.Length) != 0) throw new FormatException("expected " + word);
            i += word.Length;
        }

        static object? Value(string t, ref int i, int depth)
        {
            if (depth > MaxDepth) throw new FormatException("too deep");
            switch (Next(t, ref i))
            {
                case '{':
                    i++;
                    var o = new Obj();
                    if (Next(t, ref i) == '}') { i++; return o; }
                    while (true)
                    {
                        Next(t, ref i);
                        var key = String(t, ref i);
                        Next(t, ref i);
                        Expect(t, ref i, ":");
                        o[key] = Value(t, ref i, depth + 1);
                        if (Next(t, ref i) == '}') { i++; return o; }
                        Expect(t, ref i, ",");
                    }
                case '[':
                    i++;
                    var list = new List<object?>();
                    if (Next(t, ref i) == ']') { i++; return list; }
                    while (true)
                    {
                        list.Add(Value(t, ref i, depth + 1));
                        if (Next(t, ref i) == ']') { i++; return list; }
                        Expect(t, ref i, ",");
                    }
                case '"': return String(t, ref i);
                case 't': Expect(t, ref i, "true"); return true;
                case 'f': Expect(t, ref i, "false"); return false;
                case 'n': Expect(t, ref i, "null"); return null;
                default:
                    var from = i;
                    while (i < t.Length && t[i] is (>= '0' and <= '9') or '-' or '+' or '.' or 'e' or 'E') i++;
                    return double.TryParse(t.Substring(from, i - from), NumberStyles.Float, CultureInfo.InvariantCulture, out var d)
                        ? d : throw new FormatException("not a value");
            }
        }

        static string String(string t, ref int i)
        {
            Expect(t, ref i, "\"");
            var s = new StringBuilder();
            while (true)
            {
                var from = i;
                while (i < t.Length && t[i] is not ('"' or '\\')) i++;
                s.Append(t, from, i - from);
                if (i >= t.Length) throw new FormatException("ends inside a string");
                if (t[i++] == '"') return s.ToString();
                if (i >= t.Length) throw new FormatException("ends inside a string");
                var c = t[i++];
                switch (c)
                {
                    case 'b': s.Append('\b'); break;
                    case 'f': s.Append('\f'); break;
                    case 'n': s.Append('\n'); break;
                    case 'r': s.Append('\r'); break;
                    case 't': s.Append('\t'); break;
                    case 'u':
                        if (i + 4 > t.Length || !ushort.TryParse(t.Substring(i, 4), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var u))
                            throw new FormatException("bad letter number");
                        s.Append((char)u);
                        i += 4;
                        break;
                    case '"': case '\\': case '/': s.Append(c); break;
                    default: throw new FormatException("bad sign after a backslash");
                }
            }
        }
    }
}
