using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;

namespace HandsFlight
{
    /// A sentence for the person.
    sealed class Refusal : Exception { public Refusal(string why) : base(why) { } }

    static class Browsers
    {
        static readonly HashSet<string> chromium = new() { "chrome.exe", "msedge.exe", "brave.exe", "vivaldi.exe", "opera.exe", "arc.exe", "chromium.exe", "thorium.exe" };
        static readonly HashSet<string> gecko = new() { "firefox.exe", "librewolf.exe", "waterfox.exe", "zen.exe", "floorp.exe" };
        public static bool IsChromium(string program) => chromium.Contains(program);
        public static bool Is(string program) => chromium.Contains(program) || gecko.Contains(program);

        /// The window itself comes from the engine of a browser, or a page fills most of it, as in programs with a web view.
        /// The questions that Windows shows for a browser, such as the one for a file, are no page.
        public static bool IsMadeOfPages(string type, Rect window, long page) => type.StartsWith("Chrome_WidgetWin_") || type == "MozillaWindowClass" || page > window.Size / 2;
    }

    /// The numbered controls of the window in front, and what is done with them.
    sealed class ControlMap
    {
        sealed class Handle
        {
            public Entry Entry = null!;
            public bool Secure;
            public IntPtr Window;
        }

        const string NoAnswer = "The program in front does not answer.";
        /// Windows for files are read after the walk, because only their rows tell what to look for. `FilesTime` is kept for them.
        const double ActionTime = 0.3, ReadTime = 0.1, FrontTime = 0.04, FilesTime = 0.04;

        readonly Privacy privacy;
        readonly BrowserNames names;
        readonly Func<bool> blocked;
        /// Three threads, so that a key press never waits behind a map, and the address of a page is read beside the focus.
        readonly Lane lane = new("hands.map.read"), frontLane = new("hands.front.read"), hostLane = new("hands.host.read");
        readonly Pump hostPump = new("hands.host");
        readonly Files files = new("hands.files.read"), frontFiles = new("hands.front.files.read");
        // The last four maps. Used only by the thread that answers `map` and the presses.
        readonly Dictionary<long, Dictionary<int, Handle>> maps = new();
        long seq;
        /// The window of the last map, and the menus, lists and dialogs that were open beside it then. Read by the thread that presses.
        volatile Tuple<IntPtr, IntPtr[]>? known;

        /// Whether a press at this point arrives in this window, or in a menu, list or dialog of it that was in the last map. One that opened
        /// since then lies over what the core has judged.
        public bool IsAt(IntPtr window, int x, int y)
        {
            var hit = Desk.At(x, y);
            return hit != IntPtr.Zero && (hit == window || known is { } k && k.Item1 == window && Array.IndexOf(k.Item2, hit) >= 0);
        }

        /// The last answers of `at`: the point and the window that lay there. Read by the thread that presses.
        volatile (int x, int y, IntPtr window)[] told = new (int, int, IntPtr)[0];

        /// Whether the window at this point is the one that `at` told for it, or else the one of the last map.
        public bool IsAsTold(int x, int y)
        {
            foreach (var t in told) if (Math.Abs(t.x - x) <= 1 && Math.Abs(t.y - y) <= 1) return Desk.IsAt(t.window, x, y);
            return known is { } k && IsAt(k.Item1, x, y);
        }

        /// The same as in `Hands`: what we press here goes to the window below the pill, so that is the one to tell about.
        internal Func<int, int, bool> IsOurs = (_, _) => false;
        internal Action StepAside = () => { };

        public ControlMap(Privacy privacy, BrowserNames names, Func<bool> blocked) { this.privacy = privacy; this.names = names; this.blocked = blocked; }

        // MARK: the map

        /// The window in front as the privacy rules know it. `open` is false when nothing of it may be told, and nil when the core has not said yet.
        (Win win, string title, bool? open) About(IntPtr window, int waitMs)
        {
            var type = Desk.ClassOf(window);
            var pid = Desk.RealPid(window, type);
            var w = new Win { Handle = window, Pid = pid, Class = type, Title = Desk.TitleOf(window), Program = Desk.Program(Desk.PathOf(pid), type), Owner = Native.GetWindow(window, Native.GW_OWNER) };
            privacy.Learn(new[] { w }, waitMs);
            var open = privacy.MayLook(w);
            // A dialog of a private window is private too.
            for (var (o, i) = (w.Owner, 0); open == true && o != IntPtr.Zero && i < 8; o = Native.GetWindow(o, Native.GW_OWNER), i++)
            {
                if (!Desk.IsShown(o)) continue;
                var t = Desk.ClassOf(o);
                var above = new Win { Handle = o, Class = t, Title = Desk.TitleOf(o), Program = Desk.Program(Desk.PathOf(Desk.RealPid(o, t)), t) };
                privacy.Learn(new[] { above }, waitMs);
                open = privacy.MayLook(above);
            }
            return (w, w.Title + names.Extra(w), open);
        }

