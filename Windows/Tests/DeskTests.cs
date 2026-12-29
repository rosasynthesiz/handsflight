using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Reflection;
using System.Threading;

namespace HandsFlight.Tests
{
    /// Somebody touched mouse or keyboard, or another window came to the front. The test ends at once.
    sealed class SomebodyIsHere : Exception { public SomebodyIsHere(string what) : base(what) { } }

    /// The test window as a program of its own, and the pipe to it.
    sealed class Partner : IDisposable
    {
        public readonly IntPtr Window;
        public readonly Process Process;
        readonly StreamReader reader;
        readonly StreamWriter writer;
        readonly NamedPipeServerStream pipe;

        public Partner(int seconds = 60)
        {
            var name = "HandsTestWindow-" + Guid.NewGuid().ToString("N");
            pipe = new NamedPipeServerStream(name, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
            Process = Process.Start(new ProcessStartInfo(Assembly.GetExecutingAssembly().Location, $"window {name} {seconds}") { UseShellExecute = false, CreateNoWindow = true });
            if (!pipe.WaitForConnectionAsync().Wait(8000)) throw new TimeoutException("the test window did not open");
            reader = new StreamReader(pipe);
            writer = new StreamWriter(pipe) { AutoFlush = true };
            Window = (IntPtr)long.Parse(Say("handle"));
        }

        public string Say(string command) { writer.WriteLine(command); return reader.ReadLine() ?? ""; }
        public Rect Place(string what) { var n = Say("place " + what).Split(',').Select(int.Parse).ToArray(); return new Rect(n[0], n[1], n[2], n[3]); }

        /// What arrived in the window since the last call, with the time.
        public List<(double at, string what)> Log() =>
            Say("log").Split('\u0001').Where(l => l != "").Select(l => (double.Parse(l.Substring(0, l.IndexOf(' '))), l.Substring(l.IndexOf(' ') + 1))).ToList();

        /// Its own window or its question.
        public bool IsFront() => Desk.PidOf(Native.GetForegroundWindow()) == Process.Id;

        /// Closes it. The window that was in front before is in front again.
        public void GiveBack(IntPtr before)
        {
            try
            {
                if (before != IntPtr.Zero) Say("giveback " + (long)before);
                Say("end");
            }
            catch (IOException) { }
            Dispose();
        }

        public void Dispose()
        {
            pipe.Dispose();
            if (!Process.WaitForExit(3000)) Process.Kill();
        }
    }

    /// The test window, the real shell and the pretend core, and the care that nothing is pressed anywhere else.
    sealed class Stage : IDisposable
    {
        const int IdleSeconds = 300;
        static string Notes => Path.Combine(PretendCore.Folder, "last-input.txt");

        public readonly PretendCore Core;
        public IntPtr Window => partner!.Window;
        readonly Partner? partner;
        readonly IntPtr before;
        readonly POINT pointer;
        /// When a person last did something, and the last input that we know to be ours.
        static uint person, ours;

        /// Nobody may have touched the computer for five minutes. Input of earlier tests does not count, so its time is kept in a file.
        public static bool NobodyIsHere(bool quiet = false)
        {
            var last = Win32.LastInput();
            person = ours = last;
            if (File.Exists(Notes) && File.ReadAllText(Notes).Split(' ') is { Length: 2 } kept && uint.Parse(kept[0]) == last && uint.Parse(kept[1]) <= last) person = uint.Parse(kept[1]);
            var idle = unchecked((uint)Environment.TickCount - person) / 1000;
            if (!quiet) T.Note($"  nobody was here for {idle} s");
            return idle >= IdleSeconds && !Keys.OnSecureDesktop();
        }

        public Stage(bool window = true)
        {
            before = Native.GetForegroundWindow();
            Native.GetCursorPos(out pointer);
            Core = new PretendCore();
            if (!window) return;
            partner = new Partner();
            Ours(() => T.Is(Core.Ask("focusWindow", new Obj { ["name"] = TestWindow.Title }).Flag("ok"), "the shell brings the test window to the front"));
            T.Is(T.Until(1, IsFront), "the test window is in front");
        }

        public string Say(string command) => partner!.Say(command);
        public Rect Place(string what) => partner!.Place(what);
        public List<(double at, string what)> Log() => partner!.Log();
        public bool IsFront() => partner?.IsFront() == true;

        public void Check()
        {
            if (Win32.LastInput() != ours) throw new SomebodyIsHere("somebody touched mouse or keyboard");
            if (!IsFront()) throw new SomebodyIsHere("another window is in front");
        }

        /// Runs something that makes the shell or us send input.
        public void Ours(Action act)
        {
            if (Win32.LastInput() != ours) throw new SomebodyIsHere("somebody touched mouse or keyboard");
            act();
            Thread.Sleep(20);
            ours = Win32.LastInput();
        }

        /// Events through the shell, only while our window is in front.
        public void Act(params Obj[] events) { Check(); Ours(() => Core.Ask("input", new Obj { ["e"] = events.Cast<object?>().ToList(), ["win"] = (long)Desk.TakesKeys() })); }

        /// Events without the mark of the shell, as if a person did them.
        public unsafe void AsPerson(params INPUT[] events)
        {
            foreach (var one in events)
            {
                Check();
                Ours(() => { var e = one; Native.SendInput(1, &e, sizeof(INPUT)); });
            }
        }

        public void AsPerson(Action touch) { Check(); Ours(touch); }

        public void Dispose()
        {
            Core.Dispose();
            if (partner != null)
            {
                partner.GiveBack(before);
                if (Win32.LastInput() == ours) Win32.SetCursorPos(pointer.x, pointer.y);
                T.Is(T.Until(1, () => Native.GetForegroundWindow() == before), "the window from before is in front again");
            }
            // When somebody came meanwhile, their input is the last one, and the next test waits for them.
            if (Win32.LastInput() == ours || unchecked(Win32.LastInput() - ours) < 50) AllWasOurs();
        }

        /// The last input was not a person's.
        public static void AllWasOurs() => File.WriteAllText(Notes, $"{Win32.LastInput()} {person}");
    }

    static class DeskTests
    {
        public static void Run(string name)
        {
            if (!Stage.NobodyIsHere()) { T.Is(false, "not run: somebody was here in the last five minutes, or the screen is locked"); return; }
            var start = Clock.Now;
            switch (name)
            {
                case "hands": With(Typing, TypingWithKeys, TypingIntoABusyWindow, Clicking, Holding); break;
                case "busy": With(TypingIntoABusyWindow); break;
                case "keys": With(TypingWithKeys); break;
                case "touch": PretendCore.Glass = true; With(Touching, PersonsHand); break;
                case "stop": With(PersonsHand, Stopping, NothingAfter); break;
                case "win": With(Keeping, Popping, Interrupting, Covering, Aside, HangingInput); break;
                case "end": T.Case("a core that ends or hangs", CoreGone); break;
                case "map": With(Mapping, Pressing, Pointing); break;
                case "front": With(Fronting, Hanging); break;
                case "dialog": With(Dialogs); break;
                case "files": With(FileTests.InTheExplorer, FileTests.InAWindowForFiles); break;
                case "desktop": T.Case("the desktop", FileTests.OnTheDesktop); break;
                case "eyes": With(Seeing, Hiding, Costs); break;
                case "first": With(FirstPictures); break;
                case "real": T.Case("windows that are open", RealWindows); break;
                case "notepad": T.Case("Notepad", Notepad); break;
                default: T.Is(false, "no test of that name"); break;
            }
            T.Note($"  {Clock.Now - start:0.0} s in all");
        }

        static void With(params Action<Stage>[] tests)
        {
            Stage? s = null;
            T.Case("the stage", () => s = new Stage());
            if (s == null) return;
            foreach (var test in tests) T.Case(test.Method.Name, () => test(s));
            T.Case("the end", s.Dispose);
        }

        static Obj Key(int vk, bool down) => new() { ["t"] = "key", ["vk"] = vk, ["down"] = down };
        static Obj Text(string s, bool down) => new() { ["t"] = "text", ["s"] = s, ["down"] = down };
        static Obj Mouse(string t, int x, int y, string b = "left") => new() { ["t"] = t, ["b"] = b, ["at"] = new[] { x, y }, ["count"] = 1 };

        static INPUT PersonKey(int vk, bool down) => new() { type = 1, ki = { wVk = (ushort)vk, dwFlags = down ? 0u : 2u } };

