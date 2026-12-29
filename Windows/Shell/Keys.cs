using System;
using System.Runtime.InteropServices;
using System.Text;

namespace HandsFlight
{
    /// Questions about the keyboard and about who gets the keys.
    static unsafe class Keys
    {
        /// The layout of the program in front. Each program can have its own.
        public static IntPtr Layout()
        {
            var layout = Native.GetKeyboardLayout(Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out _));
            // Console windows tell none.
            return layout != IntPtr.Zero ? layout : Native.GetKeyboardLayout(0);
        }

        /// The keys that a keyboard has twice send their second place with a sign in front. Without it, an arrow types a digit.
        public static bool IsExtended(int vk) => vk is (>= 0x21 and <= 0x28) or 0x2C or 0x2D or 0x2E or 0x5B or 0x5C or 0x5D or 0x6F or 0x90 or 0xA3 or 0xA5 or (>= 0xA6 and <= 0xB7);

        public static (int vk, bool shift)? Stroke(string letter) => Stroke(letter, Layout());

        public static (int vk, bool shift)? Stroke(string letter, IntPtr layout)
        {
            if (letter.Length != 1) return null;
            var c = letter[0];
            var found = Native.VkKeyScanEx(c, layout);
            if (found != -1)
            {
                int vk = found & 0xFF, with = found >> 8;
                return with is 0 or 1 ? (vk, with == 1) : null;
            }
            // A Tamil or Greek layout has no Latin letters, but its keys keep their Latin numbers for shortcuts.
            if (c is >= 'a' and <= 'z') return (c - 32, false);
            return c is >= 'A' and <= 'Z' ? (c, true) : null;
        }

        /// How a person types this letter: the key, what is held with it, and whether it is an accent key that shows its sign only after a space.
        /// Nil when this keyboard has no key for it.
        public static (int vk, bool shift, bool altGr, bool accent)? Typed(char c, IntPtr layout, bool capsLock)
        {
            var found = Native.VkKeyScanEx(c, layout);
            if (found == -1) return null;
            int vk = found & 0xFF, with = found >> 8;
            if (with is not (0 or 1 or 6 or 7)) return null;
            // Caps Lock turns letters around and on some keyboards other keys too, so we ask what comes out.
            for (var i = 0; i < (capsLock ? 2 : 1); i++)
            {
                bool shift = (with & 1) == 1 ^ i == 1, altGr = with > 1;
                var (count, letter) = Result(vk, shift, altGr, capsLock, layout);
                if (count < 0 || count == 1 && letter == c) return (vk, shift, altGr, count < 0);
            }
            return null;
        }

        /// Ctrl+Alt is also what AltGr sends. True when one of the person's keyboards types a letter that way, which a global shortcut would take away.
        public static bool TypesLetter(HotKey k)
        {
            if ((k.Modifiers & (HotKey.Ctrl | HotKey.Alt | HotKey.Win)) != (HotKey.Ctrl | HotKey.Alt)) return false;
            var layouts = new IntPtr[Native.GetKeyboardLayoutList(0, null)];
            Native.GetKeyboardLayoutList(layouts.Length, layouts);
            return Array.Exists(layouts, l => TypesLetter(k, l));
        }

        internal static bool TypesLetter(HotKey k, IntPtr layout)
        {
            var (count, letter) = Result(k.Vk, (k.Modifiers & HotKey.Shift) != 0, true, false, layout);
            // The keyboard for English in India has letters for writing in Latin script (such as a t with a dot below) on nearly every key. Few people know them.
            if (count > 0 && letter is >= '\u1E00' and <= '\u1EFF') return false;
            // Minus one is an accent that waits for its letter.
            return count < 0 || count > 0 && !char.IsControl(letter);
        }

        static (int count, char letter) Result(int vk, bool shift, bool altGr, bool capsLock, IntPtr layout)
        {
            var state = stackalloc byte[256];
            var letters = stackalloc char[8];
            if (shift) state[0x10] = 0x80;
            if (altGr) state[0x11] = state[0x12] = 0x80;
            if (capsLock) state[0x14] = 1;
            // An accent that the person has begun stays as it is.
            const uint onlyAsk = 4;
            return (Native.ToUnicodeEx((uint)vk, Native.MapVirtualKeyEx((uint)vk, 0, layout), state, letters, 8, onlyAsk, layout), letters[0]);
        }

        public static bool CapsLock => (Native.GetKeyState(0x14) & 1) != 0;

        /// The person holds Ctrl, Alt, Shift or the Windows key, and a letter key of ours would become a shortcut.
        public static bool SomethingIsHeld => Array.Exists(new[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }, vk => (Native.GetAsyncKeyState(vk) & 0x8000) != 0);

        /// The lock screen and the question of User Account Control live on a desktop of their own, where no program can look or press.
        public static bool OnSecureDesktop()
        {
            var desktop = Native.OpenInputDesktop(0, false, 1);
            if (desktop == IntPtr.Zero) return true;
            var name = new StringBuilder(64);
            var known = Native.GetUserObjectInformation(desktop, 2, name, 128, out _);
            Native.CloseDesktop(desktop);
            return !known || name.ToString() != "Default";
        }

