using System;
using System.Runtime.InteropServices;
using System.Text;

namespace HandsFlight
{
    [StructLayout(LayoutKind.Sequential)]
    struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam, lParam; public uint time; public POINT pt; }

    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx, dy; public int mouseData; public uint dwFlags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Explicit)]
    struct INPUT
    {
        [FieldOffset(0)] public uint type;
        [FieldOffset(8)] public MOUSEINPUT mi;
        [FieldOffset(8)] public KEYBDINPUT ki;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct MSLLHOOKSTRUCT { public POINT pt; public int mouseData; public uint flags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    struct KBDLLHOOKSTRUCT { public uint vkCode, scanCode, flags, time; public IntPtr dwExtraInfo; }

    [StructLayout(LayoutKind.Sequential)]
    struct LASTINPUTINFO { public uint cbSize, dwTime; }

    [StructLayout(LayoutKind.Sequential)]
    struct GUITHREADINFO { public uint cbSize, flags; public IntPtr hwndActive, hwndFocus, hwndCapture, hwndMenuOwner, hwndMoveSize, hwndCaret; public RECT rcCaret; }

    [StructLayout(LayoutKind.Sequential)]
    struct MONITORINFO { public uint cbSize; public RECT rcMonitor, rcWork; public uint dwFlags; }

    static unsafe class Native
    {
        public const uint QS_ALLINPUT = 0x04FF, MWMO_INPUTAVAILABLE = 4;
        public const uint SMTO_BLOCK = 1, SMTO_ABORTIFHUNG = 2;
        public const uint GA_ROOT = 2, GA_ROOTOWNER = 3, GW_OWNER = 4;
        public const int GWL_STYLE = -16, GWL_EXSTYLE = -20;

        public delegate IntPtr HookProc(int code, IntPtr wParam, IntPtr lParam);
        public delegate bool EnumProc(IntPtr window, IntPtr lParam);

        [DllImport("winmm")] public static extern uint timeBeginPeriod(uint ms);
        [DllImport("winmm")] public static extern uint timeEndPeriod(uint ms);

        [DllImport("user32")] public static extern uint MsgWaitForMultipleObjectsEx(uint count, IntPtr[] handles, uint ms, uint mask, uint flags);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern bool PeekMessage(out MSG m, IntPtr window, uint from, uint to, uint remove);
        [DllImport("user32")] public static extern bool TranslateMessage(ref MSG m);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern IntPtr DispatchMessage(ref MSG m);

        [DllImport("user32", SetLastError = true)] public static extern uint SendInput(uint count, INPUT* inputs, int size);
        [DllImport("user32", SetLastError = true)] public static extern IntPtr SetWindowsHookEx(int kind, HookProc proc, IntPtr module, uint thread);
        [DllImport("user32")] public static extern bool UnhookWindowsHookEx(IntPtr hook);
        [DllImport("user32")] public static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
        [DllImport("user32")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO info);
        [DllImport("user32")] public static extern bool GetCursorPos(out POINT p);
        [DllImport("user32")] public static extern int GetSystemMetrics(int index);

        [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32")] public static extern bool AllowSetForegroundWindow(int pid);
        [DllImport("user32")] public static extern void SwitchToThisWindow(IntPtr window, bool alt);
        [DllImport("user32")] public static extern bool ShowWindowAsync(IntPtr window, int how);
        [DllImport("user32")] public static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
        [DllImport("user32")] public static extern bool EnumThreadWindows(uint thread, EnumProc proc, IntPtr lParam);
        [DllImport("user32")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);
        [DllImport("user32")] public static extern bool IsWindow(IntPtr window);
        [DllImport("user32")] public static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32")] public static extern bool IsWindowEnabled(IntPtr window);
        [DllImport("user32")] public static extern bool IsIconic(IntPtr window);
        [DllImport("user32")] public static extern bool IsHungAppWindow(IntPtr window);
        [DllImport("user32")] public static extern bool GetWindowRect(IntPtr window, out RECT r);
        [DllImport("user32")] public static extern IntPtr GetAncestor(IntPtr window, uint what);
        [DllImport("user32")] public static extern IntPtr GetWindow(IntPtr window, uint what);
        [DllImport("user32")] public static extern IntPtr WindowFromPoint(POINT p);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string? type, string? title);
        [DllImport("user32")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
        [DllImport("user32", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr window, int index);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr window, StringBuilder s, int max);
        /// Reads the title that Windows keeps, so a hanging program cannot hold us up.
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int InternalGetWindowText(IntPtr window, StringBuilder s, int max);
        [DllImport("user32")] public static extern bool GetGUIThreadInfo(uint thread, ref GUITHREADINFO info);
        [DllImport("user32", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint ms, out IntPtr result);
        [DllImport("user32")] public static extern IntPtr GetDlgItem(IntPtr dialog, int id);
        [DllImport("user32")] public static extern bool SetWindowDisplayAffinity(IntPtr window, uint affinity);

        [DllImport("user32")] public static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
        [DllImport("user32")] public static extern IntPtr MonitorFromPoint(POINT p, uint flags);
        [DllImport("shcore")] public static extern int GetDpiForMonitor(IntPtr monitor, int kind, out uint x, out uint y);
        [DllImport("user32")] public static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
        [DllImport("user32")] public static extern uint GetDpiForWindow(IntPtr window);
        [DllImport("user32")] public static extern bool PhysicalToLogicalPointForPerMonitorDPI(IntPtr window, ref POINT p);

        [DllImport("user32", SetLastError = true)] public static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
        [DllImport("user32")] public static extern bool CloseDesktop(IntPtr desktop);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern bool GetUserObjectInformation(IntPtr o, int index, StringBuilder s, uint size, out uint needed);

        [DllImport("user32")] public static extern IntPtr GetKeyboardLayout(uint thread);
        [DllImport("user32")] public static extern int GetKeyboardLayoutList(int count, [Out] IntPtr[]? layouts);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern short VkKeyScanEx(char c, IntPtr layout);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint MapVirtualKeyEx(uint code, uint kind, IntPtr layout);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern unsafe int ToUnicodeEx(uint vk, uint scan, byte* state, char* letters, int size, uint flags, IntPtr layout);
        [DllImport("user32")] public static extern short GetKeyState(int vk);
        [DllImport("user32")] public static extern short GetAsyncKeyState(int vk);
        [DllImport("imm32")] public static extern IntPtr ImmGetDefaultIMEWnd(IntPtr window);
        [DllImport("imm32")] public static extern bool ImmIsIME(IntPtr layout);

        [DllImport("user32", SetLastError = true)] public static extern bool OpenClipboard(IntPtr owner);
        [DllImport("user32")] public static extern bool CloseClipboard();
        [DllImport("user32")] public static extern bool EmptyClipboard();
        [DllImport("user32")] public static extern uint EnumClipboardFormats(uint format);
        [DllImport("user32")] public static extern IntPtr GetClipboardData(uint format);
        [DllImport("user32")] public static extern bool IsClipboardFormatAvailable(uint format);
        [DllImport("user32")] public static extern IntPtr SetClipboardData(uint format, IntPtr handle);
        [DllImport("user32")] public static extern uint GetClipboardSequenceNumber();
        [DllImport("user32")] public static extern bool AddClipboardFormatListener(IntPtr window);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint RegisterClipboardFormat(string name);
        [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int GetClipboardFormatName(uint format, StringBuilder s, int max);
        [DllImport("user32", CharSet = CharSet.Unicode)]
        public static extern IntPtr CreateWindowEx(uint ex, string type, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr module, IntPtr param);
        [DllImport("user32")] public static extern bool DestroyWindow(IntPtr window);

        [DllImport("dwmapi")] public static extern int DwmGetWindowAttribute(IntPtr window, int what, out int value, int size);
        [DllImport("dwmapi")] public static extern int DwmGetWindowAttribute(IntPtr window, int what, out RECT value, int size);

        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern IntPtr GetModuleHandle(string? name);
        [DllImport("kernel32")] public static extern IntPtr GlobalAlloc(uint flags, UIntPtr size);
        [DllImport("kernel32")] public static extern IntPtr GlobalFree(IntPtr h);
        [DllImport("kernel32")] public static extern IntPtr GlobalLock(IntPtr h);
        [DllImport("kernel32")] public static extern bool GlobalUnlock(IntPtr h);
        [DllImport("kernel32")] public static extern UIntPtr GlobalSize(IntPtr h);
        [DllImport("kernel32")] public static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32")] public static extern int GetCurrentProcessId();
        [DllImport("kernel32", SetLastError = true)] public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder path, ref uint size);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern int GetApplicationUserModelId(IntPtr process, ref uint length, StringBuilder? id);
        [DllImport("advapi32", SetLastError = true)] public static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
        [DllImport("advapi32", SetLastError = true)] public static extern bool GetTokenInformation(IntPtr token, int what, void* buffer, uint size, out uint needed);
        [DllImport("advapi32")] public static extern byte* GetSidSubAuthorityCount(IntPtr sid);
        [DllImport("advapi32")] public static extern uint* GetSidSubAuthority(IntPtr sid, uint index);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern uint GetDriveType(string root);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern uint GetPrivateProfileString(string section, string key, string missing, StringBuilder value, uint size, string file);
        [DllImport("shlwapi", CharSet = CharSet.Unicode)] public static extern bool AssocIsDangerous(string ending);
        [DllImport("shell32")] public static extern void SHGetSetSettings(byte[] state, uint mask, bool set);
        [DllImport("shell32")] public static extern int SHGetKnownFolderItem(ref Guid folder, uint flags, IntPtr token, ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object? item);
        [DllImport("ntdll")] public static extern UIntPtr RtlCompareMemory(void* a, void* b, UIntPtr length);
    }
}