        public Obj Map(int budgetMs)
        {
            var start = Clock.Now;
            var window = Desk.Front();
            if (window == IntPtr.Zero) throw new Refusal("There is no window in front.");
            var o = new Obj { ["seq"] = ++seq, ["time"] = start };
            maps[seq] = new();
            foreach (var old in maps.Keys.Where(k => k <= seq - 4).ToList()) maps.Remove(old);
            o["win"] = (long)window;
            if (Desk.PidOf(window) == Desk.OurPid) return o.Set("app", "HandsFlight").Set("program", "handsflight.exe").Set("pid", Desk.OurPid).Set("complete", true);

            var (w, title, mayLook) = About(window, 30);
            var frame = Desk.DrawnFrame(window);
            o.Set("app", Desk.AppName(window)).Set("program", w.Program).Set("pid", w.Pid).Set("title", title).Set("window", frame);
            if (mayLook != true) return o;
            var beside = Beside(window, w.Pid);
            known = Tuple.Create(window, beside.Select(b => b.Handle).ToArray());

            var budget = Math.Min(Math.Max(budgetMs, 10), 5000) / 1000.0;
            // A few milliseconds are kept back for sorting what was found, and more where the names of files are looked up after the walk.
            var end = start + budget - 0.003;
            var walkEnd = end - Math.Min(Files.Reserve(window, w.Class), budget / 3);
            var begun = files.Begin(window, w.Class, end);
            Walker? walker = null;
            var done = !Native.IsHungAppWindow(window) && lane.Run(walkEnd - Clock.Now, r =>
            {
                walker = new Walker(r, walkEnd - 0.003);
                foreach (var other in beside)
                {
                    if (!walker.HasTime) break;
                    if (r.Uia.ElementFromHandleBuildCache(other.Handle, r.All, out var e) == 0) walker.Add(e, other.Class == "#32768" ? Layer.Menu : Layer.Dialog, null);
                }
                r.Uia.ElementFromHandleBuildCache(window, r.All, out var root);
                walker.Add(root, Layer.Window, frame);
                walker.Run();
                return true;
            }, out _);

            var found = walker?.Found ?? new List<Entry>();
            if (done) FindCloseButtons(window, found);
            var kept = Arrange.Do(found, Walker.MostControls, out var lost);
            var pending = walker != null && (walker.EmptyPages > 0 || Browsers.Is(w.Program) && walker.Pages == 0);
            // A program that draws its own controls, such as Blender, shows us nothing but the buttons of its window.
            var drawsItself = !found.Exists(e => !e.InTitleBar && !e.ClosesWindow && e.Role is not ("text" or "image"));
            NameFiles(files, window, kept, Math.Max(end - Clock.Now, 0.002), begun);
            var browser = Browsers.Is(w.Program);
            var list = new List<object?>();
            for (var i = 0; i < kept.Count; i++)
            {
                kept[i].IsBrowsers = browser && !kept[i].InPage;
                maps[seq][i + 1] = new Handle { Entry = kept[i], Secure = kept[i].Secure, Window = window };
                list.Add(kept[i].Json(i + 1));
            }
            return o.Set("controls", list).Put("complete", done && walker!.Complete && !pending && !lost && !drawsItself)
                .Put("web", Browsers.IsMadeOfPages(w.Class, frame, walker?.PageSize ?? 0)).Set("ms", (int)Math.Round((Clock.Now - start) * 1000));
        }

        static void NameFiles(Files files, IntPtr window, List<Entry> all, double seconds, bool begun = false)
        {
            // What lies in another window than the one in front stays unknown.
            foreach (var e in all) if (e.IsFile) e.File = Files.Unknown;
            var rows = all.Where(e => e.IsFile && e.Layer == Layer.Window).ToList();
            if (rows.Count == 0) return;
            var names = files.Names(window, rows.Select(e => e.FileRow).ToList(), seconds, begun);
            for (var i = 0; i < rows.Count; i++) rows[i].File = names[i];
        }

