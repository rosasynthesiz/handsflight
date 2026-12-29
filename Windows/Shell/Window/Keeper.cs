using System;

namespace HandsFlight
{
    /// Why nobody can see what happens on the screen. Several can be true at once: a computer that wakes up is often still locked.
    [Flags]
    enum Away { None = 0, Locked = 1, Elsewhere = 2, Asleep = 4, Dark = 8, Broken = 16 }

    /// Starts and ends the sessions of the core: `session` and `do` of the wire. The core does the rest.
    sealed class Keeper
    {
        public const double RestTime = 60, ReadTime = 600;

        readonly Store store;
        readonly Action<string, Obj> tell;
        readonly Func<double> clock;
        /// What the core last said.
        public Snapshot Now = new();
        /// Started by us, also before the core has said so.
        bool on, deaf, listenedBefore;
        Away away;
        /// Ends a session that was started for a typed request, so that the screen is not watched for nothing.
        (bool longer, double due)? rest;

        /// No session at all, whatever is asked for.
        readonly bool barred;

        public Keeper(Store store, Action<string, Obj> tell, Func<double> clock, bool barred = false) { this.store = store; this.tell = tell; this.clock = clock; this.barred = barred; }

        public bool IsListening => on && !deaf;

        public void Listen()
        {
            PersonIsHere();
            if (store.Ears.Kind == EarsKind.Off || away != 0 || barred || !store.Check()) return;
            store.Listening = true;
            store.Save();
            Open(false);
        }

        public void Silence()
        {
            store.Listening = false;
            store.Save();
            Close();
        }

        /// A typed request. When there is no session it is started first, without the microphone.
        /// `byHand`: the person pressed Return. What another program has typed never answers a question.
        public void Submit(string text, bool byHand)
        {
            if (byHand) PersonIsHere();
            if (away != 0 || barred || !store.Check()) return;
            if (!on || Now.Phase == Phase.Failed) Open(true);
            tell("do", new Obj { ["what"] = "submit", ["text"] = text, ["byHand"] = byHand });
        }

        public void Pause() => tell("do", new Obj { ["what"] = "pause" });
        public void Resume() => tell("do", new Obj { ["what"] = "resume" });
        public void Remember() => tell("do", JobWire.Remember());
        public void Answer(bool yes, string question) => tell("do", new Obj { ["what"] = "answer", ["question"] = question, ["yes"] = yes });

        void Open(bool typed)
        {
            if (barred || !store.Check()) return;
            // A session that has failed is never started again: a new one takes its place.
            if (Now.Phase == Phase.Failed) tell("session", new Obj { ["on"] = false });
            on = true;
            deaf = typed;
            rest = null;
            var o = new Obj { ["on"] = true };
            if (typed) o["deaf"] = true;
            tell("session", o);
        }

        void Close()
        {
            on = false;
            rest = null;
            tell("session", new Obj { ["on"] = false });
        }

        /// A changed brain or other ears need a new session, and a start that failed gets another try.
        public void SettingsChanged(bool outdated)
        {
            var wasListening = IsListening;
            var failed = Now.Phase is Phase.Off or Phase.Failed;
            // Going back to a microphone later starts with a click.
            if (store.Ears.Kind == EarsKind.Off) { store.Listening = false; store.Save(); }
            if (outdated && on) Close();
            if ((wasListening && outdated) || (!wasListening && store.Listening && store.Done && failed))
                if (store.Ears.Kind != EarsKind.Off && away == 0) Open(false);
        }

        /// The screen is locked, dark, asleep or used by another person: ends the task and closes the microphone.
        public void Leave(Away why)
        {
            if (away == 0) listenedBefore = IsListening;
            away |= why;
            if (on) Close();
        }

        /// Windows sometimes forgets to tell that they are back. Whoever clicks or types here is.
        void PersonIsHere() => away &= Away.Broken;

        public void ComeBack(Away why)
        {
            if ((away & why) == 0) return;
            away &= ~why;
            if (away != 0) return;
            if (listenedBefore) Open(false);
            listenedBefore = false;
        }

        /// Call with every state of the core.
        public void Follow(Snapshot s)
        {
            Now = s;
            if (s.Phase == Phase.Failed) on = false;
            if (on && s.Phase != Phase.Off) deaf = s.Deaf;
            if (!(s.Deaf && !s.Opening && s.Phase == Phase.Idle && s.StartedAt == null)) { rest = null; return; }
            var longer = s.Note != null;
            if (rest?.longer != longer) rest = (longer, clock() + (longer ? ReadTime : RestTime));
        }

        public bool Waits => rest != null;
        public void Tick() { if (rest is { } r && clock() >= r.due) Close(); }
    }
}
