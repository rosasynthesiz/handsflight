using System;
using System.Collections.Generic;
using System.Linq;

namespace HandsFlight
{
    /// Lower numbers block what comes after them, so they are listed first.
    enum Layer { Menu, Dialog, Window }

    /// What one answer of UI Automation tells about a control. Its value is not part of it.
    sealed class Seen
    {
        public int Type;
        public string Name = "", Id = "", Class = "", Help = "", Accelerator = "", Kind = "", Framework = "", Aria = "", AriaMore = "";
        public Rect Frame;
        public bool Enabled, Focused, Focusable, Password, Offscreen, Invokes, Selects, Expands, HasValue, HasText, Toggles, HasRange, ReadOnly;
        public int Toggle;
        public bool Selected;
        /// Nil for what has nothing to open.
        public bool? Expanded;
        public double Range;
        public IntPtr Handle;

        /// Nil when the control is gone.
        public static Seen? Of(IUIAutomationElement? e)
        {
            if (e == null || e.get_CachedControlType(out var type) != 0) return null;
            var s = new Seen { Type = type };
            string? t;
            int v;
            if (e.get_CachedName(out t) == 0) s.Name = t ?? "";
            if (e.get_CachedAutomationId(out t) == 0) s.Id = t ?? "";
            if (e.get_CachedClassName(out t) == 0) s.Class = t ?? "";
            if (e.get_CachedHelpText(out t) == 0) s.Help = t ?? "";
            if (e.get_CachedAcceleratorKey(out t) == 0) s.Accelerator = t ?? "";
            if (e.get_CachedLocalizedControlType(out t) == 0) s.Kind = t ?? "";
            if (e.get_CachedFrameworkId(out t) == 0) s.Framework = t ?? "";
            if (e.get_CachedAriaRole(out t) == 0) s.Aria = t ?? "";
            if (e.get_CachedAriaProperties(out t) == 0) s.AriaMore = t ?? "";
            if (e.get_CachedBoundingRectangle(out var r) == 0) s.Frame = Rect.Of(r);
            if (e.get_CachedNativeWindowHandle(out var h) == 0) s.Handle = h;
            s.Enabled = e.get_CachedIsEnabled(out v) != 0 || v != 0;
            s.Focused = e.get_CachedHasKeyboardFocus(out v) == 0 && v != 0;
            s.Focusable = e.get_CachedIsKeyboardFocusable(out v) == 0 && v != 0;
            s.Password = e.get_CachedIsPassword(out v) == 0 && v != 0;
            s.Offscreen = e.get_CachedIsOffscreen(out v) == 0 && v != 0;
            bool Has(int p) => e.GetCachedPropertyValue(p, out var x) == 0 && x is true;
            s.Invokes = Has(Uia.HasInvoke);
            s.Selects = Has(Uia.HasSelectionItem);
            s.Expands = Has(Uia.HasExpandCollapse);
            s.HasValue = Has(Uia.HasValue);
            s.HasText = Has(Uia.HasText);
            s.Toggles = Has(Uia.HasToggle);
            s.HasRange = Has(Uia.HasRangeValue);
            s.ReadOnly = s.HasValue && Has(Uia.ValueIsReadOnly);
            s.Selected = s.Selects && Has(Uia.IsSelected);
            if (s.Toggles && e.GetCachedPropertyValue(Uia.ToggleState, out var o) == 0 && o is int i) s.Toggle = i;
            // 0 closed, 1 open, 2 partly open, 3 nothing to open.
            if (s.Expands && e.GetCachedPropertyValue(Uia.ExpandState, out o) == 0 && o is int x and >= 0 and < 3) s.Expanded = x > 0;
            if (s.HasRange && e.GetCachedPropertyValue(Uia.RangeValue, out o) == 0 && o is double d) s.Range = d;
            return s;
        }

        public bool IsWeb => Framework is "Chrome" or "Gecko" or "MozillaWindowClass" or "Edge";

        /// The page of a browser is a document that nobody writes in; the one of an editor is the text itself.
        public bool IsEditor => Type == Uia.Document && Focusable && (HasValue ? !ReadOnly : HasText && !IsWeb);

