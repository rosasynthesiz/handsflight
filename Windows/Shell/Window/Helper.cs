using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows;
using Microsoft.Win32;

namespace HandsFlight
{
    /// What Setup asks of this computer and of the core.
    sealed class SetupHelper : ISetupHelper
    {
        readonly Action<string, Obj, Action<Obj?>> ask;
        /// Brings an answer back to the thread of the window.
        readonly Action<Action> back;
        public Func<HotKey, bool> IsTaken = _ => false;

        public SetupHelper(Action<string, Obj, Action<Obj?>> ask, Action<Action> back) { this.ask = ask; this.back = back; }

        public void Models(Obj provider, Action<List<ModelInfo>?, List<LiveModel>, string?> answer) => ask("models", new Obj { ["provider"] = provider }, a => back(() =>
        {
            if (a == null || a.ContainsKey("error")) answer(null, new(), a?.Text("error"));
            else answer(a.List("models").OfType<Obj>().Select(o => new ModelInfo(o)).Where(m => m.Id != "").ToList(),
                a.List("live").OfType<Obj>().Select(o => new LiveModel { Id = o.Text("id"), Name = o.Text("name") }).Where(m => m.Id != "").ToList(), null);
        }));

        public void CheckLive(Obj provider, Action<string?> answer) => ask("checkLive", new Obj { ["provider"] = provider }, a => back(() =>
            answer(a != null && a.Flag("ok") ? null : a?.Text("error") is { Length: > 0 } why ? why : "It could not be tried right now.")));

        public void Check(Obj provider, Action<string?> answer) => ask("check", new Obj { ["provider"] = provider }, a => back(() =>
            answer(a != null && a.Flag("ok") ? null : a?.Text("error") is { Length: > 0 } why ? why : "It did not answer. Try again.")));

        public void CheckKey(Obj provider, Action<KeyAnswer, double?, string> answer) => ask("checkKey", new Obj { ["provider"] = provider }, a => back(() =>
            answer(a == null ? KeyAnswer.Unknown : a.Flag("ok") ? KeyAnswer.Good : a.Flag("refused") ? KeyAnswer.Refused : a.Flag("untold") ? KeyAnswer.Untold : KeyAnswer.Unknown,
                a?.Number("left"), a?.Text("error") ?? "")));

        public void CheckEars(Obj ears, Action<string?> answer) => ask("checkEars", new Obj { ["ears"] = ears }, a => back(() =>
            answer(a != null && a.Flag("ok") ? null : a?.Text("error") is { Length: > 0 } why ? why : "It did not answer. Check the address and try again.")));

        public void Jobs(Action<List<Job>?, string?> answer) => JobWire.List(ask, (jobs, error) => back(() => answer(jobs, error)));
        public void RemoveJob(string id, Action<string?> answer) => JobWire.Remove(ask, id, error => back(() => answer(error)));
        public void RemoveJobs(Action<string?> answer) => JobWire.RemoveAll(ask, error => back(() => answer(error)));

        /// Installed for this person, as both do by themselves, or for everybody on this computer.
        static string Exe(LocalProgram p)
        {
            var name = p == LocalProgram.Ollama ? @"Ollama\ollama app.exe" : @"LM Studio\LM Studio.exe";
            var places = new[]
            {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", name),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), name),
            };
            return places.FirstOrDefault(File.Exists) ?? places[0];
        }

        public bool ProgramIsHere(LocalProgram p) => File.Exists(Exe(p));

        public bool ProgramRuns(LocalProgram p)
        {
            var address = new Uri(p.Address);
            try
            {
                using var c = new TcpClient();
                return c.ConnectAsync(address.Host, address.Port).Wait(300) && c.Connected;
            }
            catch (AggregateException) { return false; }
        }

        public void WhenRunning(LocalProgram p, Action then) => ThreadPool.QueueUserWorkItem(_ => { if (ProgramRuns(p)) back(then); });

        [DllImport("kernel32")] static extern bool GetPhysicallyInstalledSystemMemory(out long kilobytes);
        public int MemoryGB { get; } = GetPhysicallyInstalledSystemMemory(out var kb) ? (int)(kb >> 20) : 0;

