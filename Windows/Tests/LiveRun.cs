using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Automation;

namespace HandsFlight.Tests
{
    /// A real model for the full run, with the key of whoever starts it. Costs money, so nothing starts this by itself.
    /// Two lines come through a pipe: the provider as in settings.json, and the key. The key is in no file, no report and on no command line.
    /// It lies in the Credential Manager while the run lasts, as in real use, and is taken away at the end. A key that was there before stays.
    sealed class Live : IDisposable
    {
        public const double Most = 540;
        /// A real model does what it thinks best: "into the notes" opened somebody's Notepad. So nothing else can be looked at or opened.
        public const string Only = "handstests.exe|handsflight.exe|calculatorapp.exe|applicationframehost.exe:Calculator|open:Calculator|chrome.exe:" + Play.PageTitle;
        public readonly string Provider;
        /// The speech service at the same address, with the same key.
        public string Ears => $"{{\"kind\":\"service\",\"baseURL\":\"{address}\",\"model\":\"openai/whisper-large-v3-turbo\",\"language\":\"en\",\"keyName\":\"{name}\"}}";
        readonly string address;
        readonly string name;
        bool written;

        Live(string provider, string key)
        {
            Provider = provider;
            var bytes = System.Text.Encoding.UTF8.GetBytes(provider);
            var all = Json.Read(bytes, bytes.Length);
            (name, address) = (all.Text("keyName"), all.Text("baseURL"));
            if (name == "" || Vault.Read(name) != null) return;
            Vault.Write(name, key);
            written = true;
        }

        public static Live From(string pipe)
        {
            using var p = new NamedPipeClientStream(".", pipe, PipeDirection.In);
            p.Connect(15_000);
            using var r = new StreamReader(p);
            return new Live(r.ReadLine() ?? "", r.ReadLine() ?? "");
        }

        public void Dispose()
        {
            if (!written) return;
            Vault.Write(name, "");
            written = false;
            T.Is(Vault.Read(name) == null, "the key is gone again");
        }
    }

    /// The steps with a real model. It finds its own way, so only what comes of it is looked at.
    sealed partial class Play
    {
        const string Morning = "Good morning to everyone";
        readonly Live? live;
        volatile string stranger = "";
        volatile bool unguarded;

        /// The second lock: a window of anybody else in front ends both programs at once, before they can look at it.
        void Guard()
        {
            var mine = new HashSet<int>(ours);
            var program = app!;
            new Thread(() =>
            {
                double since = 0;
                for (; !unguarded; Thread.Sleep(8))
                {
                    var w = Native.GetForegroundWindow();
                    if (w == IntPtr.Zero || mine.Contains(Desk.PidOf(w)) || IsCalculator(Desk.ClassOf(w), Desk.TitleOf(w)) || Desk.ClassOf(w) is "Shell_TrayWnd" or "Progman" or "WorkerW" or "ForegroundStaging") { since = 0; continue; }
                    if (since == 0) { since = Clock.Now; continue; }
                    if (Clock.Now - since < 0.04) continue;
                    stranger = Desk.ProgramOf(w);
                    try { program.Kill(); } catch (InvalidOperationException) { }
                    return;
                }
            }) { IsBackground = true }.Start();
        }

        static bool IsCalculator(string type, string title) => type == "ApplicationFrameWindow" && title == "Calculator";

