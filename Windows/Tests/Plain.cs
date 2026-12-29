using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;

namespace HandsFlight.Tests
{
    /// What needs no desktop.
    static unsafe class Plain
    {
        public static void Run()
        {
            var chosen = PersonsSettings();
            WindowTests.Run();
            T.Case("messages: numbers, letters and areas", JsonText);
            T.Case("messages: broken ones", JsonBroken);
            T.Case("link: both ways, with bytes, in any order", LinkWorks);
            T.Case("link: a wrong head ends it, and open questions get an answer", LinkEnds);
            T.Case("the person's hand", Hand);
            T.Case("fields and pages", Fields);
            T.Case("places on the screen", Places);
            T.Case("stop: count and resume", Stops);
            T.Case("typing: no answer about a password field is no \"no\"", SlowPrograms);
            T.Case("hands: no press without a window, and no letter after a stop", Letters);
            T.Case("hands: the pill steps aside for a press", ThePillStepsAside);
            T.Case("front: a slow program is waited for, a quick one is not", SlowFront);
            T.Case("eyes: whatever goes wrong while looking is told", EyesGoOn);
            T.Case("words: cleaning and cutting", CleanWords);
            T.Case("words: secret fields", Secrets);
            T.Case("words: menu keys and sliders", MenuKeys);
            T.Case("the address of a page", Hosts);
            T.Case("names of the Explorer", Explorer);
            T.Case("finding programs", Names);
            T.Case("rights", () => { var kind = Keys.Elevation(); T.Is(kind is 1 or 2 or 3, "known"); T.Same(Keys.HasFullRights(), kind == 2, "full"); T.Note($"  kind of rights here: {kind}"); });
            T.Case("the real names of files", FileTests.Disk);
            T.Case("private windows: asked once, private until answered", Asking);
            T.Case("private windows: the black areas", Veils);
            T.Case("pictures: smaller, but the same light", Shrinking);
            T.Case("pictures: real changes only", Changes);
            T.Case("pictures: JPEG", Jpegs);
            T.Case("pictures: from the graphics card, in parts", Cards);
            T.Case("sound: tones stay, others go", Tones);
            T.Case("sound: forms, pieces and time", Pieces);
            T.Case("sound: what a microphone says about itself", MicForms);
            T.Case("sound: a driver that hangs holds nothing up", StuckDriver);
            T.Case("clipboard: keep and put back", Clipboard);
            T.Case("a thread that hangs is left behind", Lanes);
            T.Case("the next thread is ready before it is needed", NextLane);
            T.Case("programs of this computer", Programs);
            T.Case("shell: starts, answers and ends with the core", ShellTalks);
            T.Case("shell: another version of the messages", ShellRefuses);
            T.Case("shell: the person's clipboard comes back when the core dies", PasteCutOff);
            T.Case("shell: takes the core along when it ends", ShellDies);
            T.Case("shell: a core that is missing or cannot run is said", NoCore);
            T.Case("shell: a Windows that is too old", () =>
            {
                foreach (var (build, old) in new[] { (17763, true), (18363, true), (19041, false), (19045, false), (26200, false) }) T.Same(HandsFlight.Program.IsTooOld(new Version(10, 0, build, 0)), old, "build " + build);
                T.Is(HandsFlight.Program.IsTooOld(new Version(6, 3, 9600)), "Windows 8.1");
                T.Is(!HandsFlight.Program.IsTooOld(Environment.OSVersion.Version), "this one: " + Environment.OSVersion.Version);
            });
            T.Case("the person's own settings are as before", () => T.Same(PersonsSettings(), chosen, "files"));
        }

        /// Tests start the real program, and that must not write over what somebody has chosen on this computer.
        public static string PersonsSettings()
        {
            var folder = new DirectoryInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HandsFlight"));
            return folder.Exists ? string.Join(" ", folder.GetFiles().OrderBy(f => f.Name).Select(f => $"{f.Name} {f.Length} {f.LastWriteTimeUtc.Ticks}")) : "none";
        }

        // MARK: messages

        static void JsonText()
        {
            var o = new Obj { ["s"] = "a\"b\\c\n\u0001é😀", ["n"] = 12.5, ["i"] = 7L, ["b"] = true, ["r"] = new Rect(-1, 2, 3, 4), ["l"] = new List<object?> { 1, null, "x" }, ["o"] = new Obj { ["in"] = 1 } };
            var bytes = Json.Bytes(o);
            var back = Json.Read(bytes, bytes.Length);
            T.Same(back.Text("s"), "a\"b\\c\n\u0001é😀", "text");
            T.Same(back.Number("n"), 12.5, "number");
            T.Same(back.Int("i"), 7, "whole number");
            T.Is(back.Flag("b"), "flag");
            T.Same(back.List("r"), new object?[] { -1.0, 2.0, 3.0, 4.0 }, "area");
            T.Same(back.List("l").Count, 3, "list");
            T.Same(((Obj)back["o"]!).Int("in"), 1, "object inside");
            bytes = Encoding.UTF8.GetBytes(" {\"a\":-1.5e3,\"u\":\"\\u00e9\\ud83d\\ude00\\/\",\"x\":{},\"y\":[] } ");
            var small = Json.Read(bytes, bytes.Length);
            T.Same(small.Number("a"), -1500.0, "exponent");
            T.Same(small.Text("u"), "é😀/", "escaped letters");
            bytes = Json.Bytes(new Obj { ["s"] = "a\uD83Db" });
            T.Same(Json.Read(bytes, bytes.Length).Text("s"), "a\uFFFDb", "half a letter, as some titles have it");
            T.Same(new Obj().Put("a", "").Put("b", false).Put("c", null).Count, 0, "empty things are not sent");
            var old = Thread.CurrentThread.CurrentCulture;
            Thread.CurrentThread.CurrentCulture = new System.Globalization.CultureInfo("de-DE");
            T.Same(Encoding.UTF8.GetString(Json.Bytes(new Obj { ["n"] = 1.5 })), "{\"n\":1.5}", "a point, also in German");
            Thread.CurrentThread.CurrentCulture = old;
        }

        static void JsonBroken()
        {
            foreach (var s in new[] { "", "{", "[]", "{\"a\"}", "{\"a\":}", "{\"a\":1,}", "{\"a\":1}x", "{\"a\":tru}", "{\"a\":\"\\q\"}", "{\"a\":\"", "nul", string.Concat(Enumerable.Repeat("{\"a\":", 100)) })
            {
                var b = Encoding.UTF8.GetBytes(s);
                var thrown = false;
                try { Json.Read(b, b.Length); } catch (FormatException) { thrown = true; }
                T.Is(thrown, "refused: " + s.Substring(0, Math.Min(s.Length, 12)));
            }
        }

        static (Link a, Link b) Pair()
        {
            Stream aIn = Half(out var bOut), bIn = Half(out var aOut);
            return (new Link(aIn, aOut), new Link(bIn, bOut));
        }

        static Stream Half(out Stream write)
        {
            var server = new System.IO.Pipes.AnonymousPipeServerStream(System.IO.Pipes.PipeDirection.In);
            write = new System.IO.Pipes.AnonymousPipeClientStream(System.IO.Pipes.PipeDirection.Out, server.ClientSafePipeHandle);
            return server;
        }

        static void LinkWorks()
        {
            var (a, b) = Pair();
            var got = new List<(string, int, byte)>();
            var open = new Stack<(object, int)>();
            b.Received = (m, load) =>
            {
                lock (got) got.Add((m.Text("k"), load.Count, load.Count > 0 ? load.Data[load.Count - 1] : (byte)0));
                if (m.Text("k") != "ask") return;
                // The first question is answered last, from another thread.
                open.Push((m["id"]!, m.Int("n")));
                if (open.Count == 3) ThreadPool.QueueUserWorkItem(_ => { foreach (var (id, n) in open) b.Answer(id, new Obj { ["n"] = n }); });
            };
            a.Start(); b.Start();
            var big = new byte[5_000_000];
            big[big.Length - 1] = 42;
            a.Tell("frame", new Obj { ["seq"] = 1 }, new Load(big));
            var order = new List<int>();
            for (var i = 0; i < 3; i++)
            {
                var asked = i;
                a.Ask("ask", new Obj { ["n"] = i }, m => { lock (order) order.Add(m!.Int("n") == asked ? asked : -1); });
            }
            T.Is(T.Until(10, () => { lock (order) return order.Count == 3; }), "three answers");
            T.Same(order, new[] { 2, 1, 0 }, "each question gets its own answer");
            T.Same(got[0], ("frame", 5_000_000, (byte)42), "bytes");
            a.Close();

            // All of this waits when the stop comes.
            string Order(params string[] kinds)
            {
                var (from, to) = Pair();
                var told = new List<string>();
                to.Received = (m, _) => { lock (told) told.Add(m.Text("k")); };
                foreach (var kind in kinds) from.Tell(kind, first: kind == "stopped");
                from.Start(); to.Start();
                T.Until(2, () => { lock (told) return told.Count == kinds.Length; });
                from.Close();
                lock (told) return string.Join(" ", told);
            }
            T.Same(Order("frame", "sound", "stopped"), "stopped frame sound", "a stop goes first");
            T.Same(Order("frame", "session", "do", "sound", "stopped", "do"), "frame session do stopped sound do", "but never before what the person asked for");
        }

