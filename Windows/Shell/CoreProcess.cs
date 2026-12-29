using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace HandsFlight
{
    /// The core as our child, with its input and output in our hands. Whatever ends us, also the Task Manager, ends the child too.
    sealed unsafe class CoreProcess : IDisposable
    {
        /// Room for a good part of a picture. With the usual 4 KB each picture would take a thousand turns.
        const uint PipeSize = 1 << 20;

        public readonly Stream Output, Input;
        public readonly int Pid;
        readonly IntPtr process, job;
        bool gone;

        public CoreProcess(string path)
        {
            // A missing file of the core is told by us, in our words. The child takes this over from us.
            SetErrorMode(SetErrorMode(0) | 1);
            var share = new SECURITY_ATTRIBUTES { nLength = (uint)sizeof(SECURITY_ATTRIBUTES), bInheritHandle = 1 };
            Check(CreatePipe(out var childReads, out var weWrite, ref share, PipeSize));
            Check(CreatePipe(out var weRead, out var childWrites, ref share, PipeSize));
            var nowhere = CreateFile("NUL", 0x40000000, 3, ref share, 3, 0, IntPtr.Zero);

            // The child gets exactly these three and nothing else that happens to be open here.
            var given = stackalloc IntPtr[3] { childReads, childWrites, nowhere };
            var size = IntPtr.Zero;
            InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
            var list = Marshal.AllocHGlobal(size);
            try
            {
                Check(InitializeProcThreadAttributeList(list, 1, 0, ref size));
                Check(UpdateProcThreadAttribute(list, 0, (IntPtr)0x20002, given, (IntPtr)(3 * IntPtr.Size), IntPtr.Zero, IntPtr.Zero));
                var start = new STARTUPINFOEX();
                start.info.cb = (uint)Marshal.SizeOf<STARTUPINFOEX>();
                start.info.dwFlags = 0x100;
                start.info.hStdInput = childReads;
                start.info.hStdOutput = childWrites;
                start.info.hStdError = nowhere;
                start.attributes = list;

                job = CreateJobObject(IntPtr.Zero, null);
                var limits = new LIMITS { flags = 0x2000 };
                Check(SetInformationJobObject(job, 9, &limits, (uint)sizeof(LIMITS)));

                const uint suspended = 4, noWindow = 0x08000000, extended = 0x00080000;
                Check(CreateProcess(path, new StringBuilder("\"" + path + "\""), IntPtr.Zero, IntPtr.Zero, true, suspended | noWindow | extended, IntPtr.Zero,
                                    Path.GetDirectoryName(path)!, ref start, out var made));
                process = made.hProcess;
                Pid = made.dwProcessId;
                AssignProcessToJobObject(job, process);
                ResumeThread(made.hThread);
                Native.CloseHandle(made.hThread);
            }
            finally
            {
                DeleteProcThreadAttributeList(list);
                Marshal.FreeHGlobal(list);
                // As long as we hold them too, nobody would see the end of the pipe.
                for (var i = 0; i < 3; i++) Native.CloseHandle(given[i]);
            }
            Input = new FileStream(new SafeFileHandle(weWrite, true), FileAccess.Write, 1);
            Output = new FileStream(new SafeFileHandle(weRead, true), FileAccess.Read, 64 << 10);
        }

        /// How the core ended. Null while it still runs after so many ms.
        public uint? ExitCode(uint wait) => !gone && WaitForSingleObject(process, wait) == 0 && GetExitCodeProcess(process, out var code) ? code : null;

        /// Gives the core two seconds to end by itself after its input was closed.
        public void Dispose()
        {
            if (gone) return;
            gone = true;
            if (WaitForSingleObject(process, 2000) != 0) TerminateProcess(process, 1);
            Native.CloseHandle(process);
            Native.CloseHandle(job);
        }

        static void Check(bool ok) { if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error()); }

        [StructLayout(LayoutKind.Sequential)] struct SECURITY_ATTRIBUTES { public uint nLength; public IntPtr lpSecurityDescriptor; public int bInheritHandle; }
        [StructLayout(LayoutKind.Sequential)] struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
        [StructLayout(LayoutKind.Sequential)]
        struct STARTUPINFO
        {
            public uint cb; public IntPtr lpReserved, lpDesktop, lpTitle; public uint dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
            public ushort wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }
        [StructLayout(LayoutKind.Sequential)] struct STARTUPINFOEX { public STARTUPINFO info; public IntPtr attributes; }
        /// JOBOBJECT_EXTENDED_LIMIT_INFORMATION; only the flags matter here.
        [StructLayout(LayoutKind.Explicit, Size = 144)] struct LIMITS { [FieldOffset(16)] public uint flags; }

        [DllImport("kernel32", SetLastError = true)] static extern bool CreatePipe(out IntPtr read, out IntPtr write, ref SECURITY_ATTRIBUTES a, uint size);
        [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr CreateFile(string name, uint access, uint share, ref SECURITY_ATTRIBUTES a, uint how, uint flags, IntPtr template);
        [DllImport("kernel32", SetLastError = true)] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
        [DllImport("kernel32", SetLastError = true)] static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr what, void* value, IntPtr size, IntPtr old, IntPtr returned);
        [DllImport("kernel32")] static extern void DeleteProcThreadAttributeList(IntPtr list);
        [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool CreateProcess(string path, StringBuilder line, IntPtr a, IntPtr b, bool inherit, uint flags, IntPtr environment, string folder, ref STARTUPINFOEX start, out PROCESS_INFORMATION made);
        [DllImport("kernel32")] static extern uint ResumeThread(IntPtr thread);
        [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string? name);
        [DllImport("kernel32", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int what, void* info, uint size);
        [DllImport("kernel32")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
        [DllImport("kernel32")] static extern bool GetExitCodeProcess(IntPtr process, out uint code);
        [DllImport("kernel32")] static extern uint SetErrorMode(uint mode);
        [DllImport("kernel32")] static extern bool TerminateProcess(IntPtr process, uint code);
    }
}