        public void AllLive()
        {
            FileTests.Fill();
            Backdrop();
            OpenBrowser();
            Step("start", "the pill rests", () => { var ms = Start(Settings_, done: true, seen: false); Guard(); return $"pill after {ms:0} ms"; });
            Task("write into a field", $"Put the words {Morning} into the notes", e => e.StartsWith("notes "), () =>
                T.Same(window.Say("notes").Trim().TrimEnd('.'), Morning, "the notes"));
            Task("press a button", Use, e => e == "click Press me", () =>
                T.Same(log.Count(e => e.what == "click Press me"), 1, "presses"));
            Task("two choices in one request", "Choose Plum in the fruit list and Green as the colour", e => e.StartsWith("fruit "), () =>
            {
                T.Same(log.LastOrDefault(e => e.what.StartsWith("fruit ")).what, "fruit Plum", "the fruit");
                T.Same(window.Say("colour"), "1", "the colour, 1 is green");
            });
            FromMemory("two choices, from memory", "Choose Plum in the fruit list and Green as the colour", () =>
            {
                T.Same(log.LastOrDefault(e => e.what.StartsWith("fruit ")).what, "fruit Plum", "the fruit");
                T.Same(window.Say("colour"), "1", "the colour, 1 is green");
            });
            Task("a name and a tick", "Write Anna as the name and tick Remember", e => e.StartsWith("name "), () =>
            {
                T.Same(window.Say("name"), "Anna", "the name");
                T.Same(log.LastOrDefault(e => e.what.StartsWith("check ")).what, "check True", "the tick");
            });
            FromMemory("a name and a tick, from memory", "Write Anna as the name and tick Remember", () =>
            {
                T.Same(window.Say("name"), "Anna", "the name");
                T.Same(log.LastOrDefault(e => e.what.StartsWith("check ")).what, "check True", "the tick");
            });
            Step("a question before something is sent", "it asks, and after No nothing was sent", () =>
            {
                Hear();
                log.Clear();
                var at = AskToSend();
                var asked = Clock.Now;
                T.Is(Find("Yes") != null, "it asks");
                if (Find("No") is { } no) Click(no.at);
                Finish();
                Hear();
                T.Is(!log.Any(e => e.what.StartsWith("dialog OK")), "nothing was sent");
                window.Say("cancel");
                return $"asked {(asked - at) * 1000:0} ms after the request; {Told}";
            });
            Step("a question about the window", "an answer in words, nothing is pressed", () =>
            {
                Ready();
                Request(What, out _);
                T.Is(Shows(20, () => Find("Close") != null), "the answer is there");
                Finish();
                Hear();
                T.Is(!log.Any(e => e.what.StartsWith("click ") || e.what.StartsWith("notes ") || e.what.StartsWith("name ")), "nothing was pressed or written");
                return $"{Spoken().Length} letters; {Told}";
            });
            Step("Esc twice while the model is writing", "it stops, and not a letter comes", () =>
            {
                window.Say("clear");
                Ready();
                Request("Write a story of ten sentences about a boat into the notes, all in one paragraph", out _);
                T.Is(Until(5, () => Core("brain.sent")), "the model was asked");
                Thread.Sleep(700);
                Key(window.IsFront, Escape);
                Thread.Sleep(120);
                Key(window.IsFront, Escape);
                var pressed = Clock.Now;
                T.Is(Shows(2, () => Find(Stop) == null), "the task has ended");
                T.Is(Until(1, () => Core("task stopped")), "it was stopped, and had not ended before");
                Thread.Sleep(3000);
                T.Same(window.Say("notes").Length, 0, "letters in the notes");
                return $"{Late(pressed)}; {Told}";
            });
            Step("Calculator", "it opens, and 48 times 27 is 1296", () =>
            {
                bool IsIt(Win w) => IsCalculator(w.Class, w.Title);
                if (Desk.Shown(true).Any(IsIt)) return "skipped: the person has it open";
                Raise(window.Window);
                var at = Request("Open Calculator", out _);
                Win? mine = null;
                T.Is(Shows(10, () => (mine = Desk.Shown().Find(IsIt)) != null), "it opens");
                if (mine == null) return "not opened";
                var took = Clock.Now - at;
                folder = mine.Handle;
                Lift(folder);
                Finish();
                var first = Told;
                Raise(folder);
                Thread.Sleep(500);
                logAt = CoreLog.Length;
                Request("Multiply 48 by 27", out _);
                var shown = "";
                T.Is(Until(25, () => (shown = Display(folder)).Contains("1296")), "it shows: " + shown);
                Finish();
                var sum = Told;
                // The kind of calculator that the person had comes back.
                if (Header(folder).Contains("Standard"))
                    foreach (var (words, kind) in new[] { ("Switch to the scientific calculator", "Scientific"), ("Now back to the standard calculator", "Standard") })
                    {
                        Raise(folder);
                        logAt = CoreLog.Length;
                        Request(words, out _);
                        T.Is(Until(25, () => Header(folder).Contains(kind)), $"it is the {kind} one: {Header(folder)}");
                        Finish();
                        sum += "; " + Told;
                    }
                CloseFolder();
                return $"open after {took * 1000:0} ms; {first}; {sum}";
            });
            if (page != IntPtr.Zero)
            {
                OnThePage("a form on a web page", "Fill in the form with the name Anna Berg and the city Oslo, and tick the newsletter", () => T.Same(PageState(), "Anna Berg|Oslo|true|", "the form"));
                OnThePage("a text field that is no field", "Write thank you for the books as the message", () => T.Is(PageState().ToLowerInvariant().Contains("|thank you for the books"), "the message: " + PageState()));
                OnThePage("find something on the next page", "Open the opening hours and tell me when the library opens on Saturday", () =>
                {
                    T.Same(PageState(), "hours", "the page");
                    T.Is(Spoken().Contains("9:30") || Spoken().Contains("half past nine"), "the answer: " + Spoken());
                });
            }
            if (File.Exists(Voice("notes")))
            {
                Step("a spoken request", "good morning stands in the notes", () =>
                {
                    window.Say("clear");
                    Ready();
                    Key(window.IsFront, Ctrl, Alt, 0x20);
                    var end = Speak("notes");
                    var seen = First(end - 3, e => e.StartsWith("notes "), 20);
                    Finish();
                    T.Is(window.Say("notes").ToLowerInvariant().Contains("good morning"), "the notes: " + window.Say("notes"));
                    return $"first letter {(seen - end) * 1000:0} ms after the last word; {Told}";
                });
                Step("a spoken stop while the model writes", "it stops, and not a letter comes", () =>
                {
                    window.Say("clear");
                    Ready();
                    Speak("story");
                    T.Is(Until(8, () => Core("brain.sent")), "the model was asked");
                    var end = Speak("stop");
                    T.Is(Until(6, () => Core("task stopped")), "it was stopped");
                    var took = Clock.Now - end;
                    Thread.Sleep(2500);
                    T.Same(window.Say("notes").Length, 0, "letters in the notes");
                    return $"stopped {took * 1000:0} ms after the word; {Told}";
                });
                Step("a spoken no, and a spoken yes", "nothing is sent, and then it is", () =>
                {
                    var told = "";
                    foreach (var (answer, sent) in new[] { ("no", false), ("yes", true) })
                    {
                        Hear();
                        log.Clear();
                        logAt = CoreLog.Length;
                        Raise(window.Window);
                        window.Say("dialog");
                        T.Is(Until(2, () => window.Say("question") != "" && window.IsFront()), "the test window asks");
                        Speak("send");
                        T.Is(Shows(15, () => Find("Yes") != null), "it asks");
                        Speak(answer);
                        Finish();
                        Hear();
                        T.Same(log.Any(e => e.what.StartsWith("dialog OK")), sent, $"sent after {answer}");
                        window.Say("cancel");
                        told += Told + "; ";
                    }
                    return told;
                });
                Step("the microphone again", "it closes with the same shortcut", () =>
                {
                    Raise(window.Window);
                    Key(window.IsFront, Ctrl, Alt, 0x20);
                    Thread.Sleep(600);
                    File.WriteAllBytes(Heard, new byte[4]);
                    Thread.Sleep(400);
                    var closed = File.Exists(Heard);
                    File.Delete(Heard);
                    T.Is(closed, "nothing is heard any more");
                    return "closed";
                });
            }
            Step("Quit from the tray menu", "both programs end by themselves", () => { unguarded = true; return Leave(); });
        }