        // MARK: hands

        static void Typing(Stage s)
        {
            s.Say("focus name");
            const string text = "Grüße, வணக்கம் 😀!";
            foreach (var letter in Letters(text)) s.Act(Text(letter, true), Text(letter, false));
            T.Same(s.Say("name"), text, "Unicode text");
            s.Act(Text("abc", true), Text("abc", false));
            T.Same(s.Say("name"), text + "abc", "several letters at once");
            s.Say("clear");
            s.Log();
            s.Act(Key(0x41, true), Key(0x41, false), Key(0x10, true), Key(0x42, true), Key(0x42, false), Key(0x10, false));
            T.Same(s.Say("name"), "aB", "keys, with Shift");
            s.Act(Key(0x25, true), Key(0x25, false), Key(0x2E, true), Key(0x2E, false));
            T.Same(s.Say("name"), "a", "arrow and Delete");
            T.Is(!s.Log().Exists(l => l.what.Contains("98")), "the arrow is no number key");
            T.Same(s.Core.Count("person"), 0, "our events are not the person's");
        }

        /// Blender, games and remote desktops look at the keys and not at the text.
        static void TypingWithKeys(Stage s)
        {
            const string code = "import bpy; o = bpy.data.objects[\"Cube_1\"]; o.scale = (1.5, 2, -3); d = {'a': 4 / 2}; print(~7 ^ 2, `A` != 'Z')";
            s.Say("clear");
            s.Say("focus name");
            s.Say("raw");
            foreach (var c in code) s.Act(Letter(c, true), Letter(c, false));
            T.Same(s.Say("raw"), code, "a program that reads the keys");
            T.Same(s.Say("name"), code, "and one that takes the text");
            // The test can tell the two kinds apart.
            T.Same(s.Say("raw"), "", "no letter without its key");
            foreach (var letter in new[] { "ü", "☃" }) s.Act(Letter(letter[0], true), Letter(letter[0], false));
            T.Same(s.Say("name"), code + "ü☃", "letters that this keyboard may not have");
            T.Is(!s.Say("raw").Contains("☃"), "text without a key is not there for a program that reads the keys");
            foreach (var key in new[] { 0x10, 0x11, 0x12 }) T.Is(!IsDown(key), "nothing stays down: " + key);
        }

        static Obj Letter(char c, bool down) { var o = Text(c.ToString(), down); o["key"] = true; return o; }

        /// A program that has just opened is busy, and the letters wait in a row for it.
        static void TypingIntoABusyWindow(Stage s)
        {
            const string text = "Good morning to all of you";
            foreach (var (focus, read) in new[] { ("focus name", "name"), ("rich", "rich text") })
                foreach (var pause in new[] { 0, 150, 350 })
                {
                    s.Say("clear");
                    s.Say(focus);
                    if (pause > 0) s.Say("hang " + pause);
                    var at = Clock.Now;
                    foreach (var word in text.Split(' ').Select((w, i) => i == 0 ? w : " " + w)) s.Act(Text(word, true), Text(word, false));
                    var took = Clock.Now - at;
                    T.Same(s.Say(read), text, $"{read}, busy for {pause} ms");
                    T.Note($"  {read}, busy for {pause} ms: {took * 1000:0} ms");
                }
        }

        static IEnumerable<string> Letters(string s) { var e = System.Globalization.StringInfo.GetTextElementEnumerator(s); while (e.MoveNext()) yield return e.GetTextElement(); }

        static void Clicking(Stage s)
        {
            var pad = s.Place("pad");
            s.Log();
            var points = new[] { (pad.X + 1, pad.Y + 1), (pad.X + 77, pad.Y + 33), (pad.Right - 2, pad.Bottom - 2) };
            foreach (var (x, y) in points)
            {
                s.Act(Mouse("move", x, y), Mouse("down", x, y), Mouse("up", x, y));
                var log = s.Log().Select(l => l.what).ToList();
                T.Is(log.Contains($"press Left {x},{y}") && log.Contains($"let Left {x},{y}"), $"exactly there: {string.Join(" ", log)}");
            }
            var (cx, cy) = pad.Center;
            s.Act(Mouse("down", cx, cy, "right"), Mouse("up", cx, cy, "right"));
            T.Is(s.Log().Exists(l => l.what == $"press Right {cx},{cy}"), "right button");
            Thread.Sleep(600);
            s.Act(Mouse("down", cx, cy), Mouse("up", cx, cy), Mouse("down", cx, cy), Mouse("up", cx, cy));
            T.Is(s.Log().Exists(l => l.what.StartsWith("double")), "double click");
            // One after the other: Windows makes one move out of several that a window has not fetched yet.
            s.Act(Mouse("down", cx, cy), Mouse("drag", cx + 20, cy + 10));
            s.Act(Mouse("drag", cx + 40, cy + 20), Mouse("up", cx + 40, cy + 20));
            var drag = s.Log().Select(l => l.what).ToList();
            T.Is(drag.Contains($"let Left {cx + 40},{cy + 20}") && drag.Contains($"move {cx + 20},{cy + 10}"), "drag: " + string.Join(" ", drag));
            s.Act(new Obj { ["t"] = "scroll", ["by"] = new[] { 0, 100 }, ["at"] = new[] { cx, cy } }, new Obj { ["t"] = "scroll", ["by"] = new[] { 0, -50 }, ["at"] = new[] { cx, cy } });
            T.Same(s.Log().Where(l => l.what.StartsWith("wheel")).Select(l => l.what), new[] { "wheel 120", "wheel -60" }, "wheel");
        }

        static Obj Mouse(string t, int[] at) => Mouse(t, at[0], at[1]);
        static bool IsDown(int key) => (Win32.GetAsyncKeyState(key) & 0x8000) != 0;

        static void Holding(Stage s)
        {
            var (x, y) = s.Place("pad").Center;
            s.Act(Key(0xA0, true), Mouse("down", x, y));
            T.Is(IsDown(0xA0) && IsDown(1), "Shift and the button are down");
            s.Ours(() => s.Core.Ask("release"));
            T.Is(!IsDown(0xA0) && !IsDown(1), "release lets go of both");
            s.Log();
            s.Act(Text("x", true), Text("x", false));
            // Windows itself tells a window now and then where the pointer is.
            string Arrived() => string.Join(" ", s.Log().Select(l => l.what).Where(w => !w.StartsWith("move")));
            T.Same(Arrived(), "", "nothing before resume");
            s.Core.Ask("resume", new Obj { ["stops"] = 7 });
            s.Say("focus name");
            s.Act(Text("x", true), Text("x", false));
            T.Same(Arrived(), "", "a wrong count does not open");
            s.Core.Ask("resume", new Obj { ["stops"] = 0 });
            s.Act(Text("y", true), Text("y", false));
            T.Is(s.Log().Exists(l => l.what == "char y"), "resume opens");
        }

        // MARK: the person and the stop

        static void PersonsHand(Stage s)
        {
            s.Say("focus pad");
            s.Core.Forget("person");
            s.AsPerson(PersonKey(0x41, true), PersonKey(0x41, false));
            T.Same(s.Core.Next("person")?.m.Text("did"), "key", "a key");
            Thread.Sleep(350);
            var (x, y) = s.Place("pad").Center;
            s.Act(Mouse("move", x, y));
            s.AsPerson(new INPUT { type = 0, mi = { dwFlags = 2 } }, new INPUT { type = 0, mi = { dwFlags = 4 } });
            T.Same(s.Core.Next("person")?.m.Text("did"), "click", "a click");
            Thread.Sleep(350);
            s.AsPerson(new INPUT { type = 0, mi = { dwFlags = 0x800, mouseData = 120 } });
            T.Same(s.Core.Next("person")?.m.Text("did"), "scroll", "the wheel");
            s.AsPerson(new INPUT { type = 0, mi = { dwFlags = 1, dx = 2 } });
            T.Is(s.Core.Next("person", 0.2) == null, "a shaking desk does not count");
            s.AsPerson(new INPUT { type = 0, mi = { dwFlags = 1, dx = 40 } });
            var move = s.Core.Next("person")?.m;
            T.Is(move?.Text("did") == "move" && move.Int("far") >= 12, "a move");
            s.AsPerson(PersonKey(0x10, true), PersonKey(0x10, false));
            T.Is(s.Core.Next("person", 0.2) == null, "Shift alone does not count");
        }

