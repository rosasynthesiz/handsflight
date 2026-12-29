using System;
using System.IO;
using System.Threading;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Win32;

namespace HandsFlight
{
    /// The window of the app: the pill, the tray and Setup, joined to the shell.
    sealed class Front : IPillActions, IDisposable
    {
        readonly Shell shell;
        readonly Dispatcher ui;
        readonly Store store;
        readonly Keeper keeper;
        readonly PillModel pill;
        readonly PillWindow pillWindow;
        readonly RingWindow ring = new();
        readonly MarkerWindow marker = new();
        readonly TypeWindow type = new();
        readonly Tray tray = new();
        readonly SetupModel setup;
        readonly SetupWindow setupWindow;
        readonly DispatcherTimer clock;
        readonly EventWaitHandle show;
        readonly RegisteredWaitHandle showWait;
        /// The brain and the ears that the session was made with.
        string made;
        /// Started as administrator, or the settings cannot be read: no task is taken, and pill and Setup say why.
        readonly bool fullRights = Keys.HasFullRights();
        string Barred => fullRights ? Keys.Barred : store.Broken;
        bool barred => Barred != "";

        public Front(Shell shell, Store store, EventWaitHandle show)
        {
            this.shell = shell;
            this.store = store;
            this.show = show;
            ui = Dispatcher.CurrentDispatcher;
            keeper = new Keeper(store, shell.Tell, () => Clock.Now, fullRights);
            pill = new PillModel(this, () => Clock.Now);
            pillWindow = new PillWindow(pill, store);
            var helper = new SetupHelper(shell.Ask, a => ui.BeginInvoke(a)) { IsTaken = tray.Taken };
            setup = new SetupModel(store, helper) { Barred = Barred, Quit = Application.Current.Shutdown };
            setupWindow = new SetupWindow(setup, pill, keeper.Listen, Type, SetupClosed);
            made = setup.Marked;
            Person.OurKeys = WindowNative.HasKeyboard;
            Person.OurPlace = (x, y) => pillWindow.Covers(x, y) || tray.Covers(x, y) || WindowNative.HasKeyboard() && WindowNative.IsIn(setupWindow.Handle, x, y);
            // A finger on one of our windows, told as what it is or as a message, depending on the computer.
            const int fingerFirst = 0x241, fingerLast = 0x247;
            ComponentDispatcher.ThreadFilterMessage += (ref System.Windows.Interop.MSG m, ref bool _) => { if (m.message is >= fingerFirst and <= fingerLast) Person.OurFinger = Clock.Now; };
            InputManager.Current.PreProcessInput += (_, e) => { if (e.StagingItem.Input is StylusEventArgs or TouchEventArgs) Person.OurFinger = Clock.Now; };
            shell.PillStepsAside(pillWindow.Covers, pillWindow.StepAside);
            setup.Finished = setupWindow.Close;
            setup.KeysChanged = SetKeys;
            pill.Changed = Follow;
            pill.Landed = marker.Show;
            tray.Menu = () => (MenuState.Of(pill.Snapshot, pill.TypesOnly), store.Done ? store.Brain.ShortModel : "", store.Done ? store.Ears.ShortName : "");
            tray.Picked = Pick;
            tray.ListenKey = ListenKey;
            tray.TypeKey = () => { if (store.Done) Type(); else OpenSetup(); };
            tray.StopKey = () => shell.Stop("shortcut");
            tray.NoKey = pill.Escape;
            tray.ScreenShines = Shines;
            tray.ThemeChanged = () => ui.BeginInvoke(new Action(Follow));
            store.Told = settings => shell.TellSettings(settings.Set("folder", Settings.Folder));
            // The file broke while we were running.
            store.Broke = () => ui.BeginInvoke(new Action(() =>
            {
                shell.Stop("button");
                keeper.Leave(Away.Broken);
                ShowBarred();
                OpenSetup();
            }));
            shell.StateChanged = m => { var s = Snapshot.Of(m); ui.BeginInvoke(new Action(() => Take(s))); };
            // The person's own hand: hints go away then.
            shell.Touched = t => { if (t.Did != "move") ui.BeginInvoke(new Action(marker.Hide)); };
            clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
            clock.Tick += (_, _) => Tick();
            SystemEvents.SessionSwitch += Switched;
            SystemEvents.PowerModeChanged += Slept;
            SystemEvents.DisplaySettingsChanged += ScreensChanged;
            showWait = ThreadPool.RegisterWaitForSingleObject(show, (_, _) => ui.BeginInvoke(new Action(() => OpenSetup())), null, -1, false);
        }