        /// The short name of the kind, or "" for what is only there to hold others. `inside`: the kind of what holds it.
        public string Role(int inside)
        {
            switch (Type)
            {
                case Uia.Button: return Expands ? "popup" : "button";
                case Uia.SplitButton: return "button";
                case Uia.HeaderItem: return Invokes ? "button" : "text";
                case Uia.Hyperlink: return "link";
                case Uia.Edit: return Focusable || HasText || inside is not (Uia.ListItem or Uia.DataItem or Uia.TreeItem) ? "field" : "text";
                case Uia.Document: return IsEditor ? "field" : "";
                case Uia.CheckBox: case Uia.RadioButton: return "checkbox";
                case Uia.TabItem: return "tab";
                case Uia.ComboBox: return "popup";
                case Uia.MenuItem: return inside == Uia.MenuBar ? "menu" : "menuitem";
                // A list on a web page is mostly text; one that a person can choose from says so.
                case Uia.ListItem: case Uia.TreeItem: case Uia.DataItem: return Selects || Invokes || Focusable ? "row" : "";
                case Uia.Slider: return "slider";
                case Uia.Spinner: return "other";
                case Uia.Text: return Invokes ? "link" : "text";
                case Uia.Image: return Invokes ? "button" : "image";
                case Uia.Custom: return Invokes ? "button" : "";
                default: return "";
            }
        }

        /// The list of files as Windows had it first, still on the desktop. The new one says so in its rows.
        public bool IsOldFileList => Class == "SysListView32" && Handle != IntPtr.Zero && Desk.ClassOf(Native.GetAncestor(Handle, 1)) == "SHELLDLL_DefView";
        public bool IsFileRow => Type == Uia.ListItem && Class == "UIItem";

        public bool SoundsSecret(string label) => Password || Words.SoundsSecret(label, Name, Help, Id, Kind, AriaMore);

        public bool IsMultiline
        {
            get
            {
                if (Type == Uia.Document) return true;
                if (AriaMore.IndexOf("multiline=true", StringComparison.OrdinalIgnoreCase) >= 0) return true;
                if (Class.IndexOf("RichEdit", StringComparison.OrdinalIgnoreCase) >= 0 || Class == "RichTextBox") return true;
                return Handle != IntPtr.Zero && Class.IndexOf("edit", StringComparison.OrdinalIgnoreCase) >= 0 && ((long)Native.GetWindowLongPtr(Handle, Native.GWL_STYLE) & 4) != 0;
            }
        }
    }

    sealed class Entry
    {
        public IUIAutomationElement Node = null!;
        public Seen Seen = null!;
        public string Role = "", Label = "";
        public string? Value;
        /// The part that can be seen.
        public Rect Area;
        public bool Secure, ClosesWindow, InTitleBar;
        public Layer Layer;
        /// Visible area the control was found in and the kind of what holds it; a later re-read must use the same ones.
        public Rect? Clip;
        public int Inside;
        public bool Left;
        /// It stands for a file or a folder, and the name that this one really has.
        public bool IsFile;
        public string? File;
        /// Part of a page, or of the browser around it.
        public bool InPage, IsBrowsers;
        public readonly List<string> ChildText = new();

        /// What the row shows, and its place in the list, which Windows gives as its number.
        public (string shown, int index) FileRow => (Seen.Name, int.TryParse(Seen.Id.Substring(Seen.Id.LastIndexOf('-') + 1), out var i) ? i : -1);

        public string FinalLabel => Label != "" ? Label : Words.Cut(string.Join(" ", ChildText));

        public Obj Json(int n)
        {
            var o = new Obj().Put("n", n == 0 ? null : n).Set("role", Role).Set("label", FinalLabel).Set("area", Area);
            if (!Secure) o.Put("value", Value);
            var field = Role == "field";
            o.Put("file", File).Put("oneClick", IsFile && Files.OpenWithOneClick).Put("chrome", IsBrowsers);
            return o.Put("off", !Seen.Enabled || field && Seen.ReadOnly).Put("focused", Seen.Focused).Put("secure", Secure).Put("multiline", field && Seen.IsMultiline)
                .Put("closesWindow", ClosesWindow).Put("menuKey", Role is "menuitem" or "menu" ? Words.MenuKey(Seen.Accelerator) : null);
        }
    }

