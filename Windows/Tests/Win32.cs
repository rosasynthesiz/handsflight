using System;
using System.Runtime.InteropServices;

namespace HandsFlight.Tests
{
    /// Calls that only the tests need.
    static class Win32
    {
        [DllImport("user32")] public static extern bool IsClipboardFormatAvailable(uint format);
        [DllImport("user32")] public static extern short GetAsyncKeyState(int key);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern IntPtr LoadKeyboardLayout(string name, uint flags);
        [DllImport("user32")] public static extern bool UnloadKeyboardLayout(IntPtr layout);
        [DllImport("user32")] public static extern IntPtr GetShellWindow();
        [DllImport("shcore")] public static extern int GetProcessDpiAwareness(IntPtr process, out int aware);
        [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int MessageBox(IntPtr owner, string text, string title, uint kind);
        [DllImport("user32")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);

        [DllImport("user32")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);
        [DllImport("user32")] public static extern IntPtr GetTopWindow(IntPtr parent);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern IntPtr CreateJobObject(IntPtr a, string? name);
        [DllImport("kernel32", SetLastError = true)] public static extern bool SetInformationJobObject(IntPtr job, int what, byte[] info, int size);
        [DllImport("kernel32", SetLastError = true)] public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);

        // A finger on the glass, as Windows gives it to programs.
        [StructLayout(LayoutKind.Sequential)]
        struct FINGER
        {
            public uint type, id, frame, flags;
            public IntPtr device, target;
            public POINT at, himetric, raw, rawHimetric;
            public uint time, history;
            public int data;
            public uint keys;
            public ulong count;
            public uint change, pad;
            public uint touchFlags, touchMask;
            public RECT contact, rawContact;
            public uint orientation, pressure;
        }
        [DllImport("user32", SetLastError = true)] static extern bool InitializeTouchInjection(uint most, uint mode);
        [DllImport("user32", SetLastError = true)] static extern bool InjectTouchInput(uint count, ref FINGER finger);
        static bool canTouch;

        /// `up`: the finger leaves. Otherwise it comes down.
        public static bool Finger(int x, int y, bool up)
        {
            // Without the circles that Windows draws around a finger.
            canTouch = canTouch || InitializeTouchInjection(1, 3);
            const uint inRange = 2, inContact = 4, down = 0x10000, gone = 0x40000;
            var f = new FINGER { type = 2, flags = up ? gone : inRange | inContact | down, at = new POINT { x = x, y = y } };
            return canTouch && InjectTouchInput(1, ref f);
        }

        [StructLayout(LayoutKind.Sequential)] struct RAWINPUTDEVICE { public ushort page, usage; public uint flags; public IntPtr target; }
        [DllImport("user32", SetLastError = true)] static extern bool RegisterRawInputDevices(ref RAWINPUTDEVICE devices, uint count, int size);
        [DllImport("user32")] static extern unsafe uint GetRawInputData(IntPtr input, uint what, byte* data, ref uint size, int header);
        [DllImport("user32")] static extern unsafe bool GetKeyboardState(byte* state);

        public static bool ListenToRawKeys(IntPtr window)
        {
            var keyboard = new RAWINPUTDEVICE { page = 1, usage = 6, target = window };
            return RegisterRawInputDevices(ref keyboard, 1, Marshal.SizeOf(keyboard));
        }

        /// The letter of a key that goes down, found the way Blender finds it. Text that comes without a key gives none.
        public static unsafe string RawLetter(IntPtr input)
        {
            int header = 8 + 2 * IntPtr.Size;
            var data = stackalloc byte[128];
            uint size = 128;
            if (GetRawInputData(input, 0x10000003, data, ref size, header) == uint.MaxValue || *(uint*)data != 1) return "";
            var key = (ushort*)(data + header);
            var (scan, isUp, vk) = (key[0], (key[1] & 1) != 0, key[3]);
            var layout = Native.GetKeyboardLayout(0);
            var state = stackalloc byte[256];
            GetKeyboardState(state);
            if (isUp || (state[0x11] & 0x80) != 0 && (state[0x12] & 0x80) == 0 || Native.MapVirtualKeyEx(vk, 2, layout) == 0) return "";
            var letters = stackalloc char[8];
            var n = Native.ToUnicodeEx(vk, scan, state, letters, 8, 0, layout);
            return n > 0 ? new string(letters, 0, n) : "";
        }

        /// When Windows last saw any input, ours or a person's.
        public static uint LastInput() { var i = new LASTINPUTINFO { cbSize = 8 }; Native.GetLastInputInfo(ref i); return i.dwTime; }
    }
}
