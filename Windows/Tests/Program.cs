using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace HandsFlight.Tests
{
    /// The tests, without a framework.
    ///   HandsTests plain              what needs no desktop
    ///   HandsTests desk NAME FILE     one test in the signed-in session, the result goes into FILE
    ///   HandsTests real FILE FOLDER   both real programs together, once; pictures of our own windows go into FOLDER
    ///   HandsTests live FILE PIPE     the same with a real model; what it needs for that comes through the pipe, see LiveRun.cs
    /// The same program is also the pretend core (started by the shell) and the window that the tests press in.
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (Environment.GetEnvironmentVariable(PretendCore.PipeName) is { Length: > 0 } pipe && args.Length == 0) return PretendCore.Relay(pipe);
            switch (args.FirstOrDefault())
            {
                case "plain": Plain.Run(); return T.End(null);
                case "window": TestWindow.Run(args[1], args.Length > 2 ? int.Parse(args[2]) : 60); return 0;
                case "desk":
                    DeskTests.Run(args[1]);
                    return T.End(args[2]);
                case "real":
                    RealRun.Run(args[2], args.Length > 3 ? args[3] : null);
                    return T.End(args[1]);
                case "live":
                    RealRun.Run("", null, Live.From(args[2]));
                    return T.End(args[1]);
                default: Console.WriteLine("HandsTests plain | desk NAME FILE | real FILE FOLDER | live FILE PIPE"); return 1;
            }
        }
    }

    static class T
    {
        static readonly List<string> lines = new();
        static int good, bad;

        public static void Note(string s) { lock (lines) { lines.Add(s); Console.WriteLine(s); } }

        public static void Is(bool ok, string what) { if (ok) good++; else { bad++; Note("  FAILED " + what); } }

        public static void Same<V>(V is_, V should, string what) => Is(EqualityComparer<V>.Default.Equals(is_, should), $"{what}: is <{is_}>, should be <{should}>");
        public static void Same<V>(IEnumerable<V> is_, IEnumerable<V> should, string what) => Is(is_.SequenceEqual(should), $"{what}: is <{string.Join("|", is_)}>, should be <{string.Join("|", should)}>");
        public static void Near(double is_, double should, double by, string what) => Is(Math.Abs(is_ - should) <= by, $"{what}: is {is_:0.####}, should be {should:0.####}");

        public static void Case(string name, Action test)
        {
            var (g, b) = (good, bad);
            var start = Clock.Now;
            try { test(); }
            catch (Exception e) { bad++; Note("  FAILED with " + e.GetType().Name + ": " + e.Message + " " + e.StackTrace?.Split('\n').FirstOrDefault(l => l.Contains("Tests"))?.Trim()); }
            Note($"{(bad == b ? "ok    " : "FAILED")} {name} ({good - g} checks, {(Clock.Now - start) * 1000:0} ms)");
        }

        /// Waits until something is so, and says whether it became so.
        public static bool Until(double seconds, Func<bool> so)
        {
            for (var end = Clock.Now + seconds; ; System.Threading.Thread.Sleep(5)) { if (so()) return true; if (Clock.Now > end) return false; }
        }

        public static int End(string? file)
        {
            Note($"{good} checks good, {bad} failed");
            // Written under another name first, so that nobody reads half of it.
            if (file != null) { File.WriteAllLines(file + ".tmp", lines); File.Delete(file); File.Move(file + ".tmp", file); }
            return bad == 0 ? 0 : 1;
        }
    }
}