        /// Without a touch screen: Windows takes such fingers from a program too.
        static void Touching(Stage s)
        {
            var (x, y) = s.Place("pad").Center;
            void Tap(string what)
            {
                s.Core.Forget("person");
                var at = Clock.Now;
                s.AsPerson(() => Win32.Finger(x, y, false));
                Thread.Sleep(80);
                s.AsPerson(() => Win32.Finger(x, y, true));
                var told = s.Core.Next("person", 1.5);
                T.Note($"  {what}: {(told is { } t ? $"{t.m.Text("did")} after {(t.at - at) * 1000:0} ms" : "nothing told")}; in the window: {string.Join(", ", s.Log().Select(l => l.what))}; pressed by {s.Say("pressedBy")}");
                T.Is(told?.m.Text("did") is "click" or "move", what);
                Thread.Sleep(600);
            }
            Tap("a finger in a window that knows only the mouse");
            T.Same(s.Say("pressedBy"), "4 2", "Windows says that it was a finger, and that a program sent it: so nobody says Yes with one");
            s.Say("fingers");
            Tap("a finger in a window that takes fingers itself");
            s.Core.Forget("person");
            s.Act(Mouse("move", x, y));
            s.Act(Key(0x41, true), Key(0x41, false));
            T.Is(s.Core.Next("person", 0.8) == null, "our own hand is no finger");
            foreach (var letter in Letters(new string('b', 60))) s.Act(Text(letter, true), Text(letter, false));
            T.Is(s.Core.Next("person", 0.8) == null, "nor while it types for a while");
        }

        static void Stopping(Stage s)
        {
            var gaps = new List<double>();
            var delays = new List<double>();
            var late = new List<int>();
            var stops = 0;
            for (var round = 0; round < 5; round++)
            {
                s.Say("focus name");
                s.Say("clear");
                s.Core.Forget("stopped");
                s.Log();
                s.AsPerson(PersonKey(0x1B, true), PersonKey(0x1B, false));
                // The core types as fast as it can, and in the middle of it Esc comes a second time.
                s.Check();
                var typed = new Thread(() =>
                {
                    var window = (long)Desk.TakesKeys();
                    for (var i = 0; i < 400; i++) s.Core.Tell("input", new Obj { ["e"] = new List<object?> { Text("m", true), Text("m", false) }, ["win"] = window });
                });
                double pressed = 0;
                s.Ours(() =>
                {
                    typed.Start();
                    Thread.Sleep(15);
                    unsafe
                    {
                        INPUT down = PersonKey(0x1B, true), up = PersonKey(0x1B, false);
                        pressed = Clock.Now;
                        Native.SendInput(1, &down, sizeof(INPUT));
                        Native.SendInput(1, &up, sizeof(INPUT));
                    }
                    typed.Join();
                    s.Core.Ask("clipboardCount");
                });
                stops++;
                var stopped = s.Core.Next("stopped");
                if (stopped is not { } told) { T.Is(false, "stopped"); return; }
                T.Same(told.m.Text("why"), "escape", "why");
                Thread.Sleep(100);
                var typedAt = s.Log().Where(l => l.what == "char m").Select(l => l.at).ToList();
                T.Is(typedAt.Count is > 0 and < 400, $"stopped in the middle: {typedAt.Count} of 400 letters");
                if (typedAt.Count > 0) gaps.Add((typedAt.Last() - told.at) * 1000);
                late.Add(typedAt.Count(at => at > told.at));
                delays.Add((told.at - pressed) * 1000);
                s.Core.Ask("resume", new Obj { ["stops"] = stops - 1 });
                s.Act(Text("z", true), Text("z", false));
                T.Is(!s.Log().Exists(l => l.what == "char z"), "resume without having seen the stop");
                s.Core.Ask("resume", new Obj { ["stops"] = stops });
                Thread.Sleep(350);
            }
            T.Note($"  from the second Esc to `stopped` in the core: {delays.Min():0.0} to {delays.Max():0.0} ms");
            T.Note($"  last letter in the window, counted from `stopped`: {gaps.Min():0.0} to {gaps.Max():0.0} ms (below zero: before it); letters after it: {string.Join(" ", late)}");
        }

        /// The window shows a letter when it has fetched it, which can be later. Here is when the last one was sent.
        static void NothingAfter(Stage s)
        {
            s.Say("focus name");
            var hands = new Hands();
            var after = new List<double>();
            for (var round = 0; round < 20; round++)
            {
                s.Check();
                s.Ours(() =>
                {
                    var on = true;
                    var window = Desk.TakesKeys();
                    var typing = new Thread(() => { while (Volatile.Read(ref on)) hands.Input(new List<object?> { Text("k", true), Text("k", false) }, window, out _); });
                    typing.Start();
                    Thread.Sleep(10 + round % 4);
                    var asked = Clock.Now;
                    var seen = hands.Block();
                    hands.LetGo();
                    var (told, last) = (Clock.Now, hands.LastEvent);
                    Thread.Sleep(20);
                    T.Is(hands.LastEvent == last && last <= told, "nothing is sent after the stop is told");
                    after.Add((last - asked) * 1000);
                    Volatile.Write(ref on, false);
                    typing.Join();
                    hands.Resume(seen);
                });
            }
            T.Note($"  last event sent, counted from the stop: {after.Min():0.00} to {after.Max():0.00} ms; `stopped` goes out after that");
            s.Say("clear");
        }

        // MARK: only into the window that the rules have looked at

        static Obj Send(Stage s, IntPtr window, params Obj[] events)
        {
            s.Check();
            Obj answer = new();
            s.Ours(() => answer = s.Core.Ask("input", new Obj { ["win"] = (long)window, ["e"] = events.Cast<object?>().ToList() }));
            return answer;
        }

        /// The usual token of an administrator knows the full one that "Run as administrator" would use. It can be asked, not used.
        static unsafe void Rights()
        {
            var usual = Keys.Elevation();
            T.Is(!Keys.HasFullRights(), "a normal start may work");
            if (usual != 3 || !Native.OpenProcessToken(new IntPtr(-1), 8, out var token)) { T.Note($"  no second token here: {usual}"); return; }
            IntPtr full;
            var got = Native.GetTokenInformation(token, 19, (byte*)&full, (uint)sizeof(IntPtr), out _);
            Native.CloseHandle(token);
            T.Same(got ? Keys.Elevation(full) : -1, 2, "the full token is known as one");
            if (got) Native.CloseHandle(full);
        }

        static void Keeping(Stage s)
        {
            Rights();
            var name = s.Place("name");
            T.Same(s.Core.Ask("map", new Obj { ["budgetMs"] = 1500 }).Number("win"), (double)(long)s.Window, "map tells its window");
            T.Same(s.Core.Ask("at", new Obj { ["at"] = new[] { name.X + 5, name.Y + 5 } }).Number("win"), (double)(long)s.Window, "at too");
            s.Say("focus name");
            T.Same(s.Core.Ask("front").Number("win"), (double)(long)s.Window, "front too");
            s.Log();

            T.Is(!Send(s, s.Window, Text("abc", true), Text("abc", false)).ContainsKey("error"), "the right window: no error");
            T.Same(s.Say("name"), "abc", "and typed");
            var other = Win32.GetShellWindow();
            foreach (var events in new[] { new[] { Text("x", true), Text("x", false) }, new[] { Key(0x41, true), Key(0x41, false) }, new[] { Key(0xA2, true), Key(0x41, true), Key(0x41, false), Key(0xA2, false) } })
                T.Same(Send(s, other, events).Text("error"), "moved", "keys for another window");
            var pad = s.Place("pad");
            var at = new[] { pad.X + 50, pad.Y + 50 };
            T.Same(Send(s, other, Mouse("down", at), Mouse("up", at)).Text("error"), "moved", "a click for another window");
            Thread.Sleep(30);
            T.Same(s.Say("name"), "abc", "nothing was typed");
            T.Is(!s.Log().Exists(l => l.what.StartsWith("press") || l.what.StartsWith("let") || l.what.StartsWith("down 17")), "nothing was pressed, and nothing let go");
            T.Is(!IsDown(0xA2) && !IsDown(0x41), "nothing is held");

            Send(s, s.Window, Mouse("down", at), Mouse("up", at));
            T.Same(s.Log().Where(l => l.what.StartsWith("press") || l.what.StartsWith("let")).Select(l => l.what.Split(' ')[0]), new[] { "press", "let" }, "a click for the right one");
            // Without a point the pointer counts.
            Send(s, s.Window, new Obj { ["t"] = "down", ["b"] = "left" }, new Obj { ["t"] = "up", ["b"] = "left" });
            T.Is(s.Log().Exists(l => l.what.StartsWith("press")), "a click where the pointer is");
            T.Is(s.Core.Ask("input", new Obj { ["win"] = (long)other, ["e"] = new List<object?> { new Obj { ["t"] = "up", ["b"] = "left" } } }).Count == 1, "letting go needs no window");

            double With(IntPtr win) { var ms = new List<double>(); for (var i = 0; i < 40; i++) s.Ours(() => ms.Add(s.Core.Timed("input", new Obj { ["e"] = new List<object?> { Text("k", true), Text("k", false) }, ["win"] = (long)win }).ms)); ms.Sort(); return ms[20]; }
            s.Say("focus name");
            T.Note($"  one letter and its answer: {With(s.Window):0.00} ms");
            s.Say("clear");
            s.Log();
        }