    /// Breadth-first walk with a deadline. Menus and dialogs jump the queue.
    sealed class Walker
    {
        const int MostNodes = 3000, MostDepth = 40, MostChildren = 200;
        public const int MostControls = 150;

        struct Step
        {
            public IUIAutomationElement Node;
            public Seen Seen;
            public int Depth, Inside;
            public Layer Layer;
            public Rect? Clip;
            public Entry? Owner;
            public bool InTitleBar, InPage, InOldFileList;
        }

        readonly Reader reader;
        readonly double deadline;
        readonly Rect desktop = Desk.Everything;
        readonly Queue<Step> urgent = new(), normal = new();
        readonly object gate = new();
        readonly List<Entry> entries = new();
        int count;

        public bool Complete { get; private set; } = true;
        public int Pages { get; private set; }
        public int EmptyPages { get; private set; }
        /// How much of the screen the largest page takes.
        public long PageSize { get; private set; }

        public Walker(Reader reader, double deadline) { this.reader = reader; this.deadline = deadline; }

        public bool HasTime => Clock.Now < deadline;

        /// Also while the walk still waits for a slow program, from another thread.
        public List<Entry> Found { get { lock (gate) return entries.Where(e => !e.Left).ToList(); } }

        public Entry? Add(IUIAutomationElement? node, Layer layer, Rect? clip, int inside = 0)
        {
            if (Seen.Of(node) is not { } seen) { Complete = false; return null; }
            (layer < Layer.Window ? urgent : normal).Enqueue(new Step { Node = node!, Seen = seen, Layer = layer, Clip = clip, Inside = inside });
            return null;
        }

        public void Run()
        {
            while (urgent.Count + normal.Count > 0)
            {
                if (!HasTime || count >= MostNodes) { Complete = false; return; }
                Visit(urgent.Count > 0 ? urgent.Dequeue() : normal.Dequeue());
            }
        }

        /// One control alone, read the same way as in a walk, so that labels can be compared.
        public Entry? Only(IUIAutomationElement? node, Rect? clip, int inside, bool inOldFileList = false)
        {
            // Nothing that we list, and below it may lie a whole page.
            if (Seen.Of(node)?.Role(inside) == "") return null;
            if (Seen.Of(node) is not { } seen) return null;
            normal.Enqueue(new Step { Node = node!, Seen = seen, Layer = Layer.Window, Clip = clip, Inside = inside, InOldFileList = inOldFileList });
            Run();
            return entries.Count > 0 && ReferenceEquals(entries[0].Node, node) ? entries[0] : null;
        }