        /// Menus, lists and dialogs that belong to the window and have windows of their own.
        static List<Win> Beside(IntPtr front, int pid)
        {
            var found = new List<Win>();
            var above = true;
            foreach (var w in Desk.Shown())
            {
                if (w.Handle == front) { above = false; continue; }
                if (w.Class is "tooltips_class32" or "SysShadow" or "IME" or "MSCTFIME UI" or "Shell_TrayWnd" or "Progman" or "WorkerW") continue;
                var owned = false;
                for (var (o, i) = (w.Owner, 0); o != IntPtr.Zero && i < 8 && !owned; o = Native.GetWindow(o, Native.GW_OWNER), i++) owned = o == front;
                if (owned || above && w.Pid == pid && w.Program != "explorer.exe") found.Add(w);
            }
            return found;
        }

        /// The buttons of a window have names in every language. Windows itself knows which one closes: it asks the window what is at that point.
        static void FindCloseButtons(IntPtr window, List<Entry> found)
        {
            if (!Native.GetWindowRect(window, out var r)) return;
            var frame = Desk.DrawnFrame(window);
            var scale = Math.Max(Native.GetDpiForWindow(window), 96) / 96.0;
            var tries = 0;
            foreach (var e in found.Where(e => e.Role == "button" && !e.ClosesWindow && e.Area.Y - frame.Y < 24 * scale && (frame.Right - e.Area.Right < 12 * scale || e.Area.X - frame.X < 12 * scale)))
            {
                if (++tries > 4) return;
                var (x, y) = e.Area.Center;
                var own = new POINT { x = x, y = y };
                // An old program that Windows stretches counts in pixels of its own. On all others this is the same point.
                Native.PhysicalToLogicalPointForPerMonitorDPI(window, ref own);
                e.ClosesWindow = IsClose(x, y) || (own.x != x || own.y != y) && IsClose(own.x, own.y);
            }
            bool IsClose(int x, int y)
            {
                const uint hitTest = 0x84;
                return Native.SendMessageTimeout(window, hitTest, IntPtr.Zero, (IntPtr)(y << 16 | x & 0xFFFF), Native.SMTO_ABORTIFHUNG, 10, out var hit) != IntPtr.Zero && (long)hit == 20;
            }
        }

        // MARK: one control

        /// The control as it is now, or nil when it is gone or is something else by now.
        Entry? Live(long map, int n)
        {
            if (!maps.TryGetValue(map, out var all) || !all.TryGetValue(n, out var h)) return null;
            var old = h.Entry;
            if (!lane.Run(ReadTime, r => old.Node.BuildUpdatedCache(r.All, out var fresh) == 0 ? new Walker(r, Clock.Now + ReadTime).Only(fresh, old.Clip, old.Inside, old.IsFile) : null, out var now)
                || now == null || now.Role != old.Role || now.FinalLabel != old.FinalLabel) return null;
            // Once a secret, always a secret for this control.
            now.Secure |= h.Secure;
            now.ClosesWindow = old.ClosesWindow;
            now.IsBrowsers = old.IsBrowsers;
            h.Entry = now;
            h.Secure = now.Secure;
            return now;
        }

        public Obj Refresh(long map, int n)
        {
            if (Live(map, n) is not { } e) return new Obj();
            // Another file can show the same name by now.
            if (e.IsFile) NameFiles(files, maps[map][n].Window, new List<Entry> { e }, FilesTime);
            var o = e.Json(n);
            // Here false is told too: it is something else than a program that does not say.
            if (e.Seen.Selects) o.Set("selected", e.Seen.Selected);
            if (e.Seen.Expanded is { } open) o.Set("expanded", open);
            return new Obj { ["control"] = o };
        }

