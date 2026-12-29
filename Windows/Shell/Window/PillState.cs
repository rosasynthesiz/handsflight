using System;
using System.Collections.Generic;

namespace HandsFlight
{
    /// `Off` is the small pill while nobody listens; `Hidden` is no pill at all.
    enum PillMode { Hidden, Off, Rest, Hearing, Thinking, Acting, Asking, Paused, Problem }

    /// `Remember` is the bookmark: next time without a model. `Fix` is "Open Setup", under a problem that Setup can put right.
    enum PillControl { Grip, Resume, Stop, Start, Type, Yes, No, Close, Fix, Remember }

    /// What the pill shows for one snapshot. The voice level is kept apart.
    sealed class PillState
    {
        /// The core ends its own words with this when a word would not be heard.
        const string Play = "Click play to go on.";

        public PillMode Mode = PillMode.Hidden;
        public string Line = "";
        /// True for our own placeholder words, which are drawn dimmer than live words and captions.
        public bool LineIsQuiet;
        public Question? Question;
        /// Words for the person to read, on a card of their own.
        public Note? Note;
        /// What a screen reader says for the question or the problem.
        public string? Spoken;
        public bool TaskRuns;
        /// A model is shown the screen as it changes. The person must always see that.
        public bool Watched;
        /// What the task took, beside its last words. "" when both do not fit.
        public string Receipt = "";
        /// What the Stop button ends: the task, or else the listening.
        public bool StopEndsTask;
        /// Kept small although there is something to say: talk that may not be meant for us, or a pointer resting on the button.
        bool small;
        bool listens = true, typesOnly, fixable, canGoOn, canRemember;

        public PillState() { }
        public PillState(PillMode mode, string line = "") { Mode = mode; Line = line; }

        /// `closed`: a question already answered here. `read`: the resting words were on screen long enough. `hint`: what the session
        /// says about the open question. `ready`: Setup is done. `held`: the pointer is on the small pill's button.
        public static PillState Of(Snapshot s, string? closed = null, bool read = false, string hint = "", bool ready = false, bool held = false, bool typesOnly = false, string warning = "")
        {
            var p = new PillState { Mode = ready ? PillMode.Off : PillMode.Hidden };
            string caption = s.Caption.Trim(), heard = s.Heard.Trim();
            void Show(PillMode mode, string words, string quiet)
            {
                p.Mode = mode;
                p.Line = words == "" ? quiet : words;
                p.LineIsQuiet = words == "";
            }
            var doubtful = s.Unsure && s.Phase is Phase.Hearing or Phase.Thinking;
            var mute = s.Silent ? "No sound from the microphone. " : "";
            var mayTalk = !s.Deaf && !s.Silent;
            var problem = s.Problem != "";
            void Trouble(string words)
            {
                Show(PillMode.Problem, read ? "" : SetupWords.Here(words), read || words != "" ? "" : "Something went wrong");
                p.Spoken = words;
                p.fixable = SetupWords.Fixing(words) != null;
            }
            // Talk next to a paused task does not hide that it is paused.
            var phase = doubtful && s.StartedAt != null ? Phase.Paused : s.Phase;
            if (s.Opening && (phase == Phase.Off || (phase == Phase.Idle && s.Note == null && !problem)))
                Show(PillMode.Hearing, "", "Speak now. Still getting ready.");
            else switch (phase)
            {
                case Phase.Off: break;
                case Phase.Idle when s.Note?.Asks == true: Show(PillMode.Asking, mute == "" ? "" : mute + "Type your answer.", ""); break;
                case Phase.Idle when s.Deaf && s.Note == null && !problem && (read || caption == ""): break;
                // A task that failed ends here too, with its reason in `problem`.
                case Phase.Idle when problem: Trouble(s.Problem); break;
                case Phase.Idle: Show(PillMode.Rest, read || s.Note != null ? "" : caption, ""); break;
                case Phase.Hearing: Show(PillMode.Hearing, heard, "Listening"); break;
                case Phase.Thinking: Show(PillMode.Thinking, caption == "" ? heard : caption, "Thinking"); break;
                case Phase.Acting: Show(PillMode.Acting, caption, "Working"); break;
                // Some pauses end by themselves. For the others the person must know that a word is not heard.
                case Phase.Paused when s.Silent && (caption == "" || caption.Contains(Play)): Show(PillMode.Paused, mute + Play, ""); break;
                case Phase.Paused: Show(PillMode.Paused, caption, "Paused. " + Play); break;
                case Phase.Failed: Trouble(s.Problem); break;
                case Phase.Confirming:
                    if (s.Question is { } q && q.Id != closed)
                    {
                        // Nobody can say yes to a closed microphone.
                        var how = mute + (mayTalk ? $"Say \u201C{q.Say}\u201D or click Yes" : "Click Yes or No");
                        Show(PillMode.Asking, hint, how);
                        p.Question = q;
                        p.Spoken = $"{q.Text} {how}. No answer means no.";
                    }
                    else Show(PillMode.Thinking, "", "One moment");
                    break;
            }
            var overheard = doubtful && s.StartedAt == null;
            p.TaskRuns = s.Phase != Phase.Off && (s.StartedAt != null || (s.Phase is Phase.Thinking or Phase.Acting or Phase.Confirming && !overheard));
            p.StopEndsTask = p.TaskRuns && p.Mode != PillMode.Hearing;
            p.listens = s.Opening || (s.Phase is not (Phase.Off or Phase.Failed) && (!s.Deaf || p.TaskRuns));
            if (s.Note is { } n && s.Phase is not (Phase.Confirming or Phase.Off))
            {
                p.Note = n;
                if (!s.Silent && (s.Phase == Phase.Idle || overheard)) { p.Line = n.Heard == "" ? "" : "You asked: " + n.Heard; p.LineIsQuiet = true; }
            }
            p.Watched = s.Watching && p.Mode is PillMode.Thinking or PillMode.Acting or PillMode.Hearing;
            p.small = (overheard && !p.Watched) || held;
            p.canGoOn = s.CanGoOn && s.Phase == Phase.Idle;
            var result = p.Mode == PillMode.Rest && p.Note == null && p.Line != "" && !p.LineIsQuiet;
            p.canRemember = s.CanRemember && result && !p.canGoOn && !p.small;
            if (result) p.Receipt = s.Receipt;
            // The words come first. Where both do not fit, the receipt is left out.
            if (p.Receipt != "" && PillLayout.AllLines(p) > PillLayout.Most(p)) p.Receipt = "";
            p.typesOnly = typesOnly;
            // While nothing else wants to be read. It stays whole until it is put right.
            if (warning != "" && !problem && !s.Opening && !p.TaskRuns && p.Note == null && s.Phase is Phase.Off or Phase.Idle && (ready || s.Phase != Phase.Off))
            {
                Show(PillMode.Problem, warning, "");
                p.Spoken = warning;
                p.small = false;
                p.canRemember = false;
            }
            return p;
        }

