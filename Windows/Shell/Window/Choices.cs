using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;

namespace HandsFlight
{
    /// A program on this computer that runs models, at the address it uses by itself.
    sealed class LocalProgram
    {
        public string Name = "", Address = "", Page = "";
        public static readonly LocalProgram Ollama = new() { Name = "Ollama", Address = "http://127.0.0.1:11434/v1", Page = "https://ollama.com/download" };
        public static readonly LocalProgram[] All = { Ollama, new() { Name = "LM Studio", Address = "http://127.0.0.1:1234/v1", Page = "https://lmstudio.ai/download" } };
    }

    static class Addresses
    {
        public static Uri? Read(string text) => Uri.TryCreate(text.Trim(), UriKind.Absolute, out var u) && u.Host != "" && u.Scheme is "http" or "https" ? u : null;
        public static bool IsThisComputer(string host) => host.ToLowerInvariant() is "localhost" or "127.0.0.1" or "::1" or "[::1]";

        /// This computer or the home network, where a server of one's own runs without https.
        public static bool IsAtHome(string host)
        {
            var h = host.ToLowerInvariant().Trim('[', ']');
            if (h is "localhost" or "::1" || h.EndsWith(".local")) return true;
            // Exactly four plain numbers: others may be read in more than one way.
            var parts = h.Split('.');
            var n = parts.Select(p => byte.TryParse(p, out var b) && b.ToString() == p ? (int)b : -1).ToArray();
            if (parts.Length != 4 || n.Any(x => x < 0)) return false;
            return n[0] is 10 or 127 || (n[0] == 192 && n[1] == 168) || (n[0] == 172 && n[1] is >= 16 and <= 31);
        }

        /// The name under which the key of a server is kept. A key belongs to one service, so another address has another name.
        public static string KeyName(Uri u) => u.Host.ToLowerInvariant() == "openrouter.ai" && u.Scheme == "https" ? "OPENROUTER_API_KEY" : $"KEY_{u.Host.ToLowerInvariant()}:{u.Port}";
    }

    /// What the service said about a model. It is kept as it came and sent back unchanged.
    sealed class ModelInfo
    {
        public Obj Raw = new();
        public string Id => Raw.Text("id");
        public string Name => Raw.Text("name") is { Length: > 0 } n ? n : Id;
        public bool SeesPictures => Raw.Flag("seesPictures");
        public bool AlwaysThinks => Raw.Text("thinking") == "always";
        public bool IsFree => Raw.Flag("free");
        public bool IsQuick => SeesPictures && !AlwaysThinks;
        public ModelInfo() { }
        public ModelInfo(Obj raw) { Raw = raw; }

        /// "Google: Gemma 4 31B" is shown without the maker.
        public string Shown { get { var i = Name.IndexOf(": ", StringComparison.Ordinal); return i >= 0 && i + 2 < Name.Length ? Name.Substring(i + 2) : Name; } }

        /// For about 100 steps of 2,000 words in and 100 out. Null when the service gives no price.
        public double? UsdPer100Steps => IsFree ? 0 : Raw.Number("usdIn") is { } i && Raw.Number("usdOut") is { } o ? (i * 2000 + o * 100) * 100 / 1_000_000 : null;

        public string Price => UsdPer100Steps is not { } usd ? "Varies" : usd == 0 ? "Free" : usd < 0.01 ? "<$0.01" : "$" + usd.ToString("0.00", CultureInfo.InvariantCulture);
        public string? Extra => !SeesPictures ? "no pictures" : AlwaysThinks ? "slower" : null;
    }

    /// A model that is shown the screen as it changes.
    sealed class LiveModel
    {
        /// The model that does the steps watches too. The core has the same word for it.
        public const string Same = "same";
        public string Id = "", Name = "";
    }

    /// An amount as people type it. "0.10" and "0,10" are the same everywhere, so that a point never makes ten dollars of ten cents.
    static class Dollars
    {
        /// 0 when it is no amount.
        public static double Read(string text) =>
            double.TryParse(text.Trim().TrimStart('$').Trim().Replace(',', '.'), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var v) ? v : 0;
    }

    /// The brain that the person chose. The key itself is never here: it is in the vault, under `KeyName`.
    sealed class BrainChoice
    {
        public const string CloudAddress = "https://openrouter.ai/api/v1";
        public const string FirstModel = "gemma4:e4b-it-qat", FirstName = "Gemma 4", FirstSize = "about 6 GB";

        public string Address = LocalProgram.Ollama.Address, Model = FirstModel;
        public ModelInfo? Info;
        public double UsdPerTask = 0.10, UsdPerDay = 1.00;
        /// OpenRouter passes a request on to one of many services. True: only to those that keep nothing.
        public bool PrivateOnly = true;
        /// Watches the screen while a task runs. "": off, and the model above gets one picture for each step.
        public string LiveModel = "";