        /// What a click does, without the mouse. Not for fields, and not for a row: there Windows knows only the double click.
        public bool Press(long map, int n)
        {
            if (Live(map, n) is not { } e || !e.Seen.Enabled || e.Role == "field" || blocked()) return false;
            // No answer in time usually means that the press opened a question. Reporting a failure would make the caller click again and do it twice.
            var sent = false;
            var answered = lane.Run(ActionTime, r =>
            {
                object? p;
                if (blocked()) return false;
                if (e.Role is "popup" or "menu" or "menuitem" && !e.Seen.Invokes && e.Seen.Expands && e.Node.GetCurrentPattern(Uia.ExpandCollapsePattern, out p) == 0 && p is IUIAutomationExpandCollapsePattern x)
                {
                    x.get_CurrentExpandCollapseState(out var state);
                    sent = true;
                    return (state == 1 ? x.Collapse() : x.Expand()) == 0;
                }
                if (e.Role is "row" or "tab" || e.Seen.Type == Uia.RadioButton)
                {
                    if (!e.Seen.Selects || e.Node.GetCurrentPattern(Uia.SelectionItemPattern, out p) != 0 || p is not IUIAutomationSelectionItemPattern s) return false;
                    if (IsOldList(r, e.Node)) return false;
                    sent = true;
                    // Some lists say yes and choose nothing. Then the caller has to click.
                    return s.Select() == 0 && (s.get_CurrentIsSelected(out var chosen) != 0 || chosen != 0);
                }
                if (e.Seen.Toggles && !e.Seen.Invokes && e.Node.GetCurrentPattern(Uia.TogglePattern, out p) == 0 && p is IUIAutomationTogglePattern t) { sent = true; return t.Toggle() == 0; }
                if (!e.Seen.Invokes || e.Node.GetCurrentPattern(Uia.InvokePattern, out p) != 0 || p is not IUIAutomationInvokePattern i) return false;
                sent = true;
                return i.Invoke() == 0;
            }, out var ok);
            return answered ? ok : Volatile.Read(ref sent);
        }

        /// The list box of the first Windows: chosen this way, the row turns blue and the program never hears of it.
        static bool IsOldList(Reader r, IUIAutomationElement row) =>
            r.Up.GetParentElementBuildCache(row, r.All, out var list) == 0 && Seen.Of(list) is { } s && s.Handle != IntPtr.Zero && Desk.ClassOf(s.Handle).ToLowerInvariant() is var type && (type.Contains("listbox") || type == "combolbox");

        public bool Focus(long map, int n) => Live(map, n) is { } e && !blocked() && lane.Run(ActionTime, _ => !blocked() && e.Node.SetFocus() == 0, out var ok) && ok;

        public bool SetValue(long map, int n, string text)
        {
            if (Live(map, n) is not { } e || e.Secure || !e.Seen.Enabled || blocked()) return false;
            return lane.Run(ActionTime, _ =>
            {
                object? p;
                if (blocked()) return false;
                if (e.Role == "slider")
                {
                    if (e.Seen.HasRange && e.Node.GetCurrentPattern(Uia.RangeValuePattern, out p) == 0 && p is IUIAutomationRangeValuePattern range)
                        return range.get_CurrentMinimum(out var low) == 0 && range.get_CurrentMaximum(out var high) == 0 && high > low
                            && Words.SliderValue(text, low, high) is { } number && !blocked() && range.SetValue(number) == 0;
                    // The slider of the first Windows knows only percent, as a text.
                    return e.Seen.HasValue && !e.Seen.ReadOnly && e.Node.GetCurrentPattern(Uia.ValuePattern, out p) == 0 && p is IUIAutomationValuePattern old
                        && Words.SliderValue(text, 0, 100) is { } percent && !blocked() && old.SetValue(Math.Round(percent).ToString(System.Globalization.CultureInfo.InvariantCulture)) == 0;
                }
                if (e.Role != "field" || e.Seen.ReadOnly || !e.Seen.HasValue || e.Node.GetCurrentPattern(Uia.ValuePattern, out p) != 0 || p is not IUIAutomationValuePattern v || v.SetValue(text) != 0) return false;
                // Some programs say yes and change nothing, and browsers need a moment.
                static string Plain(string? s) => (s ?? "").Replace("\r\n", "\n").Replace('\r', '\n');
                for (var i = 0; i < 6; i++)
                {
                    if (v.get_CurrentValue(out var now) == 0 && Plain(now) == Plain(text)) return true;
                    Thread.Sleep(15);
                }
                return false;
            }, out var ok) && ok;
        }

        // MARK: what is at a point