        /// What the pill says when one of the ways to stop does not work. "" when both do. `taken`: the stop shortcut that
        /// another program has.
        public static string Warning(bool unwatched, HotKey? stop, string? taken) =>
            unwatched && taken != null ? "Esc twice and the stop shortcut do not work now. Stop with the Stop button."
            : unwatched ? $"Esc twice does not work now. Stop with {(stop == null ? "" : stop.Shown + " or ")}the Stop button."
            : taken != null ? $"Another program uses {taken}. Stop with Esc twice or the Stop button."
            : "";

        /// The open card, and the place on the screen that it is about.
        public string? Card => Question?.Id ?? Note?.Id;
        public Box? Place => Question == null ? Note?.Place : Question.Place;

        /// Only the marks and the button are on screen.
        public bool IsCompact => Question == null && Note == null && (Mode == PillMode.Off || small || (Mode is PillMode.Rest or PillMode.Problem && Line == "" && !TaskRuns));

        /// Only the "!" of a problem is left, and its words can come back.
        public bool HasMore => IsCompact && Mode == PillMode.Problem;

        public List<PillControl> Controls
        {
            get
            {
                var c = new List<PillControl>();
                if (Mode == PillMode.Hidden) return c;
                c.Add(PillControl.Grip);
                c.Add(Mode == PillMode.Off || !listens ? typesOnly ? PillControl.Type : PillControl.Start : PillControl.Stop);
                if (Mode == PillMode.Paused || (canGoOn && Note == null && !fixable && !IsCompact)) c.Add(PillControl.Resume);
                if (canRemember) c.Add(PillControl.Remember);
                if (Question != null) { c.Add(PillControl.Yes); c.Add(PillControl.No); }
                if (Note != null) c.Add(PillControl.Close);
                if (fixable && Note == null && !IsCompact) c.Add(PillControl.Fix);
                return c;
            }
        }

