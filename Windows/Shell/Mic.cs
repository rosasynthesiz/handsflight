using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace HandsFlight
{
    /// The microphone that Windows uses for talking, shared with other programs.
    sealed unsafe class Mic : IDisposable
    {
        readonly Action<byte[], double> heard;
        readonly Action changed;
        readonly Action<string> failed;
        readonly object life = new();
        Thread? thread;
        /// The listening that is going on. A thread that is stuck in the sound driver keeps its own, so it cannot come back to life.
        volatile Run? now;
        readonly Action<Run, Action> listen;
        readonly int patience;

        sealed class Run
        {
            public volatile bool On = true;
            /// Set when nobody waits for it any more. Never disposed: a stuck thread may come very late.
            public readonly ManualResetEvent Left = new(false);
            public void End() { On = false; Left.Set(); }
        }

        /// `heard`: 20 ms of samples and the time of the last one.
        public Mic(Action<byte[], double> heard, Action changed, Action<string> failed)
        {
            this.heard = heard; this.changed = changed; this.failed = failed;
            listen = Instead == null ? Listen : Play;
            patience = 5000;
        }

        /// For tests: a sound driver of their own, and how long it is waited for.
        internal Mic(Action<Action> driver, int ms) : this((_, _) => { }, () => { }, _ => { }) { listen = (_, started) => driver(started); patience = ms; }

        /// For a test with a real speech service: what is heard comes out of this file, and no microphone is opened. 32-bit float, 16 kHz, one
        /// channel. The file is taken away once it is heard, and around it there is a quiet room.
        internal static string? Instead;

        void Play(Run run, Action started)
        {
            started();
            var room = new Random(1);
            var (sound, at) = (new byte[0], 0);
            for (var next = Clock.Now + 0.02; run.On; next += 0.02)
            {
                if (at >= sound.Length && System.IO.File.Exists(Instead))
                {
                    (sound, at) = (System.IO.File.ReadAllBytes(Instead), 0);
                    System.IO.File.Delete(Instead);
                }
                var piece = new byte[Sound.Piece * 4];
                fixed (byte* p = piece) for (var i = 0; i < Sound.Piece; i++) ((float*)p)[i] = (float)(room.NextDouble() - 0.5) / 2000;
                var n = Math.Min(piece.Length, sound.Length - at);
                if (n > 0) Buffer.BlockCopy(sound, at, piece, 0, n);
                at += Math.Max(n, 0);
                while (run.On && Clock.Now < next) Thread.Sleep(1);
                heard(piece, next);
            }
        }

        public const string NoAnswer = "The microphone does not answer. Try again, or plug it in once more.";

        /// Throws a `Refusal` when there is no microphone or Windows does not give it.
        public void Start()
        {
            lock (life)
            {
                Halt();
                var run = now = new Run();
                Refusal? problem = null;
                var ready = new ManualResetEvent(false);
                thread = new Thread(() =>
                {
                    var told = false;
                    try { listen(run, () => { told = true; ready.Set(); }); }
                    // Drivers fail in many ways, and any of them would end the whole program here.
                    catch (Exception e)
                    {
                        var why = e as Refusal ?? Explain(e.HResult);
                        if (!told) { problem = why; ready.Set(); return; }
                        if (!run.On) return;
                        if (e.HResult is Gone or Restarted or Asleep) changed(); else failed(why.Message);
                    }
                }) { IsBackground = true, Name = "hands.mic", Priority = ThreadPriority.Highest };
                thread.Start();
                if (WaitHandle.WaitAny(new WaitHandle[] { ready, run.Left }, patience) != 0) { run.End(); thread = null; throw new Refusal(NoAnswer); }
                if (problem != null) { run.End(); throw problem; }
            }
        }

        /// Quit comes here too, so it does not wait for a driver.
        public void Dispose()
        {
            now?.End();
            if (!Monitor.TryEnter(life, 200)) return;
            try { Halt(); } finally { Monitor.Exit(life); }
        }

        void Halt() { now?.End(); thread?.Join(500); thread = null; }

        const int Gone = unchecked((int)0x88890004), Restarted = unchecked((int)0x88890026), Asleep = unchecked((int)0x88890010), Refused = unchecked((int)0x80070005), Missing = unchecked((int)0x80070490), Taken = unchecked((int)0x8889000A);

        static Refusal Explain(int error) => new(error switch
        {
            Refused => "Windows does not allow the microphone. Open Settings, then Privacy & security, then Microphone.",
            Missing => "There is no microphone.",
            Taken => "Another program has the microphone for itself.",
            _ => $"The microphone does not start (0x{error:X8}).",
        });

        void Listen(Run run, Action started)
        {
            var devices = (IMMDeviceEnumerator)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("bcde0395-e52f-467c-8e3d-c4579291692e")));
            Check(devices.GetDefaultAudioEndpoint(1, 0, out var device));
            Check(device.GetId(out var id));
            var watch = new Watch(id, () => { if (run.On) changed(); });
            devices.RegisterEndpointNotificationCallback(watch);
            WAVEFORMATEX* wave = null;
            IAudioClient? client = null;
            using var signal = new AutoResetEvent(false);
            try
            {
                var type = typeof(IAudioClient).GUID;
                Check(device.Activate(ref type, 23, IntPtr.Zero, out var o));
                client = (IAudioClient)o;
                Check(client.GetMixFormat(out wave));
                var sound = new Sound((int)wave->nSamplesPerSec, wave->nChannels, FormOf(wave), heard);
                const uint byEvent = 0x40000;
                // Room for 200 ms, in case this computer is busy. The sound comes just as soon.
                Check(client.Initialize(0, byEvent, 2_000_000, 0, wave, IntPtr.Zero));
                Check(client.SetEventHandle(signal.SafeWaitHandle.DangerousGetHandle()));
                type = typeof(IAudioCaptureClient).GUID;
                Check(client.GetService(ref type, out o));
                var capture = (IAudioCaptureClient)o;
                Check(client.Start());
                started();
                var rate = (double)wave->nSamplesPerSec;
                while (run.On)
                {
                    signal.WaitOne(200);
                    while (run.On)
                    {
                        Check(capture.GetNextPacketSize(out var waiting));
                        if (waiting == 0) break;
                        Check(capture.GetBuffer(out var data, out var frames, out var flags, out _, out var at));
                        const uint silent = 2, noTime = 4;
                        // Windows gives the time of the first sample, in units of 100 ns of the same counter.
                        var end = (flags & noTime) != 0 ? Clock.Now : at / 1e7 + (frames - 1) / rate;
                        sound.Add((flags & silent) != 0 ? null : data, (int)frames, end);
                        Check(capture.ReleaseBuffer(frames));
                    }
                }
                client.Stop();
            }
            finally
            {
                devices.UnregisterEndpointNotificationCallback(watch);
                if (wave != null) Marshal.FreeCoTaskMem((IntPtr)wave);
                if (client != null) Marshal.ReleaseComObject(client);
            }
        }

        internal static Sound.Form FormOf(WAVEFORMATEX* w)
        {
            // The long form says what it is in its first two bytes, just as the short one does.
            var tag = w->wFormatTag == 0xFFFE && w->cbSize >= 22 ? *(ushort*)((byte*)w + 24) : w->wFormatTag;
            return (tag, w->wBitsPerSample) switch
            {
                (3, 32) => Sound.Form.Float32, (1, 16) => Sound.Form.Int16, (1, 24) => Sound.Form.Int24, (1, 32) => Sound.Form.Int32,
                _ => throw new Refusal("This microphone has a form of sound that HandsFlight does not know."),
            };
        }

        static void Check(int hr) { if (hr < 0) Marshal.ThrowExceptionForHR(hr); }

        /// Tells once when the microphone that we listen to is gone or another one takes its place.
        [ComVisible(true)]
        sealed class Watch : IMMNotificationClient
        {
            readonly string id;
            Action? changed;
            public Watch(string id, Action changed) { this.id = id; this.changed = changed; }
            // On another thread: Windows must not wait here, and the answer to this closes the device.
            void Tell() { if (Interlocked.Exchange(ref changed, null) is { } tell) ThreadPool.QueueUserWorkItem(_ => tell()); }
            public int OnDeviceStateChanged(string device, uint state) { if (device == id && state != 1) Tell(); return 0; }
            public int OnDeviceAdded(string device) => 0;
            public int OnDeviceRemoved(string device) { if (device == id) Tell(); return 0; }
            public int OnDefaultDeviceChanged(int flow, int role, string? device) { if (flow == 1 && role == 0 && device != id) Tell(); return 0; }
            public int OnPropertyValueChanged(string device, PropertyKey key) => 0;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 2)]
        internal struct WAVEFORMATEX { public ushort wFormatTag, nChannels; public uint nSamplesPerSec, nAvgBytesPerSec; public ushort nBlockAlign, wBitsPerSample, cbSize; }

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        internal struct PropertyKey { public Guid set; public uint id; }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDeviceEnumerator
        {
            void _EnumAudioEndpoints();
            [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
            void _GetDevice();
            [PreserveSig] int RegisterEndpointNotificationCallback(IMMNotificationClient client);
            [PreserveSig] int UnregisterEndpointNotificationCallback(IMMNotificationClient client);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IMMDevice
        {
            [PreserveSig] int Activate(ref Guid type, uint context, IntPtr parameters, [MarshalAs(UnmanagedType.IUnknown)] out object o);
            void _OpenPropertyStore();
            [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        }

        [ComImport, Guid("7991EEC9-7E89-4D85-8390-6C703CEC60C0"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IMMNotificationClient
        {
            [PreserveSig] int OnDeviceStateChanged([MarshalAs(UnmanagedType.LPWStr)] string device, uint state);
            [PreserveSig] int OnDeviceAdded([MarshalAs(UnmanagedType.LPWStr)] string device);
            [PreserveSig] int OnDeviceRemoved([MarshalAs(UnmanagedType.LPWStr)] string device);
            [PreserveSig] int OnDefaultDeviceChanged(int flow, int role, [MarshalAs(UnmanagedType.LPWStr)] string? device);
            [PreserveSig] int OnPropertyValueChanged([MarshalAs(UnmanagedType.LPWStr)] string device, PropertyKey key);
        }

        [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IAudioClient
        {
            [PreserveSig] int Initialize(int share, uint flags, long buffer, long period, WAVEFORMATEX* form, IntPtr session);
            void _GetBufferSize();
            void _GetStreamLatency();
            void _GetCurrentPadding();
            void _IsFormatSupported();
            [PreserveSig] int GetMixFormat(out WAVEFORMATEX* form);
            void _GetDevicePeriod();
            [PreserveSig] int Start();
            [PreserveSig] int Stop();
            void _Reset();
            [PreserveSig] int SetEventHandle(IntPtr handle);
            [PreserveSig] int GetService(ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object o);
        }

        [ComImport, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IAudioCaptureClient
        {
            [PreserveSig] int GetBuffer(out byte* data, out uint frames, out uint flags, out ulong position, out ulong time);
            [PreserveSig] int ReleaseBuffer(uint frames);
            [PreserveSig] int GetNextPacketSize(out uint frames);
        }
    }
}
