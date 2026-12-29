using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;

namespace HandsFlight
{
    /// Makes a picture smaller by averaging, so that small letters stay readable. Only the asked part is done.
    /// The four colours of a pixel are worked on together inside one 64-bit number, which is four times quicker than one by one.
    sealed unsafe class Shrinker
    {
        const ulong Lanes = 0x00FF00FF00FF00FF;

        public readonly int FromWidth, FromHeight, Width, Height;
        readonly int[] startX, startY;
        readonly ushort[][] weightX, weightY;
        ulong[] sums = new ulong[0];

        public Shrinker(int width, int height, int maxSide)
        {
            FromWidth = width;
            FromHeight = height;
            var scale = Math.Min(1.0, maxSide / (double)Math.Max(width, height));
            Width = Math.Max(1, (int)Math.Round(width * scale));
            Height = Math.Max(1, (int)Math.Round(height * scale));
            (startX, weightX) = Weights(width, Width);
            (startY, weightY) = Weights(height, Height);
        }

        /// For each new pixel: the first old one it covers, and how much each counts, of 256.
        static (int[], ushort[][]) Weights(int from, int to)
        {
            var start = new int[to];
            var weights = new ushort[to][];
            var step = from / (double)to;
            for (var i = 0; i < to; i++)
            {
                double a = i * step, b = Math.Min(from, (i + 1) * step);
                int first = (int)a, last = Math.Min(from - 1, (int)Math.Ceiling(b - 1e-9) - 1);
                var w = new ushort[last - first + 1];
                int left = 256, biggest = 0;
                for (var j = 0; j < w.Length; j++)
                {
                    var part = Math.Min(b, first + j + 1) - Math.Max(a, first + j);
                    w[j] = (ushort)Math.Round(part / (b - a) * 256);
                    left -= w[j];
                    if (w[j] > w[biggest]) biggest = j;
                }
                // They must add up to 256 exactly, or white would turn grey.
                w[biggest] = (ushort)(w[biggest] + left);
                start[i] = first;
                weights[i] = w;
            }
            return (start, weights);
        }

        /// The part of the small picture that an area of the large one touches.
        public Rect Down(Rect r) => Edges(r.X, r.Right, FromWidth, Width, r.Y, r.Bottom, FromHeight, Height).And(new Rect(0, 0, Width, Height));
        /// The area of the large picture that a part of the small one shows.
        public Rect Up(Rect r) => Edges(r.X, r.Right, Width, FromWidth, r.Y, r.Bottom, Height, FromHeight).And(new Rect(0, 0, FromWidth, FromHeight));

        static Rect Edges(int l, int r, int w, int w2, int t, int b, int h, int h2) =>
            Rect.Edges((int)((long)l * w2 / w), (int)((long)t * h2 / h), (int)(((long)r * w2 + w - 1) / w), (int)(((long)b * h2 + h - 1) / h));

        /// `from`: rows of BGRA. `to`: the small picture, without gaps.
        public void Run(byte* from, int stride, uint* to, Rect part)
        {
            if (part.IsEmpty) return;
            if (Width == FromWidth && Height == FromHeight)
            {
                for (var y = part.Y; y < part.Bottom; y++)
                    Buffer.MemoryCopy(from + (long)y * stride + part.X * 4L, to + (long)y * Width + part.X, part.Width * 4L, part.Width * 4L);
                return;
            }
            var lastX = part.Right - 1;
            int left = startX[part.X], right = startX[lastX] + weightX[lastX].Length;
            if (sums.Length < right - left) sums = new ulong[FromWidth];
            fixed (ulong* sum = sums)
                for (var y = part.Y; y < part.Bottom; y++)
                {
                    var rows = weightY[y];
                    for (var j = 0; j < rows.Length; j++)
                    {
                        var line = (uint*)(from + (long)(startY[y] + j) * stride) + left;
                        ulong w = rows[j];
                        var n = right - left;
                        if (j == 0) for (var i = 0; i < n; i++) sum[i] = Spread(line[i]) * w;
                        else for (var i = 0; i < n; i++) sum[i] += Spread(line[i]) * w;
                    }
                    var target = to + (long)y * Width;
                    for (var x = part.X; x < part.Right; x++)
                    {
                        var columns = weightX[x];
                        var s = sum + (startX[x] - left);
                        ulong all = 0;
                        for (var j = 0; j < columns.Length; j++) all += ((s[j] >> 8) & Lanes) * columns[j];
                        all = (all >> 8) & Lanes;
                        all |= all >> 8;
                        target[x] = (uint)(all & 0xFFFF) | (uint)(all >> 16) & 0xFFFF0000;
                    }
                }
        }