        /// Menus, lists and dialogs: known when they were in the last map, in the way when they came later.
        static void Popping(Stage s)
        {
            Obj Click(IntPtr window, (int x, int y) p) => Send(s, window, Mouse("down", new[] { p.x, p.y }), Mouse("up", new[] { p.x, p.y }));
            void Map() => s.Core.Ask("map", new Obj { ["budgetMs"] = 1500 });
            (int, int) Point(string p) => (int.Parse(p.Split(',')[0]), int.Parse(p.Split(',')[1]));

            Map();
            s.Say("menu");
            Thread.Sleep(150);
            var item = Point(s.Say("newitem"));
            T.Same(Click(s.Window, item).Text("error"), "moved", "a menu that opened after the map");
            Thread.Sleep(50);
            T.Is(!s.Log().Exists(l => l.what == "menu New"), "nothing was chosen in it");
            Map();
            T.Is(!Click(s.Window, item).ContainsKey("error"), "a menu that was in the map");
            T.Is(T.Until(1, () => s.Log().Exists(l => l.what == "menu New")), "it was chosen");
            s.Say("nomenu");

            var colour = s.Place("colour");
            var second = (colour.X + 30, colour.Y + colour.Height + 24);
            Map();
            s.Say("drop on");
            Thread.Sleep(250);
            T.Same(Click(s.Window, second).Text("error"), "moved", "a list that opened after the map");
            Map();
            T.Is(!Click(s.Window, second).ContainsKey("error"), "a list that was in the map");
            T.Is(T.Until(1, () => s.Say("colour") == "1"), "green");
            s.Say("drop off");

            Map();
            var pad = s.Place("pad");
            s.Say("dialog");
            T.Is(T.Until(2, () => s.Say("question") != "" && (long)Native.GetForegroundWindow() == long.Parse(s.Say("question"))), "a dialog is in front");
            var dialog = (IntPtr)long.Parse(s.Say("question"));
            Native.GetWindowRect(dialog, out var r);
            T.Same(Send(s, s.Window, Text("y", true), Text("y", false)).Text("error"), "moved", "letters for the window behind the dialog");
            T.Same(Send(s, s.Window, Key(0x0D, true), Key(0x0D, false)).Text("error"), "moved", "Return for the window behind the dialog");
            T.Same(Click(s.Window, ((r.left + r.right) / 2, r.bottom - 8)).Text("error"), "moved", "a click that the dialog would get");
            T.Same(s.Say("reason"), "", "nothing arrived in it");
            T.Is(!s.Log().Exists(l => l.what.StartsWith("dialog")), "and it is still open");
            T.Same(s.Core.Ask("front").Number("win"), (double)(long)dialog, "front has the number of the dialog");
            T.Is(!Send(s, dialog, Text("y", true), Text("y", false)).ContainsKey("error"), "letters for the dialog");
            T.Is(T.Until(1, () => s.Say("reason") == "y"), "arrive there");
            s.Say("cancel");
            T.Is(T.Until(1, s.IsFront), "closed");
            s.Log();

            // The end of a drag. The dialog comes up right there while the button is down.
            int[] from = { pad.X + 5, pad.Bottom - 8 }, to = { (r.left + r.right) / 2, r.bottom - 8 }, near = { from[0] + 20, from[1] };
            Obj Drag(string t, int[] at) => Mouse(t, at[0], at[1]);
            Map();
            T.Is(!Send(s, s.Window, Drag("down", from), Drag("drag", near), Drag("up", near)).ContainsKey("error"), "a drag inside of the window of the map");
            T.Same(s.Core.Ask("at", new Obj { ["at"] = to }).Number("win"), (double)(long)s.Window, "at tells what lies under the end");
            T.Is(!Send(s, s.Window, Drag("down", from), Drag("drag", near)).ContainsKey("error"), "begun");
            s.Say("dialog");
            T.Is(T.Until(2, () => s.Say("question") != ""), "a dialog is there");
            s.Act(Drag("drag", to));
            T.Same(Send(s, s.Window, Drag("up", to)).Text("error"), "moved", "it is not let go over the dialog");
            Native.GetCursorPos(out var where);
            T.Is(Math.Abs(where.x - from[0]) <= 1 && Math.Abs(where.y - from[1]) <= 1 && !IsDown(1), "but where it came from");
            T.Is(!s.Log().Exists(l => l.what.StartsWith("dialog")), "the dialog has got nothing");
            s.Say("cancel");
            T.Is(T.Until(1, s.IsFront), "closed again");
            s.Log();
        }

        /// A dialog that takes the front in the middle of a text.
        static void Interrupting(Stage s)
        {
            T.Until(1, () => Native.GetForegroundWindow() == s.Window);
            s.Say("focus name");
            s.Say("clear");
            var spilled = new List<int>();
            for (var round = 0; round < 3; round++)
            {
                s.Say("dialogat 5");
                var text = new string('w', 3000);
                var answer = Send(s, s.Window, Text(text, true), Text(text, false));
                T.Is(T.Until(2, () => s.Say("question") != ""), "the dialog came");
                Thread.Sleep(100);
                var (went, into) = (answer.Int("letters", -1), s.Say("reason").Length);
                T.Same(answer.Text("error"), "moved", "stopped in the middle");
                T.Is(went is >= 5 and < 3000, $"after {went} of 3000 letters");
                T.Is(!IsDown(0xE7), "nothing is held");
                T.Note($"  {went} of 3000 letters went out, {into} of them were shown in the dialog");
                spilled.Add(into);
                s.Say("cancel");
                T.Is(T.Until(1, () => Native.GetForegroundWindow() == s.Window), "closed");
                s.Say("clear");
            }
            s.Log();
        }

        /// Our own mark lets clicks through, our pill does not.
        static void Covering(Stage s)
        {
            s.Core.Ask("map", new Obj { ["budgetMs"] = 1500 });
            var pad = s.Place("pad");
            var at = new[] { pad.X + 60, pad.Y + 60 };
            var ui = new Pump("test.cover", messages: true);
            Floating? over = null;
            void Cover(bool through)
            {
                ui.Do(() =>
                {
                    over = new Floating(through) { Width = 120, Height = 120, Content = new System.Windows.Controls.Border { Background = System.Windows.Media.Brushes.Gray } };
                    over.Show();
                    over.MoveTo(pad.X, pad.Y);
                });
                Thread.Sleep(200);
            }
            try
            {
                Cover(true);
                T.Is(!Send(s, s.Window, Mouse("down", at), Mouse("up", at)).ContainsKey("error"), "the mark is not in the way");
                T.Is(T.Until(1, () => s.Log().Exists(l => l.what.StartsWith("press"))), "the click went through it");
                ui.Do(() => over!.Close());
                Cover(false);
                T.Same(Send(s, s.Window, Mouse("down", at), Mouse("up", at)).Text("error"), "moved", "the pill is in the way");
                T.Is(!s.Log().Exists(l => l.what.StartsWith("press")), "nothing went out");
            }
            finally { ui.Do(() => over?.Close()); ui.End(500); }
        }