        /// One request, the first thing that it does, and what is there in the end.
        void Task(string name, string words, Func<string, bool> first, Action check) => Step(name, words, () =>
        {
            Ready();
            var at = Request(words, out _);
            var seen = First(at, first, 20);
            Finish();
            Thread.Sleep(200);
            Hear();
            check();
            return $"first effect {(seen is { } f ? $"{(f - at) * 1000:0} ms" : "never")}; {Told}";
        });

        /// The task that has just ended is remembered with a click on the bookmark, everything is put back, and the same words do it again without the model.
        void FromMemory(string name, string words, Action check) => Step(name, words, () =>
        {
            var shown = Shows(6, () => Find("Remember this task") != null);
            T.Is(shown, "the bookmark is there");
            // The pill grows for a moment, and the button moves with it.
            Rect? last = null;
            Until(2, () => { var now = Find("Remember this task")?.at; var same = now != null && now.Equals(last); last = now; if (!same) Thread.Sleep(80); return same; });
            if (!shown || last is not { } bookmark) return Jobs(CoreLog);
            Click(bookmark);
            T.Is(Shows(4, () => CoreLog.Contains(" job kept")), "it is remembered");
            window.Say("reset");
            Ready();
            var at = Request(words, out _);
            Finish();
            var took = Clock.Now - at;
            Thread.Sleep(200);
            Hear();
            check();
            T.Is(!Since.Contains(" brain.sent") && Since.Contains(" job done"), "no model was asked");
            return $"{took * 1000:0} ms; {Jobs(Since)}; {Told}";
        });
        static string Jobs(string log) => string.Join("; ", log.Split('\n').Where(l => l.Contains(" job ")).Select(l => l.Substring(l.IndexOf(" job ") + 1).Trim()));

