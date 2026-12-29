using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace HandsFlight
{
    /// The clipboard: keeps the person's content while a text of ours is on it. All calls come from one thread with a message loop.
    sealed class Clip
    {
        const uint UnicodeText = 13, Moveable = 2;
        /// The person's content stays in memory, so there is an end to it.
        const long MostKept = 256L << 20;
        const int MostTokens = 4;
        const double Patience = 1.5;

        /// Signs that Windows and clipboard programs know: not for the history, not for other computers.
        static readonly (string name, byte[] data)[] unnoticed =
        {
            ("ExcludeClipboardContentFromMonitorProcessing", new byte[4]), ("CanIncludeInClipboardHistory", new byte[4]), ("CanUploadToCloudClipboard", new byte[4]),
        };

        /// The person's content before each text of ours, and the clipboard's number before that text and after it.
        readonly Dictionary<long, (List<(uint format, byte[] data)> old, uint before, uint after, bool wasOurs, bool wasPrivate)> kept = new();
        double wrote = double.NegativeInfinity;
        readonly Action<uint> copied;
        IntPtr window;
        long lastToken;
        /// The number that the core knows, or that our own text made.
        uint? told;
        /// The last number that the core was told, and whether a text of ours is on the clipboard since then.
        uint? reported;
        bool isOurs;
        /// Whether its owner has marked it as private. Nil: not looked yet. What we put back carries our own marks too.
        bool? isPrivate;

        public static uint Count => Native.GetClipboardSequenceNumber();

        /// `copied`: somebody else has changed the clipboard, with its new number.
        public Clip(Action<uint>? copied = null) => this.copied = copied ?? (_ => { });

        /// From now on Windows sends a message for each change. The number of now is told once.
        public void Listen() { Native.AddClipboardFormatListener(Window()); Notice(); }

        /// Every message of our thread comes by here.
        public void Heard(uint message) { const uint changed = 0x31D; if (message == changed) Notice(); }

        void Notice()
        {
            var now = Count;
            if (now == told) return;
            told = reported = now;
            isOurs = false;
            isPrivate = null;
            copied(now);
        }

        // Windows takes data only from a program that has a window.
        IntPtr Window() => window != IntPtr.Zero ? window : window = Native.CreateWindowEx(0, "STATIC", "", 0, 0, 0, 0, 0, (IntPtr)(-3), IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);

        public Obj Write(string text)
        {
            Open();
            var before = Count;
            List<(uint, byte[])> old;
            bool wasPrivate;
            try
            {
                wasPrivate = isPrivate ?? IsMarked();
                // What could not be kept could not be put back either. Then the text is typed instead.
                old = Save() ?? throw new Refusal("The clipboard holds more than can be kept.");
                Native.EmptyClipboard();
                Put(UnicodeText, Encoding.Unicode.GetBytes(text + "\0"));
                foreach (var (name, data) in unnoticed) Put(Native.RegisterClipboardFormat(name), data);
            }
            finally { Close(); }
            kept[++lastToken] = (old, before, told!.Value, isOurs, wasPrivate);
            isOurs = true;
            kept.Remove(lastToken - MostTokens);
            wrote = Clock.Now;
            return new Obj { ["count"] = told!.Value, ["token"] = lastToken };
        }

        /// Puts the old content back, unless somebody else has copied something since.
        public void Restore(long token, uint ifCount)
        {
            if (!kept.TryGetValue(token, out var one)) return;
            var old = one.old;
            if (Count != ifCount) { kept.Remove(token); return; }
            Open();
            try
            {
                Native.EmptyClipboard();
                foreach (var (format, data) in old) Put(format, data);
                // It was in the history once already, if it belongs there.
                if (old.Count > 0) foreach (var (name, data) in unnoticed) Put(Native.RegisterClipboardFormat(name), data);
            }
            finally { Close(); }
            (isOurs, isPrivate) = (one.wasOurs, one.wasPrivate);
            kept.Remove(token);
        }

        /// The text that the person copied under this number, for the one check whether it could run as code in Blender. Empty when there is none, as with a picture.
        /// Nil when something else was copied since, when it is long, and when a password manager has marked it: that is left alone.
        public string? Read(uint count)
        {
            Open();
            try
            {
                if (reported != count || isOurs || (isPrivate ??= IsMarked()) == true) return null;
                var h = Native.GetClipboardData(UnicodeText);
                if (h == IntPtr.Zero) return Native.IsClipboardFormatAvailable(UnicodeText) ? null : "";
                if ((long)Native.GlobalSize(h) is <= 0 or > LongestRead) return null;
                var p = Native.GlobalLock(h);
                if (p == IntPtr.Zero) return null;
                try { return Marshal.PtrToStringUni(p); } finally { Native.GlobalUnlock(h); }
            }
            // Only looked at, so the number stays as it is.
            finally { Native.CloseClipboard(); }
        }
        /// In bytes, with the zero at the end.
        const long LongestRead = 2 * 12_000 + 2;

        /// Its owner does not want it to be read by others than the program where it is pasted.
        static bool IsMarked()
        {
            foreach (var name in new[] { "ExcludeClipboardContentFromMonitorProcessing", "Clipboard Viewer Ignore" })
                if (Native.IsClipboardFormatAvailable(Native.RegisterClipboardFormat(name))) return true;
            // Here the sign is a zero in it.
            var h = Native.GetClipboardData(Native.RegisterClipboardFormat("CanIncludeInClipboardHistory"));
            if (h == IntPtr.Zero || (long)Native.GlobalSize(h) < 4) return false;
            var p = Native.GlobalLock(h);
            if (p == IntPtr.Zero) return true;
            try { return Marshal.ReadInt32(p) == 0; } finally { Native.GlobalUnlock(h); }
        }

        /// Nobody will ask for it any more: puts back what the person had before our texts, if nothing else was copied since.
        public void PutBack()
        {
            var now = Count;
            var token = kept.FirstOrDefault(k => k.Value.after == now).Key;
            if (token == 0) return;
            // Our text may have been put over an earlier one of ours.
            while (kept.FirstOrDefault(k => k.Value.after == kept[token].before).Key is var earlier && earlier != 0) token = earlier;
            // A paste that is under way must still find our text, never the person's own.
            var wait = wrote + 0.5 - Clock.Now;
            if (wait > 0) Thread.Sleep((int)(wait * 1000));
            if (Count != now) return;
            Restore(token, now);
            // The number of the restored content is not the one that `Restore` was given.
            kept.Clear();
        }

        void Open()
        {
            for (var i = 0; i < 25; i++)
            {
                // What somebody copied just before must not get lost behind our own change.
                if (Native.OpenClipboard(Window())) { Notice(); return; }
                // Another program is reading it just now.
                Thread.Sleep(10);
            }
            throw new Refusal("Another program holds the clipboard.");
        }

        /// Closing counts too, so the number is asked for after it. It is our own, so the core hears nothing of it.
        void Close() { Native.CloseClipboard(); told = Count; }

        /// Nil when it is too large, or when the program that copied it needs too long to hand it over.
        static List<(uint, byte[])>? Save()
        {
            var end = Clock.Now + Patience;
            var all = new List<(uint, byte[])>();
            long size = 0;
            for (uint f = 0; (f = Native.EnumClipboardFormats(f)) != 0;)
            {
                // Pictures are there a second time as plain bytes. These forms are no bytes at all, but numbers that mean something only to Windows.
                if (f is 2 or 3 or 9 or 14 or 0x80 or 0x82 or 0x83 or 0x8E or (>= 0x200 and <= 0x3FF)) continue;
                var name = new StringBuilder(128);
                if (f >= 0xC000 && Native.GetClipboardFormatName(f, name, name.Capacity) > 0 && name.ToString() is "DataObject" or "Ole Private Data") continue;
                var h = Native.GetClipboardData(f);
                if (Clock.Now > end) return null;
                if (h == IntPtr.Zero) continue;
                var n = (long)Native.GlobalSize(h);
                if (n <= 0) continue;
                if ((size += n) > MostKept) return null;
                var p = Native.GlobalLock(h);
                if (p == IntPtr.Zero) continue;
                var data = new byte[n];
                Marshal.Copy(p, data, 0, data.Length);
                Native.GlobalUnlock(h);
                all.Add((f, data));
            }
            return all;
        }

        static void Put(uint format, byte[] data)
        {
            var h = Native.GlobalAlloc(Moveable, (UIntPtr)(ulong)data.Length);
            if (h == IntPtr.Zero) return;
            Marshal.Copy(data, 0, Native.GlobalLock(h), data.Length);
            Native.GlobalUnlock(h);
            // From here on it belongs to Windows, unless Windows did not take it.
            if (Native.SetClipboardData(format, h) == IntPtr.Zero) Native.GlobalFree(h);
        }
    }
}
