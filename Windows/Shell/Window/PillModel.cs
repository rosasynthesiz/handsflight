using System;

namespace HandsFlight
{
    /// What the pill asks of the rest of the app.
    interface IPillActions
    {
        /// Ends the task, at once.
        void Stop();
        /// Turns the listening on and off.
        void Listen();
        void Silence();
        void Resume();
        /// Has the task that ended last remembered.
        void Remember();
        void Answer(bool yes, string question);
        /// Opens the typing field.
        void Type();
        /// Opens the page of Setup for this problem.
        void Fix(string problem);
    }

    /// The pill's state. It turns snapshots into drawing state and clicks into actions. It has no clock of its own:
    /// `Tick` is called while `Waits` says that something is due.
    sealed class PillModel
    {
        /// Shorter than this, a second press belongs to the first one.
        const double Twice = 0.7, ProblemStays = 2.5;
        /// How long a result stays, how long a pointer rests on the "!" before its words come back, and how long a pointer on the
        /// small pill's button keeps it small.
        public const double ReadTime = 8, PointTime = 0.3, HoldTime = 1;

        public PillState State { get; private set; } = new();
        public readonly MarkMotion Motion = new();
        public readonly LevelMeter Meter = new();
        public readonly ConfirmDesk Desk = new();
        public Snapshot Snapshot { get; private set; } = new();
        public PillControl? Hovered { get; private set; }
        public PillControl? Pressed;
        /// Yes or No, while the pill has the keyboard.
        public PillControl? Focused { get; private set; }

        /// Called after the state or the phase changed.
        public Action Changed = delegate { };
        /// Called when a pointer action landed.
        public Action<double, double> Landed = delegate { };

        readonly IPillActions actions;
        readonly Func<double> clock;
        bool ready, typesOnly, clicked;
        string warning = "";
        (double, double)? leftAt;
        double buttonAt = -1, taskEndedAt = -1;
        Phase toldPhase;
        (string line, double due)? reading;
        string? readLine;
        /// The caption when the question opened. Only a later one is about the question.
        string captionBefore = "";
        double? pointing, holding;
        bool holdingIsOver;

        public PillModel(IPillActions actions, Func<double> clock) { this.actions = actions; this.clock = clock; }

        /// Setup is done: the small pill stays on screen while nobody listens.
        public bool Ready { get => ready; set { if (ready == value) return; ready = value; Refresh(clock()); } }
        /// The person chose to type only.
        public bool TypesOnly { get => typesOnly; set { if (typesOnly == value) return; typesOnly = value; Refresh(clock()); } }

        /// Something about stopping that the person has to know, or "".
        public string Warning { get => warning; set { if (warning == value) return; warning = value; Refresh(clock()); } }

        public void Apply(Snapshot s)
        {
            var now = clock();
            // Said out loud: "stop listening".
            if (s.WantsSilence && !Snapshot.WantsSilence) { Snapshot.WantsSilence = true; actions.Silence(); return; }
            Meter.Push(s.Level, now);
            var old = Snapshot;
            // Started by a shortcut or the menu while the pointer rests on the button: nobody is about to press it.
            if ((!IsOn(old) && IsOn(s)) || (old.Deaf && !s.Deaf)) clicked = true;
            if (s.Question?.Id != old.Question?.Id) captionBefore = s.Caption;
            Desk.Show(s.Phase == Phase.Confirming ? s.Question : null, now);
            var late = Desk.Expire(now);
            Settle(late);
            if (s.Steps != old.Steps) Motion.Beat = now;
            if (s.At is { } p && (!p.Equals(old.At) || s.Steps != old.Steps)) Landed(p.x, p.y);
            if (s.Key != old.Key || late != null) { Snapshot = s; Refresh(now); }
        }

        static bool IsOn(Snapshot s) => s.Opening || s.Phase is not (Phase.Off or Phase.Failed);

        // MARK: what the person does

        /// The Stop button: ends the task, or the listening when there is no task. A press meant for a task that has just ended,
        /// or the second half of a double click, does not turn the listening off.
        public void StopButton()
        {
            var now = clock();
            var listeningOnly = !State.StopEndsTask && now - taskEndedAt > Twice && now - buttonAt > Twice;
            buttonAt = now;
            clicked = true;
            actions.Stop();
            if (listeningOnly) actions.Silence();
            Refresh(now);
        }

        public void StartButton()
        {
            var now = clock();
            if (now - buttonAt <= Twice) return;
            buttonAt = now;
            clicked = true;
            actions.Listen();
            Refresh(now);
        }

        /// A press on one of the buttons, from the pointer or a screen reader. Yes and No go through `Answer`.
        public void Press(PillControl c)
        {
            switch (c)
            {
                case PillControl.Stop: StopButton(); break;
                case PillControl.Start: StartButton(); break;
                case PillControl.Type: actions.Type(); break;
                case PillControl.Fix: actions.Fix(Snapshot.Problem); break;
                case PillControl.Close: actions.Stop(); break;
                case PillControl.Resume: actions.Resume(); break;
                case PillControl.Remember: actions.Remember(); break;
                case PillControl.No: if (Desk.Question is { } q) Answer(false, q.Id); break;
                case PillControl.Grip when State.HasMore: ReadAgain(); break;
            }
        }