        void Visit(Step step)
        {
            count++;
            var seen = step.Seen;
            var (layer, clip, owner) = (step.Layer, step.Clip, step.Owner);
            var popup = seen.Type == Uia.Menu || seen.Type == Uia.Window && step.Depth > 0 && seen.Class != "Windows.UI.Core.CoreWindow" && step.Inside != Uia.Window;
            if (popup)
            {
                layer = seen.Type == Uia.Menu ? Layer.Menu : (Layer)Math.Min((int)layer, (int)Layer.Dialog);
                // These can reach past the window that opened them.
                clip = null;
                owner = null;
            }
            // The menu behind the icon of a window repeats what its buttons do.
            if (seen.Type == Uia.MenuBar && step.InTitleBar) return;
            var titleBar = step.InTitleBar || seen.Type == Uia.TitleBar;

            var sized = !seen.Frame.IsEmpty;
            var area = seen.Frame.And(desktop);
            if (clip is { } c) area = area.And(c);
            if (sized && (seen.Offscreen || area.IsEmpty)) return;

            var role = seen.Role(step.Inside);
            // The arrow of a list that opens does the same as the list.
            if (step.Inside == Uia.ComboBox && seen.Type == Uia.Button) return;
            var visible = sized && !seen.Offscreen;
            if (owner != null && role is "text" or "image")
            {
                lock (gate) owner!.ChildText.Add(Label(seen, role));
                return;
            }
            if (role is "text" or "image")
            {
                var label = Label(seen, role);
                if (visible && label.Any(char.IsLetterOrDigit)) Append(step, role, label, layer, clip, area, titleBar);
                if (label != "") return;
            }
            else if (role != "" && visible)
            {
                // A box that can be written in is the box itself; the frame around it has nothing more to give.
                if (role == "field" && owner is { } around && around.Seen.Type is Uia.ComboBox or Uia.Spinner)
                {
                    around!.Left = true;
                    if (seen.Name == "") seen.Name = around.Seen.Name;
                }
                owner = Append(step, role, Label(seen, role), layer, clip, area, titleBar);
            }
            if (!HoldsMore(seen, role)) return;

            if (step.Depth >= MostDepth) { Complete = false; return; }
            if (!HasTime) { Complete = false; return; }
            if (step.Node.FindAllBuildCache(Uia.Children, reader.View, reader.All, out var all) != 0) { Complete = false; return; }
            var n = 0;
            all?.get_Length(out n);
            if (seen.Type == Uia.Document && seen.IsWeb && !seen.IsEditor) { Pages++; if (n == 0) EmptyPages++; PageSize = Math.Max(PageSize, area.Size); }
            if (n == 0) return;
            if (n > MostChildren) { Complete = false; n = MostChildren; }
            var inPage = step.InPage || seen.Type == Uia.Document;
            var inOldFileList = seen.IsOldFileList;
            if (sized && seen.Type is Uia.Document or 50008 or 50023 or 50028 or 50036) clip = clip?.And(seen.Frame) ?? seen.Frame;
            for (var i = 0; i < n; i++)
            {
                all!.GetElement(i, out var child);
                if (Seen.Of(child) is not { } s) continue;
                (layer < Layer.Window ? urgent : normal).Enqueue(new Step
                    { Node = child!, Seen = s, Depth = step.Depth + 1, Inside = seen.Type, Layer = layer, Clip = clip, Owner = owner, InTitleBar = titleBar, InPage = inPage, InOldFileList = inOldFileList });
            }
        }

        /// What is inside a button with a name only repeats the name, and what is inside a password box is the secret itself.
        static bool HoldsMore(Seen seen, string role)
        {
            const int scrollBar = 50014, progress = 50012, toolTip = 50022, thumb = 50027, separator = 50038;
            if (seen.Type is scrollBar or progress or toolTip or thumb or separator or Uia.Edit or Uia.Slider) return false;
            if (role == "field") return false;
            // Below a closed folder in the tree of the Explorer lies nothing, and asking for it takes a tenth of the whole walk. While somebody
            // gives it a new name it is chosen, and has a field.
            if (seen.Type == Uia.TreeItem && seen.Framework == "Win32" && seen.Name != "" && seen.Expanded != true && !seen.Selected) return false;
            return role is not ("button" or "link" or "checkbox" or "menuitem") || Words.Clean(seen.Name) == "" || seen.Type is Uia.SplitButton || role == "menuitem" && seen.Expands;
        }

        static string Label(Seen seen, string role)
        {
            var name = Words.Clean(seen.Name);
            // Long text is content, not a name.
            if (role == "text") return name.Length > Words.LabelLimit ? "" : name;
            return Words.Cut(name != "" ? name : role == "image" ? "" : seen.Help);
        }

        Entry Append(Step step, string role, string label, Layer layer, Rect? clip, Rect area, bool titleBar)
        {
            var seen = step.Seen;
            var e = new Entry { Node = step.Node, Seen = seen, Role = role, Label = label, Layer = layer, Clip = clip, Area = area, Inside = step.Inside, InTitleBar = titleBar, InPage = step.InPage };
            e.IsFile = role == "row" && (seen.IsFileRow || step.InOldFileList);
            e.Secure = role is "field" or "popup" && seen.SoundsSecret(label);
            e.ClosesWindow = role == "button" && titleBar && seen.Id == "Close";
            if (!e.Secure) e.Value = Value(step.Node, seen, role);
            lock (gate) entries.Add(e);
            return e;
        }

