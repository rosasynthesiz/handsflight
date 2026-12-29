using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

namespace HandsFlight
{
    /// Pictures of the screen with the window in front. Private windows are black before a picture leaves this file.
    sealed unsafe class Eyes : IDisposable
    {
        const double Every = 1 / 15.0;
        /// Windows fades a closed or moved window out, so its picture is still there when the window is not.
        const double Fade = 0.45;
        /// How long a look waits for the core to say whether it may look at a new window.
        const int AnswerMs = 60;
        /// So long the slow way of looking waits for those who read controls.
        const double Patience = 0.15;

        readonly Link link;
        readonly Privacy privacy;
        readonly Func<bool> reading;
        readonly AutoResetEvent signal = new(false);
        readonly object life = new(), copying = new();
        Thread? thread;
        volatile bool on;
        volatile int maxSide = 1280;

        // Touched only by the thread that looks, except `seen`.
        IScreenPixels? source;
        Shrinker? shrinker;
        IntPtr monitor;
        Rect screen, work;
        uint[] plain = new uint[0], shown = new uint[0];
        byte[] outgoing = new byte[0];
        readonly List<Rect> changes = new();
        List<Rect> black = new();
        Veil? veil;
        bool whole = true, withheld, failed;
        double holdUntil, betterWayAt, betterWayIn, waited, failingSince = double.NaN;
        long seq, seen;

        public Eyes(Link link, Privacy privacy, Func<bool> reading) { this.link = link; this.privacy = privacy; this.reading = reading; }

        /// Another way to look, for tests.
        internal Action? LookInstead;

        public bool UsesDuplication => source is Duplication;

        public void Start(int side)
        {
            lock (life)
            {
                Halt();
                maxSide = Math.Min(Math.Max(side, 64), 8192);
                on = true;
                thread = new Thread(Run) { IsBackground = true, Name = "hands.eyes" };
                thread.Start();
            }
        }

        /// The program ends then, and with it a thread that is stuck.
        public void Dispose() { lock (life) try { Halt(); } catch (Refusal) { } }

        void Halt()
        {
            on = false;
            signal.Set();
            // A graphics driver can hang. Two threads must never look at once, so then there is no new one.
            if (thread?.Join(2000) == false) throw new Refusal("Windows does not finish the last look at the screen. Start HandsFlight again.");
            thread = null;
        }

        /// Returns when no copy of the screen is under way.
        public void LetFinish() { if (Monitor.TryEnter(copying, 100)) Monitor.Exit(copying); }

        /// The core has taken that picture, so the next one may go out.
        public void Seen(long number) { Volatile.Write(ref seen, number); signal.Set(); }

        void Run()
        {
            using var fine = FineTimer.Begin();
            // A core that turned the eyes off and on again never takes the old picture any more.
            Volatile.Write(ref seen, seq);
            Forget();
            withheld = failed = false;
            betterWayIn = 5;
            while (on)
            {
                var begin = Clock.Now;
                waited = 0;
                try { if (LookInstead != null) LookInstead(); else LookOnce(); }
                // Whatever goes wrong here would end the whole program. The core is told when it goes on.
                catch (Exception e) { Fail(e.Message); }
                // On a slow computer looking takes half of the time at most. Waiting is no work, except for a copy that keeps the others waiting too.
                var next = begin + Math.Max(Every, waited + (Clock.Now - begin - waited) * 2);
                while (on)
                {
                    var left = next - Clock.Now;
                    if (left <= 0 || changes.Count > 0 && Volatile.Read(ref seen) == seq) break;
                    signal.WaitOne((int)Math.Ceiling(left * 1000));
                }
            }
            Close();
            // With the eyes closed, no picture stays in memory. A new start gets new ones, because the last one may still be on its way.
            shrinker = null;
            plain = shown = new uint[0];
            outgoing = new byte[0];
        }

        void Close() { source?.Dispose(); source = null; }

        /// The next picture is a new beginning.
        void Forget() { Close(); whole = true; changes.Clear(); veil = null; black = new List<Rect>(); }

        void Fail(string why)
        {
            Close();
            whole = true;
            if (double.IsNaN(failingSince)) failingSince = Clock.Now;
            // The screen goes away for a moment when its size changes.
            if (failed || Clock.Now - failingSince < 2) return;
            failed = true;
            link.Tell("eyesFailed", new Obj { ["error"] = "Windows does not show the screen: " + why });
        }

        /// The last picture no longer counts.
        void Withhold()
        {
            whole = true;
            if (withheld) return;
            withheld = true;
            changes.Clear();
            link.Tell("withheld");
        }

