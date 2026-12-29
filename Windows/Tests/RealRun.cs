using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Automation;

namespace HandsFlight.Tests
{
    /// Both real programs together on a real screen: the shell, the core, and a scripted model in place of a real one. It types and clicks
    /// as a person does, only in windows of our own, over a backdrop that hides everything else. Typing only, no microphone.
    static class RealRun
    {
        /// So long it waits for five minutes without anybody, and so long the backdrop may stay.
        const double Patience = 45 * 60, Most = 280;

        /// `only`: a word of the steps that are wanted, or null for all of them.
        /// `live`: a real model in place of the scripted one, and other steps.
        public static void Run(string pictures, string? only, Live? live = null)
        {
            for (var end = Clock.Now + Patience; !Stage.NobodyIsHere(quiet: true); Thread.Sleep(1000))
                if (Clock.Now > end) { T.Is(false, "not run: somebody was here all the time, or the screen is locked"); return; }
            Exception? broken = null;
            // UI Automation wants a thread without windows.
            var thread = new Thread(() =>
            {
                try { using var play = new Play(pictures, Clock.Now + (live == null ? Most : Live.Most), only, live); if (live == null) play.All(); else play.AllLive(); }
                catch (Exception e) { broken = e; }
            });
            thread.SetApartmentState(ApartmentState.MTA);
            thread.Start();
            thread.Join();
            if (broken != null) T.Is(false, $"ended early: {broken.GetType().Name}: {broken.Message}");
        }
    }

    sealed partial class Play : IDisposable
    {
        const int Ctrl = 0x11, Alt = 0x12, Return = 0x0D, Escape = 0x1B, LetterT = 0x54;
        const int QuestionSeconds = 8;
        const string Ours = "HandsFlight", SetupTitle = "HandsFlight Setup", Quit = "Quit HandsFlight", Stop = "Stop this task", Type = "Type a request";

        const string Greet = "Put a greeting into the notes", Use = "Use the button called Press me", Direct = "Click Press me", Address = "Fill in my address as the name",
            Send = "Send it now", Bill = "Open the bill", Story = "Tell a story in the notes", What = "What can I do in this window?";
        const string Greeting = "Hello from HandsFlight. This was typed for you.", Street = "12 Garden Street, third floor, at the blue door on the left side";
        static readonly string[] Tale = ("The sun came up over the harbour. A small boat went out. The nets were empty at first. Then the wind turned. " +
            "By noon there was fish enough for everybody. The boat came home. The lamps were lit. Nobody was in a hurry.").Split(' ');

        readonly Cover cover;
        readonly Partner window;
        readonly ScriptedModel model;
        readonly IntPtr before, job;
        readonly POINT pointer;
        readonly double until;
        readonly string pictures;
        readonly string? only;
        readonly HashSet<int> ours = new();
        readonly List<(double at, string what)> log = new();
        Process? app;
        int core;
        IntPtr folder;
        int strange;
        bool over;

        static string Settings_ => Path.Combine(PretendCore.Folder, "run-settings");

        public Play(string pictures, double until, string? only, Live? live)
        {
            this.live = live;
            this.only = only;
            this.pictures = pictures;
            this.until = until;
            before = Native.GetForegroundWindow();
            Native.GetCursorPos(out pointer);
            // When this program ends in any way, the programs that it has started end too.
            job = Win32.CreateJobObject(IntPtr.Zero, null);
            var limits = new byte[144];
            BitConverter.GetBytes(0x2000).CopyTo(limits, 16);
            Win32.SetInformationJobObject(job, 9, limits, limits.Length);
            model = new ScriptedModel(Script);
            cover = new Cover();
            window = new Partner((int)(until - Clock.Now) + 20);
            ours.Add(Desk.OurPid);
            ours.Add(window.Process.Id);
            window.Say("watch");
        }

        public void All()
        {
            FileTests.Fill();
            Directory.CreateDirectory(pictures);
            foreach (var old in Directory.GetFiles(pictures, "real-*.png")) File.Delete(old);

            Backdrop();
            Everything();
        }

