using System.Collections.Generic;
using System.Globalization;

namespace HandsFlight
{
    enum MenuItem { Listen, Silence, Pause, Resume, Remember, Stop, Type, Jobs, Ears, Model, Setup, Quit }

    /// The menu for one snapshot: which lines it has.
    sealed class MenuState
    {
        public string Title = "";
        public List<MenuItem> Items = new();

        public static MenuState Of(Snapshot s, bool typesOnly = false)
        {
            var running = PillState.Of(s).TaskRuns;
            var problem = s.Problem != "";
            var title = s.Phase switch
            {
                Phase.Off when s.Opening => "Getting ready",
                Phase.Idle when s.Opening && s.Note == null && !problem => "Getting ready",
                Phase.Off => typesOnly ? "Ready for typing" : "Not listening",
                Phase.Idle when s.Note?.Asks == true => "Waiting for your answer",
                Phase.Idle when s.Deaf && !problem => typesOnly ? "Ready for typing" : "Not listening",
                Phase.Idle => problem ? "Needs attention" : "Ready",
                Phase.Hearing or Phase.Thinking when s.Unsure => "Listening",
                Phase.Hearing => "Hearing you",
                Phase.Thinking => "Thinking",
                Phase.Acting => "Working",
                Phase.Confirming => "Waiting for your answer",
                Phase.Paused => "Paused",
                _ => "Needs attention",
            };
            // Numbers only. What was said stays in the pill.
            if (running && s.Steps > 0) title += $", {s.Steps} step{(s.Steps == 1 ? "" : "s")}";
            if (running && s.Usd >= 0.001) title += ", $" + s.Usd.ToString("0.000", CultureInfo.InvariantCulture);
            var items = new List<MenuItem>();
            if (s.Opening && !running) items.Add(MenuItem.Silence);
            else if (s.Phase is Phase.Off or Phase.Failed || (s.Deaf && !running)) items.Add(MenuItem.Listen);
            else { items.Add(s.Phase == Phase.Paused ? MenuItem.Resume : MenuItem.Pause); items.Add(s.Deaf ? MenuItem.Listen : MenuItem.Silence); }
            if (s.CanGoOn && s.Phase == Phase.Idle) { items.Remove(MenuItem.Pause); items.Insert(0, MenuItem.Resume); }
            if (s.CanRemember && s.Phase == Phase.Idle) items.Insert(0, MenuItem.Remember);
            if (running) items.Insert(0, MenuItem.Stop);
            if (typesOnly) items.RemoveAll(i => i is MenuItem.Listen or MenuItem.Silence);
            items.AddRange(new[] { MenuItem.Type, MenuItem.Jobs, MenuItem.Ears, MenuItem.Model, MenuItem.Setup, MenuItem.Quit });
            return new MenuState { Title = title, Items = items };
        }

        public static string Words(MenuItem i) => i switch
        {
            MenuItem.Listen => "Start listening",
            MenuItem.Silence => "Stop listening",
            MenuItem.Pause => "Pause",
            MenuItem.Resume => "Resume",
            MenuItem.Remember => "Remember the last task",
            MenuItem.Stop => "Stop this task",
            MenuItem.Type => "Type a request\u2026",
            MenuItem.Jobs => "Remembered tasks\u2026",
            MenuItem.Ears => "Ears\u2026",
            MenuItem.Model => "Model\u2026",
            MenuItem.Setup => "Setup\u2026",
            _ => "Quit HandsFlight",
        };
    }
}