        void LookOnce()
        {
            if (Keys.OnSecureDesktop()) { Withhold(); Close(); return; }
            if (!Aim()) { Fail("no screen"); return; }
            // A copy of the whole screen holds up every program that draws, for a twentieth of a second on some computers, and with it the answers
            // about its controls. So nobody copies while controls are read, and nobody reads while a copy is made.
            var begin = Clock.Now;
            var slow = source is ScreenCopy;
            List<Win> before;
            Veil early;
            double time;
            byte* pixels;
            int stride;
            var parts = new List<Rect>();
            Look look;
            bool Hold() => slow && on && reading() && Clock.Now < begin + Patience;
            while (true)
            {
                while (Hold()) Thread.Sleep(2);
                waited = Clock.Now - begin;
                before = Desk.Shown(away: true);
                privacy.Learn(before, AnswerMs);
                early = new Veil(before, privacy.Hidden(before), screen);

                source ??= Open();
                lock (copying)
                {
                    if (Hold()) continue;
                    time = Clock.Now;
                    look = source.Grab(out pixels, out stride, parts);
                    if (!slow) waited += Clock.Now - time;
                }
                break;
            }
            if (look == Look.Lost) { Fail("the picture is lost"); return; }
            if (look == Look.Changed)
            {
                if (shrinker == null || shrinker.FromWidth != source.Width || shrinker.FromHeight != source.Height) Size(source.Width, source.Height);
                for (var i = 0; i < parts.Count; i++)
                {
                    parts[i] = shrinker!.Down(parts[i]);
                    fixed (uint* to = plain) shrinker.Run(pixels, stride, to, parts[i]);
                }
                source.Done();
            }
            if (shrinker == null) return;
            failingSince = double.NaN;
            failed = false;

            // Asked again after the picture was taken: a window that is in the picture is in this list, or in the one before.
            var late = early;
            if (look == Look.Changed) { var after = Desk.Shown(away: true); late = new Veil(after, privacy.Hidden(after), screen); }
            if (veil != null && (early.Lost(veil) || late.Lost(early))) holdUntil = Clock.Now + Fade;
            veil = late;
            if (Clock.Now < holdUntil || late.Covers(work)) { Withhold(); return; }

            var dark = Blackened(early, late);
            if (whole || !dark.SequenceEqual(black)) { parts.Clear(); parts.Add(new Rect(0, 0, shrinker.Width, shrinker.Height)); }
            black = dark;
            foreach (var part in parts)
            {
                var real = Pixels.Take(plain, shown, shrinker.Width, part, black);
                if (!real.IsEmpty) changes.Add(real);
            }
            if (changes.Count > 24)
            {
                var all = changes.Aggregate((a, b) => a.Or(b));
                changes.Clear();
                changes.Add(all);
            }

            if (!whole && changes.Count == 0) { link.Tell("still", new Obj { ["time"] = time }); return; }
            // Until the core has taken the last picture, the changes gather for the next one.
            if (Volatile.Read(ref seen) == seq) Send(time);
            else if (whole) changes.Add(new Rect(0, 0, shrinker.Width, shrinker.Height));
        }

        /// Finds the screen with the window in front.
        bool Aim()
        {
            var front = Desk.Front();
            var wanted = front == IntPtr.Zero || Desk.PidOf(front) == Desk.OurPid ? monitor : Native.MonitorFromWindow(front, 2);
            var about = Desk.Screen(wanted) ?? Desk.Screen(wanted = Native.MonitorFromWindow(IntPtr.Zero, 1));
            if (about is not { } found) return false;
            if (wanted != monitor || !found.all.Equals(screen)) { Forget(); monitor = wanted; screen = found.all; }
            // From time to time, whether the better way is free again.
            else if (source is ScreenCopy && Clock.Now > betterWayAt) Close();
            work = found.work;
            return true;
        }

        IScreenPixels Open()
        {
            try { return new Duplication(monitor); }
            catch (Exception e) when (e is COMException or NotSupportedException or UnauthorizedAccessException or ArgumentException or DllNotFoundException)
            {
                // Trying costs a third of a second, so it is tried less and less often.
                betterWayAt = Clock.Now + betterWayIn;
                betterWayIn = Math.Min(betterWayIn * 2, 60);
                return new ScreenCopy(screen);
            }
        }

        void Size(int width, int height)
        {
            shrinker = new Shrinker(width, height, maxSide);
            plain = new uint[shrinker.Width * shrinker.Height];
            shown = new uint[plain.Length];
            outgoing = new byte[plain.Length * 4];
            whole = true;
        }

        /// The black areas in pixels of the small picture, always rounded outwards.
        List<Rect> Blackened(Veil a, Veil b)
        {
            var all = new List<Rect>();
            foreach (var r in a.Black.Concat(b.Black))
            {
                var small = shrinker!.Down(new Rect(r.X - screen.X, r.Y - screen.Y, r.Width, r.Height));
                if (!small.IsEmpty && !all.Exists(o => o.Has(small))) all.Add(small);
            }
            return all;
        }

        void Send(double time)
        {
            var s = shrinker!;
            Pixels.ToRgba(shown, outgoing, shown.Length);
            seq++;
            var o = new Obj { ["seq"] = seq, ["time"] = time, ["size"] = new[] { s.Width, s.Height }, ["area"] = screen };
            if (!whole) o["dirty"] = changes.Select(r => { var up = s.Up(r); return (object)new Rect(up.X + screen.X, up.Y + screen.Y, up.Width, up.Height); }).ToList();
            changes.Clear();
            whole = withheld = false;
            link.Tell("frame", o, new Load(outgoing));
        }
    }
}