        public void Begin()
        {
            SetKeys();
            SetUp();
            if (barred) ShowBarred();
            Follow();
            clock.Start();
            if (barred || !store.Done) OpenSetup();
            else if (!setup.EarsAreReady) OpenSetup(SetupStep.Ears, "Choose how HandsFlight should hear you, then it is ready again.");
            else if (store.Listening) keeper.Listen();
        }

        void ShowBarred()
        {
            setup.Barred = Barred;
            pill.Apply(new Snapshot { Phase = Phase.Failed, Problem = Barred });
        }

        /// From then on the small pill is always there, so one click starts the listening.
        void SetUp()
        {
            pill.Ready = store.Done;
            pill.TypesOnly = store.Ears.Kind == EarsKind.Off;
        }

        void Take(Snapshot s)
        {
            if (barred) return;
            var old = pill.Snapshot;
            s.Problem = setup.Explained(s.Problem);
            keeper.Follow(s);
            pill.Apply(s);
            setup.Tried(old, s);
            if (setupWindow.IsOpen && setup.Step == SetupStep.TryIt && old.Key != s.Key) setupWindow.Draw();
        }

        void Follow()
        {
            pillWindow.Sync();
            ring.Follow(pill.State);
            tray.Show(pill.State.Mode, MenuState.Of(pill.Snapshot, pill.TypesOnly).Title);
            tray.EscapeMeansNo(pill.Desk.Question != null);
            pillWindow.Announce(pill.Snapshot.Deaf ? store.TypeKey.Shown : null);
        }

        int ticks;

        void Tick()
        {
            if (pill.Waits) pill.Tick();
            if (keeper.Waits) keeper.Tick();
            if (pillWindow.Waits) pillWindow.Tick();
            if (ring.Waits) ring.Tick();
            // Icons move when others come and go.
            if (++ticks % 20 == 0) { tray.Locate(); tray.TryAgain(); Warn(); }
            if (ticks % 100 == 10) setup.GoOnFetching();
        }

        /// The shortcuts are off while one is recorded in Setup.
        void SetKeys()
        {
            if (setup.Recording != null) tray.Keys(null, null, null);
            else tray.Keys(store.Listen, store.TypeKey, store.Stop);
            Warn();
        }

        void Warn()
        {
            if (store.IsUnsaved) store.Save();
            var keys = PillState.Warning(shell.Unwatched, tray.StopTaken == null ? store.Stop : null, tray.StopTaken?.Shown);
            pill.Warning = keys != "" ? keys : store.IsUnsaved ? "Windows does not let HandsFlight save its settings. Look whether the disk is full." : "";
        }

        void OpenSetup(SetupStep? page = null, string why = "")
        {
            setup.Open(page, why);
            setupWindow.Show();
        }

        void SetupClosed()
        {
            setup.Leave();
            SetUp();
            var now = setup.Marked;
            keeper.SettingsChanged(now != made);
            made = now;
        }

        /// The shortcut for listening. It opens the typing field when the person types only, or when a question cannot be said aloud.
        void ListenKey()
        {
            if (barred || !store.Done) { OpenSetup(); return; }
            var s = pill.Snapshot;
            if (pill.Desk.Question != null && s.Deaf && pill.Focused == null) pillWindow.Hits.TakeKeys();
            else if (pill.TypesOnly) Type();
            else if (!s.Opening && (s.Phase is Phase.Off or Phase.Failed || s.Deaf)) keeper.Listen();
            else keeper.Silence();
        }