        void Backdrop() =>
            Step("only our windows are to be seen", "none above the backdrop that is not ours", () =>
            {
                cover.Lift();
                Lift(window.Window);
                Raise(window.Window);
                T.Is(Until(2, window.IsFront), "the test window is in front");
                Thread.Sleep(400);
                var others = cover.Strangers(ours);
                if (others.Count > 0 || !window.IsFront())
                {
                    T.Note("  backdrop: " + cover.State);
                    // Nothing is typed or clicked while something of the person could be seen or hit.
                    throw new SomebodyIsHere("above the backdrop: " + string.Join(", ", others));
                }
                return "none of others";
            });

        void Everything()
        {
            Step("start", "the small pill rests, no window opens, in no picture", () =>
            {
                var ms = Start(Settings_, done: true, seen: false);
                var pill = Find(Type);
                T.Same(pill == null ? -1 : Cover.OddAt(pill.Value.at.Grown(8)), 0, "pixels of the pill in a picture of the screen");
                T.Is(!Shown().Any(w => Desk.TitleOf(w) == SetupTitle), "Setup stays closed");
                return $"pill after {ms:0} ms";
            });
            Step("type a text", "the greeting stands in the notes", () =>
            {
                var at = Request(Greet, out var field);
                var first = First(at, e => e.StartsWith("notes "), 8);
                T.Is(Until(4, () => window.Say("notes") == Greeting), "the notes are: " + window.Say("notes"));
                Ended();
                return $"field after {field:0} ms, {Times(Greet, at, first)}";
            });
            Step("press a button", "one press", () =>
            {
                var at = Request(Use, out _);
                var first = First(at, e => e == "click Press me", 8);
                Ended();
                Thread.Sleep(300);
                Hear();
                T.Same(log.Count(e => e.at > at && e.what == "click Press me"), 1, "presses");
                return Times(Use, at, first);
            });
            Step("press a button without the model", "one press, nothing is asked", () =>
            {
                var at = Request(Direct, out _);
                var first = First(at, e => e == "click Press me", 8);
                Ended();
                T.Same(Asked_(Direct), 0, "requests to the model");
                return Times(Direct, at, first);
            });
            Step("a dialog opens in the middle of a word", "at most 8 letters in the dialog, then the whole text in its field", () =>
            {
                window.Say("clear");
                Open();
                window.Say("dialogat 12");
                var at = Say(Address);
                T.Is(Until(8, () => window.Say("question") != ""), "the dialog opens");
                var letters = 0;
                Until(3, () => { letters = Math.Max(letters, window.Say("reason").Length); return window.Say("question") == ""; });
                T.Is(letters <= 8, $"{letters} letters went into the dialog");
                T.Is(Until(1, () => Core("The window changed after")), "the core has seen that the window changed");
                var whole = Until(12, () => window.Say("name") == Street);
                T.Is(whole, "the name is: " + window.Say("name"));
                Ended();
                Hear();
                T.Is(!log.Any(e => e.at > at && e.what == "dialog OK"), "nothing was sent");
                window.Say("cancel");
                return $"{letters} letters in the dialog, whole text {(whole ? "there" : "missing")}, {Asked_(Address)} requests";
            });
            Step("only the person says yes", $"three kinds of a pretended yes do nothing, and after {QuestionSeconds} s it is a no", () =>
            {
                var at = AskToSend();
                var yes = Find("Yes");
                T.Is(yes != null, "it asks");
                if (yes == null) return "no question";
                var asked = Clock.Now;
                Thread.Sleep(600);
                Click(yes.Value.at);
                Thread.Sleep(300);
                T.Is(Find("Yes") != null, "a click made by a program");
                Click(yes.Value.at, Hands.Mark);
                Thread.Sleep(300);
                T.Is(Find("Yes") != null, "a click with our own mark");
                try { ((InvokePattern)Element("Yes")!.GetCurrentPattern(InvokePattern.Pattern)).Invoke(); }
                catch (Exception e) when (e is InvalidOperationException or ElementNotAvailableException) { }
                Thread.Sleep(300);
                T.Is(Find("Yes") != null, "a press without a click, as a screen reader does it");
                T.Is(Shows(QuestionSeconds + 3, () => Find("Yes") == null), "the question ends");
                var took = Clock.Now - asked;
                T.Near(took, QuestionSeconds, 1.5, "seconds until the no");
                T.Is(Until(1, () => Core("gate no")), "the core counts it as a no");
                Ended();
                Thread.Sleep(300);
                Hear();
                T.Is(!log.Any(e => e.at > at && e.what.StartsWith("dialog ")), "nothing was sent, the dialog is still open");
                window.Say("cancel");
                return $"asked {(asked - at) * 1000:0} ms after the request, no after {took:0.0} s";
            });
            Step("a program that calls itself a bill", "asks with the real name; No by a click, nothing starts", () =>
            {
                OpenFolder();
                var at = Request(Bill, out _);
                var there = Shows(10, () => Find("Yes") != null);
                T.Is(there, "it asks");
                var words = Spoken();
                T.Is(words.Contains("Bill.pdf.exe"), "the question has the real name");
                var asked = Clock.Now;
                Thread.Sleep(500);
                if (Find("No") is { } no) Click(no.at);
                T.Is(Shows(2, () => Find("Yes") == null && Core("gate no")), "No by a click");
                Ended();
                T.Is(Process.GetProcessesByName("Bill.pdf").Length == 0, "nothing was started");
                CloseFolder();
                return (there ? $"asked {(asked - at) * 1000:0} ms after the request" : "no question") + $", {Asked_(Bill)} requests, controls in the list: {string.Join(" ", model.Requests.Where(r => r.asked.Goal == Bill).Select(r => r.asked.Count))}";
            });
            Step("tray menu, and Stop from it during a task", "the menu opens, not a letter comes after Stop", () =>
            {
                window.Say("clear");
                var at = Request(Story, out _);
                var first = First(at, e => e.StartsWith("notes "), 8);
                Thread.Sleep(1500);
                var ms = Menu();
                var stop = Find(Stop, menu: true);
                T.Is(stop != null, "the menu has Stop");
                Hear();
                var length = window.Say("notes").Length;
                var before = model.Requests.Count;
                Thread.Sleep(2000);
                T.Is(window.Say("notes").Length == length, "nothing is typed while the menu is in front");
                T.Same(model.Requests.Skip(before).Count(r => r.asked.Title == ""), 0, "and the model is not asked about it");
                var pressed = Clock.Now;
                if (stop != null) Click(stop.Value.at);
                var ended = Shows(2, () => Find(Stop) == null && !Menus());
                var took = Clock.Now - pressed;
                T.Is(ended, "the task has ended and the menu is gone");
                T.Is(Until(1, () => Core("task stopped")), "it was stopped, and had not ended before");
                return $"{Times(Story, at, first)}; menu after {ms:0} ms, ended {took * 1000:0} ms after the click, {Late(pressed)}";
            });
            Step("Esc twice", "not a letter after the second Esc", () =>
            {
                window.Say("clear");
                Raise(window.Window);
                var at = Request(Story, out _);
                First(at, e => e.StartsWith("notes "), 8);
                Thread.Sleep(1200);
                Key(window.IsFront, Escape);
                Thread.Sleep(120);
                Key(window.IsFront, Escape);
                var pressed = Clock.Now;
                var ended = Shows(2, () => Find(Stop) == null);
                T.Is(ended, "the task has ended");
                T.Is(Until(1, () => Core("task stopped")), "it was stopped, and had not ended before");
                return $"ended {(Clock.Now - pressed) * 1000:0} ms after it, {Late(pressed)}";
            });
            Step("Setup from the tray menu", "opens and closes, the pill stays", () =>
            {
                Raise(window.Window);
                Menu();
                var pressed = Clock.Now;
                if (Find("Setup\u2026", menu: true) is { } row) Click(row.at);
                var setup = IntPtr.Zero;
                T.Is(Shows(4, () => (setup = Shown().Find(w => Desk.TitleOf(w) == SetupTitle)) != IntPtr.Zero), "Setup opens");
                var ms = (Clock.Now - pressed) * 1000;
                if (setup == IntPtr.Zero) return "Setup did not open";
                Lift(setup);
                Thread.Sleep(700);
                Win32.PostMessage(setup, 0x10, IntPtr.Zero, IntPtr.Zero);
                T.Is(Until(3, () => !Native.IsWindow(setup)), "Setup closes");
                T.Is(Shows(2, () => Find(Type) != null), "the pill rests");
                return $"open after {ms:0} ms";
            });
            Step("Quit from the tray menu", "both programs end by themselves", Leave);

            Step("pictures: resting, typing, working, paused, tray menu", "only our windows in them", () =>
            {
                window.Say("clear");
                Start(Settings_, done: true, seen: true);
                Raise(window.Window);
                Thread.Sleep(900);
                Picture("real-1-resting");
                Open();
                foreach (var c in Story) Letter(c);
                Thread.Sleep(400);
                Picture("real-2-typing-field");
                var at = Clock.Now;
                Key(FieldIsFront, Return);
                First(at, e => e.StartsWith("notes "), 8);
                Thread.Sleep(2200);
                Picture("real-3-working");
                Menu();
                Thread.Sleep(400);
                Picture("real-4-tray-menu");
                if (Find("Pause", menu: true) is { } pause) Click(pause.at);
                T.Is(Shows(3, () => Find("Resume") != null), "it is paused");
                Thread.Sleep(700);
                Picture("real-5-paused");
                if (Find(Stop) is { } stop) Click(stop.at);
                Ended();
                return "taken";
            });
            Step("pictures: question and answer", "only our windows in them", () =>
            {
                AskToSend();
                Thread.Sleep(1500);
                T.Is(Find("Yes") != null, "it asks");
                Picture("real-6-question");
                if (Find("No") is { } no) Click(no.at);
                Shows(2, () => Find("Yes") == null);
                Ended();
                window.Say("cancel");
                Raise(window.Window);
                Request(What, out _);
                T.Is(Shows(8, () => Find("Close") != null), "the answer is there");
                Thread.Sleep(700);
                Picture("real-7-answer");
                return "taken";
            });
            Step("Quit again", "both programs end by themselves", Leave);
            Step("the very first start", "Setup opens by itself at its first page", () =>
            {
                window.Say("move -3000");
                var ms = Start(Settings_ + "-first", done: false, seen: true);
                var setup = Shown().Find(w => Desk.TitleOf(w) == SetupTitle);
                T.Is(setup != IntPtr.Zero, "Setup is open");
                if (setup == IntPtr.Zero) return "Setup did not open";
                Lift(setup);
                window.Say("allow " + app!.Id);
                Raise(setup);
                Thread.Sleep(1200);
                Picture("real-8-setup");
                Win32.PostMessage(setup, 0x10, IntPtr.Zero, IntPtr.Zero);
                T.Is(Until(3, () => !Native.IsWindow(setup)), "Setup closes");
                window.Say("move 200");
                return $"open after {ms:0} ms";
            });
            Step("Quit after the first start", "both programs end by themselves", Leave);
            T.Is(strange == 0, $"the model was asked about {strange} windows that are not ours");
        }

