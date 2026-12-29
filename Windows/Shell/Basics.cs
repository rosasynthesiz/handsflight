using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;

namespace HandsFlight
{
    static class Clock
    {
        /// Seconds of the performance counter, the same clock on both sides of the pipe.
        public static double Now => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
        public static double Of(long ticks) => ticks / (double)Stopwatch.Frequency;
    }

    /// An area in physical pixels of the whole desktop.
    readonly struct Rect : IEquatable<Rect>
    {
        public readonly int X, Y, Width, Height;
        public Rect(int x, int y, int width, int height) { X = x; Y = y; Width = width; Height = height; }
        public static Rect Of(RECT r) => new(r.left, r.top, r.right - r.left, r.bottom - r.top);
        public static Rect Edges(int left, int top, int right, int bottom) => new(left, top, right - left, bottom - top);

        public int Right => X + Width;
        public int Bottom => Y + Height;
        public bool IsEmpty => Width <= 0 || Height <= 0;
        public long Size => IsEmpty ? 0 : (long)Width * Height;
        public (int x, int y) Center => (X + Width / 2, Y + Height / 2);
        public bool Has(int x, int y) => x >= X && y >= Y && x < Right && y < Bottom;
        public bool Has(Rect o) => o.X >= X && o.Y >= Y && o.Right <= Right && o.Bottom <= Bottom;
        public Rect Grown(int by) => new(X - by, Y - by, Width + 2 * by, Height + 2 * by);

        public Rect And(Rect o)
        {
            int l = Math.Max(X, o.X), t = Math.Max(Y, o.Y), r = Math.Min(Right, o.Right), b = Math.Min(Bottom, o.Bottom);
            return r > l && b > t ? Edges(l, t, r, b) : default;
        }

        public Rect Or(Rect o) => IsEmpty ? o : o.IsEmpty ? this : Edges(Math.Min(X, o.X), Math.Min(Y, o.Y), Math.Max(Right, o.Right), Math.Max(Bottom, o.Bottom));

        /// What is left of this area without `o`: up to four pieces.
        public void Without(Rect o, List<Rect> into)
        {
            var cut = And(o);
            if (cut.IsEmpty) { into.Add(this); return; }
            if (cut.Y > Y) into.Add(Edges(X, Y, Right, cut.Y));
            if (cut.Bottom < Bottom) into.Add(Edges(X, cut.Bottom, Right, Bottom));
            if (cut.X > X) into.Add(Edges(X, cut.Y, cut.X, cut.Bottom));
            if (cut.Right < Right) into.Add(Edges(cut.Right, cut.Y, Right, cut.Bottom));
        }

        public bool Equals(Rect o) => X == o.X && Y == o.Y && Width == o.Width && Height == o.Height;
        public override bool Equals(object? o) => o is Rect r && Equals(r);
        public override int GetHashCode() => X ^ Y << 8 ^ Width << 16 ^ Height << 24;
        public override string ToString() => $"[{X},{Y},{Width},{Height}]";
    }

    /// Waits that are exact to about a millisecond. Without this Windows rounds them up to 16. Only while somebody needs it: it costs power.
    readonly struct FineTimer : IDisposable
    {
        public static FineTimer Begin() { Native.timeBeginPeriod(1); return default; }
        public void Dispose() => Native.timeEndPeriod(1);
    }

    /// A thread that does what it is given, in order. With `messages` it also has a message loop, for hooks, clipboard and shell objects.
    sealed class Pump
    {
        readonly ConcurrentQueue<Action> work = new();
        readonly AutoResetEvent signal = new(false);
        readonly Thread thread;
        readonly bool messages;
        readonly Action? tick;
        readonly double every;
        volatile bool ended;
        /// Gets the number of each message that Windows sends to this thread. To be set before the first work.
        public Action<uint>? Heard;

        /// `tick` runs about once in `every` seconds.
        public Pump(string name, bool messages = false, ThreadPriority priority = ThreadPriority.Normal, Action? tick = null, double every = 1)
        {
            this.messages = messages;
            this.tick = tick;
            this.every = every;
            thread = new Thread(Run) { IsBackground = true, Name = name, Priority = priority };
            thread.SetApartmentState(messages ? ApartmentState.STA : ApartmentState.MTA);
            thread.Start();
        }

        public void Do(Action action) { work.Enqueue(action); signal.Set(); }

        /// Ends after what was given before. `wait`: at most so many ms, for work that must be done before the program ends.
        public void End(int wait = 0) { Do(() => ended = true); if (wait > 0 && Thread.CurrentThread != thread) thread.Join(wait); }

        void Run()
        {
            var handles = new[] { signal.SafeWaitHandle.DangerousGetHandle() };
            var next = Clock.Now + every;
            while (!ended)
            {
                var ms = tick == null ? Timeout.Infinite : Math.Max(0, (int)((next - Clock.Now) * 1000));
                if (messages)
                {
                    Native.MsgWaitForMultipleObjectsEx(1, handles, (uint)ms, Native.QS_ALLINPUT, Native.MWMO_INPUTAVAILABLE);
                    while (Native.PeekMessage(out var m, IntPtr.Zero, 0, 0, 1)) { Heard?.Invoke(m.message); Native.TranslateMessage(ref m); Native.DispatchMessage(ref m); }
                }
                else signal.WaitOne(ms);
                while (!ended && work.TryDequeue(out var action)) action();
                if (tick != null && Clock.Now >= next) { next = Clock.Now + every; tick(); }
            }
        }
    }
}
