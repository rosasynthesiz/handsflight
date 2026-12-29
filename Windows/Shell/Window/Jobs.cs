using System;
using System.Collections.Generic;
using System.Linq;

namespace HandsFlight
{
    /// A task that runs again without a model.
    sealed class Job
    {
        public string Id = "", Words = "", App = "";
        public int Runs;
        /// The app looks different now, so the model does it again.
        public bool Off;

        /// Where it works and how often it did.
        public string About => Off ? $"{App} looks different now. Do it once more, then remember it again."
            : $"{App} \u00B7 " + (Runs == 0 ? "not used yet" : Runs == 1 ? "used once" : $"used {Runs} times");
    }

    /// Everything that is sent and read about remembered tasks: `do`, `jobs`, `removeJob` and `removeJobs` of the wire.
    static class JobWire
    {
        public static Obj Remember() => new() { ["what"] = "remember" };

        public static void List(Action<string, Obj, Action<Obj?>> ask, Action<List<Job>?, string?> answer) => ask("jobs", new Obj(), a =>
        {
            if (a == null || a.ContainsKey("error")) answer(null, a?.Text("error") is { Length: > 0 } why ? why : "The list could not be read right now.");
            else answer(a.List("jobs").OfType<Obj>().Select(o => new Job { Id = o.Text("id"), Words = o.Text("words"), App = o.Text("app"), Runs = o.Int("runs"), Off = o.Flag("off") })
                .Where(j => j.Id != "").ToList(), null);
        });

        public static void Remove(Action<string, Obj, Action<Obj?>> ask, string id, Action<string?> answer) => ask("removeJob", new Obj { ["job"] = id }, a => answer(Failed(a)));
        public static void RemoveAll(Action<string, Obj, Action<Obj?>> ask, Action<string?> answer) => ask("removeJobs", new Obj(), a => answer(Failed(a)));

        static string? Failed(Obj? a) => a != null && !a.ContainsKey("error") ? null : a?.Text("error") is { Length: > 0 } why ? why : "It could not be removed.";
    }
}
