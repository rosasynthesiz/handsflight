using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace HandsFlight
{
    enum Look { Same, Changed, Lost }

    /// The pixels of one screen. `Grab` gives a pointer to the whole picture that is good until the next call.
    interface IScreenPixels : IDisposable
    {
        int Width { get; }
        int Height { get; }
        /// `changed`: the areas that are different from the last time, in pixels of this screen.
        unsafe Look Grab(out byte* pixels, out int stride, List<Rect> changed);
        void Done();
    }

    /// Calls of the graphics card's objects by their place in the table, because .NET Framework has no names for them.
    static unsafe class Graphics
    {
        public static void* At(void* o, int method) => (*(void***)o)[method];

        public static void Release(ref void* o)
        {
            if (o == null) return;
            ((delegate* unmanaged[Stdcall]<void*, uint>)At(o, 2))(o);
            o = null;
        }

        public static int As(void* o, Guid type, void** other) => ((delegate* unmanaged[Stdcall]<void*, Guid*, void**, int>)At(o, 0))(o, &type, other);

        public static void Check(int hr) { if (hr != 0) Marshal.ThrowExceptionForHR(hr); }

        /// Without an adapter: the one that Windows calculates without a graphics card, for tests.
        public static void Open(void* adapter, out void* device, out void* context)
        {
            const int software = 5;
            const uint blueFirst = 0x20, sdk = 7;
            void* d, c;
            Check(D3D11CreateDevice(adapter, adapter == null ? software : 0, IntPtr.Zero, blueFirst, null, 0, sdk, &d, null, &c));
            device = d;
            context = c;
        }

        [StructLayout(LayoutKind.Sequential)] public struct TEXTURE { public uint Width, Height, MipLevels, ArraySize, Format, SampleCount, SampleQuality, Usage, BindFlags, CPUAccessFlags, MiscFlags; }
        [StructLayout(LayoutKind.Sequential)] public struct BOX { public uint left, top, front, right, bottom, back; }
        [StructLayout(LayoutKind.Sequential)] public struct MAPPED { public void* pData; public uint RowPitch, DepthPitch; }

        [DllImport("d3d11")] static extern int D3D11CreateDevice(void* adapter, int driver, IntPtr software, uint flags, void* levels, uint count, uint sdk, void** device, int* level, void** context);
    }

    /// Brings a picture from the graphics card into memory, only the parts that changed.
    sealed unsafe class Readback : IDisposable
    {
        readonly void* device, context;
        void* staging;
        bool mapped;

        public int Width { get; private set; }
        public int Height { get; private set; }

        /// Both still belong to the caller.
        public Readback(void* device, void* context) { this.device = device; this.context = context; }

        /// False when it is a picture that we cannot read.
        public bool Prepare(void* texture)
        {
            if (staging != null) return true;
            Graphics.TEXTURE t;
            ((delegate* unmanaged[Stdcall]<void*, Graphics.TEXTURE*, void>)Graphics.At(texture, 10))(texture, &t);
            // Four bytes for a pixel, blue first.
            if (t.Format != 87) return false;
            Width = (int)t.Width;
            Height = (int)t.Height;
            t.Usage = 3;
            t.BindFlags = 0;
            t.CPUAccessFlags = 0x20000;
            t.MiscFlags = 0;
            void* s;
            if (((delegate* unmanaged[Stdcall]<void*, Graphics.TEXTURE*, void*, void**, int>)Graphics.At(device, 5))(device, &t, null, &s) != 0) return false;
            staging = s;
            return true;
        }

        public void Copy(void* texture, List<Rect> parts)
        {
            Done();
            foreach (var r in parts)
            {
                var box = new Graphics.BOX { left = (uint)r.X, top = (uint)r.Y, right = (uint)r.Right, bottom = (uint)r.Bottom, back = 1 };
                ((delegate* unmanaged[Stdcall]<void*, void*, uint, uint, uint, uint, void*, uint, Graphics.BOX*, void>)Graphics.At(context, 46))(context, staging, 0, (uint)r.X, (uint)r.Y, 0, texture, 0, &box);
            }
        }

        /// The whole picture as it is now in memory. Good until `Done`.
        public bool Map(out byte* pixels, out int stride)
        {
            pixels = null;
            stride = 0;
            Graphics.MAPPED map;
            if (((delegate* unmanaged[Stdcall]<void*, void*, uint, uint, uint, Graphics.MAPPED*, int>)Graphics.At(context, 14))(context, staging, 0, 1, 0, &map) != 0) return false;
            mapped = true;
            pixels = (byte*)map.pData;
            stride = (int)map.RowPitch;
            return true;
        }

        public void Done()
        {
            if (!mapped) return;
            mapped = false;
            ((delegate* unmanaged[Stdcall]<void*, void*, uint, void>)Graphics.At(context, 15))(context, staging, 0);
        }

        public void Dispose() { Done(); Graphics.Release(ref staging); }
    }

    /// The copy of the screen that Windows makes for remote desktops. It sees windows that the graphics card draws, says which
    /// parts changed, costs nothing while the screen stands still, and draws no yellow frame around the screen as the newer way does.
    sealed unsafe class Duplication : IScreenPixels
    {
        const int Timeout = unchecked((int)0x887A0027);

        void* device, context, copy, output;
        Readback? memory;
        /// The first picture is there already, but nobody has taken it.
        bool first, isUndrawn;

        public int Width => memory?.Width ?? 0;
        public int Height => memory?.Height ?? 0;

        /// Throws when this screen cannot be copied this way: too many programs already do it, the screen is turned, or no picture comes.
        /// The last one happens on a computer without a real monitor, where Windows only pretends to have a screen.
        public Duplication(IntPtr monitor)
        {
            var factoryId = new Guid("770aae78-f26f-4dba-a829-253c83d1b387");
            void* factory;
            Graphics.Check(CreateDXGIFactory1(&factoryId, &factory));
            try
            {
                for (uint i = 0; output == null; i++)
                {
                    void* adapter;
                    if (((delegate* unmanaged[Stdcall]<void*, uint, void**, int>)Graphics.At(factory, 12))(factory, i, &adapter) != 0) break;
                    try { output = Find(adapter, monitor); if (output != null) Open(adapter); }
                    finally { Graphics.Release(ref adapter); }
                }
                if (output == null) throw new NotSupportedException("no such screen");
                first = Fetch(250, new List<Rect>()) == Look.Changed;
                if (!first) throw new NotSupportedException("no picture comes");
                // The very first one can be from before anything was drawn. A newer one is there at once, or this one is right.
                if (isUndrawn) Fetch(50, new List<Rect>());
            }
            catch { Dispose(); throw; }
            finally { Graphics.Release(ref factory); }
        }

        static void* Find(void* adapter, IntPtr monitor)
        {
            for (uint j = 0; ; j++)
            {
                void* found;
                if (((delegate* unmanaged[Stdcall]<void*, uint, void**, int>)Graphics.At(adapter, 7))(adapter, j, &found) != 0) return null;
                OUTPUT about;
                ((delegate* unmanaged[Stdcall]<void*, OUTPUT*, int>)Graphics.At(found, 7))(found, &about);
                if (about.Monitor == monitor)
                {
                    // A turned screen comes unturned; the slower way gets that right by itself.
                    if (about.Rotation > 1) { Graphics.Release(ref found); throw new NotSupportedException("turned screen"); }
                    return found;
                }
                Graphics.Release(ref found);
            }
        }

        void Open(void* adapter)
        {
            Graphics.Open(adapter, out device, out context);
            void* one, dup;
            Graphics.Check(Graphics.As(output, new Guid("00cddea8-939b-4b83-a340-a685226666cc"), &one));
            var hr = ((delegate* unmanaged[Stdcall]<void*, void*, void**, int>)Graphics.At(one, 22))(one, device, &dup);
            Graphics.Release(ref one);
            Graphics.Check(hr);
            copy = dup;
            memory = new Readback(device, context);
        }

        public Look Grab(out byte* pixels, out int stride, List<Rect> changed)
        {
            pixels = null;
            stride = 0;
            if (first) { first = false; changed.Add(new Rect(0, 0, Width, Height)); }
            else if (Fetch(0, changed) is var look && look != Look.Changed) return look;
            return memory!.Map(out pixels, out stride) ? Look.Changed : Look.Lost;
        }

        /// Takes over what is new, all of it the first time.
        Look Fetch(uint wait, List<Rect> changed)
        {
            FRAME frame;
            void* resource, texture = null;
            var hr = ((delegate* unmanaged[Stdcall]<void*, uint, FRAME*, void**, int>)Graphics.At(copy, 8))(copy, wait, &frame, &resource);
            if (hr == Timeout) return Look.Same;
            if (hr != 0) return Look.Lost;
            try
            {
                var whole = Width == 0;
                // Only the pointer moved.
                if (frame.LastPresentTime == 0 && !whole) return Look.Same;
                if (Graphics.As(resource, new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c"), &texture) != 0 || !memory!.Prepare(texture)) return Look.Lost;
                if (whole) changed.Add(new Rect(0, 0, Width, Height));
                else if (!Changes(frame.TotalMetadataBufferSize, changed)) return Look.Lost;
                if (changed.Count == 0) return Look.Same;
                memory.Copy(texture, changed);
                isUndrawn = frame.LastPresentTime == 0;
                return Look.Changed;
            }
            finally
            {
                Graphics.Release(ref texture);
                Graphics.Release(ref resource);
                ((delegate* unmanaged[Stdcall]<void*, int>)Graphics.At(copy, 14))(copy);
            }
        }

        /// False when Windows does not tell.
        bool Changes(uint size, List<Rect> into)
        {
            if (size == 0) { into.Add(new Rect(0, 0, Width, Height)); return true; }
            var buffer = new byte[size];
            fixed (byte* b = buffer)
            {
                uint used;
                if (((delegate* unmanaged[Stdcall]<void*, uint, void*, uint*, int>)Graphics.At(copy, 10))(copy, size, b, &used) != 0) return false;
                Moved(b, (int)used, into);
                if (((delegate* unmanaged[Stdcall]<void*, uint, void*, uint*, int>)Graphics.At(copy, 9))(copy, size, b, &used) != 0) return false;
                Drawn(b, (int)used, into);
            }
            var whole = new Rect(0, 0, Width, Height);
            for (var i = into.Count - 1; i >= 0; i--) { into[i] = into[i].And(whole); if (into[i].IsEmpty) into.RemoveAt(i); }
            if (into.Count <= 40) return true;
            var all = default(Rect);
            foreach (var r in into) all = all.Or(r);
            into.Clear();
            into.Add(all);
            return true;
        }

        /// A moved part is a point and an area: from where, and to where. The place it left is told as drawn again.
        internal static void Moved(byte* b, int used, List<Rect> into) { for (var i = 0; i < used / 24; i++) into.Add(Rect.Of(*(RECT*)(b + i * 24 + 8))); }
        internal static void Drawn(byte* b, int used, List<Rect> into) { for (var i = 0; i < used / 16; i++) into.Add(Rect.Of(((RECT*)b)[i])); }

        public void Done() => memory?.Done();

        public void Dispose()
        {
            memory?.Dispose();
            Graphics.Release(ref copy);
            Graphics.Release(ref context);
            Graphics.Release(ref device);
            Graphics.Release(ref output);
        }

        [StructLayout(LayoutKind.Sequential)] struct OUTPUT { public fixed char Name[32]; public RECT Where; public int Attached; public int Rotation; public IntPtr Monitor; }
        [StructLayout(LayoutKind.Sequential)]
        struct FRAME { public long LastPresentTime, LastMouseUpdateTime; public uint AccumulatedFrames; public int RectsCoalesced, ProtectedContentMaskedOut; public POINT Pointer; public int PointerVisible; public uint TotalMetadataBufferSize, PointerShapeBufferSize; }

        [DllImport("dxgi")] static extern int CreateDXGIFactory1(Guid* id, void** factory);
    }

    /// The old way: a copy of the whole screen each time. Works everywhere, but takes a few milliseconds also when nothing changed,
    /// and Windows lets us wait until it has drawn the screen the next time.
    sealed unsafe class ScreenCopy : IScreenPixels
    {
        readonly IntPtr screen, memory, bitmap, old;
        readonly byte* bits;
        readonly Rect area;
        readonly uint[] before;
        bool first = true;

        public int Width => area.Width;
        public int Height => area.Height;

        public ScreenCopy(Rect area)
        {
            this.area = area;
            screen = GetDC(IntPtr.Zero);
            memory = CreateCompatibleDC(screen);
            var head = new BITMAPINFOHEADER { biSize = 40, biWidth = area.Width, biHeight = -area.Height, biPlanes = 1, biBitCount = 32 };
            void* b;
            bitmap = CreateDIBSection(screen, &head, 0, &b, IntPtr.Zero, 0);
            bits = (byte*)b;
            if (bitmap == IntPtr.Zero) { Dispose(); throw new NotSupportedException("no picture of this size"); }
            old = SelectObject(memory, bitmap);
            before = new uint[area.Width * area.Height];
        }

        public Look Grab(out byte* pixels, out int stride, List<Rect> changed)
        {
            pixels = bits;
            stride = area.Width * 4;
            if (!BitBlt(memory, 0, 0, area.Width, area.Height, screen, area.X, area.Y, 0x00CC0020)) return Look.Lost;
            GdiFlush();
            // Comparing is much cheaper than making the picture smaller, and most of the time nothing has changed.
            var part = Pixels.Changed((uint*)bits, before, area.Width, area.Height);
            if (first) part = new Rect(0, 0, area.Width, area.Height);
            first = false;
            if (part.IsEmpty) return Look.Same;
            changed.Add(part);
            return Look.Changed;
        }

        public void Done() { }

        public void Dispose()
        {
            if (old != IntPtr.Zero) SelectObject(memory, old);
            if (bitmap != IntPtr.Zero) DeleteObject(bitmap);
            if (memory != IntPtr.Zero) DeleteDC(memory);
            if (screen != IntPtr.Zero) ReleaseDC(IntPtr.Zero, screen);
        }

        [StructLayout(LayoutKind.Sequential)]
        struct BITMAPINFOHEADER { public uint biSize; public int biWidth, biHeight; public ushort biPlanes, biBitCount; public uint biCompression, biSizeImage; public int biXPelsPerMeter, biYPelsPerMeter; public uint biClrUsed, biClrImportant; }
        [DllImport("user32")] static extern IntPtr GetDC(IntPtr window);
        [DllImport("user32")] static extern int ReleaseDC(IntPtr window, IntPtr dc);
        [DllImport("gdi32")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32")] static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32")] static extern IntPtr CreateDIBSection(IntPtr dc, BITMAPINFOHEADER* info, uint usage, void** bits, IntPtr section, uint offset);
        [DllImport("gdi32")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
        [DllImport("gdi32")] static extern bool DeleteObject(IntPtr o);
        [DllImport("gdi32")] static extern bool BitBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int fx, int fy, uint how);
        [DllImport("gdi32")] static extern bool GdiFlush();
    }
}