        static void LinkEnds()
        {
            var input = Half(out var evil);
            var link = new Link(input, new MemoryStream());
            var ends = 0;
            var answers = new List<Obj?>();
            link.Ended = _ => Interlocked.Increment(ref ends);
            link.Ask("mayLook", new Obj(), a => { lock (answers) answers.Add(a); });
            link.Start();
            evil.Write(BitConverter.GetBytes(9 << 20), 0, 4);
            evil.Write(BitConverter.GetBytes(0), 0, 4);
            evil.Flush();
            T.Is(T.Until(2, () => ends == 1), "ended");
            T.Is(T.Until(1, () => { lock (answers) return answers.Count == 1; }) && answers[0] == null, "the open question is closed");
            link.Ask("mayLook", new Obj(), a => { lock (answers) answers.Add(a); });
            T.Is(T.Until(1, () => { lock (answers) return answers.Count == 2; }), "a question after the end is closed too");
            link.Close();
            T.Same(ends, 1, "it ends once");
        }

        // MARK: hands

        static void Hand()
        {
            var j = Judge.New();
            T.Is(j.Of(Sort.Button, true, 1) == null, "our own click");
            T.Same(j.Of(Sort.Button, false, 1)?.Did, "click", "click");
            T.Is(j.Of(Sort.Key, false, 1.1, 65) == null, "not again so soon");
            T.Same(j.Of(Sort.Wheel, false, 1.5)?.Did, "scroll", "wheel");
            T.Is(j.Of(Sort.Key, false, 5, Judge.Escape)?.EscapeTwice == false, "Esc once");
            T.Is(j.Of(Sort.Key, false, 5.2, Judge.Escape, repeated: true)?.EscapeTwice != true, "Esc held down");
            T.Is(j.Of(Sort.Key, true, 5.3, Judge.Escape) == null, "our own Esc");
            T.Is(j.Of(Sort.Key, false, 5.9, Judge.Escape)?.EscapeTwice == true, "Esc twice");
            T.Is(j.Of(Sort.Key, false, 6.2, Judge.Escape)?.EscapeTwice != true, "a third one begins anew");
            T.Is(j.Of(Sort.Key, false, 7.4, Judge.Escape)?.EscapeTwice != true, "too slow");

            j = Judge.New();
            T.Is(j.Of(Sort.Move, false, 1, x: 5) == null, "a shaking desk");
            T.Same(j.Of(Sort.Move, false, 1.05, x: 8)?.Did, "move", "a hand");
            j = Judge.New();
            Touch? drift = null;
            for (var i = 0; i < 100; i++) drift ??= j.Of(Sort.Move, false, 1 + i * 0.1, x: 1);
            T.Is(drift == null, "a worn mouse that drifts");

            // A hand that moves 5 pixels every 10 ms.
            j = Judge.New();
            var told = new List<(double at, double far)>();
            for (var i = 1; i <= 100; i++) if (j.Of(Sort.Move, false, 1 + i * 0.01, x: 5) is { } t) told.Add((i * 0.01, t.Far));
            T.Same(told.Select(t => t.far).Take(4), new double[] { 15, 30, 60, 120 }, "at once, and each time it has gone twice as far");
            T.Is(told.Skip(1).Zip(told, (b, a) => b.far >= a.far * 2 || b.at - a.at >= 0.3).All(x => x) && told.Last().at > 0.7, "later every 0.3 s: " + string.Join(" ", told));
            T.Same(j.Of(Sort.Move, false, 2.4, x: 13)?.Far, 13, "after a pause it begins anew");
            T.Same(j.Of(Sort.Key, false, 2.41, 65)?.Did, "key", "a movement does not hold back a key");
            T.Is(j.Of(Sort.Button, false, 2.7) == null && j.Of(Sort.Button, false, 2.72)?.Did == "click", "clicks, keys and the wheel share their 0.3 s");
            j = Judge.New();
            T.Is(j.Of(Sort.Move, false, 1, x: 23, scale: 2) == null, "a screen at 200 %: 23 of its pixels are not 12");
            T.Same(j.Of(Sort.Move, false, 1.01, x: 1, scale: 2)?.Far, 12, "24 are");
        }

        static void Fields()
        {
            foreach (var type in new[] { "Edit", "WindowsForms10.EDIT.app.0.141b42a_r6_ad1", "RICHEDIT50W", "RichEditD2DPT", "TEdit" }) T.Is(ControlMap.IsWindowsField(type), type);
            foreach (var type in new[] { "VsTextEditPane", "Chrome_WidgetWin_1", "Scintilla", "EditorWindow", "" }) T.Is(!ControlMap.IsWindowsField(type), "no field of Windows: " + type);
            var window = new Rect(0, 0, 1000, 1000);
            T.Is(Browsers.IsMadeOfPages("Chrome_WidgetWin_1", window, 0) && Browsers.IsMadeOfPages("MozillaWindowClass", window, 0), "the window of a browser");
            T.Is(Browsers.IsMadeOfPages("TeamsWebView", window, 900_000), "a page fills the window");
            T.Is(!Browsers.IsMadeOfPages("Notepad", window, 0) && !Browsers.IsMadeOfPages("XLMAIN", window, 200_000), "no page, or a small one at the side");
            T.Is(!Browsers.IsMadeOfPages("#32770", window, 0), "the question for a file, also when a browser asks it");
        }

        static void Places()
        {
            // Windows turns the number back into a pixel by cutting. Both ways of doing it must give the same pixel.
            foreach (var size in new[] { 1, 800, 1366, 1920, 2560, 3840, 5760, 7680, 12288 })
            {
                var good = true;
                for (var x = 0; x < size; x++) { var n = Hands.Scaled(x, size); good &= (long)n * size / 65536 == x && n is >= 0 and <= 65535; }
                T.Is(good, "every pixel of " + size);
            }
            T.Same(Hands.Scaled(-5, 100), Hands.Scaled(0, 100), "left of the screen");
            T.Same(Hands.Scaled(500, 100), Hands.Scaled(99, 100), "right of the screen");
            T.Same(Hands.WheelUnits(100), 120, "one notch");
            T.Same(Hands.WheelUnits(-50), -60, "half a notch back");
            T.Is(Keys.IsExtended(0x2E) && Keys.IsExtended(0x25) && !Keys.IsExtended(0x41) && !Keys.IsExtended(0x0D), "extended keys");
            // With whatever keyboard this computer has: the letters are where they are on every one that a shortcut can use.
            T.Same(Keys.Stroke("s")?.shift, false, "s");
            T.Same(Keys.Stroke("S")?.shift, true, "S");
            T.Same(Keys.Stroke("☃"), null, "a sign that no keyboard has");
            T.Same(Keys.Stroke("ab"), null, "two letters");
            var here = Keys.Layout();
            T.Same((Keys.Typed('s', here, false)?.shift, Keys.Typed('S', here, false)?.shift), ((bool?)false, (bool?)true), "typed as a person does");
            T.Same((Keys.Typed('s', here, true)?.shift, Keys.Typed('S', here, true)?.shift, Keys.Typed('1', here, true)?.shift), ((bool?)true, (bool?)false, Keys.Typed('1', here, false)?.shift), "with Caps Lock on");
            T.Is(Keys.Typed('☃', here, false) == null, "no key for that");
        }

        static void Stops()
        {
            var h = new Hands();
            T.Is(!h.Blocked, "free at the start");
            h.Block();
            T.Is(h.Blocked, "blocked at once");
            h.Resume(0);
            T.Is(h.Blocked, "a core that has not seen the stop");
            h.Block();
            h.Resume(1);
            T.Is(h.Blocked, "a second stop is on its way");
            h.Resume(2);
            T.Is(!h.Blocked, "seen both");
            h.Release();
            T.Is(h.Blocked, "release blocks too");
            h.Resume(2);
            T.Is(!h.Blocked, "and resume opens");
            var before = h.LastEvent;
            h.Block();
            h.Input(new List<object?> { new Obj { ["t"] = "key", ["vk"] = 0x87, ["down"] = true } }, null, out _);
            T.Is(!h.Nudge() && h.LastEvent == before, "nothing goes out");
        }