        /// The same on the screen.
        public bool Looks(PillState o) => Mode == o.Mode && Line == o.Line && LineIsQuiet == o.LineIsQuiet && Question?.Id == o.Question?.Id && Question?.Text == o.Question?.Text
            && Note?.Id == o.Note?.Id && Note?.Text == o.Note?.Text && TaskRuns == o.TaskRuns && StopEndsTask == o.StopEndsTask && Watched == o.Watched && Receipt == o.Receipt && IsCompact == o.IsCompact
            && string.Join(",", Controls) == string.Join(",", o.Controls) && Equals(Place, o.Place);
    }

    /// The three type sizes of the app, with fixed line heights so that all scripts are equally tall.
    readonly struct TextSize
    {
        public readonly double Size, Line;
        TextSize(double size, double line) { Size = size; Line = line; }
        public static readonly TextSize Large = new(24, 34), Body = new(15, 23), Small = new(12, 18);
    }

    /// Fixed places inside the pill's window, from its top left. The drawing and the click areas both use them.
    /// Everything is anchored to the bottom row and the card grows upward, so Stop never moves under the pointer.
    static class PillLayout
    {
        public const double Margin = 48, Wide = 408, CompactW = 88, CompactH = 40, Row = 52, Radius = 26, Inset = 10, Button = 44, Round = 32;
        /// The button in the small pill, and the X of a card.
        public const double Small = 28;
        public const double QuestionTop = 22, QuestionBottom = 18, QuestionWidth = Wide - 44, NoteWidth = Wide - 22 - 52, NoteTop = 18, NoteBottom = 6;
        public const double TimeLeftWidth = 72, LiveWidth = 48;
        /// Room for four large lines, or eight at reading size.
        public static readonly double QuestionMost = TextSize.Body.Line * 8;
        /// Tallest the card can get.
        public static readonly double Tallest = QuestionTop + QuestionMost + QuestionBottom + Button + Row + TextSize.Body.Line;
        public static readonly double PanelW = Wide + Margin * 2, PanelH = Tallest + Margin * 2;

        /// How many lines a text needs: text, size, width, and whether it is drawn bold. The window puts in the real measure of its font.
        public static Func<string, TextSize, double, bool, int> Measure = (text, size, width, bold) =>
            text == "" ? 1 : (int)Math.Ceiling(text.Length * size.Size * 0.5 / width);

        /// How long a small text is in one line. The window puts in the real measure here too.
        public static Func<string, double> Width = text => Math.Ceiling(text.Length * TextSize.Small.Size * 0.5);
        /// What the receipt takes, with the room before it.
        public static double ReceiptWidth(string words) => Width(words) + 16;

        static double Bottom => PanelH - Margin;
        public static double RowCentre => Bottom - Row / 2;

        /// A button under the words lifts them above the round buttons, and they get the whole width.
        public static double Lift(PillState s) => s.Controls.Contains(PillControl.Fix) ? Round + 8 : 0;
        /// Room right of the words, for the round buttons.
        public static double Trailing(PillState s) => Lift(s) > 0 ? 22 : s.Controls.Contains(PillControl.Resume) || s.Controls.Contains(PillControl.Remember) ? 10 + 2 * (Round + 8) : 18 + Round + 8;
        /// Lines of words in the bottom row. A problem is shown whole, because it says what to do.
        public static int Most(PillState s) => s.Mode == PillMode.Problem ? 6 : 2;
        public static double LineWidth(PillState s) => Wide - Row - Trailing(s) - (s.Question != null ? TimeLeftWidth : s.Watched ? LiveWidth : s.Receipt != "" ? ReceiptWidth(s.Receipt) : 0);
        public static int AllLines(PillState s) => Math.Max(Measure(s.Line, TextSize.Body, LineWidth(s), false), 1);
        public static int Lines(PillState s) => Math.Min(AllLines(s), Most(s));
        public static double RowHeight(PillState s) => Row + Lift(s) + (Lines(s) - 1) * TextSize.Body.Line;

        /// The mark that a model watches: right of the words, beside their last line.
        public static Box LiveMark(PillState s) => new(Margin + Row + LineWidth(s), Bottom - Lift(s) - (Row - TextSize.Body.Line) / 2 - TextSize.Body.Line, LiveWidth, TextSize.Body.Line);

