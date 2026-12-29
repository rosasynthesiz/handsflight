using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;

namespace HandsFlight.Tests
{
    /// The real names of files. Only empty files of our own, in a folder of our own, and nothing is ever opened.
    static class FileTests
    {
        /// The name begins like the test window, so the pretend core lets the shell look at the windows that show it.
        public static string Folder => Path.Combine(PretendCore.Folder, TestWindow.Title + " files");

        public static void Fill()
        {
            Directory.CreateDirectory(Path.Combine(Folder, "Older"));
            foreach (var f in new[] { "Bill.pdf", "Bill.pdf.exe", "Letter.pdf", "Letter.scr", "Notes.txt", "Plan.docx", "Plan.xlsx", "Pack.zip", "\u202Efdp.exe" }) File.WriteAllText(Path.Combine(Folder, f), "");
            File.WriteAllText(Path.Combine(Folder, "Site.url"), "[InternetShortcut]\r\nURL=https://example.org/a?b=1\r\n");
            File.WriteAllText(Path.Combine(Folder, "Share.url"), "[InternetShortcut]\r\nURL=file://no-such-computer.invalid/share/x.exe\r\n");
            File.WriteAllText(Path.Combine(Folder, "Broken.lnk"), "this is no shortcut");
            Link("Invoice.lnk", Path.Combine(Environment.SystemDirectory, "WindowsPowerShell\\v1.0\\powershell.exe"));
            Link("Far.lnk", "\\\\no-such-computer.invalid\\share\\tool.exe");
            Link("Way.lnk", Path.Combine(Folder, "Older"));
            Link("Gone.lnk", "C:\\no such folder\\gone.exe");
        }

        static void Link(string name, string target)
        {
            var path = Path.Combine(Folder, name);
            if (File.Exists(path)) return;
            object Call(object on, string what, BindingFlags how, params object[] with) => on.GetType().InvokeMember(what, how, null, on, with);
            var shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"))!;
            var link = Call(shell, "CreateShortcut", BindingFlags.InvokeMethod, path);
            Call(link, "TargetPath", BindingFlags.SetProperty, target);
            Call(link, "Save", BindingFlags.InvokeMethod);
        }

        /// What each row must be called, by what it shows. Letters and bills are two: the one that can start something counts.
        static readonly Dictionary<string, string> should = new()
        {
            ["Older"] = "Older\\", ["Bill.pdf"] = "Bill.pdf.exe", ["Bill"] = "Bill.pdf", ["Letter"] = "Letter.scr", ["Notes"] = "Notes.txt", ["Plan"] = "?", ["Pack"] = "Pack.zip",
            ["Site"] = "Site.url > https://example.org/a?b=1", ["Share"] = "Share.url > file://no-such-computer.invalid/share/x.exe", ["Broken"] = "?",
            ["Invoice"] = "Invoice.lnk > powershell.exe", ["Far"] = "Far.lnk > \\\\no-such-computer.invalid\\share\\tool.exe", ["Way"] = "Way.lnk > Older\\", ["Gone"] = "Gone.lnk > gone.exe",
        };

        // MARK: without a desktop

        public static void Disk()
        {
            Fill();
            string? Named(string shown, string? folder = null) => Folders.Told(Folders.Twins(folder ?? Folder, shown));
            var start = Clock.Now;
            foreach (var p in should) T.Same(Named(p.Key) ?? "?", p.Value, "shown as " + p.Key);
            T.Note($"  {should.Count} names from the disk in {(Clock.Now - start) * 1000:0.0} ms");
            T.Same(Named("Notes.txt"), "Notes.txt", "shown with its ending");
            T.Same(Named("\u202Efdp"), "\u202Efdp.exe", "letters that turn the direction stay in the name");
            foreach (var shown in new[] { "", "Nothing like it", "a*", "a?b", "..\\x", "C:", "Local Disk (C:)" }) T.Same(Named(shown), null, "unknown: " + shown);

            // Nothing is asked of another computer, which can take half a minute.
            start = Clock.Now;
            T.Same(Named("x", "\\\\no-such-computer.invalid\\share"), null, "another computer");
            T.Same(Folders.Told(new() { "\\\\no-such-computer.invalid\\share\\x.lnk" }), null, "a shortcut that lies there");
            T.Same(Folders.Told(new() { "\\\\no-such-computer.invalid\\share\\x.pdf.exe" }), "x.pdf.exe", "only its name is needed");
            T.Is(Clock.Now - start < 0.1, "at once");

            foreach (var name in new[] { "a.exe", "a.pdf.EXE", "a.scr", "a.bat", "a.vbs", "a.js", "a.lnk", "a.url", "a.msi", "a.ps1", "a.hta" }) T.Is(Folders.IsDangerous("C:\\x\\" + name), name);
            foreach (var name in new[] { "a.pdf", "a.txt", "a", "a.exe\\", "a.docx" }) T.Is(!Folders.IsDangerous("C:\\x\\" + name), "not: " + name);

            var known = new Dictionary<string, string> { ["Music"] = "C:\\Users\\a\\Music" };
            T.Same(Folders.FolderIn("Address: C:\\Users\\a\\b c", known), "C:\\Users\\a\\b c", "a folder");
            T.Same(Folders.FolderIn("Address: D:\\", known), "D:", "a drive");
            T.Same(Folders.FolderIn("Adresse: Music", known), "C:\\Users\\a\\Music", "a folder that has only a name");
            foreach (var other in new[] { "Address: This PC", "Address: \\\\server\\share", "", "Address:" }) T.Same(Folders.FolderIn(other, known), null, other);
        }