        /// The real pill over what has to be pressed.
        static void Aside(Stage s)
        {
            var pad = s.Place("pad");
            var (x, y) = (pad.X + 60, pad.Y + 60);
            var events = new List<object?>();
            foreach (var t in new[] { "down", "up" }) events.Add(new Obj { ["t"] = t, ["b"] = "left", ["at"] = new List<object?> { (double)x, (double)y }, ["count"] = 1.0 });
            var ui = new Pump("test.pill", messages: true);
            PillWindow? pill = null;
            var shown = "";
            using var ready = new ManualResetEvent(false);
            ui.Do(() =>
            {
                try
                {
                    var (window, model) = WindowTests.RealPill();
                    pill = window;
                    pill.Sync();
                    if (model.State.Controls.Count == 0) { shown = "no buttons"; return; }
                    var button = PillLayout.Rect(model.State.Controls[0], model.State);
                    var scale = System.Windows.Media.VisualTreeHelper.GetDpi(pill.Hits).DpiScaleX;
                    pill.Hits.MoveTo(x - (button.X + button.W / 2) * scale, y - (button.Y + button.H / 2) * scale);
                }
                catch (Exception e) { shown = e.Message; }
                finally { ready.Set(); }
            });
            ready.WaitOne(3000);
            Thread.Sleep(300);
            try
            {
                T.Same(shown, "", "the pill is there");
                s.Log();
                var hands = new Hands();
                string? Press() { var why = ""; s.Ours(() => why = hands.Input(events, s.Window, out _)); return why; }
                T.Same(Press(), Hands.Moved, "one of its buttons is in the way");
                hands.IsOurs = (_, _) => true;
                hands.StepAside = pill!.StepAside;
                var start = Clock.Now;
                T.Same(Press(), null, "it steps aside");
                T.Note($"  the press with it: {(Clock.Now - start) * 1000:0} ms");
                T.Is(T.Until(1, () => s.Log().Exists(l => l.what.StartsWith("press"))), "and the press arrives in the window below");
                Thread.Sleep(450);
                hands.StepAside = () => { };
                T.Same(Press(), Hands.Moved, "after that its buttons can be clicked again");
            }
            finally { ui.Do(() => pill?.Close()); ui.End(500); }
        }

        /// The looking asks Windows, not the program.
        static void HangingInput(Stage s)
        {
            s.Say("focus name");
            var pad = s.Place("pad");
            var at = new[] { pad.X + 50, pad.Y + 50 };
            s.Say("hang 1200");
            Thread.Sleep(30);
            List<double> Times(IntPtr win, params Obj[] events)
            {
                var o = new Obj { ["e"] = events.Cast<object?>().ToList(), ["win"] = (long)win };
                var ms = new List<double>();
                for (var i = 0; i < 6; i++) s.Ours(() => ms.Add(s.Core.Timed("input", o).ms));
                return ms;
            }
            var key = Times(s.Window, Text("q", true), Text("q", false));
            var click = Times(s.Window, Mouse("down", at), Mouse("up", at));
            string Say(List<double> ms) => string.Join(" ", ms.Select(m => m.ToString("0.0")));
            T.Note($"  while it hangs, ms: letters {Say(key)}; clicks {Say(click)}");
            // The first letter gives it a moment to take what was typed before.
            T.Is(key[0] < 550 && key.Skip(1).Max() < 100 && click.Max() < 100, "a window that hangs holds nothing up for long, and only once");
            Thread.Sleep(1300);
            s.Say("clear");
            s.Log();
        }

        static void CoreGone()
        {
            var s = new Stage();
            s.Act(Key(0xA0, true));
            T.Is(IsDown(0xA0), "Shift is down");
            // The core says nothing more.
            s.Ours(() => T.Is(T.Until(5, () => !IsDown(0xA0)), "a silent core: let go"));
            T.Same(s.Core.Next("stopped")?.m.Text("why"), "hang", "and told why");
            s.Core.Ask("resume", new Obj { ["stops"] = 1 });
            s.Act(Key(0xA0, true));
            var start = Clock.Now;
            s.Ours(() => { s.Core.Close(); T.Is(T.Until(2, () => !IsDown(0xA0)), "a core that ends: let go"); });
            T.Note($"  let go {(Clock.Now - start) * 1000:0} ms after the end of the core");
            s.Dispose();
        }

        // MARK: controls

        static List<Obj> Controls(Obj map) => map.List("controls").Cast<Obj>().ToList();
        static Obj? Find(Obj map, string label) => Controls(map).Find(c => c.Text("label") == label && (label != "" || c.Text("role") == "slider"));
        static Rect Area(Obj c) { var l = c.List("area").Cast<double>().Select(d => (int)d).ToArray(); return new Rect(l[0], l[1], l[2], l[3]); }
        static string Line(Obj c) => c.Text("role") + ":" + c.Text("label") + (c.ContainsKey("value") ? "=" + c.Text("value") : "") + (c.Flag("off") ? " off" : "") + (c.Flag("secure") ? " secure" : "") + (c.Flag("multiline") ? " multiline" : "") + (c.Flag("closesWindow") ? " closes" : "");

        static void Mapping(Stage s)
        {
            s.Core.Ask("map", new Obj { ["budgetMs"] = 1500 });
            var (map, ms) = s.Core.Timed("map", new Obj { ["budgetMs"] = 500 });
            var all = Controls(map).Select(Line).ToList();
            T.Note($"  {all.Count} controls in {ms:0} ms: {string.Join(", ", all)}");
            T.Same(map.Text("program"), "handstests.exe", "program");
            T.Same(map.Text("title"), TestWindow.Title, "title");
            T.Is(map.Flag("complete"), "complete");
            foreach (var should in new[] { "field:Name", "field:Entry secure", "field:Notes multiline", "button:Press me", "button:Not now off", "checkbox:Remember=off", "slider:=5", "row:Apple", "row:Pear", "text:Plain words", "menu:File", "popup:Colour=Red" })
                T.Same(all.Count(l => l == should), 1, should);
            T.Is(!all.Exists(l => l.Contains("Hidden one") || l.Contains("Outside one")), "nothing that cannot be seen");
            T.Is(!System.Text.Encoding.UTF8.GetString(Json.Bytes(map)).Contains("do-not-tell"), "no value of a password field");
            T.Same(Controls(map).Count(c => c.Flag("closesWindow")), 1, "one button closes the window");
            var tops = Controls(map).Where(c => c.Text("role") != "menu").Select(c => Area(c)).Select(r => r.Y + r.Height / 2).ToList();
            T.Is(tops.Zip(tops.Skip(1), (a, b) => b - a).All(d => d > -9), "from top to bottom");
            var name = s.Place("name");
            T.Is(Find(map, "Name") is { } field && Area(field).Has(name.Center.x, name.Center.y), "the right place");
            T.Same(Controls(map).Select(c => c.Int("n")), Enumerable.Range(1, all.Count), "numbers");
            T.Is(!map.ContainsKey("web") && map.Int("pid") > 0, "no page");
            void Nothing(string title, string what)
            {
                s.Say("title " + title);
                foreach (var kind in new[] { "map", "front" })
                {
                    var hidden = s.Core.Ask(kind, new Obj { ["budgetMs"] = 300 });
                    T.Is(hidden.Text("title") == title && hidden.Keys.All(k => k is "re" or "win" or "app" or "program" or "title" || kind == "map" && k is "seq" or "time" or "pid" or "window"), $"{what}, {kind}: {string.Join(" ", hidden.Keys)}");
                }
            }
            Nothing(TestWindow.Title + " private", "a private window");
            s.Core.Refuses = true;
            var asked = s.Core.Asked;
            for (var i = 0; i < 5; i++) Nothing(TestWindow.Title + " two", "no answer yet");
            T.Same(s.Core.Asked, asked + 1, "and asked only once");
            s.Core.Refuses = false;
            // Only a core that has not answered at all leaves it open.
            var rule = s.Core.MayLook;
            s.Core.MayLook = (_, _) => null;
            s.Say("title " + TestWindow.Title + " three");
            T.Is(s.Core.Ask("front") is var open && open.ContainsKey("error") && !open.ContainsKey("title"), "front before the core has said anything: an error");
            s.Core.MayLook = rule;
            s.Say("title " + TestWindow.Title);
        }

