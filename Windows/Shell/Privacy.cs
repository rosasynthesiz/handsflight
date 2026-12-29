using System;
using System.Collections.Generic;
using System.Threading;

namespace HandsFlight
{
    /// What the core said about each program and title. The rules live in the core; until it has answered, a window counts as private.
    sealed class Privacy
    {
        const int Most = 3000;

        readonly Action<string, string, Action<bool>> ask;
        readonly Func<Win, string?> extra;
        readonly object gate = new();
        readonly Dictionary<(string, string), bool?> known = new();
        int round;

        /// `ask`: the question to the core; whatever is no clear yes is given as false. `extra`: what a browser says about a window besides its title, nil while it is not known.
        public Privacy(Action<string, string, Action<bool>> ask, Func<Win, string?>? extra = null)
        {
            this.ask = ask;
            this.extra = extra ?? (_ => "");
        }

        /// For a test with a real model: only these may be looked at and opened, whatever the core says: "program", "program:title" and
        /// "open:name in the Start menu". Nil in the person's own use. It can only take away.
        internal static HashSet<string>? Only;
        internal static bool IsIn(string program, string title) => Only == null || Only.Contains(program) || Only.Contains(program + ":" + title);

        /// The rules may have changed. Until then an answer stays: a no is asked about only once, too.
        public void Forget() { lock (gate) { known.Clear(); round++; } }

        /// True when the core allows to look. Asks once for each program and title.
        public bool? MayLook(string program, string title)
        {
            return IsIn(program, title) ? Answer(program, title) : false;
        }

        public bool? MayLook(Win w) => !IsIn(w.Program, w.Title) ? false : extra(w) is { } more ? Answer(w.Program, w.Title + more) : null;

        bool? Answer(string program, string title)
        {
            int mine;
            lock (gate)
            {
                if (known.TryGetValue((program, title), out var answer)) return answer;
                if (known.Count >= Most) known.Clear();
                known[(program, title)] = null;
                mine = round;
            }
            ask(program, title, ok =>
            {
                lock (gate)
                {
                    if (mine != round) return;
                    known[(program, title)] = ok;
                    Monitor.PulseAll(gate);
                }
            });
            lock (gate) return known.TryGetValue((program, title), out var now) ? now : null;
        }

        /// Asks about all of them and waits a moment for the answers. Whoever is still open after that counts as private.
        public void Learn(IEnumerable<Win> windows, int ms)
        {
            var end = Clock.Now + ms / 1000.0;
            foreach (var w in windows)
                while (MayLook(w) == null)
                {
                    var left = (int)((end - Clock.Now) * 1000);
                    if (left <= 0) return;
                    lock (gate) Monitor.Wait(gate, Math.Min(left, 5));
                }
        }

        /// The windows nobody may see. What a private window has opened is private too: its menus have no title of their own.
        public HashSet<IntPtr> Hidden(List<Win> windows)
        {
            var hidden = new HashSet<IntPtr>();
            foreach (var w in windows) if (MayLook(w) != true) hidden.Add(w.Handle);
            if (hidden.Count > 0) foreach (var w in windows) if (Desk.ShowsPreviews(w)) hidden.Add(w.Handle);
            for (var grew = hidden.Count > 0; grew;)
            {
                grew = false;
                foreach (var w in windows) if (w.Owner != IntPtr.Zero && hidden.Contains(w.Owner) && hidden.Add(w.Handle)) grew = true;
            }
            return hidden;
        }
    }

    /// The black areas over one screen.
    sealed class Veil
    {
        /// Windows 11 rounds the corners of windows, and what is behind shows there.
        const int Corner = 10;

        public readonly List<Rect> Black = new();
        /// Where each private window stands, also behind others: when one goes or moves, its picture fades out for a moment.
        public readonly Dictionary<IntPtr, Rect> Places = new();

        public Veil(List<Win> windows, HashSet<IntPtr> hidden, Rect screen)
        {
            var over = new List<Rect>();
            foreach (var w in windows)
            {
                if (w.Away) continue;
                if (!hidden.Contains(w.Handle))
                {
                    if (!w.Glassy) { var solid = w.Drawn.Grown(-Corner); if (!solid.IsEmpty) over.Add(solid); }
                    continue;
                }
                var seen = w.Frame.Or(w.Drawn).And(screen);
                Places[w.Handle] = w.Frame;
                if (seen.IsEmpty) continue;
                var left = new List<Rect> { seen };
                foreach (var o in over)
                {
                    var next = new List<Rect>();
                    foreach (var piece in left) piece.Without(o, next);
                    left = next;
                    // Many small pieces cost more than they show.
                    if (left.Count > 64) { left = new List<Rect> { seen }; break; }
                }
                Black.AddRange(left);
            }
        }

        /// The person sees nothing but private things on this screen.
        public bool Covers(Rect work)
        {
            var left = new List<Rect> { work };
            foreach (var b in Black)
            {
                var next = new List<Rect>();
                foreach (var piece in left) piece.Without(b, next);
                left = next;
                if (left.Count > 256) return false;
            }
            long open = 0;
            foreach (var piece in left) open += piece.Size;
            return open * 50 < work.Size;
        }

        /// A private window of before is gone or stands somewhere else.
        public bool Lost(Veil before)
        {
            foreach (var p in before.Places) if (!Places.TryGetValue(p.Key, out var now) || !now.Equals(p.Value)) return true;
            return false;
        }
    }
}