        public static BrainChoice Cloud() => new() { Address = CloudAddress, Model = "" };
        public BrainChoice Copy() => (BrainChoice)MemberwiseClone();

        /// Null when the address is not complete, or a key and a picture would travel unencrypted.
        public Uri? Url => Addresses.Read(Address) is { } u && (u.Scheme == "https" || Addresses.IsThisComputer(u.Host)) ? u : null;
        public bool IsLocal => Url is { } u && Addresses.IsThisComputer(u.Host);
        public bool IsOpenRouter => Url?.Host.ToLowerInvariant() == "openrouter.ai";
        public LocalProgram? Program => IsLocal ? LocalProgram.All.FirstOrDefault(p => new Uri(p.Address).Port == Url!.Port) : null;
        public string Name => Url is not { } u ? Address : IsLocal ? "This computer" : IsOpenRouter ? "OpenRouter" : u.Host;
        /// Ollama also passes requests on to its own computers. The names of those models end in "cloud".
        public static bool PassesOn(string model) => model.Trim().ToLowerInvariant().EndsWith("cloud");
        public bool IsPassedOn => IsLocal && PassesOn(Model);
        public bool NeedsKey => IsOpenRouter;
        public string KeyName => Url is { } u ? Addresses.KeyName(u) : "";
        public string ShortModel => IsPassedOn ? Model : IsLocal ? "On this computer" : Info != null && Info.Id == Model ? Info.Shown : Model;
        /// A model on this computer spends nothing, so there only the day counts, for the hearing.
        public bool LimitsMakeSense => UsdPerDay > 0 && !double.IsInfinity(UsdPerDay) && (IsLocal || (UsdPerTask > 0 && UsdPerDay >= UsdPerTask));

        /// As the core gets it. Without a model there is nothing to tell.
        public Obj? Provider(bool hasKey)
        {
            if (Url == null || Model == "") return null;
            var o = new Obj { ["name"] = Name, ["baseURL"] = Address.Trim(), ["model"] = Model, ["taskLimitUSD"] = UsdPerTask, ["dailyLimitUSD"] = UsdPerDay };
            o.Put("keyName", hasKey || NeedsKey ? KeyName : "").Put("mayKeep", !PrivateOnly).Put("live", LiveModel);
            if (Info != null && Info.Id == Model) o.Set("info", Info.Raw);
            return o;
        }

        public static BrainChoice? Of(Obj p)
        {
            if (p.Text("baseURL") == "") return null;
            var b = new BrainChoice { Address = p.Text("baseURL"), Model = p.Text("model"), PrivateOnly = !p.Flag("mayKeep"), LiveModel = p.Text("live") };
            b.UsdPerTask = p.Number("taskLimitUSD") ?? b.UsdPerTask;
            b.UsdPerDay = p.Number("dailyLimitUSD") ?? b.UsdPerDay;
            if (p.TryGetValue("info", out var i) && i is Obj info) b.Info = new ModelInfo(info);
            return b;
        }
    }

    /// How the person's voice becomes words. `Off` is typing only.
    enum EarsKind { Own, Service, Off }

    sealed class EarsChoice
    {
        public EarsKind Kind = EarsKind.Service;
        /// Everything before `/audio/transcriptions`.
        public string Address = BrainChoice.CloudAddress, Model = "", Language = "";

        public static EarsChoice Start(EarsKind kind) => new() { Kind = kind, Address = kind == EarsKind.Service ? BrainChoice.CloudAddress : "" };
        public EarsChoice Copy() => (EarsChoice)MemberwiseClone();

        /// Null when the sound must not go there: http is only for this computer and the home network.
        public Uri? Url => Addresses.Read(Address) is { } u && (u.Scheme == "https" || (Kind == EarsKind.Own && Addresses.IsAtHome(u.Host))) ? u : null;
        public bool IsOnThisComputer => Kind == EarsKind.Off || (Kind == EarsKind.Own && Url is { } u && Addresses.IsThisComputer(u.Host));
        public string Host => Url?.Host ?? Address;
        public string ServiceName => Url is not { } u ? Address : u.Host == "openrouter.ai" ? "OpenRouter" : Addresses.IsAtHome(u.Host) ? "Your server" : u.Host;
        public bool NeedsKey => Url?.Host == "openrouter.ai";
        public string KeyName => Url is { } u ? Addresses.KeyName(u) : "";
        /// Only what is on the internet sends a bill.
        public bool Costs => Kind == EarsKind.Service || (Kind == EarsKind.Own && Url is { } u && !Addresses.IsAtHome(u.Host));
        public bool IsComplete(bool hasKey) => Kind switch
        {
            EarsKind.Off => true,
            EarsKind.Own => Url != null,
            _ => Url != null && Model != "" && (!NeedsKey || hasKey),
        };