        static void SlowPrograms()
        {
            var lane = new Lane<int>("test.password", () => 0, ApartmentState.MTA);
            bool? Ask(bool classic, bool hung, int ms, bool? says, out string said)
            {
                said = "";
                try { return ControlMap.Secret(classic, hung, lane, _ => { Thread.Sleep(ms); return says; }); }
                catch (Refusal e) { said = e.Message; return null; }
            }
            T.Same(Ask(true, true, 0, null, out _), (bool?)true, "a password field of Windows says so itself");
            T.Is(Ask(false, false, 0, true, out _) == true && Ask(false, false, 0, false, out _) == false, "the answer of the program");
            var start = Clock.Now;
            Ask(false, false, 0, false, out _);
            T.Is(Clock.Now - start < 0.1, "a quick one is not waited for");
            T.Is(Ask(false, false, 150, false, out _) == false, "an answer after 150 ms counts");
            start = Clock.Now;
            Ask(false, false, 3000, false, out var said);
            T.Same(said, ControlMap.Slow, "none at all");
            T.Is(Clock.Now - start < 0.8, "and it is given up before the core stops waiting");
            Ask(false, false, 0, null, out said);
            T.Same(said, ControlMap.Slow, "a program that cannot say");
            Ask(false, true, 0, false, out said);
            T.Same(said, ControlMap.Slow, "a program that hangs");
        }

        static void SlowFront()
        {
            var lane = new Lane<int>("test.front", () => 0, ApartmentState.MTA);
            bool Ask(int ms, out string answer) => ControlMap.Patient(lane, _ => { Thread.Sleep(ms); return "the field"; }, out answer);
            var start = Clock.Now;
            T.Is(Ask(0, out var quick) && quick == "the field" && Clock.Now - start < 0.1, "a quick one is not waited for");
            T.Is(Ask(150, out var slow) && slow == "the field", "an answer after 150 ms counts");
            start = Clock.Now;
            T.Is(!Ask(3000, out _), "none at all");
            T.Is(Clock.Now - start < 0.8, "and it is given up before the core stops waiting");
        }

        static void EyesGoOn()
        {
            var said = new MemoryStream();
            using var quiet = new System.IO.Pipes.AnonymousPipeServerStream(System.IO.Pipes.PipeDirection.In);
            var link = new Link(quiet, said);
            link.Start();
            var looks = 0;
            var eyes = new Eyes(link, null!, () => false) { LookInstead = () => { Interlocked.Increment(ref looks); throw new InvalidOperationException("a fault of ours"); } };
            eyes.Start(640);
            Thread.Sleep(2800);
            eyes.Dispose();
            T.Is(Volatile.Read(ref looks) > 2, "it goes on looking");
            var text = Encoding.UTF8.GetString(said.ToArray());
            T.Is(text.Contains("eyesFailed") && text.Contains("a fault of ours"), "and the core is told: " + text);
        }

        static void Letters()
        {
            var window = (IntPtr)7;
            var (h, sent) = (new Hands(), new List<INPUT>());
            var asked = 0;
            h.Focus = () => window;
            h.Taken = _ => { asked++; return true; };
            h.Sink = events => sent.AddRange(events);
            foreach (var press in new[] { new Obj { ["t"] = "key", ["vk"] = 0x87, ["down"] = true }, new Obj { ["t"] = "text", ["s"] = "a", ["down"] = true }, new Obj { ["t"] = "down", ["b"] = "left" } })
                T.Same(h.Input(new List<object?> { press }, null, out _), Hands.Moved, "no window: " + press.Text("t"));
            T.Same(sent.Count, 0, "nothing went out");
            T.Is(h.Input(new List<object?> { new Obj { ["t"] = "up", ["b"] = "left" }, new Obj { ["t"] = "key", ["vk"] = 0x87 } }, null, out _) == null, "letting go needs none");

            // A letter with its key: held together, let go in the other order, and an accent key shows its sign with a space.
            List<string> Went(Hands of, params Obj[] events)
            {
                var all = new List<string>();
                of.Sink = e => all.AddRange(e.Select(i => (i.ki.wVk == 0 ? "'" + (char)i.ki.wScan : i.ki.wVk.ToString("X")) + ((i.ki.dwFlags & 2) != 0 ? "-" : "+")));
                T.Is(of.Input(events.ToList<object?>(), window, out var n) == null && n == 1, "one letter");
                return all;
            }
            Obj One(bool down) => new() { ["t"] = "text", ["s"] = "q", ["down"] = down, ["key"] = true };
            var typist = new Hands { Focus = () => window, Taken = _ => true };
            foreach (var (stroke, keys) in new ((int, bool, bool, bool)?, string)[] { ((0x51, false, false, false), "51+ 51-"), ((0x51, true, false, false), "10+ 51+ 51- 10-"),
                ((0x51, true, true, false), "10+ A5+ 51+ 51- A5- 10-"), ((0xDE, true, false, true), "10+ DE+ DE- 10- 20+ 20-"), (null, "'q+ 'q-") })
            {
                typist.Strokes = _ => stroke;
                T.Same(string.Join(" ", Went(typist, One(true), One(false))), keys, "keys of a letter");
                T.Is(!typist.HoldsSince(double.MaxValue), "nothing stays down");
            }

            // A stop in the middle of a word, asked for while the letters go out.
            h.Sink = events => { sent.AddRange(events); if (sent.Count == 5) h.Block(); };
            var why = h.Input(new List<object?> { new Obj { ["t"] = "text", ["s"] = "abcdefgh", ["down"] = true } }, window, out var letters);
            T.Same((why, letters, sent.Count), (Hands.Stopped, 3, 6), "no letter after the third");
            T.Same(asked, 3, "asked before each letter whether the one before was taken");

            // A window that is busy gets a moment, and a stop does not wait for it.
            Obj Word() => new() { ["t"] = "text", ["s"] = "ab", ["down"] = true };
            var slow = new Hands { Focus = () => window };
            var (went, busy) = (new List<int>(), 0);
            slow.Sink = _ => went.Add(busy);
            slow.Taken = _ => ++busy % 4 == 0;
            T.Is(slow.Input(new List<object?> { Word() }, window, out _) == null, "written");
            T.Same(went, new[] { 4, 4, 8 }, "each letter only after the window had time");
            slow.Taken = _ => { Thread.Sleep(20); return false; };
            var start = Clock.Now;
            T.Is(slow.Input(new List<object?> { Word() }, window, out letters) == null && letters == 2, "one that never answers gets the text all the same");
            T.Is(Clock.Now - start is > 0.3 and < 0.7, $"after one wait for the whole word: {(Clock.Now - start) * 1000:0} ms");
            start = Clock.Now;
            for (var i = 0; i < 5; i++) slow.Input(new List<object?> { Word() }, window, out _);
            T.Is(Clock.Now - start < 0.3, $"and is not waited for again: five more words in {(Clock.Now - start) * 1000:0} ms");
            (busy, slow.Taken) = (0, _ => ++busy % 4 == 0);
            went.Clear();
            for (var i = 0; i < 5; i++) slow.Input(new List<object?> { Word() }, window, out _);
            T.Same(string.Join(" ", went), "1 1 1 2 2 2 3 3 3 4 4 8 12 12 16", "until it answers");
            slow.Taken = _ => { slow.Block(); return false; };
            T.Same((slow.Input(new List<object?> { Word() }, window, out letters), letters), (Hands.Stopped, 0), "a stop during the wait");
        }

        /// The pill lies over something that has to be pressed.
        static void ThePillStepsAside()
        {
            var window = (IntPtr)7;
            var (h, order) = (new Hands(), new List<string>());
            var aside = false;
            h.Focus = () => window;
            h.IsOurs = (x, y) => x < 100;
            h.StepAside = () => { aside = true; order.Add("aside"); };
            h.Hits = (_, x, _) => x >= 100 || aside;
            h.Sink = _ => order.Add("sent");
            Obj Mouse(string t, int x) => new() { ["t"] = t, ["b"] = "left", ["at"] = new List<object?> { (double)x, 5.0 }, ["by"] = new List<object?> { 0.0, -100.0 } };
            string? Send(params Obj[] events) => h.Input(events.Cast<object?>().ToList(), window, out _);

            T.Same(Send(Mouse("down", 300), Mouse("up", 300)), null, "somewhere else");
            T.Is(!aside, "the pill stays as it is");
            order.Clear();
            T.Same(Send(Mouse("down", 50), Mouse("up", 50)), null, "below the pill");
            T.Same(order[0], "aside", "first aside, then the press");
            T.Same(order.FindAll(o => o == "aside").Count, 1, "once for both");
            order.Clear();
            Send(Mouse("scroll", 50));
            T.Same(order[0], "aside", "the wheel too");
            order.Clear();
            Send(new Obj { ["t"] = "text", ["s"] = "a", ["down"] = true }, new Obj { ["t"] = "text", ["s"] = "a" });
            T.Is(!order.Contains("aside"), "not for a letter");
            order.Clear();
            h.Block();
            T.Same(Send(Mouse("down", 50)), Hands.Stopped, "after a stop");
            T.Same(order.Count, 0, "the pill stays, so that it can be clicked");
        }

