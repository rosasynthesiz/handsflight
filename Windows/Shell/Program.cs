using System;
using System.ComponentModel;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Windows;

[assembly: AssemblyTitle("HandsFlight")]
[assembly: AssemblyCopyright("\u00a9 2026 Rosa Synthesiz. MIT License.")]
[assembly: AssemblyDescription("Say it or type it, and the computer does it.")]
[assembly: AssemblyVersion("0.1.0.0")]
[assembly: InternalsVisibleTo("HandsTests")]

namespace HandsFlight
{
    static class Program
    {
        const int NoCore = 2, AlreadyRuns = 3, TooOld = 4;

        [STAThread]
        static int Main(string[] args)
        {
            var core = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "hands-core.exe");
            // For tests: why the core could not be used goes into this file, not into a box that somebody has to close.
            string? report = null;
            for (var i = 0; i + 1 < args.Length; i++)
                if (args[i] == "--report") report = Path.GetFullPath(args[i + 1]);
            void Say(string why)
            {
                if (report != null) File.WriteAllText(report, why);
                else MessageBox.Show(why, "HandsFlight", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
            for (var i = 0; i + 1 < args.Length; i++)
                if (args[i] == "--core") core = Path.GetFullPath(args[i + 1]);
                else if (args[i] == "--folder") Settings.Folder = Path.GetFullPath(args[i + 1]);
            // For pictures of our own windows on a real screen. Only with a folder of its own, so never in the person's own use.
            Floating.Seen = Array.IndexOf(args, "--seen") >= 0 && Array.IndexOf(args, "--folder") >= 0;
            for (var i = 0; i + 1 < args.Length; i++)
                if (args[i] == "--only") Privacy.Only = new(args[i + 1].Split('|'), StringComparer.OrdinalIgnoreCase);
            // Together with that lock: a file that is heard in place of the microphone.
            for (var i = 0; i + 1 < args.Length; i++)
                if (args[i] == "--hear" && Privacy.Only != null) Mic.Instead = Path.GetFullPath(args[i + 1]);
            // For a test on a computer without a touch screen. It only makes us look more often for the person's hand.
            if (Array.IndexOf(args, "--glass") >= 0) Person.HasGlass = true;
            // Draws without the graphics card, for a test beside a program that needs all of it.
            if (Array.IndexOf(args, "--soft") >= 0) System.Windows.Media.RenderOptions.ProcessRenderMode = System.Windows.Interop.RenderMode.SoftwareOnly;
            // The window measures its words with the font that draws them.
            PillLayout.Measure = Letters.Lines;
            PillLayout.Width = text => Letters.Width(text, TextSize.Small);
            for (var i = 0; i + 1 < args.Length; i++)
                if (args[i] == "--previews") { Previews.Write(Path.GetFullPath(args[i + 1])); return 0; }

            if (IsTooOld(Environment.OSVersion.Version)) { Say("HandsFlight needs Windows 10, version 2004, or a later one."); return TooOld; }

            // Two of us would take each other's events for the person's hand.
            using var alone = new Mutex(true, "Local\\HandsFlight", out var first);
            // Starting it again is how somebody asks for the window.
            using var show = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\HandsFlight.Show");
            if (!first)
            {
                show.Set();
                // The one before may be about to end, as when somebody quits and starts it again right away.
                try { first = alone.WaitOne(3000); } catch (AbandonedMutexException) { first = true; }
                if (!first) return AlreadyRuns;
                show.Reset();
            }

            CoreProcess process;
            try { process = new CoreProcess(core); }
            catch (Win32Exception e) { Say(NotStarted(File.Exists(core), e.Message)); return NoCore; }

            string? trouble = null;

            using (process)
            {
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                var shell = new Shell(process.Output, process.Input);
                AppDomain.CurrentDomain.ProcessExit += (_, _) => shell.LetGo();
                AppDomain.CurrentDomain.UnhandledException += (_, _) => shell.LetGo();
                app.DispatcherUnhandledException += (_, _) => shell.LetGo();
                var store = new Store(Settings.Folder, new VaultKeys());
                store.Load();
                // The shell reads this file when it starts.
                store.Save();
                using var front = new Front(shell, store, show);
                // Not run when we quit ourselves: by then nothing is taken from the dispatcher any more.
                shell.Ended = _ =>
                {
                    var why = Stopped(shell.OtherVersion, process.ExitCode(1000));
                    app.Dispatcher.BeginInvoke(new Action(() => { trouble = why; app.Shutdown(); }));
                };
                app.Startup += (_, _) => { shell.Start(); front.Begin(); };
                app.Run();
                shell.Dispose();
            }
            if (trouble == null) return 0;
            // While this box is open, a new start must not take us for one that still runs.
            alone.ReleaseMutex();
            Say(trouble);
            return NoCore;
        }

        /// Before this one, Windows cannot keep our own windows out of the pictures of the screen.
        internal static bool IsTooOld(Version windows) => windows < new Version(10, 0, 19041);

        internal static string NotStarted(bool there, string error) => there
            ? "HandsFlight cannot start hands-core.exe: " + error
            : "HandsFlight cannot start, because hands-core.exe is missing. It belongs in the same folder as HandsFlight.exe. Build it with build.ps1 -Core.";

        /// `code`: how the core ended, null when it has not.
        internal static string Stopped(bool otherVersion, uint? code) => otherVersion || code == 2
            ? "HandsFlight and hands-core.exe are not of the same version. Build both again with build.ps1 -Core."
            // A DLL or a part of one is not there.
            : code is 0xC0000135 or 0xC0000139 or 0xC000007B
            ? "hands-core.exe could not start, because a file that it needs is missing or does not fit. Build it again with build.ps1 -Core."
            : $"hands-core.exe stopped unexpectedly{(code is { } c && c != 0 ? $" (code 0x{c:X8})" : "")}. Start HandsFlight again.";
    }
}