        public Obj At((int x, int y) at)
        {
            var point = new POINT { x = at.x, y = at.y };
            if (IsOurs(at.x, at.y)) StepAside();
            var window = Desk.At(at.x, at.y);
            if (window == IntPtr.Zero) return new Obj();
            told = new[] { (at.x, at.y, window) }.Concat(told).Take(8).ToArray();
            var nameless = new Obj { ["role"] = "other", ["label"] = "", ["area"] = default(Rect) };
            if (Desk.PidOf(window) == Desk.OurPid) return new Obj { ["win"] = (long)window, ["control"] = nameless.Set("place", new Obj { ["app"] = "HandsFlight", ["program"] = "handsflight.exe" }) };

            var (w, title, open) = About(window, 30);
            var place = new Obj { ["app"] = Desk.AppName(window), ["program"] = w.Program }.Put("title", title);
            Entry? found = null;
            if (open == true && !Native.IsHungAppWindow(window))
                lane.Run(0.2, r => r.Uia.ElementFromPointBuildCache(point, r.All, out var e) == 0 ? Nearest(r, e, Browsers.Is(w.Program)) : null, out found);
            if (found is { IsFile: true }) NameFiles(files, window, new List<Entry> { found }, FilesTime);
            // Something else came in between, so nobody knows whose control this is.
            if (!Desk.IsAt(window, at.x, at.y)) found = null;
            return new Obj { ["win"] = (long)window, ["control"] = (found?.Json(0) ?? nameless).Set("place", place) };
        }

        /// The nearest thing at or above the element that can be pressed.
        static Entry? Nearest(Reader r, IUIAutomationElement? hit, bool browser)
        {
            var found = Nearest(r, hit);
            if (found != null) found.IsBrowsers = browser && r.IsOutsideOfPages(found.Node);
            return found;
        }

        static Entry? Nearest(Reader r, IUIAutomationElement? hit)
        {
            var node = hit;
            for (var i = 0; i < 10 && node != null; i++)
            {
                if (Seen.Of(node) is not { } seen) break;
                r.Up.GetParentElementBuildCache(node, r.All, out var parent);
                var around = Seen.Of(parent);
                var inside = around?.Type ?? 0;
                if (seen.Role(inside) is not ("" or "text" or "image")) return new Walker(r, Clock.Now + ReadTime).Only(node, null, inside, around?.IsOldFileList ?? false);
                node = parent;
            }
            if (new Walker(r, Clock.Now + ReadTime).Only(hit, null, 0) is { } plain) return plain;
            // A control of a kind that is not listed. Without a short name it is content, or unknown.
            if (Seen.Of(hit) is not { } last) return null;
            var label = Words.Cut(last.Name);
            return label != "" && label.Split(' ').Length <= 4 ? new Entry { Node = hit!, Seen = last, Role = "other", Label = label, Area = last.Frame } : null;
        }

        // MARK: the window in front, quickly