        /// Large type for up to four lines, reading size for more. An approval must not hide its own words.
        public static (TextSize size, int lines) QuestionFit(string text)
        {
            var large = Measure(text, TextSize.Large, QuestionWidth, true);
            return large <= 4 ? (TextSize.Large, Math.Max(large, 1)) : (TextSize.Body, Math.Min(Measure(text, TextSize.Body, QuestionWidth, true), (int)(QuestionMost / TextSize.Body.Line)));
        }
        public static double QuestionHeight(string text) { var f = QuestionFit(text); return QuestionTop + f.lines * f.size.Line + QuestionBottom; }

        public static (TextSize size, int lines) NoteFit(string text)
        {
            var large = Measure(text, TextSize.Large, NoteWidth, true);
            var most = (int)((Tallest - Row - NoteTop - NoteBottom) / TextSize.Body.Line) - 1;
            return large <= 2 ? (TextSize.Large, Math.Max(large, 1)) : (TextSize.Body, Math.Min(Measure(text, TextSize.Body, NoteWidth, true), most));
        }
        public static double NoteHeight(string text) { var f = NoteFit(text); return NoteTop + f.lines * f.size.Line + NoteBottom; }

        /// The dark slab as it is drawn now.
        public static Box Slab(PillState s)
        {
            if (s.IsCompact) return new Box(PanelW / 2 - CompactW / 2, RowCentre - CompactH / 2, CompactW, CompactH);
            var height = RowHeight(s) + (s.Question is { } q ? QuestionHeight(q.Text) + Button : 0) + (s.Note is { } n ? NoteHeight(n.Text) : 0);
            return new Box(Margin, Bottom - height, Wide, height);
        }

        public static Box Rect(PillControl c, PillState s)
        {
            Box Disc(double x, double y, double side) => new(x - side / 2, y - side / 2, side, side);
            double half = (Wide - Inset * 2 - 8) / 2, corner = (CompactH - Small) / 2 + Small / 2;
            var tiny = new Box(PanelW / 2 - CompactW / 2, RowCentre - CompactH / 2, CompactW, CompactH);
            double left = Margin, right = Margin + Wide;
            switch (c)
            {
                case PillControl.Grip:
                    return s.IsCompact ? new Box(tiny.X, tiny.Y, CompactW - corner * 2, CompactH) : new Box(left, Bottom - Row, Row, Row);
                case PillControl.Stop:
                case PillControl.Start:
                case PillControl.Type:
                    return s.IsCompact ? Disc(tiny.Right - corner, RowCentre, Small) : Disc(right - Row / 2, RowCentre, Round);
                case PillControl.Resume:
                case PillControl.Remember: return Disc(right - Row / 2 - Round - 8, RowCentre, Round);
                case PillControl.Fix: return new Box(left + Row, RowCentre - Round / 2, 118, Round);
                case PillControl.Close: return Disc(right - 12 - Small / 2, Bottom - Top(s) + 12 + Small / 2, Small);
                // No sits above Stop, so a missed Stop can never land on Yes.
                case PillControl.Yes: return new Box(left + Inset, Bottom - RowHeight(s) - Button, half, Button);
                default: return new Box(right - Inset - half, Bottom - RowHeight(s) - Button, half, Button);
            }
        }

        /// Height of a card with a note.
        static double Top(PillState s) => RowHeight(s) + (s.Note is { } n ? NoteHeight(n.Text) : 0);

        /// Height the pill can reach in this state, with a second line in the row. It keeps the pill on the screen.
        public static double Height(PillState s) => s.Question is { } q
            ? Row + TextSize.Body.Line + Button + QuestionHeight(q.Text)
            : Math.Max(Row + (s.Note is { } n ? NoteHeight(n.Text) : 0) + TextSize.Body.Line, Top(s));
    }

    /// What a screen reader says when the pill changes: only what needs the person, and each thing once.
    sealed class Announcer
    {
        string? card;
        string line = "";

        /// `keys`: the shortcut that gives an open question the keyboard, when nobody can answer it aloud.
        public string? Next(PillState s, string? keys = null)
        {
            var waits = s.Mode is PillMode.Paused or PillMode.Problem;
            string? said = null;
            if (s.Card != card) said = s.Spoken != null ? s.Spoken + (keys == null ? "" : $" {keys} gives you the keyboard for it.") : s.Note?.Text;
            if (said == null && waits && s.Line != "" && s.Line != line) said = s.Spoken ?? s.Line;
            card = s.Card;
            // Words that come back under the pointer are not new.
            if (!waits || s.Line != "") line = waits ? s.Line : "";
            return said;
        }
    }
}
