using System;

namespace HandsFlight
{
    enum Phase { Off, Idle, Hearing, Thinking, Acting, Confirming, Paused, Failed }

    sealed class Question
    {
        public string Id = "", Text = "", Say = "yes";
        /// The time of the performance counter after which it counts as no.
        public double Expires;
        /// The control that it is about, in physical pixels. The card stays clear of it.
        public Box? Place;
    }

    sealed class Note
    {
        public string Id = "", Text = "", Heard = "";
        public bool Asks;
        public Box? Place;
    }

    /// The `state` of the core: everything that the pill shows.
    sealed class Snapshot
    {
        public Phase Phase;
        /// `Receipt`: what the task that just ended took, in the core's words.
        public string Heard = "", Caption = "", Problem = "", Receipt = "";
        public Question? Question;
        public Note? Note;
        public double Level, Usd;
        public int Steps;
        public double? StartedAt;
        public (double x, double y)? At;
        public bool Unsure, WantsSilence, Deaf, Opening, Silent, CanGoOn;
        /// Pictures of the screen go to a live model right now.
        public bool Watching;
        /// `CanRemember`: the task that ended last can be remembered. `FromMemory`: it is a remembered one, and no model works on it.
        public bool CanRemember, FromMemory;

        public static Snapshot Of(Obj m)
        {
            var s = new Snapshot
            {
                Heard = m.Text("heard"), Caption = m.Text("caption"), Problem = m.Text("problem"), Receipt = m.Text("receipt"), Level = m.Number("level") ?? 0, Usd = m.Number("usd") ?? 0,
                Steps = m.Int("steps"), StartedAt = m.Number("startedAt"), At = m.Point("at") is { } p ? (p.x, p.y) : null,
                Unsure = m.Flag("unsure"), WantsSilence = m.Flag("wantsSilence"), Deaf = m.Flag("deaf"), Opening = m.Flag("opening"),
                Silent = m.Flag("silent"), CanGoOn = m.Flag("canGoOn"), Watching = m.Flag("watching"),
                CanRemember = m.Flag("canRemember"), FromMemory = m.Flag("fromMemory"),
                Phase = Enum.TryParse<Phase>(m.Text("phase"), true, out var phase) ? phase : Phase.Off,
            };
            if (m.TryGetValue("question", out var q) && q is Obj o && o.Text("id") != "")
                s.Question = new Question { Id = o.Text("id"), Text = o.Text("text"), Say = o.Text("say") is { Length: > 0 } say ? say : "yes", Expires = o.Number("expires") ?? 0, Place = Area(o) };
            if (m.TryGetValue("note", out var n) && n is Obj x && x.Text("id") != "")
                s.Note = new Note { Id = x.Text("id"), Text = x.Text("text"), Heard = x.Text("heard"), Asks = x.Text("kind") == "question", Place = Area(x) };
            return s;
        }

        static Box? Area(Obj o)
        {
            var l = o.List("area");
            return l.Count == 4 && l[0] is double x && l[1] is double y && l[2] is double w && l[3] is double h ? new Box(x, y, w, h) : null;
        }

        /// Everything but the voice level, which changes all the time and lays out no words.
        public string Key => string.Join("\u0001", Phase, Heard, Caption, Problem, Question?.Id, Question?.Text, Question?.Expires, Note?.Id, Note?.Text,
            Usd, Steps, StartedAt, At, Unsure, WantsSilence, Deaf, Opening, Silent, CanGoOn, Watching, Receipt, CanRemember, FromMemory);
    }

    /// An area with y going down, as on the screen of Windows.
    readonly struct Box : IEquatable<Box>
    {
        public readonly double X, Y, W, H;
        public Box(double x, double y, double w, double h) { X = x; Y = y; W = w; H = h; }
        public double Right => X + W;
        public double Bottom => Y + H;
        public double MidX => X + W / 2;
        public double MidY => Y + H / 2;
        public bool Has(double x, double y) => x >= X && y >= Y && x < Right && y < Bottom;
        public Box Grown(double by) => new(X - by, Y - by, W + 2 * by, H + 2 * by);
        public double Covered(Box o) => Math.Max(0, Math.Min(Right, o.Right) - Math.Max(X, o.X)) * Math.Max(0, Math.Min(Bottom, o.Bottom) - Math.Max(Y, o.Y));
        public bool Equals(Box o) => X == o.X && Y == o.Y && W == o.W && H == o.H;
        public override bool Equals(object? o) => o is Box b && Equals(b);
        public override int GetHashCode() => (X, Y, W, H).GetHashCode();
        public override string ToString() => $"[{X},{Y},{W},{H}]";
    }
}
