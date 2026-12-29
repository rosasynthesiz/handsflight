using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace HandsFlight
{
    /// Connects the messages of docs/WIRE.md with the parts that do the work. It decides nothing about safety.
    sealed class Shell : IDisposable
    {
        public const int Wire = 1;
        public const string Version = "0.1.0";
        /// No step of ours holds a key this long without a word from the core. If it does, the core hangs.
        const double LongestHold = 3;

        readonly Link link;
        readonly Hands hands = new();
        readonly Privacy privacy;
        readonly BrowserNames names = new();
        readonly ControlMap controls;
        readonly Eyes eyes;
        readonly Person person;
        readonly Apps apps;
        readonly Clip clip;
        readonly Mic mic;
        // One thread for each kind of question that can take a while, so that none waits for another.
        readonly Pump stopper = new("hands.stop", priority: ThreadPriority.Highest), mapping = new("hands.map"), fronting = new("hands.front", priority: ThreadPriority.AboveNormal),
            starting = new("hands.apps", messages: true), clipping = new("hands.clipboard", messages: true), slow = new("hands.slow");
        readonly Timer watchdog;
        int ended;
        /// The core said another number for the messages than ours.
        public bool OtherVersion { get; private set; }

        /// What the window has to show now.
        public Action<Obj> StateChanged = delegate { };
        /// The person's own hand: the window hides hints then.
        public Action<Touch> Touched = delegate { };
        /// Once, with the reason. The program ends after it.
        public Action<string> Ended = delegate { };

        public Shell(Stream fromCore, Stream toCore)
        {
            link = new Link(fromCore, toCore) { Received = Receive, Ended = End };
            privacy = new Privacy((program, title, answer) => link.Ask("mayLook", new Obj { ["program"] = program, ["title"] = title }, a => answer(a != null && a.Flag("ok"))), names.Extra);
            controls = new ControlMap(privacy, names, () => hands.Blocked);
            hands.Hits = controls.IsAt;
            hands.IsAsTold = controls.IsAsTold;
            eyes = new Eyes(link, privacy, () => Volatile.Read(ref reading) > 0);
            apps = new Apps(hands);
            clip = new Clip(count => link.Tell("copied", new Obj { ["count"] = count }));
            clipping.Heard = clip.Heard;
            mic = new Mic((samples, time) => link.Tell("sound", new Obj { ["time"] = time }, new Load(samples)), () => link.Tell("micChanged"), why => link.Tell("micFailed", new Obj { ["error"] = why }));
            person = new Person(hands, t =>
            {
                var o = new Obj { ["did"] = t.Did };
                if (t.Did == "move") o["far"] = Math.Round(t.Far);
                link.Tell("person", o);
                Touched(t);
            }, () => Stop("escape"));
            watchdog = new Timer(_ => { if (hands.HoldsSince(Clock.Now - LongestHold) && Clock.Now - link.LastHeard > LongestHold) Stop("hang"); }, null, 1000, 500);
        }

        /// The pill lets through what is pressed for the person. `isOurs`: it lies at this point.
        public void PillStepsAside(Func<int, int, bool> isOurs, Action stepAside)
        {
            hands.IsOurs = controls.IsOurs = isOurs;
            hands.StepAside = controls.StepAside = stepAside;
        }

        /// Windows refused to let us watch the keyboard and the mouse.
        public bool Unwatched => person.Refused;

        public void Start()
        {
            link.Tell("hello", new Obj { ["wire"] = Wire, ["version"] = Version });
            if (Settings.Load() is { } settings) TellSettings(settings);
            clipping.Do(clip.Listen);
            link.Start();
        }

        /// Blocks all input at once and never waits, so that it can be called from anywhere, also from inside a hook.
        /// `why`: escape, button, shortcut or hang.
        public void Stop(string why)
        {
            hands.Block();
            stopper.Do(() =>
            {
                hands.LetGo();
                link.Tell("stopped", new Obj { ["why"] = why }, first: true);
            });
        }

        /// The rules may be others now, so every window is asked about again.
        public void TellSettings(Obj settings) { link.Tell("settings", settings); privacy.Forget(); }

        /// For the window: `session`, `do`, `models`, `check`, `spent`.
        public void Tell(string kind, Obj body) => link.Tell(kind, body);
        public void Ask(string kind, Obj body, Action<Obj?> answer) => link.Ask(kind, body, answer);

        public void Dispose() => link.Close();

        /// The last thing before a crash: nothing may stay pressed.
        public void LetGo() { hands.Release(); PutBack(); }

        /// Nobody will ask for the person's clipboard any more, for example when the core dies in the middle of a paste.
        void PutBack()
        {
            // Not disposed: the other thread may come after we have stopped waiting.
            var done = new ManualResetEvent(false);
            clipping.Do(() =>
            {
                try { clip.PutBack(); }
                // Another program holds it, and we are on the way out.
                catch (Refusal) { }
                done.Set();
            });
            done.WaitOne(1500);
        }

        void End(string why)
        {
            if (Interlocked.Exchange(ref ended, 1) != 0) return;
            hands.Release();
            watchdog.Dispose();
            person.Dispose();
            eyes.Dispose();
            mic.Dispose();
            PutBack();
            Ended(why);
        }

        // MARK: messages of the core

        void Receive(Obj m, Load load)
        {
            m.TryGetValue("id", out var id);
            switch (m.Text("k"))
            {
                case "hello":
                    if (m.Int("wire") != Wire) { OtherVersion = true; link.Close(); }
                    break;

                // Done here and now, in the order of the pipe. None of them waits for another program, but for a text into a busy window: 400 ms, once.
                case "input":
                    var problem = hands.Input(m.List("e"), m.Number("win") is { } w ? (IntPtr)(long)w : null, out var letters);
                    if (id != null) link.Answer(id, problem == null ? null : new Obj { ["error"] = problem }.Put("letters", letters == 0 ? null : letters));
                    break;
                case "release": hands.Release(); Done(id); break;
                case "resume": hands.Resume(m.Int("stops")); Done(id); break;
                case "seen": eyes.Seen((long)(m.Number("seq") ?? 0)); break;
                case "clipboardCount": Do(null, id, () => new Obj { ["count"] = Clip.Count }); break;
                case "stroke": Do(null, id, () => Keys.Stroke(m.Text("letter")) is { } s ? new Obj { ["vk"] = s.vk }.Put("shift", s.shift) : new Obj()); break;
                case "state": StateChanged(m); Done(id); break;

                case "front": Do(fronting, id, controls.Front); break;
                case "mayType": Do(fronting, id, controls.MayType); break;

                case "map": Do(mapping, id, () => controls.Map(m.Int("budgetMs", 120))); break;
                case "refresh": Do(mapping, id, () => controls.Refresh(Map(m), m.Int("n"))); break;
                case "press": Do(mapping, id, () => Ok(controls.Press(Map(m), m.Int("n")))); break;
                case "focus": Do(mapping, id, () => Ok(controls.Focus(Map(m), m.Int("n")))); break;
                case "setValue": Do(mapping, id, () => Ok(controls.SetValue(Map(m), m.Int("n"), m.Text("text")))); break;
                case "at": Do(mapping, id, () => m.Point("at") is { } p ? controls.At(p) : new Obj()); break;

                case "apps": Do(starting, id, () => new Obj { ["names"] = apps.Names() }); break;
                case "findApp": Do(starting, id, () => apps.Find(m.Text("name"))); break;
                case "activate": Do(starting, id, () => { Allowed(); apps.Activate(m.Text("app")); return new Obj(); }); break;
                case "isFront": Do(starting, id, () => Ok(apps.IsFront(m.Text("app")))); break;
                case "openURL": Do(starting, id, () => { Allowed(); return Ok(apps.OpenUrl(m.Text("url"))); }); break;
                case "focusWindow": Do(starting, id, () => { Allowed(); return Ok(apps.FocusWindow(m.Text("name"))); }); break;

                case "clipboardWrite": Do(clipping, id, () => { if (hands.Blocked) throw new Refusal(Hands.Stopped); return clip.Write(m.Text("text")); }); break;
                // Also after a stop: the person's own content has to come back.
                case "clipboardRead": Do(clipping, id, () => clip.Read((uint)(m.Number("count") ?? 0)) is { } text ? new Obj { ["text"] = text } : new Obj()); break;
                case "clipboardRestore": Do(clipping, id, () => { clip.Restore((long)(m.Number("token") ?? 0), (uint)(m.Number("ifCount") ?? 0)); return new Obj(); }); break;

                case "eyes":
                    // The first time takes ten times as long as all others, so it happens here, where nobody waits for it.
                    if (m.Flag("on")) { Do(fronting, null, controls.Front); Do(fronting, null, controls.MayType); }
                    Do(slow, id, () => { if (m.Flag("on")) eyes.Start(m.Int("maxSide", 1280)); else eyes.Dispose(); return new Obj(); }); break;
                case "mic": Do(slow, id, () => { if (!m.Flag("on")) { mic.Dispose(); return new Obj(); } if (Keys.OnSecureDesktop()) throw new Refusal(Locked); mic.Start(); return new Obj { ["rate"] = Sound.Rate }; }); break;
                case "jpeg": ThreadPool.QueueUserWorkItem(_ => Picture(id, m, load)); break;
                case "key": Do(slow, id, () => new Obj().Put("key", Vault.Read(m.Text("name")))); break;

                default:
                    if (id != null) link.Fail(id, "unknown message");
                    break;
            }
        }

        static long Map(Obj m) => (long)(m.Number("map") ?? 0);
        static Obj Ok(bool ok) => new Obj().Put("ok", ok);
        void Done(object? id) { if (id != null) link.Answer(id); }

        /// After a stop nothing of ours happens any more, until the core has seen it.
        void Allowed()
        {
            if (hands.Blocked) throw new Refusal(Hands.Stopped);
            // Nothing is opened or brought to the front behind a locked screen.
            if (Keys.OnSecureDesktop()) throw new Refusal(Locked);
        }
        /// The question of User Account Control has the same screen of its own.
        const string Locked = "The screen is locked, or Windows asks something first.";

        /// How many questions about controls wait for their answer.
        int reading;

        void Do(Pump? on, object? id, Func<Obj> work)
        {
            var reads = on == mapping || on == fronting;
            void Now()
            {
                try { if (reads) eyes.LetFinish(); var o = work(); if (id != null) link.Answer(id, o); }
                catch (Refusal e) { if (id != null) link.Fail(id, e.Message); }
                // One question that goes wrong must not take the hands and the stop with it.
                catch (Exception e) when (e is COMException or InvalidOperationException or IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception or ArgumentException or NotSupportedException or InvalidCastException or OutOfMemoryException)
                { if (id != null) link.Fail(id, "Windows did not do this: " + (e.InnerException ?? e).GetType().Name); }
                finally { if (reads) Interlocked.Decrement(ref reading); }
            }
            if (reads) Interlocked.Increment(ref reading);
            if (on == null) Now(); else on.Do(Now);
        }

        void Picture(object? id, Obj m, Load rgba)
        {
            if (id == null) return;
            var size = m.Point("size");
            if (size is not { } s || s.x <= 0 || s.y <= 0 || (long)s.x * s.y * 4 != rgba.Count) { link.Fail(id, "the size does not fit the picture"); return; }
            try { link.Answer(id, null, new Load(Pixels.Jpeg(rgba.Data, s.x, s.y, m.Number("quality") ?? 0.7))); }
            catch (Exception e) when (e is ExternalException or ArgumentException or OutOfMemoryException) { link.Fail(id, "no picture"); }
        }
    }
}