        static ulong Spread(uint p)
        {
            var x = (p | (ulong)p << 16) & 0x0000FFFF0000FFFF;
            return (x | x << 8) & Lanes;
        }
    }

    static unsafe class Pixels
    {
        /// Takes `now` over into `shown` inside one area, with the black parts black, and tells which part really changed.
        /// Windows often reports whole windows as redrawn although no pixel of them is different.
        public static Rect Take(uint[] now, uint[] shown, int width, Rect area, List<Rect> black)
        {
            if (area.IsEmpty) return default;
            int top = -1, bottom = 0, left = int.MaxValue, right = 0;
            var line = new uint[area.Width];
            fixed (uint* from = now, to = shown, l = line)
                for (var y = area.Y; y < area.Bottom; y++)
                {
                    uint* source = from + (long)y * width + area.X, target = to + (long)y * width + area.X;
                    var dark = false;
                    foreach (var b in black)
                    {
                        if (y < b.Y || y >= b.Bottom) continue;
                        int a = Math.Max(b.X, area.X) - area.X, z = Math.Min(b.Right, area.Right) - area.X;
                        if (z <= a) continue;
                        if (!dark) { Buffer.MemoryCopy(source, l, area.Width * 4L, area.Width * 4L); dark = true; }
                        for (var x = a; x < z; x++) l[x] = 0xFF000000;
                    }
                    if (dark) source = l;
                    var bytes = area.Width * 4;
                    var same = (int)Native.RtlCompareMemory(source, target, (UIntPtr)bytes);
                    if (same >= bytes) continue;
                    if (top < 0) top = y;
                    bottom = y;
                    left = Math.Min(left, same / 4);
                    var end = area.Width - 1;
                    while (end > right && source[end] == target[end]) end--;
                    right = Math.Max(right, end);
                    Buffer.MemoryCopy(source, target, bytes, bytes);
                }
            return top < 0 ? default : Rect.Edges(area.X + left, top, area.X + right + 1, bottom + 1);
        }

        /// The rows that differ from the last time, over the whole width. Remembers the new ones.
        public static Rect Changed(uint* now, uint[] before, int width, int height)
        {
            int top = -1, bottom = 0, bytes = width * 4;
            fixed (uint* b = before)
                for (var y = 0; y < height; y++)
                {
                    uint* line = now + (long)y * width, old = b + (long)y * width;
                    if ((int)Native.RtlCompareMemory(line, old, (UIntPtr)bytes) >= bytes) continue;
                    if (top < 0) top = y;
                    bottom = y;
                    Buffer.MemoryCopy(line, old, bytes, bytes);
                }
            return top < 0 ? default : new Rect(0, top, width, bottom - top + 1);
        }

        /// Blue and red change places on the way to the wire, and nothing is see-through.
        public static void ToRgba(uint[] from, byte[] to, int count)
        {
            fixed (uint* f = from)
            fixed (byte* t = to)
            {
                var o = (uint*)t;
                for (var i = 0; i < count; i++) { var p = f[i]; o[i] = p & 0xFF00 | (p & 0xFF) << 16 | (p >> 16) & 0xFF | 0xFF000000; }
            }
        }

        static readonly ImageCodecInfo codec = Array.Find(ImageCodecInfo.GetImageEncoders(), c => c.FormatID == ImageFormat.Jpeg.Guid);

        public static byte[] Jpeg(byte[] rgba, int width, int height, double quality)
        {
            using var picture = new Bitmap(width, height, PixelFormat.Format32bppRgb);
            var bits = picture.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.WriteOnly, PixelFormat.Format32bppRgb);
            fixed (byte* from = rgba)
                for (var y = 0; y < height; y++)
                {
                    uint* f = (uint*)from + (long)y * width, t = (uint*)((byte*)bits.Scan0 + (long)y * bits.Stride);
                    for (var x = 0; x < width; x++) { var p = f[x]; t[x] = p & 0xFF00 | (p & 0xFF) << 16 | (p >> 16) & 0xFF; }
                }
            picture.UnlockBits(bits);
            using var options = new EncoderParameters(1);
            options.Param[0] = new EncoderParameter(Encoder.Quality, (long)Math.Round(Math.Min(Math.Max(quality, 0.05), 1) * 100));
            using var file = new MemoryStream(width * height / 6);
            picture.Save(file, codec, options);
            return file.ToArray();
        }
    }
}