        public void OpenProgram(LocalProgram p) => Start(Exe(p));
        public void OpenPage(string url) => Start(url);
        public void OpenMicrophoneSettings() => Start("ms-settings:privacy-microphone");

        static void Start(string what)
        {
            try { Process.Start(new ProcessStartInfo(what) { UseShellExecute = true })?.Dispose(); }
            catch (Win32Exception) { }
        }

        /// What Windows has noted down. It is only read, and no microphone is opened.
        public bool MicrophoneAllowed()
        {
            const string at = @"\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
            foreach (var key in new[] { @"HKEY_LOCAL_MACHINE" + at, @"HKEY_CURRENT_USER" + at, @"HKEY_CURRENT_USER" + at + @"\NonPackaged" })
                if (Registry.GetValue(key, "Value", null) is string v && v == "Deny") return false;
            return true;
        }

        public string? Clipboard()
        {
            try { return System.Windows.Clipboard.ContainsText() ? System.Windows.Clipboard.GetText() : null; }
            // Another program may hold the clipboard just now.
            catch (ExternalException) { return null; }
        }

        public bool Taken(HotKey k) => IsTaken(k);
        public bool TypesLetter(HotKey k) => Keys.TypesLetter(k);

        public Action Fetch(string address, string model, Action<long, long> progress, Action<string?> ended)
        {
            var stopped = false;
            HttpWebRequest? request = null;
            var work = new Thread(() =>
            {
                var error = Ollama.Pull(address, model, (d, t) => back(() => { if (!stopped) progress(d, t); }), r => { request = r; if (stopped) r.Abort(); });
                back(() => { if (!stopped) ended(error); });
            }) { IsBackground = true, Name = "hands.fetch" };
            work.Start();
            return () => { stopped = true; request?.Abort(); };
        }
    }

    /// Asks the Ollama on this computer to get a model, through its own local address. Nothing else is ever called.
    static class Ollama
    {
        const string Again = "The download stopped. Check the internet connection, then press Download. It goes on where it was.";

        /// Null when the model is there; else a sentence for the person. `progress`: done and total bytes.
        public static string? Pull(string address, string model, Action<long, long> progress, Action<HttpWebRequest> made)
        {
            if (Addresses.Read(address) is not { } u || !Addresses.IsThisComputer(u.Host)) return Again;
            var request = (HttpWebRequest)WebRequest.Create(new Uri(u, "/api/pull"));
            made(request);
            // Never through a proxy, and never led away by a redirect.
            request.Proxy = null;
            request.AllowAutoRedirect = false;
            request.Method = "POST";
            request.ContentType = "application/json";
            // Checking a large file at the end takes a while without a word.
            request.ReadWriteTimeout = request.Timeout = 600_000;
            var layers = new Dictionary<string, (long done, long total)>();
            try
            {
                var body = Json.Bytes(new Obj { ["model"] = model });
                using (var s = request.GetRequestStream()) s.Write(body, 0, body.Length);
                using var response = request.GetResponse();
                using var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8);
                var said = 0.0;
                while (reader.ReadLine() is { } line)
                {
                    Obj o;
                    var bytes = Encoding.UTF8.GetBytes(line);
                    try { o = Json.Read(bytes, bytes.Length); } catch (FormatException) { continue; }
                    if (o.Text("error") is { Length: > 0 } e) return Plain(e);
                    if (o.Text("status") == "success") return null;
                    if (o.Text("digest") is not { Length: > 0 } digest || o.Number("total") is not { } total) continue;
                    layers[digest] = ((long)(o.Number("completed") ?? 0), (long)total);
                    if (Clock.Now - said < 0.2) continue;
                    said = Clock.Now;
                    progress(layers.Values.Sum(l => l.done), layers.Values.Sum(l => l.total));
                }
                return Again;
            }
            catch (Exception e) when (e is WebException or IOException or ObjectDisposedException) { return Again; }
        }

        static string Plain(string said)
        {
            var s = said.ToLowerInvariant();
            if (s.Contains("newer version")) return "Ollama is too old for this model. Update Ollama, then press Download.";
            if (s.Contains("no space")) return $"There is not enough room on this computer. Make room for {BrainChoice.FirstSize}, then press Download.";
            return Again;
        }
    }
}