        public string ShortName => Kind switch
        {
            EarsKind.Own => "Your own model",
            EarsKind.Service => Model == "" ? "A service" : Model.Split('/').Last(),
            _ => "Only typing",
        };

        public string Title => Kind switch { EarsKind.Own => "Your own model", EarsKind.Service => "A service", _ => "Only typing" };

        /// One line for the page and for the microphone question.
        public string WhatLeaves => Kind switch
        {
            EarsKind.Own => Costs ? "Your voice goes only to the server you name here." : "Free. Your voice goes only to a speech model you run yourself.",
            EarsKind.Service => "A company online turns your voice into words. It costs a little.",
            _ => "The microphone stays closed.",
        };

        public Obj Told(bool hasKey)
        {
            var o = new Obj { ["kind"] = Kind == EarsKind.Off ? "none" : "service" };
            if (Kind == EarsKind.Off) return o;
            return o.Put("baseURL", Address.Trim()).Put("model", Model).Put("language", Language).Put("keyName", hasKey || NeedsKey ? KeyName : "");
        }

        public static EarsChoice Of(Obj o)
        {
            if (o.Text("kind") == "none") return Start(EarsKind.Off);
            if (o.Text("kind") != "service") return new EarsChoice();
            // A server of one's own and a service differ only in where they are.
            var u = Addresses.Read(o.Text("baseURL"));
            return new EarsChoice { Kind = u != null && Addresses.IsAtHome(u.Host) ? EarsKind.Own : EarsKind.Service, Address = o.Text("baseURL"), Model = o.Text("model"), Language = o.Text("language") };
        }

        /// Languages that speech models know. A person's own language is added to them.
        public static readonly string[] Spoken = ("am ar bg bn ca cs da de el en es et fa fi fil fr gu ha he hi hr hu id it ja kk kn ko lt lv ml mr ms my nb ne nl pa pl pt ro ru si sk " +
            "sl sr sv sw ta te th tr uk ur vi yo yue zh").Split(' ');

        public static string LanguageName(string id)
        {
            if (id == "") return "Any language";
            try { return new CultureInfo(id).EnglishName; } catch (ArgumentException) { return id; }
        }
    }

    /// Where keys are kept. The window sees only the last letters.
    interface IKeyStore
    {
        string? Read(string name);
        void Write(string name, string key);
    }

    sealed class VaultKeys : IKeyStore
    {
        public string? Read(string name) => Vault.Read(name);
        public void Write(string name, string key) => Vault.Write(name, key);
    }

    /// What Setup has saved. `settings.json` is what the core gets, and `window.json` is what only the window needs. Keys are in neither.
    sealed class Store
    {
        public BrainChoice Brain = new();
        public EarsChoice Ears = new();
        public HotKey Listen = HotKey.ListenDefault, TypeKey = HotKey.TypeDefault, Stop = HotKey.StopDefault;
        public PillPlace? Place;
        public SetupStep Step = SetupStep.Welcome;
        public bool Done;
        /// The person started the download of the first model, and it has neither ended nor been cancelled.
        public bool Fetching;
        /// Whether it was listening when last used; the next launch does the same.
        public bool Listening;

        readonly string folder;
        public readonly IKeyStore Keys;
        /// The settings for the core are others now.
        public Action<Obj> Told = delegate { };
        string lastTold = "";
        /// A file could not be written. `Save` tries it again.
        public bool IsUnsaved { get; private set; }
        /// Our own file is there, but could not be read. It is put aside before a new one takes its place.
        bool isPutAside = true;

        public Store(string folder, IKeyStore keys) { this.folder = folder; Keys = keys; }

        public bool HasKey(string name) => name != "" && Keys.Read(name) != null;
        /// The last four letters of a key, for the page.
        /// The last letters of a saved key, to tell keys apart. Of a short one they would be too much of it, so there are none.
        public string? Ending(string name) => name != "" && Keys.Read(name) is { Length: >= 16 } k ? k.Substring(k.Length - 4) : null;

        /// Our own file holds nothing that could not be chosen again, so a broken one is no reason not to start.
        Obj ReadOwn()
        {
            var own = Settings.Read(OwnFile, out _);
            isPutAside = own != null;
            return own ?? new Obj();
        }

        /// What is wrong with the core's file, in words for the person, and "" when nothing is. It stays until the next start:
        /// the file is not written over, and there is no session.
        public string Broken = "";
        /// Once, when `Broken` is filled.
        public Action Broke = delegate { };

        /// False when the core's file cannot be used.
        public bool Check() => ReadTold() != null;