        static void StuckDriver()
        {
            using var free = new ManualResetEvent(false);
            var mic = new Mic(_ => free.WaitOne(), 300);
            var start = Clock.Now;
            var said = "";
            try { mic.Start(); } catch (Refusal e) { said = e.Message; }
            T.Same(said, Mic.NoAnswer, "given up");
            T.Is(Clock.Now - start < 1.5, "in time");
            start = Clock.Now;
            mic.Dispose();
            T.Is(Clock.Now - start < 0.5, "and Quit does not wait");

            // Quit while a start is still waiting.
            mic = new Mic(_ => free.WaitOne(), 20_000);
            var starting = new Thread(() => { try { mic.Start(); } catch (Refusal) { } }) { IsBackground = true };
            starting.Start();
            Thread.Sleep(100);
            start = Clock.Now;
            mic.Dispose();
            T.Is(Clock.Now - start < 0.5 && starting.Join(1000), "Quit is not held up by a start that waits");
            free.Set();

            // A driver that fails in a way of its own.
            mic = new Mic(_ => throw new InvalidOperationException("a driver"), 2000);
            said = "";
            try { mic.Start(); } catch (Refusal e) { said = e.Message; }
            T.Is(said.StartsWith("The microphone does not start"), "said, not the end of the program: " + said);
            mic.Dispose();
        }

        // MARK: words

        static void CleanWords()
        {
            T.Same(Words.Clean("  a\r\n b\u202E\u200Bc\t "), "a b c", "one line");
            T.Same(Words.Clean("க்\u200Dஷ"), "க்\u200Dஷ", "joiners stay");
            T.Same(Words.Clean(null), "", "nothing");
            T.Same(Words.Cut(new string('x', 200)).Length, 80, "80 letters");
            var tamil = string.Concat(Enumerable.Repeat("கி", 100));
            T.Same(Words.Cut(tamil).Length, 160, "a letter with its sign is one");
            var faces = string.Concat(Enumerable.Repeat("😀", 100));
            T.Is(Words.Cut(faces).Length == 160 && !char.IsHighSurrogate(Words.Cut(faces).Last()), "no half letters");
        }

        static void Secrets()
        {
            foreach (var s in new[] { "Password", "Enter PIN", "CVV", "One-time code", "api_key", "கடவுச்சொல்", "Security code", "OTP:" }) T.Is(Words.SoundsSecret(s), s);
            foreach (var s in new[] { "PIN code", "Search", "Spinning", "Shopping", "Name", "Company", "" }) T.Is(!Words.SoundsSecret(s), "not: " + s);
        }

        static void MenuKeys()
        {
            T.Same(Words.MenuKey("Ctrl+Shift+W"), "ctrl+shift+w", "small letters");
            T.Same(Words.MenuKey("Shift+Ctrl+W, Ctrl+F4"), "ctrl+shift+w", "in our order, only the first");
            T.Same(Words.MenuKey("Alt+F4"), "alt+f4", "Alt");
            T.Same(Words.MenuKey("Strg+Entf"), "ctrl+delete", "German");
            T.Same(Words.MenuKey("F5"), "f5", "alone");
            T.Same(Words.MenuKey("n"), "", "an access key");
            T.Same(Words.MenuKey("Press and hold for more"), "", "a sentence");
            T.Same(Words.SliderValue("80", 0, 1), 0.8, "percent of a small one");
            T.Same(Words.SliderValue("80", 0, 255), 80.0, "in its own numbers");
            T.Same(Words.SliderValue("50%", 0, 255), 127.5, "with a sign");
            T.Is(Words.SliderValue("loud", 0, 1) == null && Words.SliderValue("300", 0, 1) == null, "no number for it");
        }

        static void Hosts()
        {
            T.Same(Pages.HostOf("https://Mail.Example.com:8443/a?b#c"), "mail.example.com", "a site");
            T.Same(Pages.HostOf("https://bank.example@evil.example/"), "evil.example", "a name in front of the real one");
            // Loaded for the question only, and only where nobody types: the keyboards of this computer stay as they are.
            if (Process.GetCurrentProcess().SessionId == 0) foreach (var (layout, key, types) in new[]
            {
                ("00000409", "ctrl+alt+t", false), ("00020409", "ctrl+alt+t", true), ("00020409", "ctrl+alt+shift+t", true), ("00020409", "ctrl+alt+f10", false),
                ("00000407", "ctrl+alt+q", true), ("00000407", "ctrl+alt+t", false), ("00000407", "ctrl+alt+space", false), ("00000407", "ctrl+alt+.", false),
                ("00000415", "ctrl+alt+a", true), ("00004009", "ctrl+alt+t", false), ("00004009", "ctrl+alt+4", true),
            })
            {
                var had = new IntPtr[Native.GetKeyboardLayoutList(0, null)];
                Native.GetKeyboardLayoutList(had.Length, had);
                const uint tellNobody = 0x80;
                var l = Win32.LoadKeyboardLayout(layout, tellNobody);
                if (l == IntPtr.Zero) continue;
                try { T.Same(Keys.TypesLetter(HotKey.Parse(key)!, l), types, $"{key} on the keyboard {layout}"); }
                finally { if (!had.Contains(l)) Win32.UnloadKeyboardLayout(l); }
            }
            foreach (var (title, name, more) in new[]
            {
                ("Bank - Google Chrome", "Bank - Google Chrome", ""),
                ("Bank - Google Chrome", "Bank - Google Chrome (Incognito)", " (Incognito)"),
                ("Song - Google Chrome", "Song - Audio playing - Google Chrome", " - Audio playing - "),
                ("A - B - Google Chrome", "A - B - High memory usage - 812 MB - Google Chrome \u2013 Work", " - High memory usage - 812 MB -  \u2013 Work"),
                ("Song - Google Chrome", "Song - Audio playing - Google Chrome (Incognito)", " - Audio playing -  (Incognito)"),
                ("Song - Google Chrome", "News - Google Chrome", null),
                ("New tab", "Another tab", null),
                ("- Google Chrome", "Another - Google Chrome", null),
            })
                T.Same(BrowserNames.More(title, name), more, $"the name of a browser: {name}");
            T.Same(Pages.HostOf("https://xn--bcher-kva.example/"), "xn--bcher-kva.example", "no pretty letters that look like others");
            T.Same(Pages.HostOf("about:blank"), "", "no site");
            T.Same(Pages.HostOf("file:///C:/a.html"), "", "a file");
            T.Is(Pages.HostOf("just words") == null, "no address");
        }

        static void Explorer()
        {
            const string e = @"C:\Windows\explorer.exe";
            T.Same(Desk.Program(e, "CabinetWClass"), "explorer.exe", "folder");
            T.Same(Desk.Program(e, "Progman"), "explorer.exe#desktop", "desktop");
            T.Same(Desk.Program(e, "WorkerW"), "explorer.exe#desktop", "desktop with moving pictures");
            T.Same(Desk.Program(e, "Shell_TrayWnd"), "explorer.exe#taskbar", "taskbar");
            T.Same(Desk.Program(e, "#32770"), "explorer.exe#dialog", "Run");
            T.Same(Desk.Program(@"C:\X\Notepad.EXE", "#32770"), "notepad.exe", "a dialog of another program");
            T.Same(Desk.Program("", "x"), "", "a program that does not tell");
            T.Same(Desk.Program(@"C:\X\tool.exe", "ConsoleWindowClass"), "tool.exe#console", "a program in a console window");
            T.Same(Desk.Program("", "ConsoleWindowClass"), "", "a console that does not tell");
        }

        static void Names()
        {
            var all = new List<string> { "Google Chrome", "Word", "WordPad", "Visual Studio Code", "Visual Studio 2022", "Microsoft Edge", "Uninstall Word", "OneNote", "Settings", "Adobe Photoshop 2026" };
            List<string> Find(string q) => AppNames.Matches(q, all).Select(i => all[i]).ToList();
            T.Same(Find("word"), new[] { "Word" }, "the whole name wins");
            T.Same(Find("chrome"), new[] { "Google Chrome" }, "short");
            T.Same(Find("vs code"), new[] { "Visual Studio Code" }, "a space more");
            T.Same(Find("vscode"), new[] { "Visual Studio Code" }, "a common short name");
            T.Same(Find("one note"), new[] { "OneNote" }, "with a space");
            T.Same(Find("photoshop"), new[] { "Adobe Photoshop 2026" }, "without maker and version");
            T.Same(Find("visual studio").Count, 2, "two that fit");
            T.Same(Find("photoshob"), new[] { "Adobe Photoshop 2026" }, "one slip");
            T.Same(Find("wort"), new string[0], "short names take no slip");
            T.Is(AppNames.Nearest("wordpat", all).FirstOrDefault() == "WordPad", "near");
            T.Same(AppNames.Matches("கால்குலேட்டர்", new List<string> { "கால்குலேட்டர்" }).Count, 1, "Tamil");
        }