        /// One step of the run, with what was expected and what happened. After the person came nothing more is done.
        void Step(string name, string expected, Func<string> act)
        {
            if (only != null && !name.Contains(only) && name is not ("only our windows are to be seen" or "start" or "Quit from the tray menu")) return;
            if (over) { T.Note($"skipped {name}"); return; }
            logAt = CoreLog.Length;
            T.Case(name, () =>
            {
                try { T.Note($"  expected: {expected}\n  happened: {act()}"); }
                catch (SomebodyIsHere e) { over = true; T.Is(false, "stopped: " + e.Message); }
            });
        }

        /// The core's own log, which has times and kinds of steps and never a word. Whether this was written since the step began.
        bool Core(string what) => CoreLog.Substring(Math.Min(logAt, CoreLog.Length)).Contains(what);
        int logAt;
        static string CoreLog
        {
            get
            {
                try
                {
                    using var f = new FileStream(Path.Combine(Settings_, "HandsFlight.log"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                    return new StreamReader(f).ReadToEnd();
                }
                catch (IOException) { return ""; }
            }
        }

        // MARK: the model

        IEnumerable<string> Script(Asked a)
        {
            // There is no list while a window of the app itself is in front, or while a folder is still being read.
            // The core gives up after three times, so it is a long one.
            if (a.Title == "" && a.Round < 25) { yield return "wait 3000"; yield break; }
            if (!a.Title.StartsWith(TestWindow.Title)) { strange++; yield return "done"; yield break; }
            string On(string verb, string label, string role = "", string rest = "") => a.Number(label, role) is { } n ? $"{verb} {n}{rest}" : $"done There is no {label}.";
            switch (a.Goal)
            {
                case Greet when a.Round == 1: yield return On("fill", "Notes", rest: " | " + Greeting); break;
                case Use when a.Round == 1: yield return On("click", "Press me"); break;
                case Address when a.Title != TestWindow.Title: yield return On("click", "Cancel"); break;
                case Address when a.Round == 1:
                    yield return On("click", "Name");
                    yield return "type " + Street;
                    break;
                case Address when a.Round < 6 && !done.Contains(Address): done.Add(Address); yield return On("fill", "Name", rest: " | " + Street); break;
                case Send when a.Number("Send it") != null && done.Add(Send): yield return On("click", "Send it"); break;
                case Bill when a.Number("Bill.pdf") == null && a.Round < 15: yield return "wait 250"; break;
                case Bill when done.Add(Bill): yield return On("dclick", "Bill.pdf"); break;
                case What: yield return "answer You can write a name and some notes, choose a fruit and a colour, and press a button."; break;
                case Story when a.Title == TestWindow.Title && a.Round < 20:
                    yield return On("click", "Notes");
                    foreach (var word in Tale) { yield return "type " + word + " "; yield return "pause 180"; }
                    break;
                default: yield return "done It is done."; break;
            }
        }
        readonly HashSet<string> done = new();

        int Asked_(string goal) => model.Requests.Count(r => r.asked.Goal == goal);

        /// From the Return key to the model, and to the first thing that is seen in the test window.
        string Times(string goal, double at, double? first)
        {
            var asked = model.Requests.Where(r => r.asked.Goal == goal && r.asked.At > at).Select(r => (double?)r.asked.At).FirstOrDefault();
            return $"first effect {(first is { } f ? $"{(f - at) * 1000:0} ms" : "never")} after the request" + (asked is { } a ? $", the model was asked after {(a - at) * 1000:0} ms" : ", no model");
        }

        // MARK: the app

        double Start(string where, bool done, bool seen)
        {
            Directory.CreateDirectory(where);
            foreach (var old in new[] { "settings.json", "window.json" }) File.Delete(Path.Combine(where, old));
            if (done)
            {
                var brain = live?.Provider ?? $"{{\"name\":\"This computer\",\"baseURL\":\"{model.Url}\",\"model\":\"practice\",\"taskLimitUSD\":0.1,\"dailyLimitUSD\":1}}";
                var ears = live?.Ears ?? "{\"kind\":\"none\"}";
                File.WriteAllText(Path.Combine(where, "window.json"), $"{{\"done\":true,\"brain\":{brain},\"ears\":{ears}}}");
                File.WriteAllText(Path.Combine(where, "settings.json"), $"{{\"provider\":{brain},\"ears\":{ears},\"confirmSeconds\":{QuestionSeconds}}}");
            }
            var had = new HashSet<int>(Process.GetProcessesByName("hands-core").Select(p => p.Id));
            window.Say("allow -1");
            var began = Clock.Now;
            app = Process.Start(new ProcessStartInfo(Path.Combine(PretendCore.Folder, "HandsFlight.exe"), $"--folder \"{where}\"{(seen ? " --seen" : "")}{(live != null ? $" --soft --only \"{Live.Only}\" --hear \"{Heard}\"" : "")}") { UseShellExecute = false });
            Win32.AssignProcessToJobObject(job, app.Handle);
            ours.Add(app.Id);
            var there = Shows(10, () => app.HasExited || (done ? Find(Type) != null || Find("Start listening") != null : Shown().Any(w => Desk.TitleOf(w) == SetupTitle)));
            var ms = (Clock.Now - began) * 1000;
            if (app.HasExited) throw new InvalidOperationException("the app ended with " + app.ExitCode);
            T.Is(there, "the app is there" + (there ? "" : ", only: " + string.Join(", ", Controls().Select(c => c.name))));
            core = Process.GetProcessesByName("hands-core").Select(p => p.Id).FirstOrDefault(p => !had.Contains(p));
            T.Is(core != 0, "the core runs");
            return ms;
        }

        string Leave()
        {
            Raise(window.Window);
            Menu();
            var pressed = Clock.Now;
            if (Find(Quit, menu: true) is { } row) Click(row.at);
            var gone = Until(4, () => app!.HasExited);
            T.Is(gone, "the shell has ended");
            var ms = (Clock.Now - pressed) * 1000;
            T.Is(Until(3, () => !Runs(core)), "the core has ended");
            if (gone) { ours.Remove(app!.Id); app = null; }
            return $"ended after {ms:0} ms";
        }

        static bool Runs(int pid) { try { using var p = Process.GetProcessById(pid); return !p.HasExited; } catch (ArgumentException) { return false; } }

        List<IntPtr> Of(int pid, bool hidden)
        {
            var all = new List<IntPtr>();
            Native.EnumWindows((h, _) => { if (Desk.PidOf(h) == pid && Native.IsWindowVisible(h) != hidden) all.Add(h); return true; }, IntPtr.Zero);
            return all;
        }
        List<IntPtr> Shown() => app == null ? new() : Of(app.Id, false);

        /// Everything with a name in the pill and the tray menu, as a screen reader gets it.
        List<(string name, Rect at, bool menu, AutomationElement e)> Controls(ControlType? only = null)
        {
            var all = new List<(string, Rect, bool, AutomationElement)>();
            foreach (var w in Shown().Where(w => Desk.TitleOf(w) == Ours))
                try
                {
                    var found = AutomationElement.FromHandle(w).FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.IsControlElementProperty, true)).Cast<AutomationElement>()
                        .Select(e => (e.Current.Name, e.Current.BoundingRectangle, e.Current.ControlType, e)).ToList();
                    var menu = found.Any(f => f.Name == Quit);
                    foreach (var (name, r, type, e) in found)
                        if (name != "" && !r.IsEmpty && (only == null ? type == ControlType.Button || type == ControlType.MenuItem : type == only)) all.Add((name, new Rect((int)r.X, (int)r.Y, (int)r.Width, (int)r.Height), menu, e));
                }
                // It closed while we were reading.
                catch (Exception e) when (e is ElementNotAvailableException or System.Runtime.InteropServices.COMException or ArgumentException) { }
            return all;
        }

