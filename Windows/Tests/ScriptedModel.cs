using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace HandsFlight.Tests
{
    /// What the core has asked: the task, what was done so far, and the list of controls. Pictures are thrown away unseen.
    sealed class Asked
    {
        public string Goal = "", Title = "";
        /// Which request for this goal it is, from 1.
        public int Round;
        public double At;
        readonly List<(int n, string role, string label)> controls = new();

        public static Asked Of(List<string> parts)
        {
            var a = new Asked { At = Clock.Now };
            var first = parts.FirstOrDefault() ?? "";
            a.Goal = first.Split('\n')[0].Replace("Task: ", "");
            foreach (var line in (parts.LastOrDefault() ?? "").Split('\n'))
            {
                if (Regex.Match(line, "^App: .* \\| Window: (.*)$") is { Success: true } w) a.Title = w.Groups[1].Value;
                if (Regex.Match(line, "^(\\d+) (\\w+)(?: \"(.*?)\")?") is { Success: true } c) a.controls.Add((int.Parse(c.Groups[1].Value), c.Groups[2].Value, c.Groups[3].Value));
            }
            return a;
        }

        /// The number of a control, or null when it is not in the list.
        public int? Number(string label, string role = "") =>
            controls.Where(c => (c.label == label || c.label.StartsWith(label + " ")) && (role == "" || c.role == role)).Select(c => (int?)c.n).FirstOrDefault();
        public int Count => controls.Count;
    }

    /// A model service on this computer without a model: it knows a few tasks and says for each what is to be done. Nothing leaves the
    /// computer, and only this computer can reach it.
    sealed class ScriptedModel : IDisposable
    {
        readonly TcpListener listener = new(IPAddress.Loopback, 0);
        readonly Func<Asked, IEnumerable<string>> script;
        readonly Dictionary<string, int> rounds = new();
        readonly List<(Asked asked, int lines, bool whole)> all = new();

        public string Url => $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/v1";
        public List<(Asked asked, int lines, bool whole)> Requests { get { lock (all) return all.ToList(); } }

        /// `script`: the lines for one request. A line "pause 300" waits, so that there is something to interrupt.
        public ScriptedModel(Func<Asked, IEnumerable<string>> script)
        {
            this.script = script;
            listener.Start();
            new Thread(() =>
            {
                try { while (true) { var c = listener.AcceptTcpClient(); new Thread(() => Serve(c)) { IsBackground = true }.Start(); } }
                catch (Exception e) when (e is SocketException or ObjectDisposedException or InvalidOperationException) { }
            }) { IsBackground = true }.Start();
        }

        public void Dispose() => listener.Stop();

        void Serve(TcpClient client)
        {
            using (client)
                try
                {
                    client.NoDelay = true;
                    using var s = client.GetStream();
                    var (path, body) = Read(s);
                    if (!path.EndsWith("chat/completions")) { Whole(s, "{\"data\":[{\"id\":\"practice\"}]}"); return; }
                    var o = Json.Read(body, body.Length);
                    var messages = o.List("messages").OfType<Obj>().ToList();
                    var system = messages.FirstOrDefault()?.Text("content") ?? "";
                    var content = messages.LastOrDefault();
                    var parts = content == null ? new() : content.Text("content") is { Length: > 0 } t ? new List<string> { t } : content.List("content").OfType<Obj>().Select(p => p.Text("text")).Where(p => p != "").ToList();
                    if (system.StartsWith("An assistant on")) Message(s, "yes");
                    else if (system.StartsWith("Judge")) Message(s, "{\"verdict\":\"success\",\"reason\":\"\"}");
                    else Stream(s, Asked.Of(parts));
                }
                // The core hangs up when it does not want the answer any more.
                catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException or FormatException) { }
        }

        void Stream(Stream s, Asked a)
        {
            lock (rounds) { rounds.TryGetValue(a.Goal, out var r); rounds[a.Goal] = a.Round = r + 1; }
            var at = 0;
            lock (all) { at = all.Count; all.Add((a, 0, false)); }
            var said = 0;
            Send(s, "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n");
            foreach (var line in script(a))
            {
                if (line.StartsWith("pause ")) { Thread.Sleep(int.Parse(line.Substring(6))); continue; }
                Send(s, "data: " + Text(new Obj { ["choices"] = new List<object?> { new Obj { ["delta"] = new Obj { ["content"] = line + "\n" } } } }) + "\n\n");
                said++;
                lock (all) all[at] = (a, said, false);
            }
            Send(s, "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: {\"choices\":[],\"usage\":{\"prompt_tokens\":100,\"completion_tokens\":10}}\n\ndata: [DONE]\n\n");
            lock (all) all[at] = (a, said, true);
        }

        static void Message(Stream s, string text) =>
            Whole(s, Text(new Obj { ["choices"] = new List<object?> { new Obj { ["message"] = new Obj { ["content"] = text }, ["finish_reason"] = "stop" } } }));

        static string Text(Obj o) => Encoding.UTF8.GetString(Json.Bytes(o));
        static void Whole(Stream s, string json) => Send(s, $"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {Encoding.UTF8.GetByteCount(json)}\r\nConnection: close\r\n\r\n{json}");
        static void Send(Stream s, string text) { var b = Encoding.UTF8.GetBytes(text); s.Write(b, 0, b.Length); s.Flush(); }

        static (string path, byte[] body) Read(Stream s)
        {
            var head = new List<byte>();
            while (!(head.Count >= 4 && head[head.Count - 1] == 10 && head[head.Count - 2] == 13 && head[head.Count - 3] == 10))
            {
                var b = s.ReadByte();
                if (b < 0 || head.Count > 64 << 10) throw new IOException("no request");
                head.Add((byte)b);
            }
            var lines = Encoding.ASCII.GetString(head.ToArray()).Split(new[] { "\r\n" }, StringSplitOptions.None);
            var length = lines.Where(l => l.StartsWith("content-length:", StringComparison.OrdinalIgnoreCase)).Select(l => int.Parse(l.Substring(15))).FirstOrDefault();
            var body = new byte[length];
            for (int at = 0, n; at < length; at += n) if ((n = s.Read(body, at, length - at)) <= 0) throw new IOException("half a request");
            return (lines[0].Split(' ')[1], body);
        }
    }
}
