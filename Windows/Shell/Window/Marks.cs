using System;

namespace HandsFlight
{
    /// Five marks, one per finger. Every state is another arrangement of the same five, so a change of state is a movement.
    struct Mark
    {
        public double X, Y, W, H, Turn, Alpha, Warm;
        public Mark(double x, double y, double w, double h, double turn = 0, double alpha = 1, double warm = 0) { X = x; Y = y; W = w; H = h; Turn = turn; Alpha = alpha; Warm = warm; }

        public Mark Mixed(Mark o, double k)
        {
            double M(double a, double b) => a + (b - a) * k;
            return new Mark(M(X, o.X), M(Y, o.Y), M(W, o.W), M(H, o.H), M(Turn, o.Turn), M(Alpha, o.Alpha), M(Warm, o.Warm));
        }
    }

    static class Marks
    {
        /// Marks live in a square of this side, from its top left.
        public const double BoxSide = 28, TurnTime = 1.5, BeatTime = 1.1;

        public static Mark[] Pose(PillMode mode, double time = 0, double level = 0, bool still = false)
        {
            var c = BoxSide / 2;
            var m = new Mark[5];
            var share = new[] { 0.55, 0.85, 1.0, 0.75, 0.5 };
            var pace = new[] { 9.1, 11.3, 8.3, 12.7, 10.1 };
            for (var i = 0; i < 5; i++)
            {
                switch (mode)
                {
                    case PillMode.Hidden:
                    case PillMode.Off:
                    case PillMode.Rest: m[i] = new Mark(c + (i - 2) * 5.6, c, 3.4, 3.4, alpha: mode == PillMode.Off ? 0.4 : 0.85); break;
                    case PillMode.Hearing:
                        var sway = still ? 1 : 0.8 + 0.2 * Math.Sin(time * pace[i] + i * 1.7);
                        m[i] = new Mark(c + (i - 2) * 5.6, c, 3.2, 5 + 21 * level * share[i] * sway);
                        break;
                    case PillMode.Thinking:
                        var a = (still ? 0 : time / TurnTime * 2 * Math.PI) - i * 2 * Math.PI / 5 - Math.PI / 2;
                        m[i] = new Mark(c + 9 * Math.Cos(a), c + 9 * Math.Sin(a), 5, 5, alpha: 1 - i * 0.16);
                        break;
                    case PillMode.Acting: m[i] = new Mark(c, c, 12, 12, warm: 1); break;
                    case PillMode.Paused: m[i] = new Mark(i < 2 ? c - 4.6 : c + 4.6, c, 4.6, 16); break;
                    case PillMode.Problem: m[i] = i < 4 ? new Mark(c, c - 3.4, 4, 14) : new Mark(c, c + 9, 4, 4); break;
                }
            }
            // An open, raised hand.
            if (mode == PillMode.Asking)
                return new[] { new Mark(4.6, 18.2, 3.6, 9.5, turn: -0.62), new Mark(9.8, 13.0, 3.6, 17), new Mark(14.8, 11.8, 3.6, 20), new Mark(19.8, 12.8, 3.6, 17.6), new Mark(24.6, 15.4, 3.4, 12.6) };
            return m;
        }

        /// A press ring that leaves the disc while the hands work. `age` runs from the last real step.
        public static (double radius, double alpha) Ring(double age)
        {
            var k = age / BeatTime % 1;
            return (6 + 7 * (1 - Math.Pow(1 - k, 2.4)), 0.85 * Math.Pow(1 - k, 1.5));
        }
    }

    /// Moves the five marks from one state to the next.
    sealed class MarkMotion
    {
        public const double Time = 0.32;
        public PillMode Mode { get; private set; }
        PillMode last;
        double changed = -1;
        public double Beat;

        public MarkMotion(PillMode mode = PillMode.Hidden) { Mode = last = mode; }

        public void Go(PillMode m, double t)
        {
            if (m == Mode) return;
            last = Mode;
            Mode = m;
            changed = t;
            if (m == PillMode.Acting) Beat = t;
        }

        /// 0 just after a change, 1 once the marks are in place.
        public double Arrived(double t) => Math.Min(Math.Max((t - changed) / Time, 0), 1);

        public Mark[] At(double t, double level, bool still)
        {
            var to = Marks.Pose(Mode, t, level, still);
            var k = Arrived(t);
            if (still || k >= 1) return to;
            var eased = 1 - Math.Pow(1 - k, 3);
            var from = Marks.Pose(last, t, level);
            for (var i = 0; i < 5; i++) from[i] = from[i].Mixed(to[i], eased);
            return from;
        }
    }

    /// Turns the microphone level into a height from 0 to 1. Rises at once, falls softly to the last level heard.
    sealed class LevelMeter
    {
        double from, level, at;

        public void Push(double amplitude, double t)
        {
            var now = Value(t);
            level = Loudness(amplitude);
            from = Math.Max(level, now);
            at = t;
        }

        public double Value(double t) => level + (from - level) * Math.Exp(-Math.Max(0, t - at) / 0.11);

        /// Speech is only about 0.01 to 0.2 of the whole. People hear in decibels: -50 dB is a quiet room, -12 dB a close voice.
        public static double Loudness(double amplitude) =>
            double.IsNaN(amplitude) || amplitude <= 0 || double.IsInfinity(amplitude) ? 0 : Math.Min(Math.Max((20 * Math.Log10(amplitude) + 50) / 38, 0), 1);
    }
}