        // MARK: a web page of our own, in a browser with a profile of its own

        public const string PageTitle = "HandsFlight practice - Google Chrome";
        static string Web => Path.Combine(PretendCore.Folder, "web");
        System.Diagnostics.Process? browser;
        IntPtr page;

        const string Top = "<!doctype html><html lang=en><meta charset=utf-8><title>HandsFlight practice</title><style>body{font:16px sans-serif;margin:24px;width:560px}label,p{display:block;margin:12px 0}" +
            "[contenteditable]{border:1px solid #888;min-height:60px;padding:6px}</style>";
        const string Form = Top + "<h1>Join the library</h1><label>Full name <input id=name></label><label>City <select id=city><option>Choose<option>Bergen<option>Oslo<option>Narvik</select></label>" +
            "<label><input type=checkbox id=news> Send me the newsletter</label><p>Message</p><div id=message contenteditable role=textbox aria-label=Message></div><p><a href=hours.html>Opening hours</a></p>" +
            "<p id=state role=note aria-label=start>Thank you for coming.</p><script>const $=i=>document.getElementById(i);const f=()=>$('state').setAttribute('aria-label',[$('name').value,$('city').value,$('news').checked,$('message').innerText.trim()].join('|'));" +
            "addEventListener('input',f);addEventListener('change',f)</script>";
        static string Hours => Top + "<h1>Opening hours</h1><p id=state role=note aria-label=hours>All year.</p>" + string.Concat("Monday Tuesday Wednesday Thursday Friday".Split(' ').Select(d => $"<p style='margin-bottom:260px'>On {d} the library opens at 8:00.</p>")) +
            "<p>On Saturday the library opens at 9:30.</p><p>On Sunday it is closed.</p>";