        // MARK: private windows

        static Win W(int handle, string title, Rect frame, int owner = 0, bool glassy = false) =>
            new() { Handle = (IntPtr)handle, Program = "a.exe", Title = title, Frame = frame, Drawn = frame, Owner = (IntPtr)owner, Glassy = glassy };

        static void Asking()
        {
            var asked = new List<string>();
            var open = new List<Action<bool>>();
            var p = new Privacy((program, title, answer) => { asked.Add(title); open.Add(answer); });
            var list = new List<Win> { W(1, "bank", new Rect(0, 0, 10, 10)), W(2, "", new Rect(0, 0, 5, 5), owner: 1), W(3, "news", new Rect(0, 0, 10, 10)) };
            p.Learn(list, 5);
            p.Learn(list, 5);
            T.Same(asked, new[] { "bank", "", "news" }.Where(asked.Contains), "asked once each");
            T.Same(p.Hidden(list).Count, 3, "private until answered");
            T.Is(p.MayLook("a.exe", "") == null, "still open");
            for (var i = 0; i < asked.Count; i++) open[i](asked[i] != "bank");
            T.Same(p.Hidden(list).OrderBy(h => (long)h).Select(h => (int)h), new[] { 1, 2 }, "with what it opened");
            var n = asked.Count;
            p.Forget();
            T.Is(p.MayLook(list[2]) == null && asked.Count == n + 1, "new rules, new question");
            open[n](false);
            for (var i = 0; i < 20; i++) p.MayLook(list[2]);
            T.Is(p.Hidden(list).Contains((IntPtr)3) && asked.Count(t => t == "news") == 2, "no clear yes: hidden, and not asked again and again");
            p.Forget();
            p.MayLook(list[2]);
            T.Same(asked.Count(t => t == "news"), 3, "but after new settings");
            open[0](true);
            T.Is(p.MayLook("a.exe", "bank") != true, "an answer to the old rules does not count");

            // The lock of a test with a real model: the core says yes to all of it, and still only its own windows are open.
            var all = new Privacy((_, _, answer) => answer(true));
            Privacy.Only = new(new[] { "a.exe", "frame.exe:Calculator", "open:Calculator" }, StringComparer.OrdinalIgnoreCase);
            try
            {
                T.Same((all.MayLook("a.exe", "x"), all.MayLook("frame.exe", "Calculator"), all.MayLook("frame.exe", "Sticky Notes"), all.MayLook("notepad.exe", "x")), ((bool?)true, (bool?)true, (bool?)false, (bool?)false), "only its own");
                T.Is(Privacy.IsIn("open", "calculator") && !Privacy.IsIn("open", "Notepad") && !new Apps(new Hands()).OpenUrl("https://example.org"), "and nothing else is opened");
            }
            finally { Privacy.Only = null; }
            T.Is(all.MayLook("notepad.exe", "x") == true, "without the lock the core decides");

            var names = new Privacy((_, title, answer) => answer(!title.Contains("private")), w => w.Title == "tab" ? null : "");
            T.Is(names.MayLook(W(1, "tab", default)) == null, "a browser that has not told its whole name");
        }

        static void Veils()
        {
            var screen = new Rect(0, 0, 1000, 1000);
            var secret = W(1, "bank", new Rect(100, 100, 400, 400));
            HashSet<IntPtr> hidden = new() { (IntPtr)1 };
            bool Dark(Veil v, int x, int y) => v.Black.Exists(b => b.Has(x, y));
            var v = new Veil(new List<Win> { secret }, hidden, screen);
            T.Is(Dark(v, 100, 100) && Dark(v, 499, 499) && !Dark(v, 500, 500), "all of it, and no more");
            v = new Veil(new List<Win> { W(2, "news", new Rect(200, 200, 200, 200)), secret }, hidden, screen);
            T.Is(!Dark(v, 300, 300) && Dark(v, 150, 150) && Dark(v, 201, 201), "a window in front stays, but not its round corners");
            v = new Veil(new List<Win> { W(2, "news", new Rect(200, 200, 200, 200), glassy: true), secret }, hidden, screen);
            T.Is(Dark(v, 300, 300), "nothing shines through");
            T.Is(!v.Covers(screen), "a part of the screen");
            T.Is(new Veil(new List<Win> { W(1, "bank", new Rect(-8, -8, 1016, 1016)) }, hidden, screen).Covers(screen), "all of the screen");
            T.Is(new Veil(new List<Win>(), hidden, screen).Lost(v), "closed");
            T.Is(new Veil(new List<Win> { W(1, "bank", new Rect(101, 100, 400, 400)) }, hidden, screen).Lost(v), "moved");
            T.Is(!v.Lost(v), "still there");
            var away = W(1, "bank", new Rect(0, 0, 100, 100));
            away.Away = true;
            T.Is(new Veil(new List<Win> { away }, hidden, screen).Black.Count == 0, "minimised: nothing to see");
        }

        // MARK: pictures

        static void Shrinking()
        {
            const int w = 1920, h = 1080;
            var from = new uint[w * h];
            for (var i = 0; i < from.Length; i++) from[i] = i % w < w / 2 ? 0xFFFFFFFF : 0xFF204080;
            var s = new Shrinker(w, h, 1280);
            T.Same((s.Width, s.Height), (1280, 720), "size");
            var to = new uint[s.Width * s.Height];
            double Time(Rect part)
            {
                var start = Clock.Now;
                fixed (uint* f = from, t = to) s.Run((byte*)f, w * 4, t, part);
                return (Clock.Now - start) * 1000;
            }
            var all = new Rect(0, 0, s.Width, s.Height);
            Time(all);
            T.Is(to[0] == 0xFFFFFFFF && to[s.Width / 2 - 2] == 0xFFFFFFFF, "white stays white");
            T.Same(to[to.Length - 1], 0xFF204080, "colours keep their places");
            T.Note($"  1920x1080 to 1280x720: {Enumerable.Range(0, 5).Min(_ => Time(all)):0.0} ms");
            var once = (uint[])to.Clone();
            Array.Clear(to, 0, to.Length);
            foreach (var part in new[] { new Rect(0, 0, 700, 300), new Rect(700, 0, 580, 300), new Rect(0, 300, 1280, 420) }) Time(part);
            T.Is(once.SequenceEqual(to), "in parts it is the same");
            // Thin lines keep their light: half of a 2:1 picture white gives grey.
            var lines = new uint[200 * 100];
            for (var i = 0; i < lines.Length; i++) lines[i] = i % 2 == 0 ? 0xFFFFFFFF : 0xFF000000;
            var half = new Shrinker(200, 100, 100);
            var grey = new uint[half.Width * half.Height];
            fixed (uint* f = lines, t = grey) half.Run((byte*)f, 800, t, new Rect(0, 0, 100, 50));
            T.Near(grey[1234] & 0xFF, 127, 1, "grey");
            T.Is(s.Down(new Rect(1, 1, 1, 1)).Has(0, 0) && s.Up(s.Down(new Rect(500, 500, 10, 10))).Has(new Rect(500, 500, 10, 10)), "areas are rounded outwards");
            var same = new Shrinker(300, 200, 1280);
            T.Same((same.Width, same.Height), (300, 200), "never larger");
        }

        static void Changes()
        {
            const int w = 100, h = 50;
            var now = Enumerable.Repeat(0xFF112233u, w * h).ToArray();
            var shown = new uint[w * h];
            var whole = new Rect(0, 0, w, h);
            var none = new List<Rect>();
            T.Same(Pixels.Take(now, shown, w, whole, none), whole, "all new");
            T.Is(Pixels.Take(now, shown, w, whole, none).IsEmpty, "nothing new");
            now[10 * w + 20] = now[12 * w + 30] = 1;
            T.Same(Pixels.Take(now, shown, w, whole, none), new Rect(20, 10, 11, 3), "only what changed");
            now[40 * w + 90] = 2;
            T.Is(Pixels.Take(now, shown, w, new Rect(0, 0, 50, 50), none).IsEmpty, "outside of the asked area");
            var black = new List<Rect> { new(80, 30, 20, 20) };
            T.Same(Pixels.Take(now, shown, w, whole, black), black[0], "black comes over it");
            T.Is(shown[40 * w + 90] == 0xFF000000 && now[40 * w + 90] == 2, "and only in what goes out");
            now[41 * w + 91] = 7;
            T.Is(Pixels.Take(now, shown, w, whole, black).IsEmpty, "what happens under black is not told");
            var last = new uint[w * h];
            fixed (uint* n = now)
            {
                T.Same(Pixels.Changed(n, last, w, h), whole, "rows: all new");
                T.Is(Pixels.Changed(n, last, w, h).IsEmpty, "rows: nothing new");
                n[7 * w + 3] = n[9 * w + 99] = 5;
                T.Same(Pixels.Changed(n, last, w, h), new Rect(0, 7, w, 3), "rows: three of them");
            }
        }