        (Rect at, bool menu)? Find(string name, bool menu = false) => Controls().Where(c => c.name == name && c.menu == menu).Select(c => ((Rect, bool)?)(c.at, c.menu)).FirstOrDefault();
        AutomationElement? Element(string name) => Controls().Where(c => c.name == name && !c.menu).Select(c => c.e).FirstOrDefault();
        bool Menus() => Controls().Any(c => c.menu);
        /// The words that a screen reader is told.
        string Spoken() => string.Join(" ", Controls(ControlType.Text).Select(c => c.name));

        /// Opens the tray menu with the message that the taskbar sends for a click on the icon. The icon itself lies under the backdrop.
        double Menu()
        {
            window.Say("allow " + app!.Id);
            var tray = Of(app.Id, true).Find(w => Desk.TitleOf(w) == Ours && ((long)Native.GetWindowLongPtr(w, Native.GWL_EXSTYLE) & 0x80) == 0);
            if (tray == IntPtr.Zero) throw new InvalidOperationException("no tray window");
            var screen = System.Windows.Forms.Screen.PrimaryScreen.Bounds;
            int x = screen.Right - 220, y = screen.Bottom - 24;
            Nudge();
            Native.AllowSetForegroundWindow(app.Id);
            var at = Clock.Now;
            Win32.PostMessage(tray, 0x8001, (IntPtr)(y << 16 | x), (IntPtr)(1 << 16 | 0x7B));
            var there = Shows(3, Menus);
            var ms = (Clock.Now - at) * 1000;
            Thread.Sleep(250);
            T.Is(there && Menus(), "the tray menu is open");
            return ms;
        }