        public void Type()
        {
            if (barred) { OpenSetup(); return; }
            if (pill.Desk.Question != null && pill.Snapshot.Deaf && pill.Focused == null) { pillWindow.Hits.TakeKeys(); return; }
            if (type.IsOpen) { type.Close(); return; }
            var (x, y, on) = pillWindow.Above();
            type.Open(x, y, on, keeper.Submit);
        }

        void Pick(MenuItem i)
        {
            if (barred && i != MenuItem.Quit) { OpenSetup(); return; }
            switch (i)
            {
                case MenuItem.Listen: keeper.Listen(); break;
                case MenuItem.Silence: keeper.Silence(); break;
                case MenuItem.Pause: keeper.Pause(); break;
                case MenuItem.Resume: keeper.Resume(); break;
                case MenuItem.Stop: shell.Stop("button"); break;
                case MenuItem.Remember: keeper.Remember(); break;
                case MenuItem.Jobs:
                    setup.OpenJobs();
                    setupWindow.Show();
                    break;
                case MenuItem.Type: Type(); break;
                case MenuItem.Ears: OpenSetup(SetupStep.Ears); break;
                case MenuItem.Model: OpenSetup(SetupStep.Model); break;
                case MenuItem.Setup:
                    if (setup.Quick) setup.Leave();
                    OpenSetup();
                    break;
                case MenuItem.Quit: Application.Current.Shutdown(); break;
            }
        }

        // MARK: the pill

        /// Directly: the shell blocks all input before the core has heard of it.
        public void Stop() => shell.Stop("button");
        public void Listen() { if (barred) OpenSetup(); else keeper.Listen(); }
        public void Silence() => keeper.Silence();
        public void Resume() => keeper.Resume();
        public void Remember() => keeper.Remember();
        public void Answer(bool yes, string question) => keeper.Answer(yes, question);
        public void Fix(string problem) => OpenSetup(setup.PageFor(problem));

        // MARK: nobody is there

        void Switched(object sender, SessionSwitchEventArgs e) => ui.BeginInvoke(new Action(() =>
        {
            switch (e.Reason)
            {
                case SessionSwitchReason.SessionLock: keeper.Leave(Away.Locked); break;
                case SessionSwitchReason.SessionUnlock: keeper.ComeBack(Away.Locked); break;
                case SessionSwitchReason.ConsoleDisconnect or SessionSwitchReason.RemoteDisconnect: keeper.Leave(Away.Elsewhere); break;
                case SessionSwitchReason.ConsoleConnect or SessionSwitchReason.RemoteConnect: keeper.ComeBack(Away.Elsewhere); break;
            }
        }));

        void Slept(object sender, PowerModeChangedEventArgs e) => ui.BeginInvoke(new Action(() =>
        {
            if (e.Mode == PowerModes.Suspend) keeper.Leave(Away.Asleep);
            else if (e.Mode == PowerModes.Resume)
            {
                // It wakes up with the locked screen, and the message about that can come later than this one.
                if (WindowNative.IsLocked()) keeper.Leave(Away.Locked);
                keeper.ComeBack(Away.Asleep);
            }
        }));

        /// Nobody sees a screen that is switched off. In a test the screen may be dark all the time.
        void Shines(bool on) { if (Privacy.Only != null) return; if (on) keeper.ComeBack(Away.Dark); else keeper.Leave(Away.Dark); }

        /// Another screen, or another size of it: the pill may lie where there is no screen any more.
        void ScreensChanged(object sender, EventArgs e) => ui.BeginInvoke(new Action(pillWindow.Sync));

        public void Dispose()
        {
            clock.Stop();
            SystemEvents.SessionSwitch -= Switched;
            SystemEvents.PowerModeChanged -= Slept;
            SystemEvents.DisplaySettingsChanged -= ScreensChanged;
            showWait.Unregister(null);
            type.Close();
            ring.Close();
            marker.Close();
            pillWindow.Close();
            setupWindow.Close();
            tray.Dispose();
        }
    }
}