        static void Jpegs()
        {
            var rgba = new byte[64 * 32 * 4];
            for (var i = 0; i < rgba.Length; i += 4) { rgba[i] = 200; rgba[i + 1] = 40; rgba[i + 2] = 20; rgba[i + 3] = 255; }
            var file = Pixels.Jpeg(rgba, 64, 32, 0.8);
            using var picture = new Bitmap(new MemoryStream(file));
            var p = picture.GetPixel(30, 15);
            T.Same((picture.Width, picture.Height), (64, 32), "size");
            T.Is(Math.Abs(p.R - 200) < 6 && Math.Abs(p.G - 40) < 6 && Math.Abs(p.B - 20) < 6, "red stays red: " + p);
            var noise = new byte[640 * 400 * 4];
            new Random(1).NextBytes(noise);
            T.Is(Pixels.Jpeg(noise, 640, 400, 0.3).Length < Pixels.Jpeg(noise, 640, 400, 0.9).Length, "quality counts");
        }

        /// The way of a picture through the graphics card, on the one that Windows calculates by itself.
        static void Cards()
        {
            Graphics.Open(null, out var device, out var context);
            const int w = 300, h = 200;
            var pixels = Enumerable.Range(0, w * h).Select(i => (uint)i | 0xFF000000).ToArray();
            void* texture;
            fixed (uint* p = pixels)
            {
                var t = new Graphics.TEXTURE { Width = w, Height = h, MipLevels = 1, ArraySize = 1, Format = 87, SampleCount = 1, BindFlags = 8 };
                var data = new Graphics.MAPPED { pData = p, RowPitch = w * 4 };
                Graphics.Check(((delegate* unmanaged[Stdcall]<void*, Graphics.TEXTURE*, void*, void**, int>)Graphics.At(device, 5))(device, &t, &data, &texture));
            }
            using (var memory = new Readback(device, context))
            {
                T.Is(memory.Prepare(texture), "a picture we can read");
                T.Same((memory.Width, memory.Height), (w, h), "size");
                uint At(int x, int y) { T.Is(memory.Map(out var p, out var stride), "map"); var v = *(uint*)(p + y * stride + x * 4); memory.Done(); return v; }
                memory.Copy(texture, new List<Rect> { new(10, 20, 30, 40), new(299, 199, 1, 1) });
                T.Same((At(10, 20), At(39, 59), At(299, 199)), (pixels[20 * w + 10], pixels[59 * w + 39], pixels[w * h - 1]), "the asked parts");
                T.Same((At(9, 20), At(40, 59)), (0u, 0u), "and nothing else");
                memory.Copy(texture, new List<Rect> { new(0, 0, w, h) });
                T.Same((At(0, 0), At(150, 100)), (pixels[0], pixels[100 * w + 150]), "all of it");
            }
            Graphics.Release(ref texture);
            Graphics.Release(ref context);
            Graphics.Release(ref device);
            var told = new List<Rect>();
            fixed (int* b = new[] { 5, 6, 10, 20, 30, 40, 1, 2, 0, 0, 7, 8 }) Duplication.Moved((byte*)b, 48, told);
            fixed (int* b = new[] { 1, 2, 3, 5 }) Duplication.Drawn((byte*)b, 16, told);
            T.Same(told, new[] { new Rect(10, 20, 20, 20), new Rect(0, 0, 7, 8), new Rect(1, 2, 2, 3) }, "moved and drawn parts");
        }

        // MARK: sound

        static List<float> Hear(int rate, int channels, Sound.Form form, Func<double, double> wave, double seconds, List<double>? times = null, int block = 480)
        {
            var all = new List<float>();
            var sound = new Sound(rate, channels, form, (b, t) => { T.Same(b.Length, 1280, "20 ms"); for (var i = 0; i < 320; i++) all.Add(BitConverter.ToSingle(b, i * 4)); times?.Add(t); });
            var n = (int)(rate * seconds);
            for (var i = 0; i < n; i += block)
            {
                var m = new MemoryStream();
                var count = Math.Min(block, n - i);
                for (var k = 0; k < count; k++)
                    for (var c = 0; c < channels; c++)
                    {
                        var v = wave((i + k) / (double)rate);
                        var b = form switch
                        {
                            Sound.Form.Float32 => BitConverter.GetBytes((float)v),
                            Sound.Form.Int16 => BitConverter.GetBytes((short)(v * 32767)),
                            Sound.Form.Int24 => BitConverter.GetBytes((int)(v * 8388607)).Take(3).ToArray(),
                            _ => BitConverter.GetBytes((int)(v * 2147483000)),
                        };
                        m.Write(b, 0, b.Length);
                    }
                fixed (byte* p = m.ToArray()) sound.Add(p, count, (i + count - 1) / (double)rate);
            }
            return all;
        }

        /// How loud one tone is, 1 for a full one.
        static double Loud(List<float> s, double hertz)
        {
            double a = 0, b = 0;
            var part = s.Skip(1600).Take(8000).ToList();
            for (var i = 0; i < part.Count; i++) { a += part[i] * Math.Sin(2 * Math.PI * hertz * i / 16000); b += part[i] * Math.Cos(2 * Math.PI * hertz * i / 16000); }
            return 2 * Math.Sqrt(a * a + b * b) / part.Count;
        }

        static void Tones()
        {
            foreach (var rate in new[] { 48000, 44100, 16000, 96000, 8000 })
            {
                var tone = Hear(rate, 2, Sound.Form.Float32, t => 0.5 * Math.Sin(2 * Math.PI * 1000 * t), 0.7);
                T.Near(Loud(tone, 1000), 0.5, 0.01, $"1000 Hz at {rate}");
                T.Is(Loud(tone, 3000) < 0.001, $"no other tone at {rate}");
                if (rate < 40000) continue;
                T.Near(Loud(Hear(rate, 1, Sound.Form.Float32, t => 0.5 * Math.Sin(2 * Math.PI * 6500 * t), 0.7), 6500), 0.5, 0.03, $"6500 Hz at {rate}");
                var high = Hear(rate, 1, Sound.Form.Float32, t => 0.5 * Math.Sin(2 * Math.PI * 11000 * t), 0.7);
                T.Is(high.Skip(1600).Take(8000).Max(Math.Abs) < 0.005, $"11000 Hz does not come back as 5000 at {rate}: {high.Skip(1600).Take(8000).Max(Math.Abs):0.0000}");
            }
        }

        static void Pieces()
        {
            foreach (var form in new[] { Sound.Form.Int16, Sound.Form.Int24, Sound.Form.Int32 })
                T.Near(Loud(Hear(48000, 2, form, t => 0.5 * Math.Sin(2 * Math.PI * 440 * t), 0.7), 440), 0.5, 0.01, form.ToString());
            var a = Hear(44100, 1, Sound.Form.Float32, t => Math.Sin(2 * Math.PI * 300 * t), 0.7, block: 441);
            var b = Hear(44100, 1, Sound.Form.Float32, t => Math.Sin(2 * Math.PI * 300 * t), 0.7, block: 97);
            T.Is(a.Take(9000).SequenceEqual(b.Take(9000)), "the size of the blocks does not matter");
            var times = new List<double>();
            // A click at half a second, to see that the time belongs to the sound.
            var click = Hear(48000, 1, Sound.Form.Float32, t => Math.Abs(t - 0.5) < 0.0001 ? 1 : 0, 0.7, times);
            var at = click.IndexOf(click.Max());
            T.Near(times[at / 320] - (319 - at % 320) / 16000.0, 0.5, 0.0002, "time of a click");
            for (var i = 1; i < times.Count; i++) T.Near(times[i] - times[i - 1], 0.02, 0.00002, "every 20 ms");
            var quiet = new List<byte[]>();
            var silent = new Sound(48000, 2, Sound.Form.Float32, (p, _) => quiet.Add(p));
            silent.Add(null, 4800, 0);
            T.Is(quiet.Count is 4 or 5 && quiet.All(p => p.All(x => x == 0)), "silence");
            var start = Clock.Now;
            fixed (byte* p = new byte[480 * 8]) for (var i = 0; i < 100; i++) silent.Add(p, 480, i);
            T.Note($"  1 s of sound: {(Clock.Now - start) * 1000:0.0} ms of work");
        }