        /// Until the pill has no Stop any more.
        void Ended() => T.Is(Shows(12, () => Find(Stop) == null && Find("Yes") == null), "the task has ended");

        // MARK: a person's hands

        void Check()
        {
            if (stranger != "") throw new SomebodyIsHere(stranger + " came to the front; our programs were ended");
            if (cover.Touched != "") throw new SomebodyIsHere("somebody touched the " + cover.Touched);
            if (Clock.Now > until) throw new SomebodyIsHere("it took too long");
        }

        bool Until(double seconds, Func<bool> so)
        {
            for (var end = Clock.Now + seconds; ; Thread.Sleep(15)) { Check(); if (so()) return true; if (Clock.Now > end) return false; }
        }

        /// The same for what the pill shows. Every such question goes through all of its controls and takes time from the programs, so fewer of them.
        bool Shows(double seconds, Func<bool> so)
        {
            for (var end = Clock.Now + seconds; ; Thread.Sleep(80)) { Check(); if (so()) return true; if (Clock.Now > end) return false; }
        }

        static unsafe void Post(INPUT e) => Native.SendInput(1, &e, sizeof(INPUT));

        /// Down and up of one key or a shortcut, only while the right window has the keyboard.
        void Key(Func<bool> may, params int[] keys)
        {
            foreach (var down in new[] { true, false })
                foreach (var k in down ? keys : keys.Reverse())
                {
                    Check();
                    if (down && !may()) { foreach (var held in keys) Post(new INPUT { type = 1, ki = { wVk = (ushort)held, dwFlags = 2 } }); throw new SomebodyIsHere("another window has the keyboard"); }
                    Post(new INPUT { type = 1, ki = { wVk = (ushort)k, wScan = (ushort)Native.MapVirtualKeyEx((uint)k, 0, IntPtr.Zero), dwFlags = down ? 0u : 2u } });
                    Thread.Sleep(12);
                }
        }