        /// `place`: where the pointer is. A pill that moved away from a resting pointer and comes back is no new visit.
        public void Hover(PillControl? c, (double, double)? place = null)
        {
            if (c == null) leftAt = place;
            else if (Hovered == null && (place == null || !place.Equals(leftAt))) clicked = false;
            Hovered = c;
            pointing = c == PillControl.Grip && State.HasMore && (place == null || !place.Equals(leftAt)) ? clock() + PointTime : null;
            Refresh(clock());
        }

        /// The words of a problem come back when somebody points at its "!" or clicks it.
        public void ReadAgain()
        {
            if (!State.HasMore) return;
            reading = null;
            readLine = null;
            Refresh(clock());
        }

        public void Answer(bool yes, string id)
        {
            var now = clock();
            Settle(Desk.Say(yes, id, now));
            Refresh(now);
        }

        // MARK: the keyboard, only while the pill has it

        /// Starts on No, so that Return alone never agrees.
        public void FocusQuestion() => Focused = Desk.Question == null ? null : PillControl.No;
        public void DropFocus() => Focused = null;

        /// Tab and the arrows move, Return and Space press, Esc says no. A yes counts only when a real key was pressed.
        public bool Key(int vk, bool isReal)
        {
            if (Desk.Question is not { } q || Focused is not { } at) return false;
            switch (vk)
            {
                case 0x09 or 0x25 or 0x27: Focused = at == PillControl.No ? PillControl.Yes : PillControl.No; break;
                case 0x0D or 0x20:
                    if (at == PillControl.Yes && !isReal) return false;
                    Answer(at == PillControl.Yes, q.Id);
                    break;
                case 0x1B: Answer(false, q.Id); break;
                default: return false;
            }
            return true;
        }

        /// The shortcut Esc, while a question is open.
        public void Escape() { if (Desk.Question is { } q) Answer(false, q.Id); }

        void Settle(ConfirmDesk.Answer? a) { if (a is { } x) actions.Answer(x.Yes, x.Id); }

        /// Whether `Tick` still has something to do.
        public bool Waits => Desk.Question != null || reading != null || pointing != null || (holding != null && !holdingIsOver);

        public void Tick()
        {
            var now = clock();
            var again = false;
            if (Desk.Expire(now) is { } late) { Settle(late); again = true; }
            if (pointing is { } at && now >= at) { pointing = null; ReadAgain(); }
            if (holding is { } h && !holdingIsOver && now >= h) { holdingIsOver = true; again = true; }
            // Its button does not vanish under the pointer.
            if (reading is { } r && now >= r.due && Hovered is not (PillControl.Fix or PillControl.Resume or PillControl.Remember)) { readLine = r.line; reading = null; again = true; }
            if (again) Refresh(now);
        }

        /// The small pill's button stays under a resting pointer. What the person must read comes first.
        bool Holds => State.IsCompact && !clicked && Hovered is PillControl.Stop or PillControl.Start or PillControl.Type
            && !Snapshot.Opening && Snapshot.Problem == "" && Snapshot.Phase != Phase.Failed;

        /// True while the pill still waits with its words.
        bool Hold(bool wanted, double now)
        {
            if (!wanted) { holding = null; holdingIsOver = false; return false; }
            holding ??= now + HoldTime;
            return !holdingIsOver;
        }

        void Refresh(double now)
        {
            if (Desk.Question == null) DropFocus();
            if (Snapshot.Opening || (Snapshot.Phase != Phase.Idle && Snapshot.StartedAt != null)) readLine = null;
            var words = Snapshot.Problem != "" ? Snapshot.Problem : Snapshot.Caption;
            PillState Make(bool held) => PillState.Of(Snapshot, Desk.Closed, readLine == words,
                Snapshot.Caption == captionBefore ? "" : Snapshot.Caption, ready, held, typesOnly, warning);
            var next = Make(false);
            if (Hold(!next.IsCompact && Holds, now)) next = Make(true);
            WaitForReading(Snapshot.Phase is Phase.Idle or Phase.Failed && next.Note == null && next.Line != "" && !Snapshot.Silent ? words : null, now);
            if (State.StopEndsTask && !next.StopEndsTask) taskEndedAt = now;
            if (next.Looks(State) && Snapshot.Phase == toldPhase) return;
            toldPhase = Snapshot.Phase;
            if (!next.Looks(State)) { Motion.Go(next.Mode, now); State = next; }
            Changed();
        }

        /// The session never clears its last caption, so the pill puts it away.
        void WaitForReading(string? line, double now)
        {
            // Words that were already put away are not read again.
            if (line != null && line == readLine) line = null;
            if (line == reading?.line) return;
            reading = line == null ? null : (line, now + ReadTime * (Snapshot.Problem == "" ? 1 : ProblemStays));
        }
    }
}
