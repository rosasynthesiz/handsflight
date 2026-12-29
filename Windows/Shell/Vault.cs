using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

namespace HandsFlight
{
    /// Keys of the person, in the Credential Manager of Windows. Never in a file, and never kept here.
    static class Vault
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct CREDENTIAL
        {
            public uint Flags, Type; public string TargetName; public string? Comment; public long LastWritten; public uint BlobSize; public IntPtr Blob; public uint Persist, AttributeCount;
            public IntPtr Attributes; public string? TargetAlias, UserName;
        }

        static string Target(string name) => "HandsFlight/" + name;

        /// Nil when there is none.
        public static string? Read(string name)
        {
            if (name == "" || !CredRead(Target(name), 1, 0, out var p)) return null;
            try
            {
                var c = Marshal.PtrToStructure<CREDENTIAL>(p);
                return c.BlobSize == 0 ? null : Marshal.PtrToStringUni(c.Blob, (int)c.BlobSize / 2);
            }
            finally { CredFree(p); }
        }

        /// For Setup. An empty key takes it away.
        public static void Write(string name, string key)
        {
            if (key == "") { CredDelete(Target(name), 1, 0); return; }
            var blob = Marshal.StringToHGlobalUni(key);
            try
            {
                // 2: stays on this computer, for this person.
                var c = new CREDENTIAL { Type = 1, TargetName = Target(name), UserName = name, Blob = blob, BlobSize = (uint)Encoding.Unicode.GetByteCount(key), Persist = 2 };
                if (!CredWrite(ref c, 0)) throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            finally { Marshal.ZeroFreeGlobalAllocUnicode(blob); }
        }

        [DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CredRead(string target, uint type, uint flags, out IntPtr credential);
        [DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CredWrite(ref CREDENTIAL credential, uint flags);
        [DllImport("advapi32", CharSet = CharSet.Unicode)] static extern bool CredDelete(string target, uint type, uint flags);
        [DllImport("advapi32")] static extern void CredFree(IntPtr p);
    }
}