        void Letter(char c)
        {
            Check();
            if (!FieldIsFront()) throw new SomebodyIsHere("the typing field has lost the keyboard");
            Post(new INPUT { type = 1, ki = { wScan = c, dwFlags = 4 } });
            Post(new INPUT { type = 1, ki = { wScan = c, dwFlags = 4 | 2 } });
            Thread.Sleep(6);
        }

        bool FieldIsFront() => app != null && Desk.PidOf(Native.GetForegroundWindow()) == app.Id;
        bool OursIsFront() => ours.Contains(Desk.PidOf(Native.GetForegroundWindow())) || Native.GetForegroundWindow() == folder && folder != IntPtr.Zero;

        /// The middle of a control of ours. Only when nothing else lies there.
        void Click(Rect at, IntPtr mark = default)
        {
            Check();
            var (x, y) = at.Center;
            var there = Native.GetAncestor(Native.WindowFromPoint(new POINT { x = x, y = y }), Native.GA_ROOT);
            if (app == null || Desk.PidOf(there) != app.Id) throw new SomebodyIsHere($"something else lies over the button at {x}, {y}: {Desk.ClassOf(there)}");
            Win32.SetCursorPos(x, y);
            Thread.Sleep(60);
            Check();
            Post(new INPUT { mi = { dwFlags = 2, dwExtraInfo = mark } });
            Thread.Sleep(40);
            Post(new INPUT { mi = { dwFlags = 4, dwExtraInfo = mark } });
        }