        void OpenBrowser()
        {
            var chrome = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Google", "Chrome", "Application", "chrome.exe");
            if (!File.Exists(chrome)) { T.Note("no Chrome: the steps with a web page are left out"); return; }
            if (Directory.Exists(Web)) Directory.Delete(Web, true);
            Directory.CreateDirectory(Web);
            File.WriteAllText(Path.Combine(Web, "form.html"), Form);
            File.WriteAllText(Path.Combine(Web, "hours.html"), Hours);
            // Nothing of the person's browser: another profile, and no graphics card.
            browser = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(chrome, $"--user-data-dir=\"{Path.Combine(Web, "profile")}\" --no-first-run --no-default-browser-check --disable-gpu --disable-sync " +
                $"--disable-background-networking --disable-component-update --window-position=860,100 --window-size=900,760 \"{new Uri(Path.Combine(Web, "form.html"))}\"") { UseShellExecute = false });
            Win32.AssignProcessToJobObject(job, browser.Handle);
            ours.Add(browser.Id);
            T.Is(Until(20, () => (page = Of(browser.Id, false).Find(w => Desk.TitleOf(w) == PageTitle)) != IntPtr.Zero), "our own browser window is there");
            if (page == IntPtr.Zero) return;
            Lift(page);
            Thread.Sleep(1500);
        }

        void CloseBrowser()
        {
            if (browser is not { } b) return;
            browser = null;
            if (page != IntPtr.Zero) Win32.PostMessage(page, 0x10, IntPtr.Zero, IntPtr.Zero);
            if (!b.WaitForExit(5000)) b.Kill();
            // Its helpers let go of the files a little later.
            for (var i = 0; i < 20 && Directory.Exists(Web); i++)
                try { Directory.Delete(Web, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Thread.Sleep(250); }
        }

        string PageState()
        {
            try { return AutomationElement.FromHandle(page).FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "state"))?.Current.Name ?? "nothing"; }
            catch (Exception e) when (e is ElementNotAvailableException or System.Runtime.InteropServices.COMException) { return "gone"; }
        }

        void OnThePage(string name, string words, Action check) => Step(name, words, () =>
        {
            Raise(page);
            Request(words, out _);
            Finish();
            Thread.Sleep(300);
            check();
            return Told;
        });

        // MARK: a voice, made by a computer and recorded

        static string Voice(string name) => Path.Combine(PretendCore.Folder, "voice", name + ".f32");
        static string Heard => Path.Combine(Settings_, "hear.f32");

        /// Returns when the last word ends.
        double Speak(string name)
        {
            File.Copy(Voice(name), Heard + ".new", true);
            File.Move(Heard + ".new", Heard);
            T.Is(Until(4, () => !File.Exists(Heard)), "the voice is heard: " + name);
            return Clock.Now + new FileInfo(Voice(name)).Length / 4.0 / Sound.Rate;
        }

        void Ready()
        {
            Raise(window.Window);
            Hear();
            log.Clear();
        }

        static readonly Regex Over = new(" task (done|told|failed|stopped)");
        string Since => CoreLog.Substring(Math.Min(logAt, CoreLog.Length));

        /// A task that does not end by itself is stopped, so that the next one can begin. The pill also looks calm between two steps, so the core's log says when it is over.
        void Finish()
        {
            var ended = Shows(40, () => Over.IsMatch(Since) && Find(Stop) == null && Find("Yes") == null);
            T.Is(ended, "the task has ended");
            if (!ended && Find(Stop) is { } stop) { Click(stop.at); Until(2, () => Over.IsMatch(Since)); }
        }

        /// How the core sums up the task: steps, time and price, never a word.
        string Told => string.Join("; ", Since.Split('\n').Where(l => Over.IsMatch(l)).Select(l => l.Substring(l.IndexOf(" task ") + 1).Trim()));

        static string Header(IntPtr calculator)
        {
            try { return AutomationElement.FromHandle(calculator).FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "Header"))?.Current.Name ?? ""; }
            catch (Exception e) when (e is ElementNotAvailableException or System.Runtime.InteropServices.COMException) { return ""; }
        }

        static string Display(IntPtr calculator)
        {
            try
            {
                var e = AutomationElement.FromHandle(calculator).FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "CalculatorResults"));
                return new string((e?.Current.Name ?? "").Where(c => char.IsLetterOrDigit(c) || c == ' ').ToArray());
            }
            catch (Exception e) when (e is ElementNotAvailableException or System.Runtime.InteropServices.COMException) { return ""; }
        }
    }
}