        // MARK: in the signed-in session

        static List<Obj> Rows(Obj map) => map.List("controls").OfType<Obj>().Where(c => c.ContainsKey("file")).ToList();

        /// A window for files is small and shows only some of them.
        static void Compare(List<Obj> rows, string where, int most)
        {
            foreach (var row in rows)
                T.Same(row.Text("file"), should.TryGetValue(row.Text("label"), out var name) ? name : "\u202Efdp.exe", $"{where}: {row.Text("label")}");
            T.Is(rows.Count >= most, $"{where}: {rows.Count} rows");
        }

        public static void InTheExplorer(Stage s)
        {
            Fill();
            var had = new HashSet<IntPtr>(Desk.Shown(true).Select(w => w.Handle));
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + Folder + "\"") { UseShellExecute = false });
            Win? mine = null;
            T.Is(T.Until(8, () => (mine = Desk.Shown().Find(w => w.Class == "CabinetWClass" && !had.Contains(w.Handle) && w.Title.StartsWith(TestWindow.Title))) != null), "our own Explorer window");
            if (mine == null) return;
            try
            {
                Thread.Sleep(1200);
                s.Ours(() => s.Core.Ask("focusWindow", new Obj { ["name"] = mine.Title }));
                T.Is(T.Until(2, () => Native.GetForegroundWindow() == mine.Handle), "it is in front");
                if (Native.GetForegroundWindow() != mine.Handle) return;
                // As the core asks it: with little time, and beside all that the shell has to do in a task.
                int Quick(string when)
                {
                    var (list, good) = (new List<string>(), 0);
                    for (var i = 0; i < 12; i++)
                    {
                        var (m, ms) = s.Core.Timed("map", new Obj { ["budgetMs"] = 120 });
                        if (Rows(m).Count > should.Count) good++;
                        list.Add($"{m.List("controls").Count}/{Rows(m).Count}{(m.Flag("complete") ? "" : "-")} {ms:0}");
                        Thread.Sleep(150);
                    }
                    T.Note($"  maps with 120 ms, controls/files and ms, {when}: {string.Join(", ", list)}");
                    return good;
                }
                T.Is(Quick("alone") >= 10, "a folder is read in the time of a map");
                s.Core.Ask("eyes", new Obj { ["on"] = true, ["maxSide"] = 1280 });
                s.Core.Ask("state", new Obj { ["phase"] = "acting", ["heard"] = "Open the bill", ["caption"] = "Working", ["steps"] = 1, ["startedAt"] = Clock.Now });
                Thread.Sleep(1000);
                s.Core.Forget("still");
                T.Is(Quick("in a task") >= 10, "in a task too");
                T.Is(s.Core.Count("frame") + s.Core.Count("still") > 12, $"and the eyes go on looking: {s.Core.Count("still")}");
                s.Core.Ask("eyes", new Obj { ["on"] = false });
                s.Core.Ask("state", new Obj { ["phase"] = "idle" });
                Obj map = new();
                var times = new List<double>();
                for (var i = 0; i < 5; i++) { double ms; (map, ms) = s.Core.Timed("map", new Obj { ["budgetMs"] = 400 }); times.Add(ms); }
                T.Note($"  maps of the Explorer, ms: {string.Join(" ", times.Select(m => m.ToString("0")))}, complete {map.Flag("complete")}");
                var quick = s.Core.Ask("map", new Obj { ["budgetMs"] = 120 });
                T.Note($"  with 120 ms: {Rows(quick).Count(r => r.Text("file") != "?")} of {Rows(quick).Count} names, complete {quick.Flag("complete")}, {quick.Int("ms")} ms");
                T.Same(map.Number("win"), (double)(long)mine.Handle, "its number");
                Measure(mine.Handle, "Explorer");
                var rows = Rows(map);
                Compare(rows, "Explorer", should.Count + 1);
                T.Is(map.List("controls").OfType<Obj>().Where(c => c.Text("role") != "row").All(c => !c.ContainsKey("file")), "only rows have it");
                T.Is(rows.All(c => c.Flag("oneClick") == Files.OpenWithOneClick) && !map.List("controls").OfType<Obj>().Any(c => !c.ContainsKey("file") && c.ContainsKey("oneClick")), $"whether one click opens them: {Files.OpenWithOneClick}");
                T.Is(map.List("controls").OfType<Obj>().Count(c => c.Text("role") == "field" && c.Text("value").Contains("bytes")) >= 5, "the size of a file, beside its name");

                if (rows.Find(r => r.Text("label") == "Bill.pdf") is { } bill)
                {
                    // The test window lies above all others.
                    s.Say("move -3000");
                    var area = bill.List("area").Select(n => (int)(double)n!).ToArray();
                    T.Same((s.Core.Ask("refresh", new Obj { ["map"] = map["seq"], ["n"] = bill["n"] })["control"] as Obj)?.Text("file"), "Bill.pdf.exe", "refresh");
                    var at = s.Core.Ask("at", new Obj { ["at"] = new[] { area[0] + 30, area[1] + area[3] / 2 } });
                    T.Same((at["control"] as Obj)?.Text("file"), "Bill.pdf.exe", "at");
                    s.Say("move 200");
                }

                // The first row gets the focus without a press.
                var view = new Lane("test.files");
                foreach (var name in new[] { "Bill.pdf", "Notes" })
                {
                    view.Run(3, r => Choose(r, mine.Handle, name, false), out _);
                    Thread.Sleep(150);
                    var (front, ms) = s.Core.Timed("front");
                    T.Same((front["focused"] as Obj)?.Text("file"), should[name], $"front, in {ms:0.0} ms");
                    T.Is(ms < 15, $"front in time: {ms:0.0} ms");
                }
                view.Run(3, r => Choose(r, mine.Handle, "Bill.pdf", true), out _);
                Thread.Sleep(150);
                T.Same((s.Core.Ask("front")["focused"] as Obj)?.Text("file"), "Bill.pdf.exe", "one of two chosen can start something: that one counts");
            }
            finally
            {
                Win32.PostMessage(mine.Handle, 0x10, IntPtr.Zero, IntPtr.Zero);
                T.Is(T.Until(3, () => !Native.IsWindow(mine.Handle)), "our Explorer window is closed");
                s.Say("giveback " + (long)s.Window);
            }
        }

        /// Through UI Automation, so nothing is pressed.
        static bool Choose(Reader r, IntPtr window, string name, bool also)
        {
            r.Uia.ElementFromHandleBuildCache(window, r.All, out var root);
            IUIAutomationElement? Find(IUIAutomationElement e, int depth)
            {
                if (depth > 14 || Seen.Of(e) is not { } seen) return null;
                if (seen.IsFileRow) return seen.Name == name ? e : null;
                if (e.FindAllBuildCache(Uia.Children, r.View, r.All, out var all) != 0 || all == null) return null;
                all.get_Length(out var count);
                for (var i = 0; i < count; i++) { all.GetElement(i, out var c); if (c != null && Find(c, depth + 1) is { } found) return found; }
                return null;
            }
            if (root == null || Find(root, 0) is not { } row) return false;
            if (row.GetCurrentPattern(Uia.SelectionItemPattern, out var p) != 0 || p is not IUIAutomationSelectionItemPattern item) return false;
            return (also ? item.AddToSelection() : item.Select()) == 0;
        }

        public static void InAWindowForFiles(Stage s)
        {
            Fill();
            s.Say("open " + Folder);
            IntPtr dialog = IntPtr.Zero;
            T.Is(T.Until(5, () => Desk.ClassOf(dialog = Native.GetForegroundWindow()) == "#32770" && s.IsFront()), "the window for files is in front");
            Thread.Sleep(900);
            var (map, ms) = s.Core.Timed("map", new Obj { ["budgetMs"] = 400 });
            T.Note($"  map of a window for files: {ms:0} ms");
            Compare(Rows(map), "window for files", 8);
            Win32.PostMessage(dialog, 0x10, IntPtr.Zero, IntPtr.Zero);
            T.Is(T.Until(3, () => !Native.IsWindow(dialog)), "closed");
        }

        /// The person's desktop: only read, and only numbers are told.
        public static void OnTheDesktop()
        {
            Measure(Win32.GetShellWindow(), "desktop");
        }

        /// How long the walk takes, and how long the names of its rows.
        static void Measure(IntPtr window, string what)
        {
            var lane = new Lane("test.desktop");
            var walk = 0.0;
            var rows = new List<(string shown, int index)>();
            lane.Run(5, r =>
            {
                if (r.Uia.ElementFromHandleBuildCache(window, r.All, out var root) != 0 || root == null) return false;
                var began = Clock.Now;
                var walker = new Walker(r, Clock.Now + 4);
                walker.Add(root, Layer.Window, null);
                walker.Run();
                walk = (Clock.Now - began) * 1000;
                rows = walker.Found.Where(e => e.IsFile).Select(e => e.FileRow).ToList();
                return true;
            }, out _);
            var files = new Files("test.desktop.files");
            var times = new List<double>();
            var names = new string[0];
            for (var i = 0; i < 3; i++) { var start = Clock.Now; names = files.Names(window, rows, 1); times.Add((Clock.Now - start) * 1000); }
            T.Note($"  {what}: walk {walk:0} ms, {rows.Count} rows, {names.Count(n => n != "?")} known, {names.Count(n => n.Contains(" > "))} shortcuts with what they start, ms: {string.Join(" ", times.Select(t => t.ToString("0")))}");
            T.Is(names.Length == rows.Count, "one name for each");
            var late = Clock.Now;
            T.Is(files.Names(window, rows, 0.0005).Length == rows.Count && Clock.Now - late < 0.05, "too late gives an answer too");
        }
    }
}