        static void Pressing(Stage s)
        {
            Obj Map() => s.Core.Ask("map", new Obj { ["budgetMs"] = 500 });
            var map = Map();
            Obj On(string label) => new() { ["map"] = map.Int("seq"), ["n"] = Find(map, label)?.Int("n") ?? 0 };
            // Windows itself sends input for some of these, so they are looked after like our own events.
            bool Do(string kind, Obj what) { var ok = false; s.Check(); s.Ours(() => ok = s.Core.Ask(kind, what).Flag("ok")); return ok; }
            bool Press(string label) => Do("press", On(label));
            s.Log();
            T.Is(Press("Press me"), "press");
            T.Is(T.Until(1, () => s.Log().Exists(l => l.what == "click Press me")), "it was pressed");
            T.Is(Press("Remember"), "check");
            T.Is(T.Until(1, () => s.Log().Exists(l => l.what == "check True")), "it is checked");
            T.Same(((Obj)s.Core.Ask("refresh", On("Remember"))["control"]!).Text("value"), "on", "refresh");
            Obj Now(string label) => s.Core.Ask("refresh", On(label)).TryGetValue("control", out var c) ? (Obj)c! : new Obj();
            T.Is(!Now("Press me").ContainsKey("selected") && !Now("Press me").ContainsKey("expanded"), "a button has nothing to choose or to open");
            s.Say("choose 1");
            T.Same((Now("Apple").TryGetValue("selected", out var no) ? no : null, Now("Pear").TryGetValue("selected", out var yes) ? yes : null), ((object)false, (object)true), "chosen and not chosen");
            s.Log();
            T.Same(Now("Colour").TryGetValue("expanded", out var closed) ? closed : null, false, "a list that is closed");
            T.Is(Press("Colour"), "open it");
            T.Same(Now("Colour").TryGetValue("expanded", out var opened) ? opened : null, true, "it is open");
            T.Is(Press("Colour") && T.Until(1, () => !Now("Colour").Flag("expanded")), "and closed again");
            T.Is(!Press("Not now"), "a button that is off");
            T.Is(!Press("Name"), "a field is not pressed");
            T.Is(!Press("Pear"), "a row of an old list has to be clicked");
            T.Is(!s.Log().Exists(l => l.what.StartsWith("fruit")), "and it was not touched");
            T.Is(Do("focus", On("Notes")), "focus");
            T.Is(Do("setValue", On("Name").Set("text", "new text")), "set a field");
            T.Same(s.Say("name"), "new text", "it is there");
            T.Is(!Do("setValue", On("Entry").Set("text", "x")), "not a password field");
            // This one has no name of its own, as many old ones.
            T.Is(Do("setValue", On("").Set("text", "50%")), "set a slider");
            T.Same(s.Say("volume"), "100", "half of 200");
            T.Is(!s.Core.Ask("press", new Obj { ["map"] = map.Int("seq"), ["n"] = 999 }).Flag("ok"), "a number that is not there");

            T.Is(Press("File"), "open a menu");
            Obj? open = null;
            T.Is(T.Until(2, () => Find(open = Map(), "New") != null), "its entries are in the map");
            if (open != null && Find(open, "New") is { } item)
            {
                T.Same(item.Text("role"), "menuitem", "an entry");
                T.Same(Find(open, "Close everything")?.Text("menuKey"), "ctrl+shift+w", "its shortcut");
                T.Is(item.Int("n") < (Find(open, "Press me")?.Int("n") ?? 999), "a menu comes first");
                T.Is(Do("press", new Obj { ["map"] = open.Int("seq"), ["n"] = item.Int("n") }), "press the entry");
                T.Is(T.Until(1, () => s.Log().Exists(l => l.what == "menu New")), "it was pressed");
            }
            T.Same(s.Core.Count("person"), 0, "none of this is the person's hand");
            for (var i = 0; i < 4; i++) Map();
            T.Is(!s.Core.Ask("refresh", On("Name")).ContainsKey("control"), "an old map is forgotten");
        }

        static void Pointing(Stage s)
        {
            Obj At(Rect r) => s.Core.Ask("at", new Obj { ["at"] = new[] { r.Center.x, r.Center.y } }).TryGetValue("control", out var c) ? (Obj)c! : new Obj();
            var map = s.Core.Ask("map", new Obj { ["budgetMs"] = 500 });
            var button = At(Area(Find(map, "Press me")!));
            T.Same(Line(button), "button:Press me", "a button");
            T.Same(((Obj)button["place"]!).Text("title"), TestWindow.Title, "with its place");
            T.Is(At(s.Place("password")).Flag("secure"), "a password field");
            T.Is(!button.ContainsKey("n"), "without a number");
            s.Say("title " + TestWindow.Title + " private");
            var hidden = At(s.Place("name"));
            T.Is(hidden.Text("label") == "" && hidden.ContainsKey("place"), "of a private window only the place");
            s.Say("title " + TestWindow.Title);
        }

        // MARK: the window in front

        static string Took(List<double> ms) { ms.Sort(); return $"{ms[ms.Count / 2]:0.0} ms, the slowest of {ms.Count} {ms[ms.Count - 1]:0.0} ms"; }

        static void Fronting(Stage s)
        {
            s.Say("focus name");
            s.Core.Ask("front");
            var times = Enumerable.Range(0, 40).Select(_ => s.Core.Timed("front").ms).ToList();
            // The way through the pretend core is longer than the real one, and on a busy computer it is most of the time.
            var way = Enumerable.Range(0, 40).Select(_ => s.Core.Timed("clipboardCount").ms).ToList();
            T.Note($"  front: {Took(times)}; the way there and back alone {Took(way)}");
            T.Is(times[20] - way[20] < 15, "under 15 ms");
            var f = s.Core.Ask("front");
            T.Same((f.Text("app") != "", f.Text("program")), (true, "handstests.exe"), "program");
            T.Same(((Obj)f["focused"]!).Text("label"), "Name", "focus");
            T.Is(!f.ContainsKey("host"), "no address: not a browser");
            T.Same(Area(new Obj { ["area"] = f["window"] }), Desk.DrawnFrame(s.Window), "where the window is");
            T.Same(f.List("letters"), new object?[] { 0.0, 0.0 }, "an empty field");
            s.Act(Text("abc", true), Text("abc", false), Key(0x10, true), Key(0x25, true), Key(0x25, false), Key(0x10, false));
            T.Same(s.Core.Ask("front").List("letters"), new object?[] { 3.0, 1.0 }, "a field of one line");
            s.Say("clear");
            s.Say("select");
            f = s.Core.Ask("front");
            T.Same(f.List("letters"), new object?[] { 13.0, 3.0 }, "letters and selection");
            s.Say("focus remember");
            T.Is(!s.Core.Ask("front").ContainsKey("letters"), "a box to check has none");
            var asks = Enumerable.Range(0, 40).Select(_ => s.Core.Timed("mayType").ms).ToList();
            T.Note("  mayType: " + Took(asks));
            T.Is(!s.Core.Ask("mayType").Flag("secure"), "typing is allowed");
            s.Say("focus password");
            f = s.Core.Ask("front");
            T.Is(((Obj)f["focused"]!).Flag("secure") && !((Obj)f["focused"]!).ContainsKey("value") && !f.ContainsKey("letters"), "a password field tells nothing");
            T.Is(s.Core.Ask("mayType").Flag("secure"), "no typing into it");
            s.Say("dialog");
            T.Is(T.Until(2, () => s.Core.Ask("front").Text("title").EndsWith("question")), "a dialog");
            f = s.Core.Ask("front");
            T.Same((f.TryGetValue("defaultButton", out var d) ? (Obj)d! : new Obj()).Text("label"), "Send it", "the button that Return presses");
            T.Same((f.TryGetValue("focused", out d) ? (Obj)d! : new Obj()).Text("label"), "Reason", "and what has the focus");
            s.Act(Key(0x1B, true), Key(0x1B, false));
            T.Is(T.Until(1, () => s.Core.Ask("front").Text("title") == TestWindow.Title), "closed");
        }