        /// Only the description is read here. No test opens a microphone.
        static void MicForms()
        {
            static string Form(ushort tag, ushort bits, ushort inside = 0)
            {
                var b = new byte[40];
                BitConverter.GetBytes(tag).CopyTo(b, 0);
                BitConverter.GetBytes((ushort)2).CopyTo(b, 2);
                BitConverter.GetBytes(48000).CopyTo(b, 4);
                BitConverter.GetBytes(bits).CopyTo(b, 14);
                BitConverter.GetBytes((ushort)(inside == 0 ? 0 : 22)).CopyTo(b, 16);
                BitConverter.GetBytes(inside).CopyTo(b, 24);
                fixed (byte* p = b)
                {
                    var w = (Mic.WAVEFORMATEX*)p;
                    T.Same((w->nSamplesPerSec, (int)w->nChannels), (48000u, 2), "rate and channels");
                    try { return Mic.FormOf(w).ToString(); } catch (Refusal) { return "refused"; }
                }
            }
            T.Same(Form(3, 32), "Float32", "short");
            T.Same(Form(0xFFFE, 32, 3), "Float32", "long, the usual one");
            T.Same(Form(0xFFFE, 16, 1), "Int16", "long, 16 bits");
            T.Same(Form(1, 24), "Int24", "24 bits");
            T.Same(Form(0xFFFE, 32, 1), "Int32", "32 bits, whole numbers");
            T.Same(Form(6, 8), "refused", "a telephone's");
        }

        // MARK: what Windows gives

        static void Clipboard()
        {
            // Over ssh this is a clipboard of its own. On a desktop it would be the person's.
            if (Environment.UserInteractive && Process.GetCurrentProcess().SessionId != 0) { T.Note("  left out: this is somebody's clipboard"); return; }
            var pump = new Pump("test.clip", messages: true);
            Exception? problem = null;
            var done = new ManualResetEvent(false);
            pump.Do(() =>
            {
                try
                {
                    var heard = new List<uint>();
                    var clip = new Clip(heard.Add);
                    clip.Listen();
                    T.Same(heard, new[] { Clip.Count }, "told once at the beginning");
                    var first = clip.Write("the person's own text é😀");
                    var second = clip.Write("ours");
                    T.Same(Read(), "ours", "ours is there");
                    T.Is(Win32.IsClipboardFormatAvailable(1) && Read(1) != "(empty)" && (uint)second["count"]! == Clip.Count, "somebody who reads it in another form changes nothing");
                    T.Same((uint)second["count"]!, Clip.Count, "count");
                    T.Is(Win32.IsClipboardFormatAvailable(Native.RegisterClipboardFormat("ExcludeClipboardContentFromMonitorProcessing")), "marked for the history");
                    clip.Restore((long)second["token"]!, (uint)second["count"]!);
                    T.Same(Read(), "the person's own text é😀", "back again");
                    var third = clip.Write("ours again");
                    var other = clip.Write("somebody copied this");
                    clip.Restore((long)third["token"]!, (uint)third["count"]!);
                    T.Same(Read(), "somebody copied this", "not over a newer one");
                    clip.Restore(999, Clip.Count);
                    T.Same(Read(), "somebody copied this", "an unknown token does nothing");
                    clip.Restore((long)other["token"]!, (uint)other["count"]!);
                    // Our own first text was put over an empty clipboard.
                    clip.Restore((long)first["token"]!, (uint)first["count"]!);
                    clip.Heard(0x31D);
                    T.Same(heard.Count, 1, "our own changes are not told");
                    new Clip().Write("a stranger");
                    clip.Write("ours");
                    T.Same(heard.Count, 2, "a copy just before our own is told");

                    // The core is gone in the middle of a paste.
                    new Clip().Write("kept by the person");
                    clip.Write("pasted one");
                    clip.Write("pasted two");
                    var start = Clock.Now;
                    clip.PutBack();
                    T.Same(Read(), "kept by the person", "put back, over both of ours");
                    T.Is(Clock.Now - start > 0.3, "not before a paste that is under way had its time");
                    clip.Write("pasted");
                    new Clip().Write("copied since");
                    clip.PutBack();
                    T.Same(Read(), "copied since", "never over what was copied since");
                }
                catch (Exception e) { problem = e; }
                done.Set();
            });
            T.Is(done.WaitOne(5000), "in time");
            if (problem != null) throw problem;
            pump.End(500);

            static string Read(uint form = 13)
            {
                if (!Native.OpenClipboard(IntPtr.Zero)) return "(closed)";
                var h = Native.GetClipboardData(form);
                var s = h == IntPtr.Zero ? "(empty)" : System.Runtime.InteropServices.Marshal.PtrToStringUni(Native.GlobalLock(h));
                if (h != IntPtr.Zero) Native.GlobalUnlock(h);
                Native.CloseClipboard();
                return s;
            }
        }

        /// A thread needs a while before it can ask anything. That must not come out of the time of the next question.
        static void NextLane()
        {
            var made = 0;
            var lane = new Lane<int>("test.next", () => { Thread.Sleep(150); return Interlocked.Increment(ref made); }, ApartmentState.MTA);
            T.Is(lane.Run(1, r => r, out var first) && first == 1, "the first thread answers");
            T.Is(!lane.Run(0.05, r => { Thread.Sleep(1000); return r; }, out _), "a slow program");
            Thread.Sleep(300);
            T.Is(lane.Run(0.05, r => r, out var next), "the next question has an answer in 50 ms");
            T.Same(next, 2, "from the next thread");
            // One that is late only a little is kept, and the next one waits for its turn.
            T.Is(!lane.Run(0.05, r => { Thread.Sleep(100); return r; }, out _), "a little late");
            Thread.Sleep(300);
            T.Is(lane.Run(0.05, r => r, out next) && next == 2, "the same thread again");
            Thread.Sleep(100);
            T.Same(Volatile.Read(ref made), 3, "threads in all");
        }

        static void Lanes()
        {
            var lane = new Lane("test.lane");
            T.Is(lane.Run(5, _ => 1, out var one) && one == 1, "an answer");
            var start = Clock.Now;
            T.Is(!lane.Run(0.05, _ => { Thread.Sleep(1500); return 2; }, out _), "one that hangs");
            T.Is(Clock.Now - start < 0.15, "is left alone in time");
            T.Is(lane.Run(3, _ => 3, out var three) && three == 3, "the next one works");
            T.Is(!lane.Run(1, _ => throw new System.Runtime.InteropServices.COMException(), out int _), "a control that died");
            // Work that was begun beside, such as reading a folder on a slow drive.
            T.Is(lane.Begin(_ => Thread.Sleep(700)), "begun");
            start = Clock.Now;
            T.Is(!lane.Run(0.03, _ => 4, out _) && Clock.Now - start < 0.1, "a slow one holds nobody up");
            T.Is(lane.Run(0.3, _ => 5, out var five) && five == 5, "and the next question does not wait for it");
        }

        static void Programs()
        {
            var pump = new Pump("test.apps", messages: true);
            var done = new ManualResetEvent(false);
            pump.Do(() =>
            {
                try
                {
                    var apps = new Apps(new Hands());
                    var start = Clock.Now;
                    var names = apps.Names();
                    T.Note($"  {names.Count} programs in {(Clock.Now - start) * 1000:0} ms");
                    T.Is(names.Count > 5, "the Start menu");
                    var found = apps.Find("notepad").TryGetValue("app", out var a) ? (Obj)a! : new Obj();
                    T.Same(found.Text("program"), "notepad.exe", "Notepad, an app of the Store");
                    found = apps.Find("file explorer").TryGetValue("app", out a) ? (Obj)a! : new Obj();
                    T.Same(found.Text("program"), "explorer.exe", "Explorer");
                    T.Is(!apps.Find("zzqqxx").ContainsKey("app"), "nothing of that name");
                    T.Is(!apps.OpenUrl("file:///C:/Windows/notepad.exe") && !apps.OpenUrl("calc.exe") && !apps.OpenUrl("ms-settings:"), "only addresses are opened");
                }
                catch (Exception e) { T.Is(false, e.ToString()); }
                done.Set();
            });
            T.Is(done.WaitOne(30000), "in time");
        }

        // MARK: the real shell with a pretend core