        public Obj Front()
        {
            using var fine = FineTimer.Begin();
            var window = Desk.Front();
            if (window == IntPtr.Zero) throw new Refusal("There is no window in front.");
            if (Desk.PidOf(window) == Desk.OurPid) return new Obj { ["win"] = (long)window, ["app"] = "HandsFlight", ["program"] = "handsflight.exe" };
            var (w, title, open) = About(window, 8);
            if (open is not { } seen) throw new Refusal("It is not known yet whether this window may be seen.");
            var o = new Obj { ["win"] = (long)window, ["app"] = Desk.AppName(window), ["program"] = w.Program }.Put("title", title);
            if (!seen) return o;
            o["window"] = Desk.DrawnFrame(window);

            // A program that does not even answer an empty message would keep every other question waiting.
            if (Native.IsHungAppWindow(window) || Native.SendMessageTimeout(window, 0, IntPtr.Zero, IntPtr.Zero, Native.SMTO_ABORTIFHUNG | Native.SMTO_BLOCK, 8, out _) == IntPtr.Zero) throw new Refusal(NoAnswer);

            // `end`: what is asked besides the focus has until then. `last`: the latest that anything may answer.
            var end = Clock.Now + FrontTime;
            var last = Clock.Now + Patience;
            var begun = frontFiles.Begin(window, w.Class, end, chosen: true);
            var browser = Browsers.Is(w.Program);
            string? host = null;
            using var asked = new CountdownEvent(browser ? 1 : 0);
            if (browser) hostPump.Do(() =>
            {
                // What goes wrong here has no caller to go to, and would end the program. Then nobody knows the site.
                try { if (hostLane.Run(last - Clock.Now, r => Pages.Host(r, window), out var h)) Volatile.Write(ref host, h); }
                catch (InvalidOperationException) { }
                try { asked.Signal(); } catch (ObjectDisposedException) { }
            });

            var usual = DefaultButton(window, w.Class);
            var dialog = Desk.IsDialog(window, w.Class);
            var until = end;
            if (!Patient(frontLane, r => Focused(r, browser, usual, dialog, until), out var read) || read.unknown) throw new Refusal(NoAnswer);
            // After a slow answer, the rest still gets its usual time.
            if (Clock.Now >= end) end = Clock.Now + FrontTime;
            o.Put("dialog", read.dialog);
            // The person's next key waits for this, so a slow drive gets less time here.
            if (read.focused is { IsFile: true } file) NameFiles(frontFiles, window, new List<Entry> { file }, Math.Min(end - Clock.Now, 0.01), begun);
            if (read.focused != null) o["focused"] = read.focused.Json(0).Set("focused", true);
            if (read.usual != null) o["defaultButton"] = read.usual.Json(0);
            if (read.letters is { } l) o["letters"] = new[] { l.all, l.selected };
            if (browser) asked.Wait(Math.Max(0, (int)((end - Clock.Now) * 1000)));
            if (Volatile.Read(ref host) is { } site) o["host"] = site;
            // The focus was read a moment later than the window. Both have to speak of the same one.
            if (Desk.TakesKeys() != window) throw new Refusal("Another window has come to the front.");
            return o;
        }

        static (Entry? focused, Entry? usual, (int all, int selected)? letters, bool dialog, bool unknown) Focused(Reader r, bool browser, IntPtr usual, bool dialog, double end)
        {
            if (r.Uia.GetFocusedElementBuildCache(r.All, out var node) != 0 || Seen.Of(node) is not { } seen) return (null, null, null, true, true);
            // As long as a page is not built yet, a password box in it would be invisible.
            if (seen.IsWeb && seen.Type == Uia.Document && !seen.IsEditor && (node!.FindFirst(Uia.Children, r.View, out var child) != 0 || child == null)) return (null, null, null, true, true);
            if (browser && seen.Type is Uia.Pane or Uia.Window && seen.Handle != IntPtr.Zero) return (null, null, null, true, true);
            if (Clock.Now >= end) end = Clock.Now + FrontTime;

            var walker = new Walker(r, end);
            // Only rows of the first Windows need a look at their list.
            var old = seen.Type == Uia.ListItem && seen.Framework == "Win32" && r.Up.GetParentElementBuildCache(node!, r.All, out var list) == 0 && Seen.Of(list) is { IsOldFileList: true };
            var e = walker.Only(node, null, 0, old);
            // Things of no kind that we list can have the focus as well, such as an empty list.
            e ??= new Entry { Node = node!, Seen = seen, Role = "other", Label = Words.Cut(seen.Name), Area = seen.Frame, Secure = seen.Password };
            e.IsBrowsers = browser && r.IsOutsideOfPages(node!);
            var letters = e.Role == "field" && !e.Secure ? Letters(node!, seen) : null;
            Entry? button = null;
            if (usual != IntPtr.Zero && Clock.Now < end && r.Uia.ElementFromHandleBuildCache(usual, r.All, out var b) == 0) button = new Walker(r, end).Only(b, null, 0);
            // Some dialogs are no window, only a part of one.
            return (e, button, letters, dialog || r.IsInDialog(node!), false);
        }

        /// How many letters a field has and how many of them are selected. Nil when the program does not tell: the core takes
        /// "no letters" as a sign that what it typed has not arrived, and types it again.
        static (int all, int selected)? Letters(IUIAutomationElement node, Seen seen)
        {
            const uint length = 0x0E, selection = 0xB0;
            if (seen.Handle != IntPtr.Zero && IsWindowsField(seen.Class)
                && Native.SendMessageTimeout(seen.Handle, length, IntPtr.Zero, IntPtr.Zero, Native.SMTO_ABORTIFHUNG, 8, out var all) != IntPtr.Zero
                && Native.SendMessageTimeout(seen.Handle, selection, IntPtr.Zero, IntPtr.Zero, Native.SMTO_ABORTIFHUNG, 8, out var range) != IntPtr.Zero
                // Beyond this the short answer no longer holds both ends.
                && (long)all < 0xFFFF)
                return ((int)(long)all, (int)((long)range >> 16 & 0xFFFF) - (int)((long)range & 0xFFFF));
            return TextLetters(node, seen);
        }