        /// A classic password box, known without asking the program.
        public static bool FocusIsClassicPassword(IntPtr front)
        {
            var focus = Focus(front);
            return focus != IntPtr.Zero && Desk.ClassOf(focus).IndexOf("edit", StringComparison.OrdinalIgnoreCase) >= 0 && ((long)Native.GetWindowLongPtr(focus, Native.GWL_STYLE) & 0x20) != 0;
        }

        public static IntPtr Focus(IntPtr front)
        {
            var info = new GUITHREADINFO { cbSize = (uint)sizeof(GUITHREADINFO) };
            return Native.GetGUIThreadInfo(Native.GetWindowThreadProcessId(front, out _), ref info) ? info.hwndFocus : IntPtr.Zero;
        }

        /// An input method would make other letters out of what we press.
        public static bool Rewrites(IntPtr front)
        {
            var layout = Layout();
            var ime = Native.ImmGetDefaultIMEWnd(front);
            const uint control = 0x283;
            if (ime != IntPtr.Zero && Native.SendMessageTimeout(ime, control, (IntPtr)5, IntPtr.Zero, Native.SMTO_ABORTIFHUNG, 20, out var open) != IntPtr.Zero && open != IntPtr.Zero) return true;
            // Chinese, Japanese and Korean methods tell above whether they are switched on. The others only show in the list of methods.
            return ((long)layout & 0x3FF) is not (0x04 or 0x11 or 0x12) && MethodIsActive((ushort)((long)layout & 0xFFFF));
        }

        static bool MethodIsActive(ushort language)
        {
            object? o = null;
            try
            {
                o = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("33C53A50-F456-4884-B049-85FD643ECFED")));
                var category = new Guid("34745C63-B2F0-4784-8B67-5E12C8701A31");
                return o is ITfInputProcessorProfileMgr m && m.GetActiveProfile(ref category, out var p) == 0 && p.type == 1 && p.language == language;
            }
            catch (COMException) { return false; }
            finally { if (o != null) Marshal.ReleaseComObject(o); }
        }

        [StructLayout(LayoutKind.Sequential)]
        struct Profile { public uint type; public ushort language; public Guid id, profile, category; public IntPtr substitute; public uint caps; public IntPtr layout; public uint flags; }

        [ComImport, Guid("71c6e74c-0f28-11d8-a82a-00065b84435c"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface ITfInputProcessorProfileMgr
        {
            void _ActivateProfile();
            void _DeactivateProfile();
            void _GetProfile();
            void _EnumProfiles();
            void _ReleaseInputProcessor();
            void _RegisterProfile();
            void _UnregisterProfile();
            [PreserveSig] int GetActiveProfile(ref Guid category, out Profile p);
        }

        static readonly uint ourLevel = Level(System.Diagnostics.Process.GetCurrentProcess().Id) ?? 0x2000;

        /// Windows drops our events without a word when the program has more rights than we have.
        public static bool HasMoreRights(IntPtr window)
        {
            Native.GetWindowThreadProcessId(window, out var pid);
            return pid != 0 && (Level((int)pid) ?? uint.MaxValue) > ourLevel;
        }

        public const string Barred = "Started with full rights over the computer. Close HandsFlight and start it normally.";

        /// Started with "Run as administrator", though Windows would have given us fewer rights. All that we open would get them too.
        /// Where Windows makes no difference between the two, there is nothing to choose, and we work as usual.
        public static bool HasFullRights() => Elevation() == 2;

        /// 1: there is only one kind of rights, 2: all of them, 3: the usual ones, 0: Windows does not tell.
        public static int Elevation()
        {
            if (!Native.OpenProcessToken(new IntPtr(-1), 8, out var token)) return 0;
            try { return Elevation(token); }
            finally { Native.CloseHandle(token); }
        }

        public static int Elevation(IntPtr token) { int kind; return Native.GetTokenInformation(token, 18, (byte*)&kind, 4, out _) ? kind : 0; }

        /// Nil when Windows does not tell, which for a program of the same person means: more than ours.
        static uint? Level(int pid)
        {
            var process = Native.OpenProcess(0x1000, false, (uint)pid);
            if (process == IntPtr.Zero) return null;
            try
            {
                if (!Native.OpenProcessToken(process, 8, out var token)) return null;
                try
                {
                    var buffer = stackalloc byte[128];
                    if (!Native.GetTokenInformation(token, 25, buffer, 128, out _)) return null;
                    var sid = *(IntPtr*)buffer;
                    return *Native.GetSidSubAuthority(sid, (uint)(*Native.GetSidSubAuthorityCount(sid) - 1));
                }
                finally { Native.CloseHandle(token); }
            }
            finally { Native.CloseHandle(process); }
        }
    }
}