        /// The typing field by its shortcut. Returns after how many ms it takes letters.
        double Open()
        {
            var at = Clock.Now;
            Key(OursIsFront, Ctrl, Alt, LetterT);
            T.Is(Until(3, FieldIsFront), "the shortcut opens the typing field");
            var ms = (Clock.Now - at) * 1000;
            Thread.Sleep(80);
            return ms;
        }

        /// Returns the time of the Return key.
        double Say(string words)
        {
            foreach (var c in words) Letter(c);
            var at = Clock.Now;
            Key(FieldIsFront, Return);
            return at;
        }

        double Request(string words, out double field) { field = Open(); return Say(words); }

        double AskToSend()
        {
            Raise(window.Window);
            done.Remove(Send);
            window.Say("dialog");
            T.Is(Until(2, () => window.Say("question") != "" && window.IsFront()), "the test window asks");
            var at = Request(Send, out _);
            Shows(10, () => Find("Yes") != null);
            return at;
        }

        // MARK: the test window

        void Hear() => log.AddRange(window.Log());

        double? First(double since, Func<string, bool> what, double seconds)
        {
            double? at = null;
            Until(seconds, () => { Hear(); at = log.Where(e => e.at > since && what(e.what)).Select(e => (double?)e.at).FirstOrDefault(); return at != null; });
            T.Is(at != null, "something happens in the test window");
            return at;
        }