        /// The fields of Windows itself, also under the names that some toolkits give them. The names of whole editors have
        /// "edit" in them too, but those do not answer like a field.
        public static bool IsWindowsField(string type)
        {
            var t = type.ToLowerInvariant();
            return t is "edit" or "tedit" or "tmemo" || t.Contains("richedit") || t.Contains(".edit.");
        }

        /// The same for fields that are no windows of their own, such as those of a page.
        public static (int all, int selected)? TextLetters(IUIAutomationElement node, Seen seen)
        {
            // A longer text takes too long to fetch, and cut off here its number would stand still while somebody writes.
            const int most = 20_000;
            object? p;
            bool IsEmpty() => seen.HasValue && node.GetCurrentPattern(Uia.ValuePattern, out p) == 0 && p is IUIAutomationValuePattern v && v.get_CurrentValue(out var entered) == 0 && string.IsNullOrEmpty(entered);
            // An empty field of a page gives its hint as text, such as "Search".
            if (seen.IsWeb && IsEmpty()) return (0, 0);
            if (!seen.HasText || node.GetCurrentPattern(Uia.TextPattern, out p) != 0 || p is not IUIAutomationTextPattern t || t.get_DocumentRange(out var whole) != 0 || whole == null || whole.GetText(most, out var text) != 0)
                return !seen.IsWeb && IsEmpty() ? (0, 0) : null;
            if (string.IsNullOrEmpty(text)) return (0, 0);
            if (text!.Length >= most || t.GetSelection(out var parts) != 0 || parts == null || parts.get_Length(out var n) != 0) return null;
            var selected = 0;
            for (var i = 0; i < n; i++) if (parts.GetElement(i, out var part) == 0 && part != null && part.GetText(most, out var some) == 0) selected += (some ?? "").Length;
            return (text.Length, selected);
        }

        /// The button that Return presses. Classic dialogs tell its number, and others mark it by its style.
        static IntPtr DefaultButton(IntPtr window, string type)
        {
            const uint which = 0x400;
            if (type == "#32770" && Native.SendMessageTimeout(window, which, IntPtr.Zero, IntPtr.Zero, Native.SMTO_ABORTIFHUNG, 8, out var id) != IntPtr.Zero && (long)id >> 16 == 0x534B)
            {
                var button = Native.GetDlgItem(window, (int)((long)id & 0xFFFF));
                if (button != IntPtr.Zero && Native.IsWindowVisible(button)) return button;
            }
            var found = IntPtr.Zero;
            var looked = 0;
            Native.EnumChildWindows(window, (h, _) =>
            {
                // Plain, split and command buttons have one number each for "this is the one".
                if (((long)Native.GetWindowLongPtr(h, Native.GWL_STYLE) & 0xF) is 1 or 0xD or 0xF && Native.IsWindowVisible(h) && Desk.ClassOf(h).IndexOf("BUTTON", StringComparison.OrdinalIgnoreCase) >= 0) found = h;
                return found == IntPtr.Zero && ++looked < 400;
            }, IntPtr.Zero);
            return found;
        }

        // MARK: may we type

        public const string Slow = "The program in front is not answering. Try again in a moment.";

        /// How long a program may take to say what has the focus. Big web pages and the first question to a program need more
        /// than `FrontTime`. A quick one is not waited for, and the core waits a whole second.
        const double Patience = 0.4;

        /// One question to a program, which may be a slow one. Only the thread that asks waits: a stop takes another way.
        internal static bool Patient<R, T>(Lane<R> lane, Func<R, T> ask, out T answer) => lane.Run(Patience, ask, out answer);

        /// Whether the focus is in a password field. No answer is no "no": `ask` gives null when the program cannot say, and
        /// when it is hung or has not answered in `Patience` this refuses too.
        internal static bool Secret<R>(bool classic, bool hung, Lane<R> lane, Func<R, bool?> ask) =>
            classic || ((!hung && Patient(lane, ask, out var says) ? says : null) ?? throw new Refusal(Slow));

