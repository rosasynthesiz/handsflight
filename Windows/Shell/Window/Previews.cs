using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HandsFlight
{
    /// Draws every state and page into pictures, without a window: `HandsFlight.exe --previews FOLDER`.
    /// Light is on the left and dark on the right. All names and keys in them are made up.
    static class Previews
    {
        const double At = 1000.3;

        sealed class NoKeys : IKeyStore
        {
            public readonly Dictionary<string, string> Kept = new();
            public string? Read(string name) => Kept.TryGetValue(name, out var k) ? k : null;
            public void Write(string name, string key) => Kept[name] = key;
        }

        /// A computer and a core that are made up.
        sealed class Pretend : ISetupHelper
        {
            public bool Allowed = true, Here = true, Runs = true, Silent, Busy;
            public List<ModelInfo>? Found = new();
            public string? Wrong, Copied;
            /// Set: a download that has come this far, or has ended.
            public bool Arrived;
            public List<LiveModel> Watchers = new();
            public List<Job> Known = new();
            public void Jobs(Action<List<Job>?, string?> answer) => answer(Known, null);
            public void RemoveJob(string id, Action<string?> answer) => answer(null);
            public void RemoveJobs(Action<string?> answer) => answer(null);
            public string? NotWatching;
            public void Models(Obj provider, Action<List<ModelInfo>?, List<LiveModel>, string?> answer) { if (!Silent) answer(Found, Watchers, null); }
            public void CheckLive(Obj provider, Action<string?> answer) { if (!Silent) answer(NotWatching); }
            public void Check(Obj provider, Action<string?> answer) { if (!Silent) answer(Wrong); }
            public KeyAnswer Judge = KeyAnswer.Good;
            public int MemoryGB { get; set; } = 32;
            public void CheckKey(Obj provider, Action<KeyAnswer, double?, string> answer) { if (!Silent) answer(Judge, 1.25, ""); }
            public void CheckEars(Obj ears, Action<string?> answer) { if (!Silent) answer(Wrong); }
            public void WhenRunning(LocalProgram p, Action then) { }
            public bool ProgramIsHere(LocalProgram p) => Here;
            public bool ProgramRuns(LocalProgram p) => Runs;
            public void OpenProgram(LocalProgram p) { }
            public void OpenPage(string url) { }
            public Action Fetch(string address, string model, Action<long, long> progress, Action<string?> ended)
            {
                progress(Arrived ? 6_000_000_000 : 2_300_000_000, 6_000_000_000);
                if (Arrived) { Found = new() { Local(model) }; ended(null); }
                return () => { };
            }
            public bool MicrophoneAllowed() => Allowed;
            public void OpenMicrophoneSettings() { }
            public string? Clipboard() => Copied;
            public bool Taken(HotKey k) => Busy;
            public bool TypesLetter(HotKey k) => false;
        }

        sealed class NoActions : IPillActions
        {
            public void Stop() { }
            public void Listen() { }
            public void Silence() { }
            public void Resume() { }
            public void Remember() { }
            public void Answer(bool yes, string question) { }
            public void Type() { }
            public void Fix(string problem) { }
        }

        public static void Write(string folder)
        {
            Directory.CreateDirectory(folder);
            Pills(folder);
            Extras(folder);
            Setup(folder);
            Menus(folder);
        }

        static void Save(string path, double width, double height, Action<DrawingContext> draw)
        {
            var visual = new DrawingVisual();
            using (var g = visual.RenderOpen()) draw(g);
            var bitmap = new RenderTargetBitmap((int)Math.Ceiling(width * 2), (int)Math.Ceiling(height * 2), 192, 192, PixelFormats.Pbgra32);
            bitmap.Render(visual);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(bitmap));
            using var file = File.Create(path);
            png.Save(file);
        }

        static BitmapSource Render(FrameworkElement view, double width, double height)
        {
            view.Measure(new Size(width, height));
            view.Arrange(new System.Windows.Rect(0, 0, width, height));
            view.UpdateLayout();
            var bitmap = new RenderTargetBitmap((int)(width * 2), (int)(height * 2), 192, 192, PixelFormats.Pbgra32);
            bitmap.Render(view);
            return bitmap;
        }

        static readonly Color lightDesk = Color.FromRgb(255, 255, 255), darkDesk = Color.FromRgb(0, 0, 0);

        static void Pair(string path, double width, double height, Func<bool, BitmapSource> one, double gap = 0) => Save(path, width * 2 + gap, height, g =>
        {
            foreach (var dark in new[] { false, true })
            {
                var x = dark ? width + gap : 0;
                g.DrawRectangle(Ink.Paint(dark ? darkDesk : lightDesk), null, new System.Windows.Rect(x, 0, width, height));
                g.DrawImage(one(dark), new System.Windows.Rect(x, 0, width, height));
            }
        });

        // MARK: the pill

        static Question Ask(string text) => new() { Id = "1", Text = text, Say = "send", Expires = At + 12.6 };

        static void Pills(string folder)
        {
            const string said = "open my mail and find the invoice from last week";
            var states = new (string name, Snapshot s)[]
            {
                ("pill-off", new Snapshot { Phase = Phase.Off }),
                ("pill-1-rest", new Snapshot { Phase = Phase.Idle }),
                ("pill-2-hearing", new Snapshot { Phase = Phase.Hearing, Heard = said }),
                ("pill-2-unsure", new Snapshot { Phase = Phase.Hearing, Heard = "and then we went", Unsure = true }),
                ("pill-2-unsure-in-a-task", new Snapshot { Phase = Phase.Hearing, Heard = "and then we went", Unsure = true, StartedAt = 1, Caption = "You took over. Say \u201Cgo on\u201D when ready." }),
                ("pill-3-thinking", new Snapshot { Phase = Phase.Thinking, Heard = "open my mail", StartedAt = 1 }),
                ("pill-4-acting", new Snapshot { Phase = Phase.Acting, Caption = "Clicking \u201CInbox\u201D", StartedAt = 1 }),
                ("pill-5-receipt", new Snapshot { Phase = Phase.Idle, Caption = "Calculator is open.", Receipt = "1.8 s \u00B7 $0.0002" }),
                ("pill-5-remember", new Snapshot { Phase = Phase.Idle, Caption = "Your notes are open with a new note.", Receipt = "6.4 s \u00B7 $0.0011", CanRemember = true }),
                ("pill-4-live", new Snapshot { Phase = Phase.Acting, Caption = "Opening Notepad", StartedAt = 1, Watching = true }),
                ("pill-4-live-long", new Snapshot { Phase = Phase.Thinking, Caption = "Reading the page about the night trains to the coast", StartedAt = 1, Watching = true }),
                ("pill-4-live-hearing", new Snapshot { Phase = Phase.Hearing, Heard = said, StartedAt = 1, Watching = true }),
                ("pill-5-asking", new Snapshot { Phase = Phase.Confirming, StartedAt = 1, Question = Ask("Send this email?") }),
                ("question-long", new Snapshot { Phase = Phase.Confirming, StartedAt = 1, Question = Ask("Delete the 14 files in \u201COld drafts\u201D, including \u201CBudget for next year, final, checked.xlsx\u201D? They go to the Recycle Bin of this computer, and you can bring them back from there for a while.") }),
                ("pill-6-paused", new Snapshot { Phase = Phase.Paused, Caption = "You took over. Say \u201Cgo on\u201D when ready.", StartedAt = 1 }),
                ("pill-7-problem", new Snapshot { Phase = Phase.Failed, Problem = "The key was not accepted. Open Setup and paste it again." }),
                ("pill-7-problem-barred", new Snapshot { Phase = Phase.Failed, Problem = Keys.Barred }),
                ("pill-7-problem-plain", new Snapshot { Phase = Phase.Failed, Problem = "The page did not answer." }),
                ("pill-note", new Snapshot { Phase = Phase.Idle, Note = new Note { Id = "n", Text = "Your next meeting is at 3 pm, in room 2.", Heard = "when is my next meeting" } }),
                ("pill-note-asks", new Snapshot { Phase = Phase.Idle, Note = new Note { Id = "m", Text = "Which of the two invoices do you mean, May or June?", Heard = "send the invoice", Asks = true } }),
            };
            foreach (var (name, s) in states)
            {
                var state = PillState.Of(s, ready: true);
                var motion = new MarkMotion(state.Mode) { Beat = At - 0.25 };
                var height = PillLayout.Height(state) + 64;
                const double width = PillLayout.Wide + 64;
                // Light desk, dark desk, a colourful one. The pill itself is the same in light and dark.
                Save(Path.Combine(folder, name + ".png"), width * 3, height, g =>
                {
                    var desks = new Brush[] { Ink.Paint(lightDesk), Ink.Paint(darkDesk), new LinearGradientBrush(new GradientStopCollection { new(Color.FromRgb(214, 64, 92), 0), new(Color.FromRgb(240, 196, 48), 0.5), new(Color.FromRgb(40, 110, 200), 1) }, 20) };
                    for (var i = 0; i < 3; i++)
                    {
                        g.DrawRectangle(desks[i], null, new System.Windows.Rect(width * i, 0, width, height));
                        var view = new PillView { FrozenAt = At };
                        view.Show(state, motion, _ => 0.6);
                        var full = Render(view, PillLayout.PanelW, PillLayout.PanelH);
                        // Cut to the lower part, where the pill is.
                        g.PushClip(new RectangleGeometry(new System.Windows.Rect(width * i, 0, width, height)));
                        g.DrawImage(full, new System.Windows.Rect(width * i - (PillLayout.PanelW - width) / 2, height - PillLayout.PanelH + 16, PillLayout.PanelW, PillLayout.PanelH));
                        g.Pop();
                    }
                });
            }
        }

        // MARK: the tray menu

        static void Menus(string folder)
        {
            var states = new (string name, Snapshot s)[]
            {
                ("menu-1-not-listening", new Snapshot { Phase = Phase.Off }),
                ("menu-2-listening", new Snapshot { Phase = Phase.Idle }),
                ("menu-2-remember", new Snapshot { Phase = Phase.Idle, CanRemember = true }),
                ("menu-3-working", new Snapshot { Phase = Phase.Acting, StartedAt = 1, Steps = 3, Usd = 0.012 }),
                ("menu-4-waiting", new Snapshot { Phase = Phase.Confirming, StartedAt = 1, Steps = 2, Question = Ask("Send this email?") }),
            };
            foreach (var (name, s) in states)
            {
                var menu = MenuState.Of(s);
                MenuView View(bool dark)
                {
                    var view = new MenuView(dark, menu.Title, MenuLine.Of(menu, "Quick One", "Your own model", HotKey.ListenDefault, HotKey.TypeDefault, HotKey.StopDefault));
                    // One row as the pointer leaves it.
                    view.All[0].Soft(true);
                    view.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
                    return view;
                }
                var size = View(false).DesiredSize;
                double width = Math.Ceiling(size.Width), height = Math.Ceiling(size.Height);
                Save(Path.Combine(folder, name + ".png"), width * 2, height, g =>
                {
                    foreach (var dark in new[] { false, true })
                    {
                        var x = dark ? width : 0;
                        // A desk that is neither, so that the card and its shadow are seen.
                        g.DrawRectangle(Ink.Paint(dark ? Color.FromRgb(48, 52, 60) : Color.FromRgb(188, 196, 208)), null, new System.Windows.Rect(x, 0, width, height));
                        g.DrawImage(Render(View(dark), width, height), new System.Windows.Rect(x, 0, width, height));
                    }
                });
            }
        }

        static void Extras(string folder)
        {
            Pair(Path.Combine(folder, "type-field.png"), TypeView.Wide, TypeView.High, dark => Render(new TypeView(), TypeView.Wide, TypeView.High));
            Pair(Path.Combine(folder, "type-field-written.png"), TypeView.Wide, TypeView.High, dark => Render(new TypeView("Open Calculator"), TypeView.Wide, TypeView.High));
            Pair(Path.Combine(folder, "marker.png"), 160, 100, dark =>
            {
                var both = new Grid();
                both.Children.Add(new MarkerView { Width = MarkerView.Side, Height = MarkerView.Side, FrozenAt = Clock.Now, Born = Clock.Now - MarkerView.Life * 0.4, HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(8, 0, 0, 0) });
                both.Children.Add(new RingView { Width = 80, Height = 44, FrozenAt = 10, Born = 0, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 0, 8, 0) });
                // Born and FrozenAt must be on the same clock.
                ((MarkerView)both.Children[0]).FrozenAt = ((MarkerView)both.Children[0]).Born + MarkerView.Life * 0.4;
                return Render(both, 160, 100);
            });
            var modes = new[] { PillMode.Off, PillMode.Rest, PillMode.Hearing, PillMode.Thinking, PillMode.Acting, PillMode.Asking, PillMode.Paused, PillMode.Problem };
            Save(Path.Combine(folder, "menu-bar.png"), modes.Length * 32, 64, g =>
            {
                foreach (var dark in new[] { false, true })
                {
                    var y = dark ? 32 : 0;
                    g.DrawRectangle(Ink.Paint(dark ? Color.FromRgb(32, 32, 32) : Color.FromRgb(238, 238, 238)), null, new System.Windows.Rect(0, y, modes.Length * 32, 32));
                    for (var i = 0; i < modes.Length; i++) g.DrawImage(Tray.Picture(modes[i], dark ? Ink.Ivory : Ink.Night, 40), new System.Windows.Rect(i * 32 + 6, y + 6, 20, 20));
                }
            });
        }

        // MARK: Setup

        static ModelInfo Model(string id, string name, double usdIn, double usdOut, bool pictures = true, bool free = false, string thinking = "") =>
            new(new Obj { ["id"] = id, ["name"] = name, ["seesPictures"] = pictures, ["free"] = free, ["usdIn"] = usdIn, ["usdOut"] = usdOut, ["thinking"] = thinking });

        static ModelInfo Local(string id) => new(new Obj { ["id"] = id, ["name"] = id, ["seesPictures"] = true, ["free"] = true });

        const string MadeUp = "sk-or-made-up-for-the-picture-7Qx2";

        static List<ModelInfo> CloudModels() => new()
        {
            Model("maker/quick-one", "Maker: Quick One", 0.3, 2.5), Model("maker/small", "Maker: Small", 0.1, 0.4),
            Model("maker/free", "Maker: Open Small", 0, 0, free: true), Model("maker/large", "Maker: Large", 3, 15),
            Model("maker/deep", "Maker: Deep Thinker", 2, 8, thinking: "always"), Model("maker/words", "Maker: Words Only", 0.2, 0.6, pictures: false),
        };

        static void Setup(string folder)
        {
            var data = Path.Combine(Path.GetTempPath(), "HandsFlight-previews-" + Guid.NewGuid().ToString("N"));
            // Choices that the pages start from.
            void Cloud(SetupModel m, NoKeys keys, Pretend h)
            {
                m.UseCloud(true);
                keys.Write("OPENROUTER_API_KEY", MadeUp);
                h.Found = CloudModels();
                h.Watchers = new()
                {
                    new() { Id = LiveModel.Same, Name = "Same model" },
                    new() { Id = "openai/gpt-realtime-2.1-mini", Name = "GPT Realtime 2.1 Mini" },
                    new() { Id = "google/gemini-3.8-live", Name = "Gemini 3.8 Live" },
                };
            }
            void Ready(SetupModel m, NoKeys keys, Pretend h)
            {
                Cloud(m, keys, h);
                m.Choose(CloudModels()[0]);
                m.Ears.Model = "maker/speech";
                keys.Write(m.Ears.KeyName, MadeUp);
            }
            void Typing(SetupModel m, NoKeys keys, Pretend h) { Ready(m, keys, h); m.Pick(EarsKind.Off); }
            void Show(string name, SetupStep step, Action<SetupModel, NoKeys, Pretend>? before = null, Action<SetupModel>? after = null, Snapshot? now = null, bool bottom = false) =>
                Page(folder, data, name, step, before, after, now, bottom);
            try
            {
                Show("setup-1-welcome", SetupStep.Welcome);
                Show("setup-4-microphone", SetupStep.Microphone, (_, _, h) => h.Allowed = false);
                Show("setup-4-microphone-allowed", SetupStep.Microphone);

                Show("setup-5-ears-service", SetupStep.Ears);
                Show("setup-5-ears-service-ready", SetupStep.Ears, Ready);
                Show("setup-5-ears-service-works", SetupStep.Ears, Ready, m => m.TryEars());
                Show("setup-5-ears-service-failed", SetupStep.Ears, (m, k, h) => { Ready(m, k, h); h.Wrong = "OpenRouter cannot be reached. Check the internet connection and the address in Setup."; }, m => m.TryEars());
                Show("setup-5-ears-service-refused", SetupStep.Ears, (m, k, h) => { Ready(m, k, h); h.Judge = KeyAnswer.Refused; });
                Show("setup-5-ears-own", SetupStep.Ears, (m, _, _) => m.Pick(EarsKind.Own));
                Show("setup-5-ears-own-filled", SetupStep.Ears, (m, _, _) => { m.Pick(EarsKind.Own); m.Ears.Address = "http://localhost:8000/v1"; });
                Show("setup-5-ears-typing", SetupStep.Ears, (m, _, _) => m.Pick(EarsKind.Off));

                Show("setup-6-brain", SetupStep.Brain);
                Show("setup-6-brain-lm-studio", SetupStep.Brain, (m, _, _) => m.Use(LocalProgram.All[1]));
                Show("setup-6-brain-other", SetupStep.Brain, (m, _, _) => { m.UseOther(); m.SetAddress("http://127.0.0.1:8080/v1"); });
                Show("setup-6-brain-cloud-new", SetupStep.Brain, (m, _, _) => m.UseCloud(true));
                Show("setup-6-brain-cloud", SetupStep.Brain, Cloud);
                Show("setup-6-brain-cloud-wrong-key", SetupStep.Brain, (m, _, h) => { m.UseCloud(true); h.Copied = "hello"; m.Paste(m.Brain.KeyName, true); });
                Show("setup-6-brain-cloud-checking", SetupStep.Brain, (m, k, h) => { Cloud(m, k, h); h.Silent = true; });
                Show("setup-6-brain-cloud-refused", SetupStep.Brain, (m, k, h) => { Cloud(m, k, h); h.Judge = KeyAnswer.Refused; });
                Show("setup-6-brain-cloud-untold", SetupStep.Brain, (m, k, h) => { Cloud(m, k, h); h.Judge = KeyAnswer.Untold; });
                Show("setup-6-brain-cloud-other", SetupStep.Brain, (m, _, _) => { m.UseCloud(true); m.UseOther(); m.SetAddress("https://models.example.org/v1"); });

                Show("setup-7-model", SetupStep.Model, Cloud, m => m.Choose(CloudModels()[0]));
                Show("setup-7-model-live", SetupStep.Model, Cloud, m => { m.Choose(CloudModels()[0]); m.WatchWith(m.LiveModels[1].Id); });
                Show("setup-7-model-live-same", SetupStep.Model, Cloud, m => { m.Choose(CloudModels()[0]); m.WatchWith(LiveModel.Same); });
                Show("setup-7-model-live-trouble", SetupStep.Model, (m, k, h) => { Cloud(m, k, h); h.NotWatching = "OpenRouter did not open this live model. The limit of the key may be too low: leave at least $1 on it."; },
                    m => { m.Choose(CloudModels()[0]); m.WatchWith(m.LiveModels[2].Id); });
                Pretend? held = null;
                Show("setup-7-model-live-checking", SetupStep.Model, (m, k, h) => { Cloud(m, k, h); held = h; }, m => { m.Choose(CloudModels()[0]); held!.Silent = true; m.WatchWith(m.LiveModels[1].Id); });
                Show("setup-7-model-live-other-service", SetupStep.Model, (m, k, h) =>
                {
                    Cloud(m, k, h);
                    m.UseOther();
                    m.SetAddress("https://api.openai.com/v1");
                    k.Write(m.Brain.KeyName, MadeUp);
                }, m => { m.Choose(CloudModels()[0]); m.WatchWith(m.LiveModels[1].Id); });
                Show("setup-7-model-free", SetupStep.Model, Cloud, m => m.Show = HandsFlight.Show.Free);
                Show("setup-7-model-all", SetupStep.Model, Cloud, m => m.Show = HandsFlight.Show.All);
                Show("setup-7-model-search", SetupStep.Model, Cloud, m => m.Search = "small");
                Show("setup-7-model-search-nothing", SetupStep.Model, Cloud, m => m.Search = "zebra");
                Show("setup-7-model-test-works", SetupStep.Model, Cloud, m => { m.Choose(CloudModels()[0]); m.Try(); });
                Show("setup-7-model-test-failed", SetupStep.Model, (m, k, h) => { Cloud(m, k, h); h.Wrong = "The key was not accepted. Open Setup and paste it again."; }, m => { m.Choose(CloudModels()[0]); m.Try(); });
                Show("setup-7-model-loading", SetupStep.Model, (m, k, h) => { Cloud(m, k, h); h.Silent = true; });
                Show("setup-7-model-list-failed", SetupStep.Model, (m, k, h) => { Cloud(m, k, h); h.Found = null; });
                Show("setup-7-model-local", SetupStep.Model, (_, _, h) => h.Found = new() { Local(BrainChoice.FirstModel), Local("qwen3-vl:8b") });
                Show("setup-7-model-local-live", SetupStep.Model, (_, _, h) => { h.Found = new() { Local(BrainChoice.FirstModel), Local("qwen3-vl:8b") }; h.Watchers = new() { new() { Id = LiveModel.Same, Name = "Same model" } }; },
                    m => m.WatchWith(LiveModel.Same));
                Show("setup-7-model-local-empty", SetupStep.Model, (m, _, h) => m.Use(LocalProgram.All[1]));
                Show("setup-7-program-get", SetupStep.Model, (_, _, h) => { h.Found = null; h.Runs = false; h.Here = false; });
                Show("setup-7-program-open", SetupStep.Model, (_, _, h) => { h.Found = null; h.Runs = false; });
                Show("setup-7-download-ask", SetupStep.Model);
                Show("setup-7-download-ask-small-computer", SetupStep.Model, (_, _, h) => h.MemoryGB = 8);
                Show("setup-7-download-running", SetupStep.Model, after: m => m.GetModel());
                Show("setup-7-download-done", SetupStep.Model, (_, _, h) => h.Arrived = true, m => m.GetModel());

                Show("setup-8-limits", SetupStep.Limits, Cloud);
                Show("setup-8-limits-hearing-only", SetupStep.Limits);

                var done = new Snapshot { Phase = Phase.Idle, Heard = "Open Calculator", Caption = "Done" };
                Show("setup-9-try", SetupStep.TryIt, Ready, now: new Snapshot { Phase = Phase.Off });
                Show("setup-9-try-hearing", SetupStep.TryIt, Ready, now: new Snapshot { Phase = Phase.Hearing, Heard = "open calculator" });
                Show("setup-9-try-working", SetupStep.TryIt, Ready, now: new Snapshot { Phase = Phase.Acting, Heard = "open calculator", Caption = "Opening Calculator", StartedAt = 1 });
                Show("setup-9-try-worked", SetupStep.TryIt, Ready, m => m.Tried(new Snapshot { StartedAt = 1 }, done), done);
                Show("setup-9-try-problem", SetupStep.TryIt, Ready, now: new Snapshot { Phase = Phase.Failed, Problem = "The key was not accepted. Open Setup and paste it again." });
                Show("setup-9-try-missing", SetupStep.TryIt, (m, _, h) => { m.UseCloud(true); h.Found = CloudModels(); }, now: new Snapshot());
                Show("setup-9-try-no-microphone", SetupStep.TryIt, (m, k, h) => { Ready(m, k, h); h.Allowed = false; });
                Show("setup-9-try-typing", SetupStep.TryIt, Typing, now: new Snapshot { Phase = Phase.Off });

                Show("setup-barred", SetupStep.Welcome, after: m => m.Barred = Keys.Barred);
                Show("setup-privacy", SetupStep.Welcome, after: m => m.Aside = SetupModel.Page.Privacy);
                Show("setup-privacy-bottom", SetupStep.Welcome, after: m => m.Aside = SetupModel.Page.Privacy, bottom: true);
                Show("setup-privacy-cloud-bottom", SetupStep.Welcome, Ready, m => m.Aside = SetupModel.Page.Privacy, bottom: true);
                Show("setup-privacy-live", SetupStep.Welcome, Ready, m => { m.LoadModels(); m.WatchWith("openai/gpt-realtime-2.1-mini"); m.Aside = SetupModel.Page.Privacy; });
                Show("setup-acknowledgements", SetupStep.Welcome, after: m => m.Aside = SetupModel.Page.Notice);
                Show("setup-jobs", SetupStep.Welcome, (_, _, h) => h.Known = new()
                {
                    new() { Id = "1", Words = "open my notes and start a new note", App = "Notepad", Runs = 3 },
                    new() { Id = "2", Words = "show the display settings", App = "Settings", Runs = 1 },
                    new() { Id = "3", Words = "sort this folder by date", App = "File Explorer", Off = true },
                }, m => m.OpenJobs());
                Show("setup-jobs-empty", SetupStep.Welcome, after: m => m.OpenJobs());
                Show("setup-shortcuts", SetupStep.Welcome, after: m => m.Aside = SetupModel.Page.Shortcuts);
                Show("setup-shortcuts-recording", SetupStep.Welcome, after: m => { m.Aside = SetupModel.Page.Shortcuts; m.Record(SetupModel.Slot.Type); });
                Show("setup-shortcuts-taken", SetupStep.Welcome, (_, _, h) => h.Busy = true, m => m.Aside = SetupModel.Page.Shortcuts);
            }
            finally { if (Directory.Exists(data)) Directory.Delete(data, true); }
        }

        /// `before` makes the choices that Setup opens with, `after` is what the person did on the page.
        static void Page(string folder, string data, string name, SetupStep step, Action<SetupModel, NoKeys, Pretend>? before, Action<SetupModel>? after, Snapshot? now, bool bottom)
        {
            SetupView View(bool dark)
            {
                if (Directory.Exists(data)) Directory.Delete(data, true);
                var keys = new NoKeys();
                var store = new Store(data, keys) { Step = step };
                var computer = new Pretend();
                var model = new SetupModel(store, computer);
                before?.Invoke(model, keys, computer);
                model.Open(step == SetupStep.Welcome ? null : step);
                after?.Invoke(model);
                var view = new SetupView(model, () => now ?? new Snapshot(), () => { }, () => { }) { Dark = dark, Still = true };
                view.Draw();
                if (bottom)
                {
                    view.Measure(new Size(SetupView.Wide, SetupView.High));
                    view.Arrange(new System.Windows.Rect(0, 0, SetupView.Wide, SetupView.High));
                    view.UpdateLayout();
                    ToEnd(view);
                }
                return view;
            }
            Pair(Path.Combine(folder, name + ".png"), SetupView.Wide, SetupView.High, dark => Render(View(dark), SetupView.Wide, SetupView.High), 1);
        }

        static void ToEnd(DependencyObject from)
        {
            if (from is ScrollViewer s) { s.ScrollToEnd(); s.UpdateLayout(); }
            for (var i = 0; i < VisualTreeHelper.GetChildrenCount(from); i++) ToEnd(VisualTreeHelper.GetChild(from, i));
        }
    }
}