        static void ShellTalks()
        {
            using var core = new PretendCore();
            var hello = core.Next("hello")?.m;
            T.Same(hello?.Int("wire"), 1, "hello");
            T.Same(Win32.GetProcessDpiAwareness(core.Shell.Handle, out var aware) == 0 ? aware : -1, 2, "it counts in the pixels of the screen, also where Windows makes everything larger");
            T.Same(core.Next("settings")?.m.Text("folder"), PretendCore.OwnSettings, "settings with the folder of the tests");
            T.Same(core.Ask("zebra").Text("error"), "unknown message", "an unknown question");
            core.Tell("zebra");
            T.Is(core.Ask("clipboardCount").ContainsKey("count"), "after an unknown message it goes on");
            T.Same(core.Ask("key", new Obj { ["name"] = "HANDS_TEST_NO_SUCH_KEY" }).Count, 1, "a key that is not there");
            var rgba = Enumerable.Repeat((byte)128, 320 * 200 * 4).ToArray();
            var (m, load, _) = core.Answer(core.Post("jpeg", new Obj { ["size"] = new[] { 320, 200 }, ["quality"] = 0.7 }, rgba));
            T.Is(load.Length > 100 && load[0] == 0xFF && load[1] == 0xD8 && !m.ContainsKey("error"), "a JPEG");
            T.Is(core.Ask("jpeg", new Obj { ["size"] = new[] { 320, 201 } }, rgba).ContainsKey("error"), "a wrong size");
            var times = Enumerable.Range(0, 200).Select(_ => core.Timed("clipboardCount").ms).OrderBy(x => x).ToList();
            T.Note($"  there and back: {times[100]:0.00} ms, the slowest of 200 {times[199]:0.0} ms");
            if (Process.GetCurrentProcess().SessionId == 0) Copying(core);
            core.Ask("release");
            core.Tell("activate", new Obj { ["app"] = "x" });
            foreach (var kind in new[] { "press", "focus", "setValue" }) T.Is(!core.Ask(kind).Flag("ok"), kind + " while blocked");
            foreach (var kind in new[] { "openURL", "focusWindow" }) T.Is(core.Ask(kind).ContainsKey("error"), kind + " while blocked");
            T.Is(core.Ask("clipboardWrite", new Obj { ["text"] = "x" }).ContainsKey("error"), "nothing is written while blocked");
            T.Is(core.Ask("activate", new Obj { ["app"] = "x" }).ContainsKey("error"), "nothing is started while blocked");
            core.Close();
            T.Is(core.Shell.WaitForExit(5000) && core.Shell.ExitCode == 2, "ends when the core ends");
            T.Is(Reported().Contains("stopped unexpectedly"), "and says so: " + Reported());
        }

        /// Over ssh this is a clipboard of its own. Here the test is the somebody who copies.
        static void Copying(PretendCore core)
        {
            T.Same((uint?)core.Next("copied")?.m.Number("count"), Clip.Count, "the number of now, after hello");
            var pump = new Pump("test.copy", messages: true);
            pump.Do(() => new Clip().Write("somebody copies"));
            T.Is(core.Next("copied") is { } c && (uint)c.m.Number("count")! == Clip.Count, "somebody has copied");
            core.Forget("copied");
            var ours = core.Ask("clipboardWrite", new Obj { ["text"] = "ours" });
            core.Ask("clipboardRestore", new Obj { ["token"] = ours["token"], ["ifCount"] = ours["count"] });
            T.Is(core.Next("copied", 0.3) == null, "our own writing and putting back is not told");
            pump.Do(() => new Clip().Write("once more"));
            T.Is(core.Next("copied") != null, "and it still listens");
            // For the check whether it could run in Blender.
            string? Read(uint count) => core.Ask("clipboardRead", new Obj { ["count"] = count }) is { } a && a.ContainsKey("text") ? a.Text("text") : null;
            T.Same(Read(Clip.Count), null, "what is marked as private is not read");
            uint Copy(string? text, uint more = 0, byte[]? mark = null)
            {
                core.Forget("copied");
                pump.Do(() =>
                {
                    var w = Native.CreateWindowEx(0, "STATIC", "", 0, 0, 0, 0, 0, (IntPtr)(-3), IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
                    for (var i = 0; i < 50 && !Native.OpenClipboard(w); i++) Thread.Sleep(10);
                    Native.EmptyClipboard();
                    void Put(uint format, byte[] data)
                    {
                        var h = Native.GlobalAlloc(2, (UIntPtr)(ulong)data.Length);
                        System.Runtime.InteropServices.Marshal.Copy(data, 0, Native.GlobalLock(h), data.Length);
                        Native.GlobalUnlock(h);
                        Native.SetClipboardData(format, h);
                    }
                    if (text != null) Put(13, Encoding.Unicode.GetBytes(text + "\0"));
                    if (more != 0) Put(more, mark ?? new byte[4]);
                    Native.CloseClipboard();
                });
                return core.Next("copied") is { } c ? (uint)c.m.Number("count")! : 0;
            }
            var plain = Copy("a red apple");
            T.Same(Read(plain), "a red apple", "what the person copied");
            T.Same(Read(plain - 1), null, "nothing under an older number");
            T.Same(Read(plain), "a red apple", "reading changes nothing");
            ours = core.Ask("clipboardWrite", new Obj { ["text"] = "ours" });
            T.Same(Read(plain), null, "our own text is not the person's");
            core.Ask("clipboardRestore", new Obj { ["token"] = ours["token"], ["ifCount"] = ours["count"] });
            T.Same(Read(plain), "a red apple", "it is there again after our own");
            var history = Native.RegisterClipboardFormat("CanIncludeInClipboardHistory");
            var secret = Copy("secret", history);
            T.Same(Read(secret), null, "marked: not for the history");
            ours = core.Ask("clipboardWrite", new Obj { ["text"] = "ours" });
            core.Ask("clipboardRestore", new Obj { ["token"] = ours["token"], ["ifCount"] = ours["count"] });
            T.Same(Read(secret), null, "still marked after our own");
            T.Same(Read(Copy("open", history, new byte[] { 1, 0, 0, 0 })), "open", "allowed in the history");
            T.Same(Read(Copy("secret", Native.RegisterClipboardFormat("Clipboard Viewer Ignore"))), null, "marked: for no viewer");
            T.Same(Read(Copy(new string('a', 12_000))), new string('a', 12_000), "a long one");
            T.Same(Read(Copy(new string('a', 12_001))), null, "too long");
            T.Same(Read(Copy(null, Native.RegisterClipboardFormat("test.picture"))), "", "no text at all");
            pump.End(500);
        }

        static void PasteCutOff()
        {
            // As in `Copying`: only where the clipboard is nobody's.
            if (Process.GetCurrentProcess().SessionId != 0) { T.Note("  left out: this is somebody's clipboard"); return; }
            using var dying = new PretendCore();
            var mine = new Pump("test.mine", messages: true);
            mine.Do(() => new Clip().Write("the person's"));
            Thread.Sleep(200);
            dying.Ask("clipboardWrite", new Obj { ["text"] = "pasting" });
            dying.Close();
            T.Is(dying.Shell.WaitForExit(5000), "ended");
            var now = "";
            var read = new ManualResetEvent(false);
            mine.Do(() => { now = Text(); read.Set(); });
            T.Is(read.WaitOne(3000), "read");
            T.Same(now, "the person's", "the shell put it back before it ended");
            mine.End(500);

            static string Text()
            {
                if (!Native.OpenClipboard(IntPtr.Zero)) return "(held)";
                var h = Native.GetClipboardData(13);
                var s = h == IntPtr.Zero ? "(empty)" : System.Runtime.InteropServices.Marshal.PtrToStringUni(Native.GlobalLock(h));
                if (h != IntPtr.Zero) Native.GlobalUnlock(h);
                Native.CloseClipboard();
                return s;
            }
        }

        static void ShellRefuses()
        {
            using var core = new PretendCore(wire: 2);
            T.Is(core.Shell.WaitForExit(5000), "ends");
            T.Is(Reported().Contains("same version"), "and says why: " + Reported());
        }

        static string Reported() => File.Exists(PretendCore.Report) ? File.ReadAllText(PretendCore.Report) : "nothing";

        static void NoCore()
        {
            void With(string core, string says, string what)
            {
                File.Delete(PretendCore.Report);
                var how = new ProcessStartInfo(Path.Combine(PretendCore.Folder, "HandsFlight.exe"), $"--core \"{core}\" --folder \"{PretendCore.OwnSettings}\" --report \"{PretendCore.Report}\"") { UseShellExecute = false };
                using var shell = Process.Start(how);
                if (!shell.WaitForExit(8000)) { shell.Kill(); T.Is(false, what + ": did not end"); return; }
                T.Same(shell.ExitCode, 2, what);
                T.Is(Reported().Contains(says), what + ": " + Reported());
            }
            Directory.CreateDirectory(PretendCore.OwnSettings);
            With(Path.Combine(PretendCore.Folder, "no-such-core.exe"), "is missing", "no core");
            var broken = Path.Combine(PretendCore.Folder, "broken-core.exe");
            File.WriteAllText(broken, "no program");
            With(broken, "cannot start hands-core.exe", "no program");
            // Ends at once, without a word.
            With(Path.Combine(Environment.SystemDirectory, "whoami.exe"), "hands-core.exe", "a core that ends at once");
            File.Delete(broken);
        }

        static void ShellDies()
        {
            using var core = new PretendCore();
            core.Next("hello");
            core.Shell.Kill();
            T.Is(T.Until(3, () => !double.IsNaN(core.ClosedAt)), "the core ends with it");
        }
    }
}
