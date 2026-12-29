using System;
using System.Collections.Generic;

namespace HandsFlight
{
    /// Turns what a microphone gives into 16 kHz, one channel, in pieces of 20 ms.
    sealed class Sound
    {
        public const int Rate = 16000, Piece = Rate / 50;
        /// Zero crossings of the filter on each side: enough to keep what lies above 8 kHz from coming back as other tones.
        const int Reach = 16;

        public enum Form { Float32, Int16, Int24, Int32 }

        readonly int from, channels, up, down, taps, size;
        readonly Form form;
        /// For each place between two old samples that a new one can have, the weights of its neighbours.
        readonly float[][] phases;
        readonly Action<byte[], double> ready;
        readonly List<float> old = new();
        byte[] piece = new byte[Piece * 4];
        int filled;
        /// The next new sample, in steps of 1/up of an old one, counted from the start of `old`.
        long next;

        /// `ready` gets 320 samples as bytes, and the time at which the last of them was heard.
        public Sound(int rate, int channels, Form form, Action<byte[], double> ready)
        {
            (from, this.channels, this.form, this.ready) = (rate, channels, form, ready);
            size = form switch { Form.Int16 => 2, Form.Int24 => 3, _ => 4 };
            var g = Divisor(rate, Rate);
            up = Rate / g;
            down = rate / g;
            // The filter lets through what both rates can hold.
            var cut = Math.Min(1.0, Rate / (double)rate) * 0.95;
            var half = (int)Math.Ceiling(Reach / cut);
            taps = 2 * half;
            phases = new float[up][];
            for (var p = 0; p < up; p++)
            {
                var w = new double[taps];
                double sum = 0;
                for (var i = 0; i < taps; i++)
                {
                    var x = i - half + 1 - p / (double)up;
                    var bend = 0.42 + 0.5 * Math.Cos(Math.PI * x / half) + 0.08 * Math.Cos(2 * Math.PI * x / half);
                    w[i] = Math.Abs(x) >= half ? 0 : (x == 0 ? cut : Math.Sin(Math.PI * cut * x) / (Math.PI * x)) * bend;
                    sum += w[i];
                }
                phases[p] = Array.ConvertAll(w, v => (float)(v / sum));
            }
            // Silence before the first sample, so that the first new one has neighbours.
            old.AddRange(new float[half - 1]);
        }

        static int Divisor(int a, int b) => b == 0 ? a : Divisor(b, a % b);

        /// `data`: `frames` samples for all channels, nil for silence. `end`: when the last of them was heard.
        public unsafe void Add(byte* data, int frames, double end)
        {
            for (var f = 0; f < frames; f++)
            {
                double sum = 0;
                if (data != null)
                    for (var c = 0; c < channels; c++)
                    {
                        var p = data + ((long)f * channels + c) * size;
                        sum += form switch
                        {
                            Form.Float32 => *(float*)p,
                            Form.Int16 => *(short*)p / 32768.0,
                            Form.Int24 => (p[0] << 8 | p[1] << 16 | p[2] << 24) / 2147483648.0,
                            _ => *(int*)p / 2147483648.0,
                        };
                    }
                old.Add((float)(sum / channels));
            }
            while (next / up + taps <= old.Count)
            {
                var first = (int)(next / up);
                var w = phases[next % up];
                float s = 0;
                for (var i = 0; i < taps; i++) s += old[first + i] * w[i];
                fixed (byte* o = piece) ((float*)o)[filled] = s;
                next += down;
                if (++filled < Piece) continue;
                filled = 0;
                // The new sample stands in the middle of its neighbours.
                var place = first + taps / 2 - 1;
                ready(piece, end - (old.Count - 1 - place) / (double)from);
                piece = new byte[Piece * 4];
            }
            var used = (int)Math.Min(next / up, old.Count);
            if (used < 4096) return;
            old.RemoveRange(0, used);
            next -= (long)used * up;
        }
    }
}
