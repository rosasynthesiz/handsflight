using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace HandsFlight.Tests
{
    /// The window, without a screen.
    static class WindowTests
    {
        sealed class Keys : IKeyStore
        {
            public readonly Dictionary<string, string> Kept = new();
            public string? Read(string name) => Kept.TryGetValue(name, out var k) ? k : null;
            public void Write(string name, string key) => Kept[name] = key;
        }

        /// The real pill at rest, for the desktop tests.
        internal static (PillWindow window, PillModel model) RealPill()
        {
            var model = new PillModel(new Actions(), () => Clock.Now) { Ready = true };
            return (new PillWindow(model, new Store(Folder(), new Keys())), model);
        }

        sealed class Actions : IPillActions
        {
            public readonly List<string> Done = new();
            public void Stop() => Done.Add("stop");
            public void Listen() => Done.Add("listen");
            public void Silence() => Done.Add("silence");
            public void Resume() => Done.Add("resume");
            public void Remember() => Done.Add("remember");
            public void Answer(bool yes, string question) => Done.Add($"{(yes ? "yes" : "no")} {question}");
            public void Type() => Done.Add("type");
            public void Fix(string problem) => Done.Add("fix");
        }

        sealed class Computer : ISetupHelper
        {
            public string? Copied;
            public List<ModelInfo> Found = new();
            public Obj? Asked;
            public bool Busy;
            public List<LiveModel> Watchers = new() { new() { Id = LiveModel.Same, Name = "Same model" }, new() { Id = "maker/live-small", Name = "Live Small" }, new() { Id = "maker/live-large", Name = "Live Large" } };
            public List<Obj> AskedLive = new();
            public string? NotWatching;
            public List<Job> Known = new();
            public string? NotRemoved;
            public readonly List<string> Removed = new();
            public void Jobs(Action<List<Job>?, string?> answer) => answer(Known.ToList(), null);
            public void RemoveJob(string id, Action<string?> answer) { Removed.Add(id); if (NotRemoved == null) Known.RemoveAll(j => j.Id == id); answer(NotRemoved); }
            public void RemoveJobs(Action<string?> answer) { Removed.Add("all"); Known.Clear(); answer(NotRemoved); }
            public void Models(Obj provider, Action<List<ModelInfo>?, List<LiveModel>, string?> answer) { Asked = provider; answer(Runs ? Found : null, Runs ? Watchers : new(), null); }
            public void CheckLive(Obj provider, Action<string?> answer)
            {
                AskedLive.Add(provider);
                var why = NotWatching;
                if (Later != null) Later.Add(() => answer(why)); else answer(why);
            }
            public void Check(Obj provider, Action<string?> answer) => answer(null);
            public KeyAnswer Judge = KeyAnswer.Good;
            public double? Left;
            public string Why = "", EarsError = "";
            /// Set: the answers about keys wait here.
            public List<Action>? Later;
            public int Judged;
            public Obj? AskedKey, AskedEars;
            public bool Runs = true;
            public Action<long, long>? Progress;
            public Action<string?>? Ended;
            public int Fetches;
            public int MemoryGB { get; set; } = 32;
            public void CheckKey(Obj provider, Action<KeyAnswer, double?, string> answer)
            {
                Judged++;
                AskedKey = provider;
                var (judge, left, why) = (Judge, Left, Why);
                if (Later != null) Later.Add(() => answer(judge, left, why)); else answer(judge, left, why);
            }
            public void CheckEars(Obj ears, Action<string?> answer) { AskedEars = ears; answer(EarsError == "" ? null : EarsError); }
            public void WhenRunning(LocalProgram p, Action then) { if (Runs) then(); }
            public bool ProgramIsHere(LocalProgram p) => true;
            public bool ProgramRuns(LocalProgram p) => Runs;
            public void OpenProgram(LocalProgram p) { }
            public void OpenPage(string url) { }
            public Action Fetch(string address, string model, Action<long, long> progress, Action<string?> ended) { Fetches++; (Progress, Ended) = (progress, ended); return () => { }; }
            public bool MicrophoneAllowed() => true;
            public void OpenMicrophoneSettings() { }
            public string? Clipboard() => Copied;
            public bool Taken(HotKey k) => Busy;
            public bool TypesLetter(HotKey k) => k.Text == "ctrl+alt+q";
        }

        public static void Run()
        {
            T.Case("window: which click says yes", Clicks);
            T.Case("window: a question gets one answer, and silence means no", Desk);
            T.Case("window: the pill's buttons and keys", Model);
            T.Case("window: from the core's state to the pill", States);
            T.Case("window: places at the edges and on two screens", Screens);
            T.Case("window: settings to disk and back", Settings);
            T.Case("window: a settings file that cannot be read is kept", Unreadable);
            T.Case("window: of a short key nothing is shown", ShortKeys);
            T.Case("window: keys never in a file", Secrets);
            T.Case("window: a service says whether it accepts the key", JudgedKeys);
            T.Case("window: the ears are tried with made sound", TriedEars);
            T.Case("window: watching live is chosen, tried and forgotten", Watching);
            T.Case("window: what the core says about live models", WatchingWire);
            T.Case("window: the first model's download goes on", Downloads);
            T.Case("window: amounts with a point or a comma", Amounts);
            T.Case("window: a settings file that another program holds", HeldFiles);
            T.Case("window: shortcuts", Shortcuts);
            T.Case("window: sessions", Sessions);
            T.Case("window: the typing field tells whether the person pressed Return", Typing);
            T.Case("window: the pill says when a way to stop does not work", Warnings);
            T.Case("window: a stop shortcut that another program has", TakenShortcut);
            T.Case("window: the menu", Menus);
            T.Case("window: the bookmark in the pill", Bookmark);
            T.Case("window: the page of remembered tasks", Remembered);
            T.Case("window: what is said about remembered tasks", RememberedWire);
            T.Case("window: a click on the icon or its menu is ours", OurIcon);
        }

        static Question Ask(double expires, string id = "7") => new() { Id = id, Text = "Send it?", Say = "send", Expires = expires };

        static void Clicks()
        {
            T.Is(ClickRule.IsPersons(1, false), "a hand");
            T.Is(!ClickRule.IsPersons(2, false), "another program");
            T.Is(!ClickRule.IsPersons(0, false), "unknown sender");
            T.Is(!ClickRule.IsPersons(4, false), "the system");
            T.Is(!ClickRule.IsPersons(1, true), "our own event");
            T.Is(ClickRule.Counts(PillControl.Yes, true, true, true, "7", "7"), "a real click");
            T.Is(!ClickRule.Counts(PillControl.Yes, false, true, true, "7", "7"), "down was not the person's");
            T.Is(!ClickRule.Counts(PillControl.Yes, true, false, true, "7", "7"), "up was not the person's");
            T.Is(!ClickRule.Counts(PillControl.Yes, true, true, false, "7", "7"), "let go outside");
            T.Is(!ClickRule.Counts(PillControl.Yes, true, true, true, "7", "8"), "another question by now");
            T.Is(!ClickRule.Counts(PillControl.Yes, true, true, true, null, "8"), "pressed before the question");
            T.Is(ClickRule.Counts(PillControl.No, false, false, true, "7", "7"), "any click may say no");
            T.Is(!ClickRule.MayBeInvoked(PillControl.Yes), "no yes without a click");
            T.Is(ClickRule.MayBeInvoked(PillControl.No) && ClickRule.MayBeInvoked(PillControl.Stop), "no and stop are safe");
        }

        static void Desk()
        {
            var d = new ConfirmDesk();
            d.Show(Ask(100), 10);
            T.Is(d.Say(true, "7", 10.2) == null, "too soon");
            T.Is(d.Say(true, "6", 11) == null, "wrong question");
            T.Is(d.Say(true, "7", 11) is { Yes: true }, "yes");
            T.Is(d.Say(true, "7", 11.5) == null, "only once");
            d.Show(Ask(100), 12);
            T.Is(d.Question == null, "the same one stays closed");
            d.Show(Ask(20, "8"), 12);
            T.Is(d.Expire(19) == null, "still time");
            T.Is(d.Expire(20) is { Yes: false, Id: "8" }, "silence");
            d.Show(Ask(20, "9"), 12);
            T.Is(d.Say(true, "9", 25) is { Yes: false }, "a late yes is no");
            d.Show(Ask(100, "10"), 30);
            T.Is(d.Say(false, "10", 30.01) is { Yes: false }, "no counts at once");
        }

        static void Model()
        {
            var a = new Actions();
            var now = 50.0;
            var m = new PillModel(a, () => now) { Ready = true };
            m.Apply(new Snapshot { Phase = Phase.Confirming, StartedAt = 1, Question = Ask(70) });
            T.Same(m.State.Mode, PillMode.Asking, "asking");
            now = 51;
            m.FocusQuestion();
            T.Same(m.Focused, PillControl.No, "the keyboard starts on No");
            m.Key(0x09, true);
            T.Is(!m.Key(0x0D, false), "an injected Return says no yes");
            T.Is(a.Done.Count == 0, "nothing sent");
            m.Key(0x0D, true);
            T.Same(a.Done, new[] { "yes 7" }, "a real Return");
            m.Apply(new Snapshot { Phase = Phase.Confirming, StartedAt = 1, Question = Ask(70, "8") });
            now = 80;
            m.Tick();
            T.Same(a.Done.Last(), "no 8", "the time ran out");
            a.Done.Clear();
            m.Apply(new Snapshot { Phase = Phase.Acting, StartedAt = 1 });
            now = 90;
            m.StopButton();
            T.Same(a.Done, new[] { "stop" }, "Stop ends the task only");
            m.Apply(new Snapshot { Phase = Phase.Idle });
            m.StopButton();
            T.Same(a.Done, new[] { "stop", "stop" }, "a second click does not end the listening");
            now = 95;
            m.StopButton();
            T.Same(a.Done, new[] { "stop", "stop", "stop", "silence" }, "later it does");
        }

        static void States()
        {
            PillState Of(string json, bool ready = true)
            {
                var b = System.Text.Encoding.UTF8.GetBytes(json);
                return PillState.Of(Snapshot.Of(Json.Read(b, b.Length)), ready: ready);
            }
            T.Same(Of("{\"phase\":\"off\"}", false).Mode, PillMode.Hidden, "before Setup");
            T.Same(Of("{\"phase\":\"off\"}").Mode, PillMode.Off, "after Setup");
            T.Is(Of("{\"phase\":\"idle\"}").IsCompact, "small at rest");
            T.Same(Of("{\"phase\":\"hearing\"}").Line, "Listening", "hearing");
            T.Same(Of("{\"phase\":\"thinking\",\"heard\":\"open mail\",\"startedAt\":1}").Line, "open mail", "thinking");
            var asking = Of("{\"phase\":\"confirming\",\"startedAt\":1,\"question\":{\"id\":\"3\",\"text\":\"Delete it?\",\"say\":\"delete\",\"expires\":9,\"area\":[1,2,3,4]}}");
            T.Same(asking.Controls, new[] { PillControl.Grip, PillControl.Stop, PillControl.Yes, PillControl.No }, "Stop stays beside Yes and No");
            T.Is(asking.Place is { } p && p.Equals(new Box(1, 2, 3, 4)), "where it is about");
            T.Is(Of("{\"phase\":\"paused\",\"startedAt\":1}").Controls.Contains(PillControl.Resume), "paused has Resume");
            T.Is(!Of("{\"phase\":\"acting\",\"startedAt\":1}").Watched, "nothing watches");
            foreach (var phase in new[] { "hearing", "thinking", "acting" })
                T.Is(Of($"{{\"phase\":\"{phase}\",\"startedAt\":1,\"watching\":true}}").Watched, "the mark while " + phase);
            foreach (var phase in new[] { "off", "idle", "paused", "failed" })
                T.Is(!Of($"{{\"phase\":\"{phase}\",\"startedAt\":1,\"watching\":true}}").Watched, "no mark while " + phase);
            var open = Of("{\"phase\":\"confirming\",\"startedAt\":1,\"watching\":true,\"question\":{\"id\":\"3\",\"text\":\"Delete it?\",\"expires\":9}}");
            T.Is(open.Question != null && !open.Watched, "never beside a question");
            var seen = Of("{\"phase\":\"acting\",\"startedAt\":1,\"watching\":true}");
            var unseen = Of("{\"phase\":\"acting\",\"startedAt\":1}");
            T.Is(!seen.Looks(unseen) && PillLayout.LineWidth(unseen) - PillLayout.LineWidth(seen) == PillLayout.LiveWidth, "the words wrap earlier for it");
            T.Is(PillLayout.LiveMark(seen).Right <= PillLayout.Rect(PillControl.Stop, seen).X, "left of the button");
            T.Is(Of("{\"phase\":\"thinking\",\"unsure\":true}").IsCompact && !Of("{\"phase\":\"thinking\",\"unsure\":true,\"watching\":true}").IsCompact, "it never hides");
            var paid = Of("{\"phase\":\"idle\",\"caption\":\"Calculator is open.\",\"receipt\":\"4.2 s · $0.0002\"}");
            T.Same(paid.Receipt, "4.2 s · $0.0002", "what it took");
            T.Is(Of("{\"phase\":\"acting\",\"caption\":\"Opening\",\"startedAt\":1,\"receipt\":\"4.2 s\"}").Receipt == "", "only at the end");
            T.Is(Of("{\"phase\":\"idle\",\"caption\":\"The five files from the folder Downloads are now in the folder Holiday, sorted by date.\",\"receipt\":\"4.2 s\"}").Receipt == "", "the words come first");
            var bad = Of("{\"phase\":\"failed\",\"problem\":\"The key was refused. Open Setup.\"}");
            T.Same(bad.Line, "The key was refused.", "the button says it");
            T.Is(bad.Controls.Contains(PillControl.Fix), "Open Setup");
            foreach (var phase in new[] { "hearing", "thinking", "acting", "confirming", "paused" })
                T.Is(Of($"{{\"phase\":\"{phase}\",\"startedAt\":1}}").Controls.Contains(PillControl.Stop), "Stop while " + phase);
        }

        static void Screens()
        {
            var main = new Display { Id = "1", Bounds = new Box(0, 0, 1920, 1080), Work = new Box(0, 0, 1920, 1040) };
            var left = new Display { Id = "2", Bounds = new Box(-2560, 0, 2560, 1440), Work = new Box(-2560, 0, 2560, 1400), Scale = 1.5 };
            var both = new[] { main, left };
            var (x, y, on) = Placement.Anchor(null, both, 408, 200);
            T.Same((x, y, on.Id), (960.0, 1020.0, "1"), "lower middle of the main screen");
            var place = Placement.Remember(-1280, 800, both);
            T.Same(place.Display, "2", "remembers the screen");
            (x, y, on) = Placement.Anchor(place, both, 408, 200);
            T.Near(x, -1280, 0.01, "same x");
            T.Near(y, 800, 0.01, "same y");
            (x, y, on) = Placement.Anchor(place, new[] { main }, 408, 200);
            T.Same(on.Id, "1", "a screen that is gone");
            T.Is(x >= 210 && x <= 1710 && y <= 1034, "and on the screen");
            (x, y) = Placement.Clamp(-5000, -5000, left, 408, 200);
            T.Near(x, -2560 + 210 * 1.5, 0.01, "left edge with scaling");
            T.Near(y, 206 * 1.5, 0.01, "top edge with scaling");
            var asked = new Box(900, 900, 120, 40);
            var (cx, cy) = Placement.Clear(asked, 960, 1020, main, 408, 200);
            T.Is(Placement.Card(cx, cy, main, 408, 200).Covered(asked) <= 0, "the card stays clear of the control");
        }

        static string Folder() => Path.Combine(Path.GetTempPath(), "HandsFlight-test-" + Guid.NewGuid().ToString("N"));

        static void Settings()
        {
            var folder = Folder();
            var keys = new Keys();
            var s = new Store(folder, keys);
            s.Load();
            s.Brain = BrainChoice.Cloud();
            s.Brain.Model = "maker/one";
            s.Brain.UsdPerTask = 0.25;
            s.Brain.PrivateOnly = false;
            s.Brain.Info = new ModelInfo(new Obj { ["id"] = "maker/one", ["name"] = "Maker: One", ["usdIn"] = 1.0 });
            s.Ears = EarsChoice.Start(EarsKind.Own);
            s.Ears.Address = "http://localhost:8000/v1";
            s.Ears.Language = "ta";
            s.Listen = HotKey.Parse("ctrl+alt+j")!;
            s.Place = new PillPlace { Display = "d", Dx = 12, Up = 40 };
            s.Done = true;
            s.Save();
            var back = new Store(folder, keys);
            back.Load();
            T.Same((back.Brain.Model, back.Brain.UsdPerTask, back.Brain.PrivateOnly), ("maker/one", 0.25, false), "brain");
            T.Same(back.Brain.Info?.Shown, "One", "what the service said");
            T.Same((back.Ears.Kind, back.Ears.Address, back.Ears.Language), (EarsKind.Own, "http://localhost:8000/v1", "ta"), "ears");
            T.Same((back.Listen.Text, back.Place!.Dx, back.Done), ("ctrl+alt+j", 12.0, true), "the window's own");
            var told = back.ForCore()!;
            var provider = (Obj)told["provider"]!;
            T.Same(provider.Text("baseURL"), "https://openrouter.ai/api/v1", "address for the core");
            T.Same(provider.Text("keyName"), "OPENROUTER_API_KEY", "the key has a name");
            T.Is(provider.Flag("mayKeep") && provider.ContainsKey("info"), "choice and facts");
            T.Same(((Obj)told["ears"]!).Text("kind"), "service", "ears for the core");
            T.Same(told.List("ownShortcuts").Cast<string>(), new[] { "ctrl+alt+j", "ctrl+alt+t", "ctrl+alt+." }, "our shortcuts");
            File.WriteAllText(Path.Combine(folder, "settings.json"), "{\"privateApps\":[\"x\"]}");
            T.Same(back.ForCore()!.List("privateApps").Count, 1, "what we do not set is kept");
            File.WriteAllText(Path.Combine(folder, "window.json"), "{broken");
            new Store(folder, keys).Load();
            Directory.Delete(folder, true);
        }

        static void Unreadable()
        {
            var folder = Folder();
            Directory.CreateDirectory(folder);
            var file = Path.Combine(folder, "settings.json");
            File.WriteAllText(file, "{\"privateApps\":[\"diary.exe\"]}", new System.Text.UTF8Encoding(true));
            var store = new Store(folder, new Keys());
            store.Load();
            T.Same(store.ForCore()?.List("privateApps").Count ?? -1, 1, "a file that begins with the mark of UTF-8");
            T.Same(store.Broken, "", "and nothing is wrong with it");

            const string mistake = "{\"privateApps\":[\"diary.exe\",]}";
            File.WriteAllText(file, mistake);
            store = new Store(folder, new Keys()) { Done = true };
            var broke = 0;
            store.Broke = () => broke++;
            store.Load();
            store.Save();
            T.Same(File.ReadAllText(file), mistake, "a file with a mistake is kept as it is");
            T.Is(store.Broken.Contains(file) && store.Broken.Contains("mistake") && broke == 1, "said once, with the file: " + store.Broken);
            var sent = new List<string>();
            var keeper = new Keeper(store, (kind, _) => sent.Add(kind), () => 0);
            keeper.Listen();
            keeper.Submit("open mail", true);
            T.Same(sent.Count, 0, "no session and no request");
            var before = HandsFlight.Settings.Folder;
            try { HandsFlight.Settings.Folder = folder; T.Is(HandsFlight.Settings.Load() == null, "the core is told nothing"); }
            finally { HandsFlight.Settings.Folder = before; }

            // It breaks while we run.
            File.WriteAllText(file, "{}");
            store = new Store(folder, new Keys()) { Done = true };
            store.Load();
            File.WriteAllText(file, mistake);
            keeper = new Keeper(store, (kind, _) => sent.Add(kind), () => 0);
            keeper.Submit("open mail", true);
            store.Listen = HotKey.Parse("ctrl+alt+j")!;
            store.Save();
            T.Same((sent.Count, File.ReadAllText(file)), (0, mistake), "seen before the next session and the next save");

            File.Delete(file);
            store = new Store(folder, new Keys());
            store.Load();
            T.Same(store.Broken, "", "a missing file is normal");
            Directory.Delete(folder, true);
        }

        static void ShortKeys()
        {
            var folder = Folder();
            var keys = new Keys();
            var store = new Store(folder, keys);
            var setup = new SetupModel(store, new Computer());
            keys.Kept["K"] = "abcdefghijklmno";
            T.Same((store.HasKey("K"), store.Ending("K")), (true, (string?)null), "15 letters");
            T.Same(setup.KeyState("K"), ("A key is saved.", KeyLine.Good), "it is there, and no letter of it is shown");
            keys.Kept["K"] = "abcdefghijklmnop";
            T.Same(setup.KeyState("K"), ("Ends in mnop.", KeyLine.Good), "16 letters");
            T.Same(setup.KeyState("L"), ("", KeyLine.None), "none");
        }

        static void Secrets()
        {
            var folder = Folder();
            var keys = new Keys();
            var store = new Store(folder, keys);
            var computer = new Computer();
            var setup = new SetupModel(store, computer);
            setup.Open();
            setup.UseCloud(true);
            const string madeUp = "sk-or-made-up-test-key-0123456789";
            computer.Copied = "not a key";
            setup.Paste(store.Brain.KeyName, true);
            T.Is(keys.Kept.Count == 0 && setup.KeyState(store.Brain.KeyName).kind == KeyLine.Bad, "a wrong key is not kept");
            computer.Copied = madeUp + "\n";
            setup.Paste(store.Brain.KeyName, true);
            T.Same(keys.Read("OPENROUTER_API_KEY"), madeUp, "it goes to the vault");
            T.Same(setup.KeyState("OPENROUTER_API_KEY").line, "Ends in 6789.", "only the end is shown");
            computer.Found = new() { new ModelInfo(new Obj { ["id"] = "maker/one", ["seesPictures"] = true }) };
            setup.LoadModels();
            T.Is(computer.Asked!.Text("model") != "", "the list is asked for with a model");
            store.Brain.Model = "maker/one";
            setup.Try();
            T.Same(setup.Trial, Trial.Works, "the Test button asks check");
            store.Save();
            foreach (var f in Directory.GetFiles(folder)) T.Is(!File.ReadAllText(f).Contains("made-up"), "no key in " + Path.GetFileName(f));
            T.Is(Addresses.KeyName(new Uri("https://example.org/v1")) != "OPENROUTER_API_KEY", "another address, another key");
            T.Is(Addresses.KeyName(new Uri("http://openrouter.ai/v1")) != "OPENROUTER_API_KEY", "not over http");
            T.Is(Addresses.IsAtHome("192.168.1.4") && !Addresses.IsAtHome("192.168.1.4.example.org") && !Addresses.IsAtHome("8.8.8.8"), "home network");
            T.Is(new BrainChoice { Address = "http://example.org/v1" }.Url == null, "no pictures without encryption");
            Directory.Delete(folder, true);
        }

        static void JudgedKeys()
        {
            var folder = Folder();
            var store = new Store(folder, new Keys());
            var pc = new Computer { Copied = "sk-or-made-up-0123456789", Left = 1.25 };
            var setup = new SetupModel(store, pc);
            setup.Open(SetupStep.Brain);
            setup.UseCloud(true);
            const string name = "OPENROUTER_API_KEY";
            T.Is(pc.Judged == 0 && !setup.CanContinue && setup.CanSkip, "without a key nobody is asked");
            pc.Later = new();
            setup.Paste(name, true);
            T.Is(setup.KeyState(name).kind == KeyLine.Checking && !setup.CanContinue && !setup.CanSkip, "it is asked about: " + setup.KeyState(name).line);
            T.Same((pc.AskedKey!.Text("keyName"), pc.AskedKey!.Text("baseURL")), (name, BrainChoice.CloudAddress), "with the name of the key, not the key");
            pc.Later[0]();
            T.Same(setup.KeyState(name), ("Ends in 6789, $1.25 left", KeyLine.Good), "good, and what is left on it");
            T.Is(setup.CanContinue, "and on it goes");

            pc.Judge = KeyAnswer.Refused;
            pc.Copied = "sk-or-made-up-refused-0000";
            setup.Paste(name, true);
            pc.Judge = KeyAnswer.Good;
            pc.Copied = "sk-or-made-up-second-1111";
            setup.Paste(name, true);
            pc.Later[2]();
            pc.Later[1]();
            T.Same(setup.KeyState(name).line, "Ends in 1111, $1.25 left", "the late answer about the older key does not count");
            pc.Copied = "hello";
            setup.Paste(name, true);
            T.Is(setup.KeyState(name).kind == KeyLine.Bad && setup.CanContinue, "a wrong paste does not take the good key away");

            pc.Later = null;
            pc.Judge = KeyAnswer.Refused;
            pc.Copied = "sk-or-made-up-refused-0000";
            setup.Paste(name, true);
            T.Is(setup.KeyState(name).line.StartsWith("OpenRouter did not accept this key.") && !setup.CanContinue && setup.CanSkip, "refused");
            setup.Skip();
            T.Is(setup.StillMissing.Any(m => m.Step == SetupStep.Brain && m.Words == "OpenRouter did not accept the key."), "the last page says it too");
            setup.Back();
            foreach (var (judge, why, words) in new[]
            {
                (KeyAnswer.Untold, "", "This service does not say"), (KeyAnswer.Unknown, "There is no internet connection. Connect and try again.", "There is no internet connection."),
                (KeyAnswer.Unknown, "", "It could not be checked right now."),
            })
            {
                (pc.Judge, pc.Why) = (judge, why);
                setup.JudgeKey();
                T.Is(setup.KeyState(name) is { kind: KeyLine.Unsure } s && s.line.StartsWith("Ends in 0000. " + words) && setup.CanContinue, "nobody knows, so nobody is held back: " + setup.KeyState(name).line);
            }
            Directory.Delete(folder, true);
        }

        static void TriedEars()
        {
            var folder = Folder();
            var store = new Store(folder, new Keys());
            var pc = new Computer();
            var setup = new SetupModel(store, pc);
            setup.Open(SetupStep.Ears);
            setup.Pick(EarsKind.Own);
            setup.TryEars();
            T.Is(pc.AskedEars == null, "not without an address");
            setup.SetEarsAddress("http://localhost:8000/v1");
            setup.TryEars();
            T.Is(setup.EarsTrial == Trial.Works && pc.AskedEars!.Text("baseURL") == "http://localhost:8000/v1", "it answers");
            setup.SetEarsModel("small");
            T.Same(setup.EarsTrial, Trial.None, "another model has not been tried");
            pc.EarsError = "No speech server answers at localhost. Start it, then try again.";
            setup.TryEars();
            T.Same((setup.EarsTrial, setup.EarsTrialError), (Trial.Failed, pc.EarsError), "why not");
            T.Same(SetupWords.Fixing("Windows does not allow the microphone. Open Settings, then Privacy & security, then Microphone."), SetupStep.Microphone, "the page for that");
            Directory.Delete(folder, true);
        }

        static void Downloads()
        {
            const string notFound = "This model was not found. Choose another model in Setup.";
            var folder = Folder();
            var store = new Store(folder, new Keys());
            var pc = new Computer { MemoryGB = 8 };
            var setup = new SetupModel(store, pc);
            T.Same(setup.Explained(notFound), notFound, "nobody has asked for it");
            T.Is(setup.FirstNeeds.Contains("has 8 GB"), "said before the download");
            pc.MemoryGB = 16;
            T.Same(setup.FirstNeeds, "", "enough");
            setup.GetModel();
            pc.Progress!(2_000_000_000, 5_000_000_000);
            T.Same(setup.Explained(notFound), "The model is still downloading, 40%.", "instead of a model that is not there");
            T.Same(setup.Explained("Nothing answers."), "Nothing answers.", "only that sentence");
            setup.GoOnFetching();
            T.Same(pc.Fetches, 1, "it runs already");
            T.Is(setup.FetchWords.Contains("2.0 of 5.0 GB"), "it moves");

            pc.Runs = false;
            pc.Ended!("The download stopped.");
            T.Is(!setup.Fetching && store.Fetching && setup.FetchError.StartsWith("Ollama is closed."), "Ollama was closed: " + setup.FetchError);
            setup.GoOnFetching();
            T.Same(pc.Fetches, 1, "not while it is closed");
            pc.Runs = true;
            setup.GoOnFetching();
            T.Is(pc.Fetches == 2 && setup.Fetching, "it goes on by itself");
            pc.Ended!("The download stopped. Check the internet connection, then press Download.");
            T.Is(!store.Fetching && setup.Explained(notFound).StartsWith("The download of the model stopped."), "another failure waits for the person");
            setup.GoOnFetching();
            T.Same(pc.Fetches, 2, "and does not begin again by itself");

            setup.GetModel();
            var next = new Store(folder, new Keys());
            next.Load();
            var other = new Computer();
            new SetupModel(next, other).GoOnFetching();
            T.Same(other.Fetches, 1, "after a restart too, without opening Setup");
            Directory.Delete(folder, true);
        }

        static void Amounts()
        {
            var before = System.Threading.Thread.CurrentThread.CurrentCulture;
            try
            {
                foreach (var culture in new[] { "en-US", "de-DE", "fr-FR" })
                {
                    System.Threading.Thread.CurrentThread.CurrentCulture = new System.Globalization.CultureInfo(culture);
                    foreach (var (text, usd) in new[] { ("0.10", 0.1), ("0,10", 0.1), (" $2 ", 2), ("1,000.50", 0), ("ten", 0), ("-1", 0), ("", 0) })
                        T.Same(Dollars.Read(text), usd, $"{culture}: {text}");
                }
            }
            finally { System.Threading.Thread.CurrentThread.CurrentCulture = before; }
        }

        static void HeldFiles()
        {
            var folder = Folder();
            string own = Path.Combine(folder, "window.json"), core = Path.Combine(folder, "settings.json");
            var store = new Store(folder, new Keys()) { Done = true };
            store.Save();
            var told = new List<Obj>();
            store.Told = told.Add;
            store.Listen = HotKey.Parse("ctrl+alt+j")!;
            using (new FileStream(core, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                store.Save();
                T.Is(store.IsUnsaved, "somebody holds it");
                T.Is(told.Count == 1 && told[0].List("ownShortcuts").Contains("ctrl+alt+j"), "the core hears of the change all the same");
            }
            store.Save();
            T.Is(!store.IsUnsaved && File.ReadAllText(core).Contains("ctrl+alt+j"), "written as soon as it goes");
            T.Same(told.Count, 1, "and the core is not told twice");

            using (var held = new FileStream(own, FileMode.Open, FileAccess.Read, FileShare.None))
            {
                System.Threading.Tasks.Task.Delay(200).ContinueWith(_ => held.Dispose());
                var back = new Store(folder, new Keys());
                back.Load();
                T.Is(back.Done && back.Listen.Text == "ctrl+alt+j", "a backup that has it open for a moment costs nobody their choices");
            }
            File.WriteAllText(own, "{broken");
            var fresh = new Store(folder, new Keys());
            fresh.Load();
            fresh.Save();
            T.Same(File.ReadAllText(own + ".unreadable"), "{broken", "what could not be read is put aside, not written over");
            T.Is(File.ReadAllText(own).Contains("listenKey"), "and a new file takes its place");
            Directory.Delete(folder, true);
        }

        static void Shortcuts()
        {
            T.Same(HotKey.ListenDefault.Text, "ctrl+alt+space", "default");
            T.Same(HotKey.ListenDefault.Shown, "Ctrl+Alt+Space", "as shown");
            T.Is(HotKey.Parse("a") == null && HotKey.Parse("shift+a") == null && HotKey.Parse("ctrl+nothing") == null, "not a shortcut");
            T.Is(HotKey.Parse("ctrl+c")!.IsNeededElsewhere && HotKey.Parse("alt+f4")!.IsNeededElsewhere, "needed elsewhere");
            T.Is(!HotKey.ListenDefault.IsNeededElsewhere && !HotKey.StopDefault.IsNeededElsewhere, "ours are free");
            var computer = new Computer { Busy = true };
            var folder = Folder();
            var store = new Store(folder, new Keys());
            var setup = new SetupModel(store, computer);
            T.Is(setup.TakenNote.Contains("Ctrl+Alt+Space is used by another program"), "a taken one is said");
            foreach (var shown in new[] { "Ctrl+Alt+Space", "Ctrl+Alt+T", "Ctrl+Alt+." })
                T.Is(setup.TakenNote.Contains(shown + " is used by another program."), "each of the three is said");
            T.Same(HotKey.TypeDefault.Text, "ctrl+alt+t", "typing");
            setup.Record(SetupModel.Slot.Type);
            setup.Pressed(0x20, HotKey.Ctrl | HotKey.Alt);
            T.Same(setup.KeyNote, "Ctrl+Alt+Space is already used here.", "one key, one job");
            setup.Record(SetupModel.Slot.Listen);
            setup.Pressed('A', 0);
            T.Same(setup.KeyNote, "Add Ctrl or Alt to a key.", "a plain key");
            setup.Record(SetupModel.Slot.Listen);
            setup.Pressed('Q', HotKey.Ctrl | HotKey.Alt);
            T.Same(setup.KeyNote, "Ctrl+Alt+Q types a letter on your keyboard. Choose another one.", "a letter of this keyboard");
            setup.Pressed(0x1B, 0);
            T.Is(setup.Recording == null, "Esc keeps the old one");
            if (Directory.Exists(folder)) Directory.Delete(folder, true);
        }

        static void Typing()
        {
            Exception? failed = null;
            var thread = new System.Threading.Thread(() =>
            {
                try
                {
                    var view = new TypeView("yes");
                    var sent = new List<string>();
                    view.Submit = (t, byHand) => sent.Add($"{t} {byHand}");
                    using var source = new System.Windows.Interop.HwndSource(new System.Windows.Interop.HwndSourceParameters("t") { Width = 0, Height = 0, WindowStyle = 0 });
                    void Return() => view.Field.RaiseEvent(new System.Windows.Input.KeyEventArgs(System.Windows.Input.Keyboard.PrimaryDevice, source, 0, System.Windows.Input.Key.Return)
                        { RoutedEvent = System.Windows.UIElement.PreviewKeyDownEvent });
                    // No message of the person's hand is being handled, as when another program raises the key.
                    Return();
                    T.Same(sent, new[] { "yes False" }, "a program's");
                    view.FromThePerson = () => true;
                    Return();
                    T.Same(sent, new[] { "yes False", "yes True" }, "the person's");
                }
                catch (Exception e) { failed = e; }
                System.Windows.Threading.Dispatcher.CurrentDispatcher.InvokeShutdown();
            }) { IsBackground = true };
            thread.SetApartmentState(System.Threading.ApartmentState.STA);
            thread.Start();
            T.Is(thread.Join(20000), "it ended");
            T.Is(failed == null, failed?.ToString() ?? "no error");
        }

        static void Warnings()
        {
            var stop = HotKey.StopDefault;
            T.Same(PillState.Warning(false, stop, null), "", "all is well");
            T.Is(PillState.Warning(true, stop, null).Contains("Esc twice does not work"), "no hooks");
            T.Is(PillState.Warning(false, null, stop.Shown).Contains(stop.Shown), "taken");
            T.Is(PillState.Warning(true, null, stop.Shown).Contains("do not work"), "both");

            var now = 0.0;
            var pill = new PillModel(new Actions(), () => now) { Ready = true };
            pill.Warning = PillState.Warning(true, stop, null);
            T.Is(pill.State.Mode == PillMode.Problem && pill.State.Line.Contains("Esc twice") && !pill.State.IsCompact, "on the pill: " + pill.State.Line);
            T.Same(pill.State.Controls, new[] { PillControl.Grip, PillControl.Start }, "and it can still be started");
            now = 100;
            pill.Tick();
            T.Is(pill.State.Line.Contains("Esc twice"), "it stays");
            pill.Apply(new Snapshot { Phase = Phase.Acting, StartedAt = 1, Caption = "Opening Mail" });
            T.Same(pill.State.Line, "Opening Mail", "a task speaks for itself");
            pill.Apply(new Snapshot());
            pill.Warning = "";
            T.Is(pill.State.Mode == PillMode.Off && pill.State.Line == "", "gone when it works again");
        }

        static void TakenShortcut()
        {
            Exception? failed = null;
            var thread = new System.Threading.Thread(() =>
            {
                try
                {
                    var rare = HotKey.Parse("ctrl+alt+shift+f11")!;
                    var free = false;
                    var tray = new Tray { Register = (_, _, _, _) => free };
                    tray.Keys(null, null, rare);
                    T.Same(tray.StopTaken?.Text, rare.Text, "another program has it");
                    tray.TryAgain();
                    T.Same(tray.StopTaken?.Text, rare.Text, "still");
                    free = true;
                    tray.TryAgain();
                    T.Is(tray.StopTaken == null, "ours when the other lets go");
                    tray.Keys(null, null, null);
                    T.Is(tray.StopTaken == null, "and none while a shortcut is recorded");
                    tray.Dispose();
                }
                catch (Exception e) { failed = e; }
                System.Windows.Threading.Dispatcher.CurrentDispatcher.InvokeShutdown();
            }) { IsBackground = true };
            thread.SetApartmentState(System.Threading.ApartmentState.STA);
            thread.Start();
            T.Is(thread.Join(20000), "it ended");
            T.Is(failed == null, failed?.ToString() ?? "no error");
        }

        static void Watching()
        {
            var folder = Folder();
            var keys = new Keys();
            var store = new Store(folder, keys);
            var pc = new Computer { Copied = "sk-or-made-up-0123456789", Found = new() { new ModelInfo(new Obj { ["id"] = "maker/one", ["name"] = "Maker: One", ["seesPictures"] = true }) } };
            var setup = new SetupModel(store, pc);
            setup.Open(SetupStep.Brain);
            setup.UseCloud(true);
            setup.Paste("OPENROUTER_API_KEY", true);
            T.Is(setup.LiveModels.Count == 0, "none before the list is there");
            setup.Next();
            T.Same(setup.LiveModels.Count, 3, "they come with the list");
            T.Is(setup.LiveWords == null && setup.Live == LiveState.Unknown && pc.AskedLive.Count == 0, "off until it is chosen");
            T.Is(!setup.Brain.Provider(true)!.ContainsKey("live"), "off is no word to the core");
            var says = () => string.Join(" ", new PrivacyFacts(setup.Brain, setup.Ears).Leaves);
            T.Is(!says().Contains("watching live"), "the privacy page is silent about it");
            var before = setup.Marked;

            // The model that does the steps can watch too, when it has eyes.
            setup.Choose(pc.Found[0]);
            setup.WatchWith(LiveModel.Same);
            T.Same(setup.Brain.Provider(true)!.Text("live"), "same", "the core's word for it");
            T.Is(setup.LiveWords!.Contains("Each one counts toward your limits.") && says().Contains("up to three small pictures"), setup.LiveWords);
            setup.Choose(new ModelInfo(new Obj { ["id"] = "maker/words", ["name"] = "Words" }));
            T.Is(setup.Brain.LiveModel == "" && setup.LiveModels.All(m => m.Id != LiveModel.Same), "a model without eyes cannot watch");
            setup.Choose(pc.Found[0]);
            pc.AskedLive.Clear();

            var first = setup.LiveModels[1].Id;
            setup.WatchWith(first);
            T.Same((pc.AskedLive.Single().Text("live"), setup.Live), (first, LiveState.Ready), "the first one is tried");
            T.Same(setup.Brain.Provider(true)!.Text("live"), first, "the core is told");
            T.Is(setup.Marked != before, "it needs a new session");
            T.Is(setup.LiveWords!.StartsWith("The live model is ready.") && setup.LiveWords.Contains("does not cover live models"), setup.LiveWords);
            T.Is(says().Contains("up to one a second") && says().Contains("does not cover live models"), says());
            setup.SetPrivateOnly(false);
            T.Is(!setup.LiveWords.Contains("does not cover") && says().Contains("watching live") && !says().Contains("does not cover"), "nothing to warn about");
            setup.SetPrivateOnly(true);

            // Setup is opened again, and the list is not there yet.
            var back = new Store(folder, keys);
            back.Load();
            T.Same(back.Brain.LiveModel, first, "read back");
            var again = new SetupModel(back, new Computer { Runs = false });
            again.Open(SetupStep.Model);
            T.Same((again.Brain.LiveModel, again.LiveModels.Count, again.Live), (first, 0, LiveState.Unknown), "the choice stays without the list");
            T.Is(again.LiveWords!.StartsWith("It gets up to one picture a second"), again.LiveWords);

            pc.NotWatching = "Leave at least $1 on it.";
            setup.WatchWith(setup.LiveModels[2].Id);
            T.Same((setup.Live, setup.LiveWords), (LiveState.Trouble, pc.NotWatching), "why not");
            T.Is(setup.CanContinue, "the usual model does the steps then");

            pc.Later = new();
            setup.WatchWith(first);
            T.Same((setup.Live, setup.LiveWords), (LiveState.Checking, "Trying the live model."), "it is asked about");
            setup.WatchWith(null);
            pc.Later[0]();
            T.Is(setup.Live == LiveState.Unknown && setup.LiveWords == null, "the late answer does not count");
            pc.Later = null;
            pc.NotWatching = null;

            setup.WatchWith(first);
            setup.UseCloud(false);
            T.Is(setup.Brain.LiveModel == "" && setup.Live == LiveState.Unknown, "off on this computer");
            setup.UseCloud(true);
            T.Same(setup.Live, LiveState.Unknown, "not tried since");
            setup.SetAddress("https://models.example.com/v1");
            T.Is(setup.Brain.LiveModel == "" && setup.Live == LiveState.Unknown, "another service has other names");
            setup.UseCloud(false);
            store.Brain.LiveModel = "maker/live-small";
            setup.Use(LocalProgram.All[1]);
            T.Same(store.Brain.LiveModel, "", "nor another program");
            store.Brain.LiveModel = LiveModel.Same;
            T.Is(setup.LiveWords!.Contains("A step may take a little longer.") && !says().Contains("watching live"), "nothing leaves this computer");
            store.Brain.LiveModel = "";
            Directory.Delete(folder, true);
        }

        static void WatchingWire()
        {
            var sent = new List<string>();
            Obj? reply = null;
            var helper = new SetupHelper((kind, _, answer) => { sent.Add(kind); answer(reply); }, then => then());
            Obj Read(string json)
            {
                var b = System.Text.Encoding.UTF8.GetBytes(json);
                return Json.Read(b, b.Length);
            }
            var live = new List<LiveModel>();
            reply = Read("{\"models\":[{\"id\":\"a/one\"}],\"live\":[{\"id\":\"openai/small\",\"name\":\"Small\"},{\"id\":\"google/live\",\"name\":\"Live\"}]}");
            helper.Models(new Obj(), (_, offered, _) => live = offered);
            T.Same(live.Select(m => m.Id + " " + m.Name), new[] { "openai/small Small", "google/live Live" }, "in the order of the core, the cheapest first");
            reply = Read("{\"models\":[]}");
            helper.Models(new Obj(), (_, offered, _) => live = offered);
            T.Same(live.Count, 0, "none");
            string? why = "unasked";
            reply = Read("{\"ok\":true,\"ms\":300}");
            helper.CheckLive(new Obj(), e => why = e);
            T.Same((sent.Last(), why), ("checkLive", (string?)null), "it opens");
            reply = Read("{\"error\":\"The limit of the key is too low.\"}");
            helper.CheckLive(new Obj(), e => why = e);
            T.Same(why, "The limit of the key is too low.", "the core's sentence");
            reply = null;
            helper.CheckLive(new Obj(), e => why = e);
            T.Same(why, "It could not be tried right now.", "no answer");
        }

        static void Sessions()
        {
            var folder = Folder();
            var store = new Store(folder, new Keys()) { Done = true };
            var sent = new List<string>();
            var now = 0.0;
            var k = new Keeper(store, (kind, body) => sent.Add(kind + " " + System.Text.Encoding.UTF8.GetString(Json.Bytes(body))), () => now);
            k.Submit("open mail", true);
            T.Same(sent.Count, 2, "a typed request starts a session first");
            T.Is(sent[0].Contains("\"deaf\":true"), "without the microphone");
            T.Is(sent[1].Contains("\"byHand\":true"), "the person pressed Return");
            k.Submit("yes", false);
            T.Is(sent.Last().Contains("\"byHand\":false"), "a program did");
            k.Follow(new Snapshot { Phase = Phase.Idle, Deaf = true });
            now = 61;
            k.Tick();
            T.Is(sent.Last().Contains("\"on\":false"), "it rests after a minute");
            k.Listen();
            sent.Clear();
            k.Leave(Away.Locked);
            T.Is(sent.Single().Contains("\"on\":false"), "locked screen");
            k.ComeBack(Away.Locked);
            T.Is(sent.Last().Contains("\"on\":true"), "back, and it listens again");
            sent.Clear();
            k.Leave(Away.Asleep);
            k.Leave(Away.Dark);
            k.Leave(Away.Locked);
            k.ComeBack(Away.Asleep);
            k.ComeBack(Away.Dark);
            k.ComeBack(Away.Elsewhere);
            k.SettingsChanged(false);
            T.Same(sent.Count, 1, "it woke up, but the screen is still locked: the microphone stays closed");
            k.ComeBack(Away.Locked);
            T.Is(sent.Count == 2 && sent.Last().Contains("\"on\":true"), "unlocked, and it listens again");
            k.Leave(Away.Dark);
            sent.Clear();
            k.Listen();
            T.Is(sent.Last().Contains("\"on\":true"), "whoever clicks is here, whatever Windows said last");
            k.ComeBack(Away.Dark);
            T.Same(sent.Count, 1, "and nothing begins anew");
            k.Leave(Away.Broken);
            sent.Clear();
            k.Listen();
            k.Submit("open mail", true);
            T.Same(sent.Count, 0, "a broken settings file stays a reason");
            k.ComeBack(Away.Broken);
            sent.Clear();
            var barred = new Keeper(store, (kind, body) => sent.Add(kind), () => now, barred: true);
            barred.Submit("open mail", true);
            barred.Listen();
            barred.SettingsChanged(true);
            barred.Leave(Away.Locked);
            barred.ComeBack(Away.Locked);
            T.Same(sent.Count, 0, "started as administrator: no session and no request goes to the core");
            if (Directory.Exists(folder)) Directory.Delete(folder, true);
        }

        /// On the desktop of the test, which nobody sees.
        static void OurIcon()
        {
            Exception? failed = null;
            var thread = new System.Threading.Thread(() =>
            {
                try
                {
                    var tray = new Tray { Menu = () => (MenuState.Of(new Snapshot()), "", "") };
                    tray.Open(200, 200);
                    // The icon is not there, so the menu is put beside the point, inside the screen.
                    var screen = WindowNative.Displays()[0];
                    // Near the top of the screen, so the menu hangs below it.
                    var (w, h) = (200.0, 200 + 30 * screen.Scale);
                    T.Is(tray.Covers((int)w, (int)h), "in the menu");
                    T.Is(!tray.Covers((int)screen.Work.Right - 2, (int)screen.Work.Bottom - 2), "far from it");
                    tray.CloseMenu();
                    T.Is(!tray.Covers((int)w, (int)h), "nothing there after");
                    tray.IconArea = new[] { new Box(1800, 1040, 24, 40) };
                    T.Is(tray.Covers(1810, 1060) && !tray.Covers(1700, 1060), "on the icon, and beside it");
                    tray.Dispose();
                    MenuRows();
                }
                catch (Exception e) { failed = e; }
                System.Windows.Threading.Dispatcher.CurrentDispatcher.InvokeShutdown();
            }) { IsBackground = true };
            thread.SetApartmentState(System.Threading.ApartmentState.STA);
            thread.Start();
            T.Is(thread.Join(20000), "it ended");
            T.Is(failed == null, failed?.ToString() ?? "no error");
        }

        static void MenuRows()
        {
            var state = MenuState.Of(new Snapshot { Phase = Phase.Acting, StartedAt = 1 });
            var lines = MenuLine.Of(state, "Quick One", "Your own model", HotKey.ListenDefault, HotKey.TypeDefault, HotKey.StopDefault);
            T.Same(lines.Count(l => l.Rule), 2, "two lines between the groups");
            T.Same(lines.Where(l => !l.Rule).Select(l => l.Item), state.Items, "same items, same order");
            T.Same(lines.Single(l => l.On).Item, HandsFlight.MenuItem.Silence, "listening is on");
            T.Same(lines[0].Key, HotKey.StopDefault.Shown, "the key of Stop");
            var view = new MenuView(false, state.Title, lines);
            var chosen = new List<HandsFlight.MenuItem>();
            var gone = 0;
            view.Chosen = chosen.Add;
            view.Gone = () => gone++;
            var last = view.All.Count - 1;
            view.Key(System.Windows.Input.Key.Up);
            T.Same(view.Picked, last, "up starts at the end");
            view.Key(System.Windows.Input.Key.Down);
            T.Same(view.Picked, 0, "and goes round");
            view.Key(System.Windows.Input.Key.End);
            view.Key(System.Windows.Input.Key.Home);
            T.Same(view.Picked, 0, "Home");
            view.Key(System.Windows.Input.Key.Enter);
            view.Letter('q');
            T.Same(chosen, new[] { HandsFlight.MenuItem.Stop, HandsFlight.MenuItem.Quit }, "Return, and a letter that only one row has");
            view.Letter('s');
            var first = view.Picked;
            view.Letter('s');
            T.Is(view.Picked != first && chosen.Count == 2, "a letter of several moves between them");
            view.Key(System.Windows.Input.Key.Escape);
            T.Same(gone, 1, "Esc");
            var peer = System.Windows.Automation.Peers.UIElementAutomationPeer.CreatePeerForElement(view.All[0]);
            T.Same(peer.GetAutomationControlType(), System.Windows.Automation.Peers.AutomationControlType.MenuItem, "a menu item to screen readers");
            T.Same(peer.GetName(), "Stop this task", "its name");

            var screen = new Display { Bounds = new Box(0, 0, 1920, 1080), Work = new Box(0, 0, 1920, 1040) };
            T.Same(Placement.Menu(new Box(1700, 1040, 24, 40), 300, 400, screen), (1562.0, 640.0), "taskbar below");
            T.Same(Placement.Menu(new Box(1890, 1040, 24, 40), 300, 400, screen), (1620.0, 640.0), "kept inside");
            screen.Work = new Box(0, 40, 1920, 1040);
            T.Same(Placement.Menu(new Box(1700, 0, 24, 40), 300, 400, screen), (1562.0, 40.0), "above");
            screen.Work = new Box(60, 0, 1860, 1080);
            T.Same(Placement.Menu(new Box(0, 1000, 60, 40), 300, 400, screen), (60.0, 680.0), "on the left");
            screen.Work = new Box(0, 0, 1860, 1080);
            T.Same(Placement.Menu(new Box(1860, 500, 60, 40), 300, 400, screen), (1560.0, 320.0), "on the right");
            screen.Work = screen.Bounds;
            T.Same(Placement.Menu(new Box(1700, 1040, 24, 40), 300, 400, screen), (1562.0, 640.0), "a taskbar that hides");
        }

        static void Bookmark()
        {
            var done = new Snapshot { Phase = Phase.Idle, Caption = "Calculator is open.", Receipt = "1.8 s", CanRemember = true };
            var s = PillState.Of(done, ready: true);
            T.Same(s.Controls, new[] { PillControl.Grip, PillControl.Stop, PillControl.Remember }, "after a task that worked");
            T.Same(PillLayout.Rect(PillControl.Remember, s), PillLayout.Rect(PillControl.Resume, s), "where Resume would be");
            T.Same(PillLayout.Trailing(s), 10 + 2 * (PillLayout.Round + 8), "the words make room");
            T.Same(PillLayout.ReceiptWidth("1.8 s"), PillLayout.Width("1.8 s") + 16, "the receipt is measured");
            T.Same(PillLayout.LineWidth(s), PillLayout.Wide - PillLayout.Row - PillLayout.Trailing(s) - PillLayout.ReceiptWidth("1.8 s"), "and leaves the rest to the words");
            done.CanRemember = false;
            var without = PillState.Of(done, ready: true);
            T.Is(!without.Controls.Contains(PillControl.Remember) && !s.Looks(without), "only when the core says so");
            done.CanRemember = true;
            done.CanGoOn = true;
            var on = PillState.Of(done, ready: true).Controls;
            T.Is(on.Contains(PillControl.Resume) && !on.Contains(PillControl.Remember), "never beside Resume");
            done.CanGoOn = false;
            var small = PillState.Of(done, read: true, ready: true);
            T.Is(small.IsCompact && !small.Controls.Contains(PillControl.Remember), "not in the small pill");
            T.Is(!PillState.Of(done, ready: true, held: true).Controls.Contains(PillControl.Remember), "nor while it is held small");
            T.Is(!PillState.Of(done, ready: true, warning: "Esc twice does not work now.").Controls.Contains(PillControl.Remember), "nor beside a warning");
            T.Is(!PillState.Of(new Snapshot { Phase = Phase.Acting, Caption = "Opening", StartedAt = 1, CanRemember = true }).Controls.Contains(PillControl.Remember), "nor during a task");

            var a = new Actions();
            var now = 50.0;
            var m = new PillModel(a, () => now) { Ready = true };
            m.Apply(done);
            m.Press(PillControl.Remember);
            T.Same(a.Done, new[] { "remember" }, "a press");
            m.Hover(PillControl.Remember);
            now = 70;
            m.Tick();
            T.Is(m.State.Controls.Contains(PillControl.Remember), "it does not vanish under the pointer");
            m.Hover(null);
            m.Tick();
            T.Is(!m.State.Controls.Contains(PillControl.Remember), "and goes with the words");
        }

        static void Remembered()
        {
            var job = new Job { App = "Notepad" };
            T.Same(job.About, "Notepad \u00B7 not used yet", "never");
            job.Runs = 1;
            T.Same(job.About, "Notepad \u00B7 used once", "once");
            job.Runs = 4;
            T.Same(job.About, "Notepad \u00B7 used 4 times", "often");
            job.Off = true;
            T.Same(job.About, "Notepad looks different now. Do it once more, then remember it again.", "off");

            var folder = Folder();
            var store = new Store(folder, new Keys()) { Done = true };
            var pc = new Computer { Known = { new Job { Id = "a" }, new Job { Id = "b" }, new Job { Id = "c" } } };
            var closed = 0;
            var setup = new SetupModel(store, pc) { Finished = () => closed++ };
            setup.OpenJobs();
            T.Same((setup.Aside, setup.Jobs!.Count), (SetupModel.Page.Jobs, 3), "the list");
            setup.Forget(setup.Jobs![0]);
            T.Same(setup.Jobs!.Select(j => j.Id), new[] { "b", "c" }, "one is gone");
            pc.NotRemoved = "I could not save that.";
            setup.Forget(setup.Jobs![0]);
            T.Same((setup.JobNote, setup.Jobs!.Count), ("I could not save that.", 2), "why it stayed");
            pc.NotRemoved = null;
            pc.Removed.Clear();
            setup.ForgetAllJobs();
            T.Is(setup.AsksToForgetAll && pc.Removed.Count == 0, "the first click only asks");
            setup.ForgetAllJobs();
            T.Same(pc.Removed, new[] { "all" }, "the second one does it");
            T.Is(!setup.AsksToForgetAll && setup.Jobs!.Count == 0 && setup.JobNote == "", "nothing left");
            setup.CloseAside();
            T.Same(closed, 1, "opened alone, Done closes the window");
            setup.Leave();
            setup.Open();
            setup.OpenJobs();
            setup.CloseAside();
            T.Same((closed, setup.Aside), (1, SetupModel.Page.None), "from the middle of Setup it goes back there");
            if (Directory.Exists(folder)) Directory.Delete(folder, true);
        }

        static void RememberedWire()
        {
            var sent = new List<string>();
            string Text(Obj o) => System.Text.Encoding.UTF8.GetString(Json.Bytes(o));
            Obj? reply = null;
            Obj Read(string json)
            {
                var b = System.Text.Encoding.UTF8.GetBytes(json);
                return Json.Read(b, b.Length);
            }
            var helper = new SetupHelper((kind, body, answer) => { sent.Add(kind + " " + Text(body)); answer(reply); }, then => then());
            reply = Read("{\"jobs\":[{\"id\":\"1\",\"words\":\"show the display settings\",\"app\":\"Settings\",\"runs\":3},{\"id\":\"2\",\"words\":\"b\",\"app\":\"Notepad\",\"runs\":0,\"off\":true}]}");
            var found = new List<Job>();
            helper.Jobs((jobs, _) => found = jobs!);
            T.Same(found.Select(j => $"{j.Id} {j.Words} {j.App} {j.Runs} {j.Off}"), new[] { "1 show the display settings Settings 3 False", "2 b Notepad 0 True" }, "as the core lists them");
            reply = Read("{}");
            string? why = "unasked";
            helper.RemoveJob("1", e => why = e);
            T.Is(why == null, "removed");
            reply = Read("{\"error\":\"I could not save that.\"}");
            helper.RemoveJobs(e => why = e);
            T.Same(why, "I could not save that.", "the core's sentence");
            reply = null;
            helper.Jobs((jobs, e) => why = jobs == null ? e : "");
            T.Same(why, "The list could not be read right now.", "no answer");
            T.Same(sent, new[] { "jobs {}", "removeJob {\"job\":\"1\"}", "removeJobs {}", "jobs {}" }, "what is asked");

            sent.Clear();
            var folder = Folder();
            new Keeper(new Store(folder, new Keys()), (kind, body) => sent.Add(kind + " " + Text(body)), () => 0).Remember();
            T.Same(sent, new[] { "do {\"what\":\"remember\"}" }, "have it remembered");
            if (Directory.Exists(folder)) Directory.Delete(folder, true);
        }

        static void Menus()
        {
            T.Same(MenuState.Of(new Snapshot()).Title, "Not listening", "off");
            var running = MenuState.Of(new Snapshot { Phase = Phase.Acting, StartedAt = 1, Steps = 2, Usd = 0.012 });
            T.Same(running.Title, "Working, 2 steps, $0.012", "working");
            T.Same(running.Items[0], HandsFlight.MenuItem.Stop, "Stop is first");
            T.Is(!MenuState.Of(new Snapshot(), typesOnly: true).Items.Contains(HandsFlight.MenuItem.Listen), "no listening when typing only");
            var done = MenuState.Of(new Snapshot { Phase = Phase.Idle, CanRemember = true });
            T.Same(done.Items[0], HandsFlight.MenuItem.Remember, "remembering is on top");
            T.Is(!MenuState.Of(new Snapshot { Phase = Phase.Acting, StartedAt = 1, CanRemember = true }).Items.Contains(HandsFlight.MenuItem.Remember), "only when idle");
            T.Is(!MenuState.Of(new Snapshot { Phase = Phase.Idle }).Items.Contains(HandsFlight.MenuItem.Remember), "only when there is something");
            T.Same(done.Items.IndexOf(HandsFlight.MenuItem.Jobs), done.Items.IndexOf(HandsFlight.MenuItem.Type) + 1, "the list after typing");
            T.Same(MenuState.Words(HandsFlight.MenuItem.Remember) + "|" + MenuState.Words(HandsFlight.MenuItem.Jobs), "Remember the last task|Remembered tasks\u2026", "their words");
            bool Listed(string model, string ears) => MenuLine.Of(done, model, ears, null, null, null).Any(l => !l.Rule && l.Item == HandsFlight.MenuItem.Jobs);
            T.Is(Listed("Quick One", "Your own model") && !Listed("", ""), "only once Setup is done");
        }
    }
}