        static void Dialogs(Stage s)
        {
            Obj Front() => s.Core.Ask("front");
            static string Button(Obj f) => f.TryGetValue("defaultButton", out var d) ? ((Obj)d!).Text("label") : "not told";
            s.Say("focus name");
            T.Is(Front() is var main && main.ContainsKey("focused") && !main.ContainsKey("dialog"), "a main window");
            void With(string kind, bool dialog, Action<Obj>? more = null)
            {
                s.Say("ask " + kind);
                // The first window of WPF takes a while.
                T.Is(T.Until(6, () => Front() is var f && f.Text("title") == Asking.Title && f.ContainsKey("focused")), kind + " is in front");
                Thread.Sleep(100);
                var f = Front();
                T.Same(f.Flag("dialog"), dialog, kind);
                var times = Enumerable.Range(0, 20).Select(_ => s.Core.Timed("front").ms).ToList();
                T.Note($"  {kind}: dialog {f.Flag("dialog")}, default button: {Button(f)}, front {Took(times)}");
                more?.Invoke(f);
                // The box of Windows is not ours to close from inside.
                if (kind == "windows") s.Act(Key(0x1B, true), Key(0x1B, false)); else s.Say("asked close");
                T.Is(T.Until(2, () => Front().Text("title") == TestWindow.Title), kind + " is closed");
            }
            With("windows", true);
            With("forms", true);
            With("forms tool", true);
            With("forms main", false, _ =>
            {
                s.Say("asked inner");
                T.Same(((Obj)Front()["focused"]!).Text("label"), "Inner", "the focus is in a part of the window");
                T.Is(Front().Flag("dialog"), "that calls itself a dialog");
                s.Say("asked reason");
                T.Is(!Front().ContainsKey("dialog"), "and out of it again");
            });
            With("wpf", true);
            With("wpf owned", true);
            // Its field is no window of its own, so its letters come from its text.
            With("wpf main", false, f =>
            {
                T.Same(f.List("letters"), new object?[] { 5.0, 3.0 }, "letters and selection");
                s.Say("asked clear");
                T.Same(Front().List("letters"), new object?[] { 0.0, 0.0 }, "no letters");
            });
        }

        static void Hanging(Stage s)
        {
            s.Say("focus name");
            s.Core.Ask("front");
            s.Say("hang 3000");
            Thread.Sleep(50);
            var times = new List<double>();
            var errors = 0;
            for (var i = 0; i < 20; i++) { var (m, ms) = s.Core.Timed("front"); times.Add(ms); if (m.ContainsKey("error")) errors++; }
            T.Same(errors, 20, "a program that hangs: an error, not a wrong answer");
            T.Note("  front, while the program hangs: " + Took(times));
            T.Is(times[10] < 25, "quick also then");
            var (map, took) = s.Core.Timed("map", new Obj { ["budgetMs"] = 120 });
            T.Is(took < 200 && !map.Flag("complete"), $"map keeps its time: {took:0} ms");
            T.Is(s.Core.Timed("clipboardCount").ms < 20, "nothing else waits");
            s.Say("name");
            T.Is(T.Until(2, () => !s.Core.Ask("front").ContainsKey("error")), "it works again after that");
            T.Is(Controls(s.Core.Ask("map", new Obj { ["budgetMs"] = 500 })).Count > 10, "the map too");
        }

        // MARK: eyes

        static uint Pixel((Obj m, byte[] load, double at) f, int x, int y)
        {
            var size = f.m.Point("size")!.Value;
            var area = f.m.List("area").Cast<double>().ToArray();
            int px = (int)((x - area[0] + 0.5) * size.x / area[2]), py = (int)((y - area[1] + 0.5) * size.y / area[3]);
            return BitConverter.ToUInt32(f.load, (py * size.x + px) * 4);
        }

        const uint Red = 0xFF0000FF, Blue = 0xFFFF0000, Black = 0xFF000000;

        static (Obj m, byte[] load, double at)? Frame(Stage s, double seconds = 2)
        {
            var f = s.Core.Next("frame", seconds);
            if (f != null) s.Core.Tell("seen", new Obj { ["seq"] = f.Value.m.Int("seq") });
            return f;
        }

        static void Seeing(Stage s)
        {
            // All other windows stay black, so that nothing that moves there disturbs the test. Only what lies over the whole screen
            // and can be seen through has to be allowed, or everything would be black.
            s.Core.MayLook = (program, title) => title.StartsWith(TestWindow.Title) ? !title.Contains("private") : program.Contains("overlay") || program == "explorer.exe#desktop";
            var (px, py) = s.Place("patch").Center;
            var (qx, qy) = s.Place("pad").Center;
            // A blinking caret is a change too.
            s.Say("focus remember");
            Thread.Sleep(100);
            var start = Clock.Now;
            s.Core.Ask("eyes", new Obj { ["on"] = true, ["maxSide"] = 1280 });
            if (Frame(s) is not { } f) { T.Is(false, $"a picture; withheld {s.Core.Count("withheld")}, still {s.Core.Count("still")}, failed: {s.Core.Next("eyesFailed", 0)?.m.Text("error")}"); return; }
            T.Note($"  the first picture after {(f.at - start) * 1000:0} ms, {f.m.Point("size")} of {string.Join(",", f.m.List("area"))}, {(f.at - f.m.Number("time")) * 1000:0.0} ms from looking to the core");
            T.Is(!f.m.ContainsKey("dirty"), "the first one says nothing about changes");
            T.Same((Pixel(f, px, py), Pixel(f, qx, qy)), (Red, Blue), "colours at the right places");
            s.Core.Forget("still");
            var still = s.Core.Next("still");
            T.Is(still != null && Clock.Now - still.Value.m.Number("time") < 0.2, "still, with the time");
            var needless = Frame(s, 0.7);
            T.Is(needless == null, "no picture without a change: " + (needless == null ? "" : string.Join(" ", needless.Value.m.List("dirty").Cast<List<object?>>().Select(d => string.Join(",", d)))));
            s.Say("paint on");
            var after = Frame(s);
            T.Is(after != null, "a picture after a change");
            if (after != null)
            {
                var dirty = after.Value.m.List("dirty").Cast<List<object?>>().Select(l => l.Cast<double>().Select(d => (int)d).ToArray()).Select(d => new Rect(d[0], d[1], d[2], d[3])).ToList();
                T.Is(dirty.Count > 0 && dirty.Aggregate((a, b) => a.Or(b)) is var all && all.Has(px, py) && all.Width <= 210 && all.Height <= 110, "only the patch has changed: " + string.Join(" ", dirty));
            }
            // Nobody takes this one, so no other may follow.
            var waiting = s.Core.Next("frame");
            T.Is(waiting != null && s.Core.Next("frame", 0.4) == null, "not two pictures without `seen`");
            s.Core.Tell("seen", new Obj { ["seq"] = waiting?.m.Int("seq") ?? 0 });
            // Another program may need the whole graphics card for a moment, so it has three tries.
            var shots = 0;
            for (var i = 0; i < 3 && shots is not (> 18 and < 45); i++)
            {
                shots = 0;
                for (var end = Clock.Now + 2; Clock.Now < end;) if (Frame(s, 0.5) != null) shots++;
                T.Note($"  {shots / 2.0:0.0} pictures a second while something moves");
            }
            T.Is(shots is > 18 and < 45, "about 15 a second");
            s.Say("paint off");
        }

        static void Hiding(Stage s)
        {
            var (px, py) = s.Place("patch").Center;
            while (Frame(s, 0.3) != null) { }
            T.Is(s.Core.Asked < 60, $"asked about {s.Core.Asked} windows");
            s.Say("title " + TestWindow.Title + " private");
            var f = Frame(s);
            T.Is(f != null && Pixel(f.Value, px, py) == Black, "a private window is black");
            s.Say("title " + TestWindow.Title);
            f = Frame(s);
            T.Is(f != null && Pixel(f.Value, px, py) == Red, "and is seen again");
            T.Same(s.Say("unseen"), "True", "a window of ours can leave the pictures");
            f = Frame(s);
            T.Is(f != null && Pixel(f.Value, px, py) != Red, "it is not in the picture");
            s.Say("seen");
            while (Frame(s, 0.3) != null) { }
        }

        static void Costs(Stage s)
        {
            double Load(double seconds)
            {
                s.Core.Shell.Refresh();
                var (cpu, at) = (s.Core.Shell.TotalProcessorTime.TotalSeconds, Clock.Now);
                while (Clock.Now - at < seconds) Frame(s, 0.05);
                s.Core.Shell.Refresh();
                return (s.Core.Shell.TotalProcessorTime.TotalSeconds - cpu) / (Clock.Now - at) * 100;
            }
            var quiet = Load(3);
            s.Say("paint on");
            var busy = Load(3);
            s.Say("paint off");
            T.Note($"  the shell with eyes on: {quiet:0.0} % of one processor while nothing moves, {busy:0.0} % while a part changes all the time; {s.Core.Shell.WorkingSet64 >> 20} MB");
            s.Core.Ask("eyes", new Obj { ["on"] = false });
            s.Core.Forget("frame");
            s.Core.Ask("eyes", new Obj { ["on"] = true, ["maxSide"] = 640 });
            T.Same(Frame(s)?.m.Point("size"), (640, 360), "another size");
            s.Core.Ask("eyes", new Obj { ["on"] = false });
            s.Core.Forget("frame");
            s.Core.Forget("still");
            Thread.Sleep(200);
            T.Is(s.Core.Count("frame") + s.Core.Count("still") == 0, "off is off");
            T.Is(s.Core.Count("eyesFailed") == 0, "no trouble");
        }