        Obj? ReadTold()
        {
            if (Broken != "") return null;
            if (Settings.Read(TellFile, out var why) is { } o) return o;
            Broken = $"HandsFlight cannot read settings.json: {why}. Correct or delete the file, then start HandsFlight again. {TellFile}";
            Broke();
            return null;
        }

        static Obj Inner(Obj o, string key) => o.TryGetValue(key, out var v) && v is Obj i ? i : new Obj();

        string TellFile => Path.Combine(folder, "settings.json");
        string OwnFile => Path.Combine(folder, "window.json");

        public void Load()
        {
            Broken = "";
            var tell = ReadTold() ?? new Obj();
            var own = ReadOwn();
            // The window's file has the choice also when it is not complete yet and the core is told nothing.
            Brain = BrainChoice.Of(Inner(own, "brain")) ?? BrainChoice.Of(Inner(tell, "provider")) ?? new BrainChoice();
            var ears = Inner(own, "ears");
            Ears = ears.Count > 0 ? EarsChoice.Of(ears) : tell.Count > 0 ? EarsChoice.Of(Inner(tell, "ears")) : new EarsChoice();
            Listen = HotKey.Parse(own.Text("listenKey")) ?? HotKey.ListenDefault;
            TypeKey = HotKey.Parse(own.Text("typeKey")) ?? HotKey.TypeDefault;
            Stop = HotKey.Parse(own.Text("stopKey")) ?? HotKey.StopDefault;
            var place = Inner(own, "place");
            Place = place.Number("dx") is { } dx && place.Number("up") is { } up ? new PillPlace { Display = place.Text("display"), Dx = dx, Up = up } : null;
            Step = Enum.TryParse<SetupStep>(own.Text("step"), true, out var s) ? s : SetupStep.Welcome;
            Done = own.Flag("done");
            Fetching = own.Flag("fetching");
            Listening = own.Flag("listening");
            lastTold = lastHeard = "";
        }

        /// Everything of the core's file that we do not set, such as the list of private apps, is kept. Null when it cannot be read.
        public Obj? ForCore()
        {
            if (ReadTold() is not { } tell) return null;
            tell.Remove("folder");
            var provider = Brain.Provider(HasKey(Brain.KeyName));
            if (provider != null) tell["provider"] = provider; else tell.Remove("provider");
            tell["ears"] = Ears.Told(HasKey(Ears.KeyName));
            tell["ownShortcuts"] = new List<object?> { Listen.Text, TypeKey.Text, Stop.Text };
            return tell;
        }

        Obj Own()
        {
            var brain = Brain.Provider(false) ?? new Obj { ["baseURL"] = Brain.Address, ["model"] = Brain.Model, ["taskLimitUSD"] = Brain.UsdPerTask, ["dailyLimitUSD"] = Brain.UsdPerDay }.Put("live", Brain.LiveModel);
            var o = new Obj
            {
                ["brain"] = brain, ["ears"] = Ears.Told(false), ["listenKey"] = Listen.Text, ["typeKey"] = TypeKey.Text, ["stopKey"] = Stop.Text, ["step"] = Step.ToString(),
                ["done"] = Done, ["fetching"] = Fetching, ["listening"] = Listening,
            };
            if (Place is { } p) o["place"] = new Obj { ["display"] = p.Display, ["dx"] = p.Dx, ["up"] = p.Up };
            return o;
        }

        public void Save()
        {
            IsUnsaved = !PutAside() || !Write(OwnFile, Own());
            if (ForCore() is not { } tell) return;
            var text = System.Text.Encoding.UTF8.GetString(Json.Bytes(tell));
            if (text == lastTold) return;
            var first = lastHeard == "";
            // What could not be written is written with the next change, or a little later. The core hears of it now.
            if (Write(TellFile, tell)) lastTold = text; else IsUnsaved = true;
            if (first || text == lastHeard) { lastHeard = text; return; }
            lastHeard = text;
            Told(tell);
        }

        /// What the core knows.
        string lastHeard = "";

        bool PutAside()
        {
            if (isPutAside) return true;
            try
            {
                var aside = OwnFile + ".unreadable";
                File.Delete(aside);
                if (File.Exists(OwnFile)) File.Move(OwnFile, aside);
                return isPutAside = true;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
        }

        bool Write(string path, Obj o)
        {
            for (var i = 0; ; i++)
                try
                {
                    Directory.CreateDirectory(folder);
                    var fresh = path + ".new";
                    File.WriteAllBytes(fresh, Json.Bytes(o));
                    if (File.Exists(path)) File.Replace(fresh, path, null); else File.Move(fresh, path);
                    return true;
                }
                // Another program can have the file open for a moment. A full disk must not end the program while it holds the mouse.
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { if (i == 3) return false; System.Threading.Thread.Sleep(40); }
        }
    }
}
