using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace HandsFlight
{
    enum SetupStep { Welcome, Ears, Brain, Model, Limits, Microphone, TryIt }

    static class SetupWords
    {
        /// The page that puts right what an error sentence is about. Null when Setup cannot help.
        public static SetupStep? Fixing(string problem)
        {
            var t = problem.ToLowerInvariant();
            bool Says(params string[] words) => words.Any(t.Contains);
            if (Says("microphone is not allowed", "microphone cannot be used", "does not allow the microphone")) return SetupStep.Microphone;
            if (Says("still downloading", "download of the model")) return SetupStep.Model;
            if (!t.Contains("setup")) return null;
            // These are said by the ears only, some of them without naming what they are for.
            if (Says("listen", "speech", "hear", "voice", "language", "download it", "cannot be reached", "safe connection", "complete address")) return SetupStep.Ears;
            if (Says("promises to keep nothing") && !Says("turn that off")) return SetupStep.Ears;
            if (Says("limit of")) return SetupStep.Limits;
            if (Says("choose another model", "free model", "choose a model")) return SetupStep.Model;
            if (Says("key", "address")) return SetupStep.Brain;
            return SetupStep.Welcome;
        }

        /// An error sentence without its way to Setup, for where there is a button or Setup is already open.
        public static string Here(string problem)
        {
            var t = problem.Replace(" Open Setup.", "").Replace(" in Setup", "");
            var i = t.IndexOf("Open Setup and ", StringComparison.Ordinal);
            if (i < 0) return t;
            var rest = t.Substring(i + "Open Setup and ".Length);
            return rest == "" ? t : t.Substring(0, i) + char.ToUpperInvariant(rest[0]) + rest.Substring(1);
        }

        /// What a button says that helps with this step.
        public static string Action(SetupStep s) => s switch
        {
            SetupStep.Microphone => "Allow",
            SetupStep.Model => "Choose another model",
            SetupStep.Limits => "Change the limit",
            SetupStep.Ears => "Change how it listens",
            _ => "Change where it thinks",
        };
    }

    /// What leaves the computer, and when. Plain facts that follow the chosen brain and ears.
    sealed class PrivacyFacts
    {
        public List<string> Leaves = new(), Never = new(), Stays = new();

        public PrivacyFacts(BrainChoice brain, EarsChoice ears)
        {
            var host = brain.Url?.Host ?? brain.Address;
            var sees = brain.Info == null || brain.Info.SeesPictures;
            var thinksHere = brain.IsLocal && !brain.IsPassedOn;
            var thinker = brain.IsPassedOn ? "the online service of " + (brain.Program?.Name ?? "your program") : brain.Name;
            // Sound that goes out to become words does so for every sentence, also for the simple ones.
            var listener = ears.Kind == EarsKind.Service ? ears.ServiceName : ears.Kind == EarsKind.Own && !ears.IsOnThisComputer ? "your own model at " + ears.Host : null;
            var simple = listener != null ? $"For simple commands like \u201Cscroll down\u201D, only the sound is sent, to {listener}." : "Simple commands like \u201Cscroll down\u201D send nothing.";
            if (!thinksHere)
            {
                if (brain.IsPassedOn) Leaves.Add($"The model \u201C{brain.Model}\u201D does not run on this computer. It runs on somebody else\u2019s computer.");
                Leaves.Add($"To think, {(brain.IsPassedOn ? thinker : $"{brain.Name} ({host})")} gets what you said or typed{(sees ? ", a picture of the screen in front of you" : "")}, the title of the window, and the names of its buttons and fields with up to 80 letters of what is in them. It also gets what was done so far in the same task.");
                if (brain.IsOpenRouter) Leaves.Add(brain.PrivateOnly ? "OpenRouter passes this on only to services that keep nothing." : "OpenRouter passes this on to services that may keep it. You can change that on the page \u201CWhich model?\u201D.");
                if (brain.LiveModel == LiveModel.Same)
                    Leaves.Add($"You turned on watching live: with each step of a task, {thinker} also gets up to three small pictures of what changed on the screen since the step before. It stops when the task ends, pauses or asks you something.");
                else if (brain.LiveModel != "")
                    Leaves.Add($"You turned on watching live: while a task runs, {brain.Name} also gets a picture whenever the screen changes, up to one a second. It stops when the task ends, pauses or asks you something."
                        + (brain.IsOpenRouter && brain.PrivateOnly ? " \u201COnly services that keep nothing\u201D does not cover live models." : ""));
                Leaves.Add(simple + (ears.Kind == EarsKind.Off ? "" : $" Talk that might be a request goes to {thinker} as text, to find out if it was meant for HandsFlight.{(sees ? " A picture goes with it only right after you turned the listening on or after a task. A sentence that sounds like a command for a computer, such as \u201Ccheck the mail\u201D, counts as a request, whoever says it." : "")} Turn the listening off when you do not want that."));
            }
            if (ears.Kind == EarsKind.Service) Leaves.Add($"To hear you, {ears.ServiceName} ({ears.Host}) gets the sound, and only sound with a voice in it.");
            else if (listener != null) Leaves.Add($"To hear you, your own model at {ears.Host} gets the sound, and only sound with a voice in it.");
            if (Leaves.Count == 0) Leaves.Add(ears.Kind == EarsKind.Off ? "Nothing. The model you chose runs on this computer." : "Nothing. Thinking and listening both happen on this computer.");
            var pictureLeaves = !thinksHere && sees;
            Never.Add("What is in fields for passwords, one-time codes and card numbers." + (pictureLeaves ? " A picture still shows what you can see on the screen, so hide such numbers before you ask for something." : ""));
            Never.Add("Windows of password managers. They are cut out of the picture.");
            Never.Add("Windows of private browsing and of banks are cut out too, when the window\u2019s title shows it. One that does not show it is seen like any other window.");
            Stays.Add(ears.Kind == EarsKind.Off ? "The microphone stays closed." : ears.Kind == EarsKind.Own && ears.IsOnThisComputer
                ? "Your voice. It goes only to your own model on this computer. HandsFlight keeps no sound." : "Sound without a voice in it. HandsFlight keeps no sound.");
            Stays.Add(pictureLeaves ? "No picture of the screen is saved." : "Pictures of the screen. They live in memory and are never saved.");
            Stays.Add("Your key. It is in the key store of Windows, and it goes only to its own service.");
            Stays.Add("The log. It has times, the kind of each step, what it cost and the app it was in. It has no words, no typed text and no pictures.");
        }
    }

    enum KeyLine { None, Checking, Good, Unsure, Bad }
    /// What a service says about a key. `Unknown`: nobody could say, for example without a network.
    enum KeyAnswer { Good, Refused, Untold, Unknown }
    enum ModelList { Loading, Ready, Empty, Closed, Failed }
    /// Whether the chosen live model answers.
    enum LiveState { Unknown, Checking, Ready, Trouble }
    enum Need { Get, Open, Download }
    enum Show { Quick, Free, All }
    enum Trial { None, Running, Works, Failed }

    sealed class Missing
    {
        public SetupStep Step;
        public string Words = "", Action = "";
    }

    /// What Setup needs from the computer and from the core.
    interface ISetupHelper
    {
        /// `models` of the wire: the models and the live ones, or the sentence of the error.
        void Models(Obj provider, Action<List<ModelInfo>?, List<LiveModel>, string?> answer);
        /// `checkLive` of the wire.
        void CheckLive(Obj provider, Action<string?> answer);
        /// `check` of the wire.
        void Check(Obj provider, Action<string?> answer);
        /// `checkKey` of the wire: the answer, the US dollars left if the service says so, and why nobody could say.
        void CheckKey(Obj provider, Action<KeyAnswer, double?, string> answer);
        /// `checkEars` of the wire.
        void CheckEars(Obj ears, Action<string?> answer);
        /// `jobs` of the wire: the remembered tasks, or a sentence for the person.
        void Jobs(Action<List<Job>?, string?> answer);
        /// `removeJob` and `removeJobs` of the wire: null when it is done.
        void RemoveJob(string id, Action<string?> answer);
        void RemoveJobs(Action<string?> answer);
        bool ProgramIsHere(LocalProgram p);
        bool ProgramRuns(LocalProgram p);
        /// Calls back only when it runs, and never makes the window wait.
        void WhenRunning(LocalProgram p, Action then);
        /// What is built into this computer.
        int MemoryGB { get; }
        void OpenProgram(LocalProgram p);
        void OpenPage(string url);
        /// Gets the first model through Ollama. `progress`: done and total bytes. `ended`: null when it is there.
        Action Fetch(string address, string model, Action<long, long> progress, Action<string?> ended);
        bool MicrophoneAllowed();
        void OpenMicrophoneSettings();
        string? Clipboard();
        /// True when another program has the shortcut.
        bool Taken(HotKey k);
        /// True when one of the person's keyboards types a letter with it.
        bool TypesLetter(HotKey k);
    }

    /// The logic of Setup, without its drawing. `Changed` asks for the page to be drawn again.
    sealed class SetupModel
    {
        /// Plain pages beside the steps.
        public enum Page { None, Privacy, Shortcuts, Notice, Jobs }
        public enum Slot { Listen, Type, Stop }

        readonly Store store;
        readonly ISetupHelper helper;
        public Action Changed = delegate { };
        public Action Finished = delegate { };
        /// The global shortcuts are off while one is recorded.
        public Action KeysChanged = delegate { };

        public SetupStep Step { get; private set; }
        Page aside;
        public Page Aside { get => aside; set { aside = value; if (value != Page.Shortcuts) Recording = null; KeysChanged(); Changed(); } }
        public BrainChoice Brain => store.Brain;
        public EarsChoice Ears => store.Ears;
        public HotKey Listen => store.Listen;
        public HotKey TypeKey => store.TypeKey;
        public HotKey Stop => store.Stop;
        /// The choices not in use, so that switching back and forth loses nothing.
        BrainChoice cloud = BrainChoice.Cloud(), local = new();
        readonly Dictionary<EarsKind, EarsChoice> kept = new();
        public bool UsesCloud { get; private set; }
        bool typesAddress;
        public bool ShowsAddress => typesAddress || !(Brain.IsOpenRouter || Brain.Program != null);

        public ModelList List { get; private set; } = ModelList.Loading;
        public List<ModelInfo> Models { get; private set; } = new();
        public string ListError = "";
        public string Search = "";
        public Show Show = Show.Quick;
        public Trial Trial { get; private set; }
        public string TrialError = "";
        public LiveState Live { get; private set; }
        public string LiveError = "";
        List<LiveModel> watchers = new();
        /// The newest try of a live model. An older answer no longer counts.
        int watching;
        /// The answer to the last key that was pasted and did not fit.
        string keyError = "", keyErrorFor = "";
        /// What the services said about the saved keys, by the name of the key.
        readonly Dictionary<string, (string line, KeyLine kind)> judged = new();
        /// The newest question about each key. An older answer no longer counts.
        readonly Dictionary<string, int> judging = new();
        int questions;
        public Trial EarsTrial { get; private set; }
        public string EarsTrialError = "";
        public bool Fetching { get; private set; }
        public bool Fetched { get; private set; }
        public string FetchError = "";
        public long FetchDone, FetchTotal;
        double fetchMoved;
        Action? cancel;
        public bool HasWorked { get; private set; }
        public SetupStep? Visit { get; private set; }
        public string Why = "";
        /// Why HandsFlight cannot work at all as it was started. Setup then has only this one page.
        public string Barred = "";
        public Action Quit = delegate { };
        public Slot? Recording { get; private set; }
        public string KeyNote { get; private set; } = "";
        BrainChoice? brainBefore;
        EarsChoice? earsBefore;
        bool isOpen;
        /// The tasks that run without a model, the newest first. Null until the core has said.
        public List<Job>? Jobs { get; private set; }
        /// "Remove all" was clicked once. The second click does it.
        public bool AsksToForgetAll { get; private set; }
        /// Why the list could not be read, or one of them not removed.
        public string JobNote { get; private set; } = "";
        /// The window was opened for a side page alone, and closes with it.
        bool asideOnly;
        int listed;

        public SetupModel(Store store, ISetupHelper helper)
        {
            this.store = store;
            this.helper = helper;
            Step = store.Done ? SetupStep.Welcome : store.Step;
            UsesCloud = !store.Brain.IsLocal;
        }

        static string Mark(BrainChoice b) => string.Join("|", b.Address, b.Model, b.UsdPerTask, b.UsdPerDay, b.PrivateOnly, b.LiveModel);
        static string Mark(EarsChoice e) => string.Join("|", e.Kind, e.Address, e.Model, e.Language);
        /// Changes when the next session needs to be a new one.
        public string Marked => Mark(Brain) + "|" + Mark(Ears) + "|" + store.HasKey(Brain.KeyName) + store.HasKey(Ears.KeyName);

        void Touched()
        {
            store.Save();
            Changed();
        }

        // MARK: opening and closing

        /// Call before the window is shown: only the list of remembered tasks.
        public void OpenJobs()
        {
            // Somebody in the middle of Setup goes on there afterwards.
            var alone = !isOpen || asideOnly;
            if (!isOpen) Open();
            asideOnly = alone;
            Jobs = null;
            JobNote = "";
            AsksToForgetAll = false;
            Aside = Page.Jobs;
            LoadJobs();
        }

        void LoadJobs()
        {
            var mine = ++listed;
            helper.Jobs((found, error) =>
            {
                if (mine != listed) return;
                if (found != null) Jobs = found; else JobNote = error ?? "";
                Changed();
            });
        }

        public void Forget(Job job) => helper.RemoveJob(job.Id, Removed);

        public void ForgetAllJobs()
        {
            if (!AsksToForgetAll) { AsksToForgetAll = true; Changed(); return; }
            AsksToForgetAll = false;
            helper.RemoveJobs(Removed);
        }

        void Removed(string? error)
        {
            JobNote = error ?? "";
            AsksToForgetAll = false;
            LoadJobs();
        }

        /// "Done" on a side page.
        public void CloseAside()
        {
            if (Aside == Page.Notice) Aside = Page.Privacy;
            else if (asideOnly) Finished();
            else Aside = Page.None;
        }

        public void Open(SetupStep? page = null, string why = "")
        {
            aside = Page.None;
            asideOnly = false;
            Why = why;
            if (!isOpen)
            {
                isOpen = true;
                if (store.Done) { brainBefore = Brain.Copy(); earsBefore = Ears.Copy(); }
                Visit = store.Done && page != SetupStep.Welcome ? page : null;
                if (store.Done && page == null) Step = SetupStep.Welcome;
            }
            else if (page != null && Visit != null) Visit = page == SetupStep.Welcome ? null : page;
            if (page is { } p && Steps.Contains(p)) Step = p;
            Enter();
            Changed();
        }

        /// The window closes. A half-made choice is taken back.
        public void Leave()
        {
            if (brainBefore != null && Mark(Brain) != Mark(brainBefore) && !BrainIsReady) { store.Brain = brainBefore; UsesCloud = !Brain.IsLocal; List = ModelList.Loading; }
            if (earsBefore != null && Mark(Ears) != Mark(earsBefore) && !EarsAreReady) store.Ears = earsBefore;
            brainBefore = null;
            earsBefore = null;
            Visit = null;
            Why = "";
            isOpen = false;
            typesAddress = false;
            Recording = null;
            Fetched = false;
            if (store.Done) Step = SetupStep.Welcome;
            store.Save();
            KeysChanged();
        }

        bool BrainIsReady => Brain.Url != null && Brain.Model != "" && (ModelIsThere || Fetching) && Brain.LimitsMakeSense && (!Brain.NeedsKey || store.HasKey(Brain.KeyName));
        public bool EarsAreReady => Ears.IsComplete(store.HasKey(Ears.KeyName));
        /// Null when nobody has asked about it yet.
        KeyLine? Judged(string name) => store.HasKey(name) && judged.TryGetValue(name, out var j) ? j.kind : null;
        /// A key that its service has refused, or is still being asked about, is nothing to go on with.
        bool KeyIsFine(string name) => Judged(name) is not (KeyLine.Bad or KeyLine.Checking);

        // MARK: steps

        public bool Quick => Visit != null;
        /// Everything on this computer costs nothing; then the money question is left out.
        public bool SomethingCosts => !Brain.IsLocal || Ears.Costs;

        public List<SetupStep> Steps
        {
            get
            {
                IEnumerable<SetupStep> all = Visit switch
                {
                    null => (SetupStep[])Enum.GetValues(typeof(SetupStep)),
                    SetupStep.Brain or SetupStep.Model => new[] { SetupStep.Brain, SetupStep.Model, SetupStep.Limits },
                    SetupStep.Ears => new[] { SetupStep.Ears, SetupStep.Limits },
                    { } only => new[] { only },
                };
                return all.Where(s => (s != SetupStep.Limits || SomethingCosts || Visit == SetupStep.Limits) && (s != SetupStep.Microphone || Ears.Kind != EarsKind.Off)).ToList();
            }
        }

        public int Number => Math.Max(0, Steps.IndexOf(Step)) + 1;

        /// The page "Continue" leads to. A visit to one page ends there, but the first time that something costs, the limit is asked for.
        SetupStep? Following
        {
            get
            {
                var steps = Steps;
                var i = steps.IndexOf(Step);
                if (i < 0 || i + 1 >= steps.Count) return null;
                if (Quick && Step != SetupStep.Brain && (brainBefore == null || !brainBefore.IsLocal || earsBefore!.Costs)) return null;
                return steps[i + 1];
            }
        }
        public bool IsLast => Following == null;

        public bool CanContinue => Step switch
        {
            SetupStep.Ears => EarsAreReady && KeyIsFine(Ears.KeyName),
            SetupStep.Brain => Brain.Url != null && (!Brain.NeedsKey || store.HasKey(Brain.KeyName)) && KeyIsFine(Brain.KeyName),
            // Nobody has to wait for the first model: it is used as soon as it is here.
            SetupStep.Model => Brain.Model != "" && (ModelIsThere || Fetching),
            SetupStep.Limits => Brain.LimitsMakeSense,
            _ => true,
        };

        /// A model on this computer counts only when its program says that it has it.
        bool ModelIsThere => !Brain.IsLocal || (List == ModelList.Ready && Models.Any(m => m.Id == Brain.Model));

        public void Next()
        {
            if (!CanContinue) return;
            if (Following is { } s) { Go(s); return; }
            store.Done = true;
            if (Visit == null) Step = SetupStep.Welcome;
            store.Save();
            Finished();
        }

        /// Without a key, a model or ears the rest of Setup can still be done. The last page says what is missing.
        /// Not while a key is asked about: that takes a moment, and the button would only flicker.
        public bool CanSkip => !Quick && !CanContinue && Step switch
        {
            SetupStep.Brain => Judged(Brain.KeyName) != KeyLine.Checking,
            SetupStep.Ears => Judged(Ears.KeyName) != KeyLine.Checking,
            SetupStep.Model => List != ModelList.Loading,
            _ => false,
        };

        public void Skip()
        {
            if (!CanSkip) return;
            // Typing works without anything else.
            if (Step == SetupStep.Ears) store.Ears = EarsChoice.Start(EarsKind.Off);
            if (Following is { } s) Go(s);
        }

        public void Back()
        {
            var i = Steps.IndexOf(Step);
            if (i > 0) Go(Steps[i - 1]);
        }

        public void OpenLimits() { if (Steps.Contains(SetupStep.Limits)) Go(SetupStep.Limits); }

        void Go(SetupStep s)
        {
            Step = s;
            if (!Quick) store.Step = s;
            store.Save();
            Enter();
            Changed();
        }

        void Enter()
        {
            if (Step is SetupStep.Model or SetupStep.TryIt) LoadModels();
            JudgeKey();
        }

        // MARK: brain

        public void UseCloud(bool wanted)
        {
            if (wanted == UsesCloud) return;
            double task = Brain.UsdPerTask, day = Brain.UsdPerDay;
            if (wanted) { local = Brain; store.Brain = cloud; } else { cloud = Brain; store.Brain = local; }
            (store.Brain.UsdPerTask, store.Brain.UsdPerDay) = (task, day);
            UsesCloud = wanted;
            typesAddress = false;
            List = ModelList.Loading;
            Live = LiveState.Unknown;
            Touched();
            JudgeKey();
        }

        /// Ollama comes with a good first choice; another program has its own models.
        public void Use(LocalProgram p)
        {
            typesAddress = false;
            if (Brain.Program != p)
            {
                Brain.Address = p.Address;
                Brain.Model = p == LocalProgram.Ollama ? BrainChoice.FirstModel : "";
                Brain.Info = null;
                Brain.LiveModel = "";
                List = ModelList.Loading;
                Live = LiveState.Unknown;
            }
            Touched();
        }

        public void UseOpenRouter() { typesAddress = false; SetAddress(BrainChoice.CloudAddress); Touched(); JudgeKey(); }
        public void UseOther() { typesAddress = true; Changed(); }

        /// A key belongs to one service, so another address has another one. Typing does not draw the page again.
        public void SetAddress(string text)
        {
            if (text == Brain.Address) return;
            Brain.Address = text;
            Brain.Info = null;
            Brain.LiveModel = "";
            List = ModelList.Loading;
            Trial = Trial.None;
            Live = LiveState.Unknown;
            store.Save();
        }

        // MARK: keys

        /// What the key row says.
        public (string line, KeyLine kind) KeyState(string name)
        {
            if (keyErrorFor == name && keyError != "") return (keyError, KeyLine.Bad);
            if (!store.HasKey(name)) return ("", KeyLine.None);
            return judged.TryGetValue(name, out var j) ? j : (Saved(name) + ".", KeyLine.Good);
        }

        string Saved(string name) => store.Ending(name) is { } end ? $"Ends in {end}" : "A key is saved";

        /// Asks the service of this page whether it accepts the saved key. Costs nothing.
        public void JudgeKey()
        {
            var ears = Step == SetupStep.Ears;
            if (!ears && Step != SetupStep.Brain) return;
            var (name, address, service) = ears ? (Ears.KeyName, Ears.Address, Ears.ServiceName) : (Brain.KeyName, Brain.Address, Brain.Name);
            if (!store.HasKey(name)) return;
            var saved = Saved(name);
            var mine = judging[name] = ++questions;
            // What was good a moment ago stays in view until the service says something else.
            if (Judged(name) != KeyLine.Good) { judged[name] = ($"{saved}. Checking it.", KeyLine.Checking); Changed(); }
            helper.CheckKey(new Obj { ["name"] = service, ["baseURL"] = address.Trim(), ["keyName"] = name }, (answer, left, why) =>
            {
                // The key was pasted anew in between.
                if (judging.TryGetValue(name, out var newest) && newest != mine) return;
                judged[name] = answer switch
                {
                    KeyAnswer.Good => (saved + (left is { } usd ? string.Format(CultureInfo.InvariantCulture, ", ${0:0.00} left", usd) : ""), KeyLine.Good),
                    KeyAnswer.Refused => ($"{service} did not accept this key. Copy it again, then press Paste.", KeyLine.Bad),
                    KeyAnswer.Untold => ($"{saved}. This service does not say whether a key is right. You will see it at the first request.", KeyLine.Unsure),
                    _ => ($"{saved}. {(why == "" ? "It could not be checked right now." : why)}", KeyLine.Unsure),
                };
                Changed();
            });
        }

        /// The key goes to the vault and nowhere else.
        public void Paste(string name, bool openRouter, int atLeast = 16)
        {
            if (name == "") return;
            var key = (helper.Clipboard() ?? "").Trim();
            keyErrorFor = name;
            keyError = "";
            if (key.Length < atLeast || key.Length > 400 || key.Any(c => c <= ' ' || c > '~' || c is '"' or '\'') || (openRouter && !key.StartsWith("sk-or-", StringComparison.Ordinal)))
                keyError = openRouter ? "That is not an OpenRouter key. It starts with sk-or-." : "That does not look like a key.";
            else
                try { store.Keys.Write(name, key); judged.Remove(name); }
                catch (System.ComponentModel.Win32Exception) { keyError = "The key could not be saved. Try again."; }
            List = ModelList.Loading;
            EarsTrial = Trial.None;
            Touched();
            if (keyError == "") JudgeKey();
        }

        // MARK: ears

        public void Pick(EarsKind kind)
        {
            if (kind == Ears.Kind) return;
            kept[Ears.Kind] = Ears;
            store.Ears = kept.TryGetValue(kind, out var e) ? e : EarsChoice.Start(kind);
            EarsTrial = Trial.None;
            Touched();
            JudgeKey();
        }

        /// One second of made sound, so nobody has to speak.
        public void TryEars()
        {
            if (EarsTrial == Trial.Running || !EarsAreReady || Ears.Kind == EarsKind.Off) return;
            EarsTrial = Trial.Running;
            var mine = Mark(Ears);
            Changed();
            helper.CheckEars(Ears.Told(store.HasKey(Ears.KeyName)), error =>
            {
                if (mine != Mark(Ears)) return;
                EarsTrial = error == null ? Trial.Works : Trial.Failed;
                EarsTrialError = SetupWords.Here(error ?? "");
                Changed();
            });
        }

        // MARK: models

        /// The core wants a model in every provider, also when it is only asked for the list.
        Obj Provider()
        {
            var b = Brain.Copy();
            if (b.Model == "") b.Model = "-";
            return b.Provider(store.HasKey(b.KeyName)) ?? new Obj();
        }

        int asked;

        /// `quietly`: what is known stays in view until the answer is there.
        public void LoadModels(bool quietly = false)
        {
            if (Brain.Url == null) return;
            if (!quietly) { List = ModelList.Loading; Changed(); }
            var mine = ++asked;
            var address = Brain.Address;
            helper.Models(Provider(), (found, live, error) =>
            {
                if (mine != asked || address != Brain.Address) return;
                watchers = live;
                Got(found, error);
            });
        }

        void Got(List<ModelInfo>? found, string? error)
        {
            var (was, count) = (List, Models.Count);
            if (found != null)
            {
                // The page says "on this computer", so what a program passes on to other computers has no place in the list.
                if (Brain.IsLocal) found = found.Where(m => !BrainChoice.PassesOn(m.Id)).OrderBy(m => m.Id, StringComparer.OrdinalIgnoreCase).ToList();
                Models = found;
                List = found.Count == 0 ? ModelList.Empty : ModelList.Ready;
                if (!Brain.IsLocal && found.FirstOrDefault(m => m.Id == Brain.Model) is { } fresh) Brain.Info = fresh;
                // The first time, one is chosen already. Later a look around must not end with a paid model.
                if (!store.Done && Brain.IsOpenRouter && Brain.Model == "" && found.FirstOrDefault(m => m.IsQuick) is { } first) Choose(first);
                // The chosen model must be somewhere in the list that is shown.
                if (Search == "" && found.Any(m => m.Id == Brain.Model) && !Shown.Any(m => m.Id == Brain.Model)) Show = Show.All;
                if (Brain.IsLocal && store.Fetching && !Fetching) GetModel();
            }
            else if (Brain.Program is { } p && !helper.ProgramRuns(p)) List = ModelList.Closed;
            else { List = ModelList.Failed; ListError = error ?? $"Could not get the list from {Brain.Name}."; }
            store.Save();
            // A look that found the same does not draw the page again.
            if (was != List || count != Models.Count || found != null && was != ModelList.Ready) Changed();
        }

        public void Choose(ModelInfo m)
        {
            Brain.Model = m.Id;
            Brain.Info = Brain.IsLocal ? null : m;
            if (!m.SeesPictures && Brain.LiveModel == LiveModel.Same) Brain.LiveModel = "";
            Trial = Trial.None;
            Touched();
        }

        /// A search looks through all models, whatever is picked above the list.
        public List<ModelInfo> Shown
        {
            get
            {
                if (List != ModelList.Ready) return new();
                var words = Search.ToLowerInvariant().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                if (words.Length > 0) return Models.Where(m => words.All(w => (m.Name + " " + m.Id).ToLowerInvariant().Contains(w))).ToList();
                if (Brain.IsLocal) return Models;
                return Show switch { Show.Quick => Models.Where(m => m.IsQuick).ToList(), Show.Free => Models.Where(m => m.IsFree).ToList(), _ => Models };
            }
        }

        /// One small question to the model, to show that key and model work.
        public void Try()
        {
            if (Trial == Trial.Running || Brain.Model == "") return;
            Trial = Trial.Running;
            var mine = Mark(Brain);
            Changed();
            helper.Check(Provider(), error =>
            {
                if (mine != Mark(Brain)) return;
                Trial = error == null ? Trial.Works : Trial.Failed;
                TrialError = SetupWords.Here(error ?? "");
                Changed();
            });
        }

        /// One line on what the choice means.
        public string Chosen
        {
            get
            {
                if (Brain.Model == "") return "Quick models see the screen and answer at once.";
                if (Brain.Info is not { } m || m.Id != Brain.Model) return Brain.Model;
                var parts = new List<string>();
                if (m.IsFree) parts.Add(Brain.IsOpenRouter && Brain.PrivateOnly ? "Free models usually need the switch above off." : "Has a daily limit, and its maker may keep what you send.");
                if (!m.SeesPictures) parts.Add("It cannot see the screen, only the names of buttons.");
                if (m.AlwaysThinks) parts.Add("It thinks before every step, so it is slower.");
                return parts.Count == 0 ? "Sees the screen and answers at once." : string.Join(" ", parts);
            }
        }

        // MARK: watching live

        /// The model that does the steps, when it sees pictures, and the live ones that some services have. None until the list is there.
        public List<LiveModel> LiveModels => List == ModelList.Ready ? watchers.Where(m => m.Id != LiveModel.Same || Brain.Info?.SeesPictures != false).ToList() : new();

        /// Null turns it off.
        public void WatchWith(string? id)
        {
            Brain.LiveModel = id ?? "";
            Live = id == null ? LiveState.Unknown : LiveState.Checking;
            // An answer about the model is about the choices as they were.
            Trial = Trial.None;
            var mine = ++watching;
            Touched();
            if (id == null) return;
            var address = Brain.Address;
            helper.CheckLive(Provider(), error =>
            {
                // Another choice came in between.
                if (mine != watching || Brain.LiveModel != id || Brain.Address != address) return;
                Live = error == null ? LiveState.Ready : LiveState.Trouble;
                LiveError = SetupWords.Here(error ?? "");
                Changed();
            });
        }

        /// What the live model means for the person, or why it does not work. Null while it is off.
        public string? LiveWords => Brain.LiveModel == "" ? null
            : Brain.LiveModel == LiveModel.Same ? "With each step it also gets up to three small pictures of what changed. " + (Brain.IsLocal && !Brain.IsPassedOn ? "A step may take a little longer." : "Each one counts toward your limits.")
            : Live switch
        {
            LiveState.Checking => "Trying the live model.",
            LiveState.Trouble => LiveError,
            _ => (Live == LiveState.Ready ? "The live model is ready. " : "") + "It gets up to one picture a second, and each one counts toward your limits."
                + (Brain.IsOpenRouter && Brain.PrivateOnly ? " \u201COnly services that keep nothing\u201D does not cover live models." : "")
                + (Brain.Address.Contains("generativelanguage.googleapis.com") ? " With a free key, Google may use what it gets to improve its products." : ""),
        };

        // MARK: the first model

        /// The model page then has one main button, which does this.
        public Need? Need
        {
            get
            {
                if (Step != SetupStep.Model) return null;
                if (List == ModelList.Closed && Brain.Program is { } p) return helper.ProgramIsHere(p) ? HandsFlight.Need.Open : HandsFlight.Need.Get;
                return List == ModelList.Empty && CanDownload && !Fetching ? HandsFlight.Need.Download : null;
            }
        }

        /// The program is Ollama, has answered, and does not have the first model.
        public bool CanDownload => Brain.Program == LocalProgram.Ollama && (List == ModelList.Empty || (List == ModelList.Ready && Models.All(m => m.Id != BrainChoice.FirstModel)));

        public void Meet(Need n)
        {
            if (n == HandsFlight.Need.Download) { GetModel(); return; }
            if (Brain.Program is not { } p) return;
            if (n == HandsFlight.Need.Get) helper.OpenPage(p.Page); else helper.OpenProgram(p);
        }

        /// Starts only from a click, or goes on with one that the person started.
        public void GetModel()
        {
            if (Fetching || Brain.Program != LocalProgram.Ollama) return;
            if (!ModelIsThere) Brain.Model = BrainChoice.FirstModel;
            Fetching = store.Fetching = true;
            Fetched = false;
            FetchError = "";
            FetchDone = FetchTotal = 0;
            fetchMoved = Clock.Now;
            cancel = helper.Fetch(Brain.Address, BrainChoice.FirstModel, (done, total) =>
            {
                if (done != FetchDone) fetchMoved = Clock.Now;
                FetchDone = done;
                FetchTotal = total;
                Changed();
            }, error =>
            {
                // Whoever closed Ollama, or whose computer restarted it, still wants the model.
                var closed = error != null && !helper.ProgramRuns(LocalProgram.Ollama);
                Fetching = false;
                store.Fetching = closed;
                if (error == null) Fetched = true; else FetchError = closed ? "Ollama is closed. The download goes on when it is open again." : error;
                store.Save();
                LoadModels(true);
                Changed();
            });
            Touched();
        }

        public void CancelDownload()
        {
            cancel?.Invoke();
            Fetching = store.Fetching = false;
            Touched();
        }

        /// Call now and then: goes on with a download that the person started, as after a restart, also while Setup is closed.
        public void GoOnFetching()
        {
            if (!store.Fetching || Fetching || Brain.Program != LocalProgram.Ollama) return;
            helper.WhenRunning(LocalProgram.Ollama, () => { if (store.Fetching && !Fetching) GetModel(); });
        }

        /// Ollama tries again by itself when the network is gone, and says nothing about it.
        public bool FetchWaits => Fetching && FetchTotal > 0 && FetchDone < FetchTotal && Clock.Now - fetchMoved > 4;

        /// The core only knows that the model is not there. The person knows that it is on its way.
        public string Explained(string problem)
        {
            if (problem != "This model was not found. Choose another model in Setup." || Brain.Program != LocalProgram.Ollama || Brain.Model != BrainChoice.FirstModel) return problem;
            if (Fetching) return $"The model is still downloading, {(int)(FetchShare * 100)}%.";
            return FetchError != "" || store.Fetching ? "The download of the model stopped. Go on with it in Setup." : problem;
        }

        /// What the first model needs, for a computer that has less.
        public string FirstNeeds => helper.MemoryGB is > 0 and < 16
            ? $"This computer has {helper.MemoryGB} GB of memory, and 16 GB is better for it. A model in the cloud needs none." : "";

        public string FetchWords => FetchTotal <= 0 ? "Starting" : FetchDone >= FetchTotal ? "Almost done" : FetchWaits ? "Waiting for the internet."
            : string.Format(CultureInfo.InvariantCulture, "{0:0.0} of {1:0.0} GB", FetchDone / 1e9, FetchTotal / 1e9);
        public double FetchShare => FetchTotal > 0 ? Math.Min(1, (double)FetchDone / FetchTotal) : 0;

        /// The page is about the first model only, because there is no other one to choose.
        public bool IsAboutFirstModel => Need == HandsFlight.Need.Download || (Brain.Program == LocalProgram.Ollama && Brain.Model == BrainChoice.FirstModel
            && (List == ModelList.Ready ? (Fetching || Fetched) && Models.All(m => m.Id == BrainChoice.FirstModel) : Fetching));

        // MARK: the last page

        /// "Open Calculator" works without a model, so a good first try does not show that one is missing.
        public List<Missing> StillMissing
        {
            get
            {
                var all = new List<Missing>();
                void Add(SetupStep s, string words, string action) => all.Add(new Missing { Step = s, Words = words, Action = action });
                if (Ears.Kind != EarsKind.Off && !helper.MicrophoneAllowed()) Add(SetupStep.Microphone, "The microphone is not allowed yet.", "Allow");
                if (Ears.Kind != EarsKind.Off && !EarsAreReady) Add(SetupStep.Ears, "How it should hear you is not set up yet.", "Set up");
                if (Brain.Url == null) Add(SetupStep.Brain, "The address of the model is not complete.", "Fix it");
                else if (Brain.NeedsKey && !store.HasKey(Brain.KeyName)) Add(SetupStep.Brain, $"{Brain.Name} needs a key.", "Add it");
                else if (Judged(Brain.KeyName) == KeyLine.Bad) Add(SetupStep.Brain, $"{Brain.Name} did not accept the key.", "Fix it");
                else if (Brain.Model == "") Add(SetupStep.Model, "No model is chosen yet.", "Choose");
                else if (Fetching) Add(SetupStep.Model, $"The model is still downloading, {(int)(FetchShare * 100)}%.", "Show");
                else if (Brain.IsLocal && !ModelIsThere && List != ModelList.Loading)
                {
                    var p = Brain.Program;
                    if (List == ModelList.Closed && p != null) Add(SetupStep.Model, helper.ProgramIsHere(p) ? $"{p.Name} is not running." : $"{p.Name} is not on this computer yet.", helper.ProgramIsHere(p) ? "Open it" : "Get it");
                    else if (List == ModelList.Failed) Add(SetupStep.Model, ListError, "Fix it");
                    else Add(SetupStep.Model, "The model is not on this computer yet.", "Get it");
                }
                return all;
            }
        }

        /// Something was asked for on the last page. A stop, a failure and a question back are no try that worked.
        public void Tried(Snapshot old, Snapshot now)
        {
            if (old.StartedAt == null || now.StartedAt != null || now.Phase != Phase.Idle || now.Problem != "" || now.Note?.Asks == true) return;
            if (now.Caption is not ("" or "Stopped")) HasWorked = true;
        }

        public SetupStep? PageFor(string problem)
        {
            var page = SetupWords.Fixing(problem);
            return page == SetupStep.Brain && Brain.IsLocal && Ears.Kind != EarsKind.Off ? SetupStep.Ears : page;
        }

        public bool MicrophoneAllowed => helper.MicrophoneAllowed();
        public void OpenMicrophoneSettings() => helper.OpenMicrophoneSettings();
        public void OpenPage(string url) => helper.OpenPage(url);
        public void SetLanguage(string id) { Ears.Language = id; EarsTrial = Trial.None; Touched(); }
        /// Typing does not draw the page again.
        public void SetEarsAddress(string text) { if (text == Ears.Address) return; Ears.Address = text; EarsTrial = Trial.None; store.Save(); }
        public void SetEarsModel(string text) { if (text == Ears.Model) return; Ears.Model = text.Trim(); EarsTrial = Trial.None; store.Save(); }
        public void SetPrivateOnly(bool on) { Brain.PrivateOnly = on; Trial = Trial.None; Touched(); }
        public void SetLimit(bool task, double value) { if (task) Brain.UsdPerTask = value; else Brain.UsdPerDay = value; store.Save(); }

        // MARK: shortcuts

        public void Record(Slot? slot)
        {
            Recording = slot;
            KeyNote = "";
            KeysChanged();
            Changed();
        }

        /// One key press while recording. Esc keeps the old shortcut.
        public void Pressed(int vk, int modifiers)
        {
            if (Recording is not { } slot) return;
            if (vk == 0x1B && modifiers == 0) { Record(null); return; }
            var k = HotKey.Of(vk, modifiers);
            if (k == null) KeyNote = "Add Ctrl or Alt to a key.";
            else if (!k.IsDefault && helper.TypesLetter(k)) KeyNote = $"{k.Shown} types a letter on your keyboard. Choose another one.";
            else if (k.IsNeededElsewhere) KeyNote = $"Other programs need {k.Shown}. Choose another one.";
            else if (new[] { (Slot.Listen, Listen), (Slot.Type, TypeKey), (Slot.Stop, Stop) }.Any(o => o.Item1 != slot && o.Item2.Text == k.Text)) KeyNote = $"{k.Shown} is already used here.";
            else
            {
                if (slot == Slot.Listen) store.Listen = k; else if (slot == Slot.Type) store.TypeKey = k; else store.Stop = k;
                Recording = null;
                KeyNote = "";
                store.Save();
                KeysChanged();
            }
            Changed();
        }

        static string Words(HotKey k) => $"{k.Shown} is used by another program. Choose another one.";

        /// What to say about a shortcut that does not work.
        public string TakenNote => KeyNote != "" ? KeyNote : string.Join("\n", new[] { Listen, TypeKey, Stop }.Where(helper.Taken).Select(Words));
    }
}