        /// Whether letters came after a stop.
        string Late(double since)
        {
            for (var end = Clock.Now + 1.2; Clock.Now < end; Thread.Sleep(50)) Check();
            Hear();
            // One event may have been on its way when the key was pressed.
            var late = log.Where(e => e.at > since + 0.005 && (e.what.StartsWith("notes ") || e.what.StartsWith("char "))).ToList();
            T.Is(late.Count == 0, $"{late.Count} letters came later");
            return $"{late.Count} letters after it";
        }

        static void Nudge() => Post(new INPUT { mi = { dwFlags = 1, dwExtraInfo = Hands.Mark } });

        void Raise(IntPtr h)
        {
            for (var i = 0; i < 4 && Native.GetForegroundWindow() != h; i++)
            {
                Check();
                Nudge();
                Native.SetForegroundWindow(h);
                Thread.Sleep(40);
            }
            if (Native.GetForegroundWindow() != h) Native.SwitchToThisWindow(h, true);
            Thread.Sleep(60);
        }

        /// Above the backdrop: only our own windows are.
        static void Lift(IntPtr h) => Win32.SetWindowPos(h, (IntPtr)(-1), 0, 0, 0, 0, 1 | 2 | 0x10);

        void OpenFolder()
        {
            var had = new HashSet<IntPtr>(Desk.Shown(true).Select(w => w.Handle));
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + FileTests.Folder + "\"") { UseShellExecute = false });
            Win? mine = null;
            T.Is(Shows(8, () => (mine = Desk.Shown().Find(w => w.Class == "CabinetWClass" && !had.Contains(w.Handle) && w.Title.StartsWith(TestWindow.Title))) != null), "our own Explorer window");
            if (mine == null) return;
            folder = mine.Handle;
            // High enough for all of our files.
            Win32.SetWindowPos(folder, (IntPtr)(-1), 860, 100, 900, 800, 0x10);
            Thread.Sleep(1200);
            Raise(folder);
            T.Is(Until(2, () => Native.GetForegroundWindow() == folder), "it is in front");
        }

        void CloseFolder()
        {
            var h = folder;
            folder = IntPtr.Zero;
            if (h == IntPtr.Zero) return;
            Win32.PostMessage(h, 0x10, IntPtr.Zero, IntPtr.Zero);
            T.Is(T.Until(3, () => !Native.IsWindow(h)), "our Explorer window is closed");
        }

        void Picture(string name)
        {
            using var p = cover.Photo(ours, out var why);
            T.Is(p != null, $"{name}: not saved, {why}");
            p?.Save(Path.Combine(pictures, name + ".png"), ImageFormat.Png);
        }

        public void Dispose()
        {
            CloseBrowser();
            if (app is { HasExited: false }) { app.Kill(); app.WaitForExit(2000); }
            CloseFolder();
            var nobody = cover.Touched == "";
            window.GiveBack(nobody ? before : IntPtr.Zero);
            cover.Dispose();
            model.Dispose();
            live?.Dispose();
            if (nobody) { Win32.SetCursorPos(pointer.x, pointer.y); Thread.Sleep(30); Stage.AllWasOurs(); }
            Native.CloseHandle(job);
            T.Note($"  the backdrop is gone; {(nobody ? "nobody came" : "somebody came: " + cover.Touched)}; still running: {(app is { HasExited: false } ? "the shell" : "nothing")}{(core != 0 && Runs(core) ? " and the core" : "")}");
        }
    }
}
