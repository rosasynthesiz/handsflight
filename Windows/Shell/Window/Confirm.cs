namespace HandsFlight
{
    /// Makes sure one question gets one answer, with the right id, and that silence means no.
    sealed class ConfirmDesk
    {
        public readonly struct Answer
        {
            public readonly bool Yes;
            public readonly string Id;
            public Answer(bool yes, string id) { Yes = yes; Id = id; }
        }

        /// A yes this soon after the card appears was meant for something else.
        public const double Settle = 0.35;

        public Question? Question { get; private set; }
        public string? Closed { get; private set; }
        double shownAt;

        public void Show(Question? q, double now)
        {
            if (q == null || q.Id == Closed) { Question = null; return; }
            if (q.Id != Question?.Id || q.Text != Question?.Text) shownAt = now;
            Question = q;
        }

        /// Null means: send nothing.
        public Answer? Say(bool yes, string id, double now)
        {
            if (Question is not { } q || q.Id != id) return null;
            if (yes && now < q.Expires && now - shownAt < Settle) return null;
            Question = null;
            Closed = id;
            return new Answer(yes && now < q.Expires, id);
        }

        public Answer? Expire(double now) => Question is { } q && now >= q.Expires ? Say(false, q.Id, now) : null;
    }

    /// Which click or key press counts as the person's own. Only that one can say yes.
    static class ClickRule
    {
        /// The values of `INPUT_MESSAGE_ORIGIN_ID`: who sent the message that is being handled.
        public const int FromHardware = 1, FromAProgram = 2;

        /// `origin`: who sent the message. `ours`: it carries the mark of our own events.
        public static bool IsPersons(int origin, bool ours) => origin == FromHardware && !ours;

        /// A click on a button. The button went down and up on the same place, and for Yes and No on the same question.
        /// `down`, `up`: the message was the person's own.
        public static bool Counts(PillControl c, bool down, bool up, bool inside, string? aimedAt, string? asked)
        {
            if (!inside) return false;
            if (c is not (PillControl.Yes or PillControl.No)) return true;
            if (aimedAt == null || aimedAt != asked) return false;
            // No is the safe answer, so any click may say it.
            return c == PillControl.No || (down && up);
        }

        /// What a screen reader or another program may press without a click. Never Yes.
        public static bool MayBeInvoked(PillControl c) => c is not (PillControl.Yes or PillControl.Grip);
    }
}