        public Obj MayType()
        {
            if (Keys.OnSecureDesktop()) return new Obj { ["secure"] = true };
            var window = Desk.Front();
            if (window == IntPtr.Zero) return new Obj();
            if (Keys.HasMoreRights(window)) return new Obj { ["error"] = "This program runs as administrator. Windows does not let HandsFlight press there." };
            var secret = Secret(Keys.FocusIsClassicPassword(window), Native.IsHungAppWindow(window), frontLane,
                r => r.Uia.GetFocusedElementBuildCache(r.All, out var e) == 0 && Seen.Of(e) is { } seen ? seen.Password : (bool?)null);
            return new Obj().Put("secure", secret).Put("rewrites", Keys.Rewrites(window));
        }
    }

    /// The address of the page in front. A browser gives it with the page itself; the title is chosen by the page and is never used.
    static class Pages
    {
        const int LegacyValue = 30093, Value = 30045;

        public static string? Host(Reader r, IntPtr window)
        {
            r.Uia.CreatePropertyCondition(Uia.ControlType, Uia.Document, out var document);
            r.Uia.CreatePropertyCondition(Uia.IsOffscreen, false, out var shown);
            r.Uia.CreateAndCondition(document, shown, out var both);
            if (r.Uia.ElementFromHandle(window, out var root) != 0 || root == null || root.FindFirst(Uia.Descendants, both, out var page) != 0 || page == null) return null;
            foreach (var property in new[] { Value, LegacyValue })
                if (page.GetCurrentPropertyValue(property, out var v) == 0 && v is string s && s != "") return HostOf(s);
            return null;
        }

        /// "" for a page of no site. Nil for what is no address at all.
        public static string? HostOf(string address)
        {
            if (!Uri.TryCreate(address, UriKind.Absolute, out var u)) return null;
            return u.Scheme is "http" or "https" ? u.IdnHost.ToLowerInvariant() : "";
        }
    }

    /// A private window of a browser does not say so in the title that Windows knows, only in the name it gives to screen readers.
    sealed class BrowserNames
    {
        readonly System.Collections.Concurrent.ConcurrentDictionary<IntPtr, (int pid, string? more)> known = new();
        readonly Lane lane = new("hands.names.read");
        readonly Pump pump = new("hands.names");

        /// What has to be added to the title. Nil while it is not known.
        public string? Extra(Win w)
        {
            // Windows without a title are menus and hints; they follow the window that opened them.
            if (w.Title == "" || !w.Class.StartsWith("Chrome_WidgetWin_") || !Browsers.IsChromium(w.Program)) return "";
            var pid = Desk.PidOf(w.Handle);
            if (known.TryGetValue(w.Handle, out var k) && k.pid == pid) return k.more;
            if (known.Count > 500) known.Clear();
            known[w.Handle] = (pid, null);
            pump.Do(() => Ask(w.Handle, pid));
            return null;
        }

        void Ask(IntPtr window, int pid)
        {
            for (var i = 0; i < 3; i++)
            {
                if (!lane.Run(0.5, r => r.Uia.ElementFromHandle(window, out var e) == 0 && e != null && e.get_CurrentName(out var s) == 0 ? s : null, out var name) || name == null) break;
                name = Words.Clean(name);
                var title = Desk.TitleOf(window);
                // The title can change between the two questions.
                if (More(title, name) is { } more) { known[window] = (pid, more); return; }
            }
            known.TryRemove(window, out _);
        }

        /// What the name says beyond the title, or nil when it is the name of another page. Behind the title of the page Chrome can say that it
        /// plays sound, uses the camera or needs much memory: "Page - Audio playing - Google Chrome (Incognito)".
        internal static string? More(string title, string name)
        {
            if (name.StartsWith(title, StringComparison.Ordinal)) return name.Substring(title.Length);
            var at = title.LastIndexOfAny(new[] { '-', '\u2013', '\u2014' });
            if (at < 1 || at + 1 >= title.Length) return null;
            string page = title.Substring(0, at).TrimEnd(), browser = title.Substring(at + 1).Trim();
            if (browser == "" || !name.StartsWith(page, StringComparison.Ordinal)) return null;
            var rest = name.Substring(page.Length);
            var end = rest.LastIndexOf(browser, StringComparison.Ordinal);
            return end < 0 ? null : rest.Substring(0, end) + rest.Substring(end + browser.Length);
        }
    }
}