        /// Asked only after the control is known to be no secret.
        string? Value(IUIAutomationElement node, Seen seen, string role)
        {
            switch (role)
            {
                case "checkbox": return seen.Toggles ? seen.Toggle switch { 0 => "off", 1 => "on", _ => "mixed" } : seen.Selects ? seen.Selected ? "on" : "off" : null;
                case "tab": return seen.Selects ? seen.Selected ? "on" : "off" : null;
                case "slider" when seen.HasRange: case "other" when seen.HasRange: return seen.Range.ToString("0.####", System.Globalization.CultureInfo.InvariantCulture);
                case "slider": case "field": case "popup": return HasTime ? Words.Cut(Text(node, seen, 200)) : null;
                default: return null;
            }
        }

        /// The first `most` letters of a field. A whole book must not travel from one program to the other for a line of it.
        public static string? Text(IUIAutomationElement node, Seen seen, int most)
        {
            string? text = null;
            if (seen.HasText && node.GetCurrentPattern(Uia.TextPattern, out var p) == 0 && p is IUIAutomationTextPattern t && t.get_DocumentRange(out var all) == 0 && all != null
                && all.GetText(most, out text) == 0) return text;
            return seen.HasValue && node.GetCurrentPattern(Uia.ValuePattern, out p) == 0 && p is IUIAutomationValuePattern v && v.get_CurrentValue(out text) == 0 ? text : null;
        }
    }

    static class Arrange
    {
        static bool IsActionable(string role) => role is not ("text" or "image");

        /// Lower is more useful.
        static int Rank(Entry e)
        {
            if (e.Seen.Focused) return 0;
            var r = e.Role switch { "text" => 5, "image" => 6, "row" => 3, "link" => 2, _ => 1 };
            if (e.FinalLabel == "") r = Math.Max(r, 4);
            return e.Seen.Enabled ? r : r + 2;
        }

        /// Leaves out doubles, cuts to `limit` keeping the most useful, and returns them in reading order. `lost`: a control had to go.
        public static List<Entry> Do(List<Entry> found, int limit, out bool lost)
        {
            var kept = NoDoubles(found.Where(e => IsActionable(e.Role) || e.FinalLabel != "").ToList());
            var actionable = kept.Count(e => IsActionable(e.Role));
            if (kept.Count > limit) kept = kept.OrderBy(e => e.Layer == Layer.Menu ? 0 : 1).ThenBy(Rank).ThenBy(e => e.Layer).Take(limit).ToList();
            lost = kept.Count(e => IsActionable(e.Role)) < actionable;

            var result = new List<Entry>(kept.Count);
            var line = new List<Entry>();
            void Flush() { result.AddRange(line.OrderBy(e => e.Area.X)); line.Clear(); }
            static int Middle(Entry e) => e.Area.Y + e.Area.Height / 2;
            // Controls within a few pixels of each other vertically are one line.
            foreach (var e in kept.OrderBy(e => e.Layer).ThenBy(Middle).ThenBy(e => e.Area.X))
            {
                if (line.Count > 0 && (line[0].Layer != e.Layer || Middle(e) - Middle(line[0]) > 8)) Flush();
                line.Add(e);
            }
            Flush();
            return result;
        }

        /// The same words at the same place are one thing: a row around its only link, or a text that repeats a button.
        static List<Entry> NoDoubles(List<Entry> all)
        {
            var gone = new HashSet<Entry>();
            foreach (var same in all.Where(e => e.FinalLabel != "").GroupBy(e => (e.Layer, e.FinalLabel)))
            {
                var list = same.ToList();
                for (var i = 0; i < list.Count; i++)
                    for (var j = i + 1; j < list.Count; j++)
                    {
                        Entry a = list[i], b = list[j];
                        if (gone.Contains(a) || gone.Contains(b)) continue;
                        var shared = a.Area.And(b.Area).Size;
                        bool plainA = !IsActionable(a.Role), plainB = !IsActionable(b.Role);
                        // A text counts as a double of whatever it lies in, two controls only when they are the same size.
                        if (plainA || plainB)
                        {
                            var text = plainA ? a : b;
                            if (shared * 10 >= text.Area.Size * 9) gone.Add(text);
                        }
                        else if (shared * 10 >= Math.Max(a.Area.Size, b.Area.Size) * 8) gone.Add(a.Role is "row" or "other" ? a : b);
                    }
            }
            return all.Where(e => !gone.Contains(e)).ToList();
        }
    }
}
