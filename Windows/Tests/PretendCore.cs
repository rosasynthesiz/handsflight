using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;

namespace HandsFlight.Tests
{
    /// Starts the real shell and speaks the wire with it. The shell wants to start its core as a child, so this program lets
    /// itself be started and passes everything on. The form of the messages is written here a second time on purpose.
    sealed class PretendCore : IDisposable
    {
        public const string PipeName = "HANDS_TEST_PIPE";

        public readonly Process Shell;
        readonly NamedPipeServerStream pipe;
        readonly List<(Obj m, byte[] load, double at)> heard = new();
        readonly object gate = new(), door = new();
        int lastId;

        /// Whether a window may be looked at. Without a rule only our own test window may.
        public Func<string, string, bool?> MayLook = (_, title) => title.StartsWith(TestWindow.Title) && !title.Contains("private");
        /// Answers every such question with an `error`.
        public volatile bool Refuses;
        public int Asked;
        public double ClosedAt = double.NaN;

        public static string OwnSettings => Path.Combine(Folder, "settings");
        /// Where the shell writes why it could not use its core.
        public static string Report => Path.Combine(Folder, "report.txt");
        public static string Folder => Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location)!;

        public PretendCore(int wire = 1)
        {
            var name = "HandsTest-" + Guid.NewGuid().ToString("N");
            pipe = new NamedPipeServerStream(name, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous, 1 << 20, 1 << 20);
            // Settings of its own, with Setup done and only typing: no window opens and no microphone.
            Directory.CreateDirectory(OwnSettings);
            File.Delete(Path.Combine(OwnSettings, "settings.json"));
            File.WriteAllText(Path.Combine(OwnSettings, "window.json"), "{\"done\":true,\"step\":\"TryIt\",\"ears\":{\"kind\":\"none\"}}");
            var how = new ProcessStartInfo(Path.Combine(Folder, "HandsFlight.exe"), $"--core \"{Assembly.GetExecutingAssembly().Location}\" --folder \"{OwnSettings}\" --report \"{Report}\"{(Glass ? " --glass" : "")}") { UseShellExecute = false };
            File.Delete(Report);
            how.EnvironmentVariables[PipeName] = name;
            Shell = Process.Start(how);
            if (!pipe.WaitForConnectionAsync().Wait(8000)) { Kill(); throw new IOException("the shell did not start its core" + (Shell.HasExited ? ", it ended with " + Shell.ExitCode : "")); }
            new Thread(Listen) { IsBackground = true }.Start();
            Tell("hello", new Obj { ["wire"] = wire, ["version"] = "0.0.0" });
        }

        /// The shell acts as on a computer with a touch screen.
        public static bool Glass;

        /// Runs in the child: what the shell writes goes to the test, and back.
        public static int Relay(string name)
        {
            using var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.Asynchronous);
            pipe.Connect(5000);
            using Stream input = Console.OpenStandardInput(), output = Console.OpenStandardOutput();
            static void Pass(Stream from, Stream to)
            {
                var buffer = new byte[1 << 20];
                try { for (int n; (n = from.Read(buffer, 0, buffer.Length)) > 0;) { to.Write(buffer, 0, n); to.Flush(); } } catch (IOException) { } catch (ObjectDisposedException) { }
            }
            // Whichever side closes first, the other one is closed too.
            Task.WaitAny(Task.Factory.StartNew(() => Pass(input, pipe), TaskCreationOptions.LongRunning), Task.Factory.StartNew(() => Pass(pipe, output), TaskCreationOptions.LongRunning));
            return 0;
        }

        // MARK: messages

        public void Send(Obj m, byte[]? load = null)
        {
            var json = Json.Bytes(m);
            load ??= new byte[0];
            var all = new byte[8 + json.Length + load.Length];
            BitConverter.GetBytes(json.Length).CopyTo(all, 0);
            BitConverter.GetBytes(load.Length).CopyTo(all, 4);
            json.CopyTo(all, 8);
            load.CopyTo(all, 8 + json.Length);
            SendRaw(all);
        }

        public void SendRaw(byte[] bytes) { lock (door) { pipe.Write(bytes, 0, bytes.Length); pipe.Flush(); } }

        static Obj Copy(Obj? body) { var o = new Obj(); if (body != null) foreach (var p in body) o[p.Key] = p.Value; return o; }

        public void Tell(string kind, Obj? body = null, byte[]? load = null) => Send(Copy(body).Set("k", kind), load);

        public int Post(string kind, Obj? body = null, byte[]? load = null)
        {
            var id = Interlocked.Increment(ref lastId);
            Send(Copy(body).Set("k", kind).Set("id", id), load);
            return id;
        }

        public (Obj m, byte[] load, double at) Answer(int id, double seconds = 5) => Wait(seconds, m => m.Number("re") == id) ?? throw new TimeoutException("no answer to " + id);

        public Obj Ask(string kind, Obj? body = null, byte[]? load = null) => Answer(Post(kind, body, load)).m;

        /// The answer, and how many milliseconds it took.
        public (Obj m, double ms) Timed(string kind, Obj? body = null)
        {
            var start = Clock.Now;
            var a = Answer(Post(kind, body));
            return (a.m, (a.at - start) * 1000);
        }

        /// The next message that fits. It is taken out, so that the next call gives another one.
        public (Obj m, byte[] load, double at)? Wait(double seconds, Func<Obj, bool> fits)
        {
            var end = Clock.Now + seconds;
            lock (gate)
                while (true)
                {
                    var i = heard.FindIndex(h => fits(h.m));
                    if (i >= 0) { var found = heard[i]; heard.RemoveAt(i); return found; }
                    var left = (int)Math.Ceiling((end - Clock.Now) * 1000);
                    if (left <= 0) return null;
                    Monitor.Wait(gate, left);
                }
        }

        public (Obj m, byte[] load, double at)? Next(string kind, double seconds = 10) => Wait(seconds, m => m.Text("k") == kind);
        public int Forget(string kind) { lock (gate) return heard.RemoveAll(h => h.m.Text("k") == kind); }
        public int Count(string kind) { lock (gate) return heard.Count(h => h.m.Text("k") == kind); }

        void Listen()
        {
            try
            {
                while (true)
                {
                    var head = Read(8);
                    var m = Json.Read(Read(BitConverter.ToInt32(head, 0)), BitConverter.ToInt32(head, 0));
                    var load = Read(BitConverter.ToInt32(head, 4));
                    if (m.Text("k") == "mayLook")
                    {
                        Interlocked.Increment(ref Asked);
                        if (Refuses) Send(new Obj { ["re"] = m["id"], ["error"] = "not now" });
                        else if (MayLook(m.Text("program"), m.Text("title")) is { } ok) Send(new Obj { ["re"] = m["id"] }.Put("ok", ok));
                        continue;
                    }
                    lock (gate) { heard.Add((m, load, Clock.Now)); Monitor.PulseAll(gate); }
                }
            }
            catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidOperationException) { ClosedAt = Clock.Now; }
        }

        byte[] Read(int n)
        {
            var b = new byte[n];
            for (var i = 0; i < n;) { var got = pipe.Read(b, i, n - i); if (got == 0) throw new IOException("closed"); i += got; }
            return b;
        }

        // MARK: the end

        /// Closes the pipe, as a core does that ends.
        public void Close() => pipe.Dispose();

        void Kill() { try { if (!Shell.HasExited) Shell.Kill(); } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { } }

        public void Dispose()
        {
            Close();
            if (!Shell.WaitForExit(4000)) { T.Is(false, "the shell ends when the core is gone"); Kill(); }
            Shell.Dispose();
        }
    }
}