        /// The core has thrown away what it had, so it needs a picture even when nothing has changed.
        static void FirstPictures(Stage s)
        {
            s.Core.MayLook = (program, title) => title.StartsWith(TestWindow.Title) ? !title.Contains("private") : program.Contains("overlay") || program == "explorer.exe#desktop";
            s.Say("focus remember");
            Thread.Sleep(100);
            var last = new byte[0];
            void First(string when)
            {
                var f = Frame(s);
                T.Is(f != null && !f.Value.m.ContainsKey("dirty"), $"a whole picture {when}; withheld {s.Core.Count("withheld")}, still {s.Core.Count("still")}, failed {s.Core.Count("eyesFailed")}");
                if (f != null) last = f.Value.load;
                s.Core.Forget("still");
                T.Is(s.Core.Next("still") != null, "then nothing changes");
            }
            var on = new Obj { ["on"] = true, ["maxSide"] = 640 };
            s.Core.Ask("eyes", on);
            First("after the start");
            s.Core.Ask("eyes", on);
            First("after another start");
            s.Core.Ask("eyes", new Obj { ["on"] = false });
            s.Core.Forget("frame");
            s.Core.Ask("eyes", on);
            First("after off and on");

            s.Say("title " + TestWindow.Title + " private");
            while (Frame(s, 0.5) is { } black) last = black.load;
            var before = last;
            s.Core.Forget("withheld");
            // While a private window moves there are no pictures, and then it stands where it was.
            s.Say("move 230");
            T.Is(s.Core.Next("withheld") != null, "withheld");
            s.Say("move 200");
            First("after withheld");
            T.Is(last.SequenceEqual(before), "the same picture as before");
            s.Core.Ask("eyes", new Obj { ["on"] = false });
            s.Say("title " + TestWindow.Title);
        }

        // MARK: real programs, only looked at. Numbers and nothing else are written down.

        static void Measure(Stage s, string what)
        {
            s.Core.MayLook = (_, _) => true;
            s.Core.Tell("map", new Obj { ["budgetMs"] = 1000 });
            Thread.Sleep(1200);
            var maps = Enumerable.Range(0, 8).Select(_ => s.Core.Timed("map", new Obj { ["budgetMs"] = 120 })).ToList();
            var last = maps[maps.Count - 1].m;
            T.Note($"  {what}: {Controls(last).Count} controls, complete {last.Flag("complete")}, made of pages {last.Flag("web")}, map {Took(maps.Select(m => m.ms).ToList())}");
            var fronts = Enumerable.Range(0, 40).Select(_ => s.Core.Timed("front")).ToList();
            T.Note($"  {what}: front {Took(fronts.Select(f => f.ms).ToList())}; errors {fronts.Count(f => f.m.ContainsKey("error"))}, focus {fronts.Count(f => f.m.ContainsKey("focused"))}, letters {fronts.Count(f => f.m.ContainsKey("letters"))}, dialog {fronts.Count(f => f.m.Flag("dialog"))}, host known {fronts.Count(f => f.m.ContainsKey("host"))} of 40");
            T.Is(maps.All(m => m.ms < 250), $"{what}: maps in time");
        }

        static void RealWindows()
        {
            using var s = new Stage(window: false);
            var front = Desk.Front();
            var program = front == IntPtr.Zero ? "" : Desk.ProgramOf(front);
            Measure(s, Browsers.Is(program) ? "the browser in front" : "the program in front");
            var windows = Desk.Shown();
            // A browser that is open behind it, read by its window without bringing it to the front.
            if (windows.Find(w => Browsers.Is(w.Program) && w.Title != "") is { } browser)
            {
                var lane = new Lane("test.browser");
                var times = new List<double>();
                var (count, pages, empty, whole) = (0, 0, 0, false);
                var (own, same, asked1) = (0, 0, 0.0);
                for (var i = 0; i < 9; i++)
                {
                    var from = Clock.Now;
                    lane.Run(2, r =>
                    {
                        r.Uia.ElementFromHandleBuildCache(browser.Handle, r.All, out var root);
                        var walker = new Walker(r, Clock.Now + 1.5);
                        walker.Add(root, Layer.Window, browser.Drawn);
                        walker.Run();
                        var kept = Arrange.Do(walker.Found, Walker.MostControls, out _);
                        count = kept.Count;
                        own = kept.Count(e => !e.InPage);
                        // The question for a single control must say the same as the walk.
                        var begun = Clock.Now;
                        if (i == 8) same = kept.Count(e => r.IsOutsideOfPages(e.Node) == !e.InPage);
                        asked1 = (Clock.Now - begun) * 1000 / Math.Max(count, 1);
                        (pages, empty, whole) = (walker.Pages, walker.EmptyPages, walker.Complete);
                        return true;
                    }, out _);
                    // The first one wakes the browser up.
                    if (i == 0) { T.Note($"  the browser behind, first time {(Clock.Now - from) * 1000:0} ms"); Thread.Sleep(1000); }
                    else if (i < 8) times.Add((Clock.Now - from) * 1000);
                }
                T.Note($"  {own} of them are the browser's own; asked one by one the same for {same}, {asked1:0.00} ms each");
                var asked = Clock.Now;
                lane.Run(2, r => Pages.Host(r, browser.Handle), out var site);
                T.Note($"  the browser behind: {count} controls, {pages} pages ({empty} empty), complete {whole}, {Took(times)}; address: {(site == null ? "not known" : site == "" ? "a page of no site" : "a site")}, {(Clock.Now - asked) * 1000:0.0} ms");
            }
            else T.Note("  no browser is open");
            var start = Clock.Now;
            for (var i = 0; i < 50; i++) Desk.Shown(away: true);
            T.Note($"  {windows.Count} windows, listed in {(Clock.Now - start) * 20:0.00} ms; classes of the Explorer among them: {string.Join(" ", windows.Where(w => w.Program.StartsWith("explorer")).Select(w => w.Class).Distinct())}");
        }

        static void Notepad()
        {
            if (Process.GetProcessesByName("notepad").Length > 0) { T.Note("  left out: Notepad is already open, and it is not ours"); return; }
            using var s = new Stage(window: false);
            var before = Native.GetForegroundWindow();
            var app = s.Core.Ask("findApp", new Obj { ["name"] = "notepad" }).TryGetValue("app", out var a) ? (Obj)a! : new Obj();
            T.Same(app.Text("program"), "notepad.exe", "found");
            var id = new Obj { ["app"] = app.Text("id") };
            var start = Clock.Now;
            var answer = new Obj();
            s.Ours(() => answer = s.Core.Ask("activate", id));
            T.Same(answer.Text("error"), "", "activate");
            try
            {
                T.Is(T.Until(8, () => s.Core.Ask("isFront", id).Flag("ok")), "started, and in front");
                T.Note($"  in front after {(Clock.Now - start) * 1000:0} ms; {Process.GetProcessesByName("notepad").Length} processes, windows: {string.Join(" ", Desk.Shown(away: true).Where(w => w.Program == "notepad.exe").Select(w => w.Class + (w.Away ? " away" : "")))}; in front: {Desk.ProgramOf(Native.GetForegroundWindow())}");
                if (!s.Core.Ask("isFront", id).Flag("ok")) return;
                Thread.Sleep(700);
                s.Ours(() => { });
                Measure(s, "Notepad");
                // Back to the window of before by its name in the Start menu is not possible for every one, so directly.
                s.Ours(() => { Native.SetForegroundWindow(before); Thread.Sleep(300); s.Core.Ask("activate", id); });
                T.Is(T.Until(2, () => s.Core.Ask("isFront", id).Flag("ok")), "brought back to the front");
            }
            finally
            {
                foreach (var p in Process.GetProcessesByName("notepad"))
                {
                    p.CloseMainWindow();
                    if (!p.WaitForExit(2500)) p.Kill();
                }
                Thread.Sleep(200);
                T.Is(T.Until(1, () => Native.GetForegroundWindow() == before) || Native.SetForegroundWindow(before), "the window from before is in front again");
            }
        }
    }
}
