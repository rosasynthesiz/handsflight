using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Threading;
using System.Windows.Forms;
using Letter = System.Windows.Forms.Keys;

namespace HandsFlight.Tests
{
    /// The only window that the tests press and type in. It writes down all that arrives and does what the test asks through a pipe.
    sealed class TestWindow : Form
    {
        public const string Title = "HandsFlight test window";

        readonly List<string> log = new();
        readonly TextBox name = new() { AccessibleName = "Name", Bounds = new Rectangle(10, 40, 200, 24) };
        readonly TextBox password = new() { AccessibleName = "Entry", UseSystemPasswordChar = true, Text = "do-not-tell", Bounds = new Rectangle(220, 40, 150, 24) };
        readonly TextBox notes = new() { AccessibleName = "Notes", Multiline = true, Bounds = new Rectangle(10, 75, 200, 60), AcceptsReturn = true };
        readonly Panel patch = new() { BackColor = Color.FromArgb(255, 0, 0), Bounds = new Rectangle(380, 40, 200, 100) };
        readonly Pad pad = new() { BackColor = Color.FromArgb(0, 0, 255), Bounds = new Rectangle(380, 150, 200, 200) };
        readonly CheckBox remember = new() { Text = "Remember", Bounds = new Rectangle(10, 180, 120, 24) };
        readonly OldSlider volume = new() { Text = "Volume", Bounds = new Rectangle(10, 210, 200, 40) };
        readonly ListBox fruits = new() { AccessibleName = "Fruits", Bounds = new Rectangle(220, 75, 150, 60), IntegralHeight = false };
        readonly ComboBox colour = new() { AccessibleName = "Colour", DropDownStyle = ComboBoxStyle.DropDownList, Bounds = new Rectangle(220, 145, 150, 24) };
        readonly ToolStripMenuItem file = new("File");
        readonly System.Windows.Forms.Timer paint = new() { Interval = 15 };
        /// Windows says nothing when a program sets the text of a field with several lines, so we look.
        readonly System.Windows.Forms.Timer texts = new() { Interval = 10 };
        (int name, int notes) lengths;
        int step;
        Asking? asking;
        Form? question;
        TextBox? reason;
        int dialogAt;

        TestWindow()
        {
            Text = Title;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            StartPosition = FormStartPosition.Manual;
            ClientSize = new Size(600, 370);
            Location = new Point(200, 200);
            // Nothing can lie between the test and its window.
            TopMost = true;
            KeyPreview = true;

            var menu = new MenuStrip();
            file.DropDownItems.Add(new ToolStripMenuItem("New", null, (_, _) => Log("menu New")) { ShortcutKeys = Letter.Control | Letter.N });
            file.DropDownItems.Add(new ToolStripMenuItem("Close everything", null, (_, _) => Log("menu Close")) { ShortcutKeys = Letter.Control | Letter.Shift | Letter.W });
            menu.Items.Add(file);
            var press = new Button { Text = "Press me", Bounds = new Rectangle(10, 145, 90, 28) };
            press.Click += (_, _) => Log("click Press me");
            var off = new Button { Text = "Not now", Enabled = false, Bounds = new Rectangle(110, 145, 90, 28) };
            var hidden = new Button { Text = "Hidden one", Visible = false, Bounds = new Rectangle(10, 300, 90, 28) };
            var outside = new Button { Text = "Outside one", Bounds = new Rectangle(10, 900, 90, 28) };
            var words = new Label { Text = "Plain words", Bounds = new Rectangle(220, 185, 150, 20) };
            fruits.Items.AddRange(new object[] { "Apple", "Pear", "Plum" });
            colour.Items.AddRange(new object[] { "Red", "Green" });
            colour.SelectedIndex = 0;
            remember.CheckedChanged += (_, _) => Log("check " + remember.Checked);
            fruits.SelectedIndexChanged += (_, _) => Log("fruit " + fruits.SelectedItem);
            Controls.AddRange(new Control[] { name, password, notes, press, off, hidden, outside, remember, volume, fruits, colour, words, patch, pad, menu });
            MainMenuStrip = menu;

            KeyDown += (_, e) => Log($"down {(int)e.KeyCode} {(e.Shift ? "shift" : "")}".Trim());
            KeyUp += (_, e) => Log($"up {(int)e.KeyCode}");
            KeyPress += (_, e) => { Log("char " + e.KeyChar); if (dialogAt > 0 && --dialogAt == 0) Do("dialog"); };
            pad.MouseDown += (_, e) => { WindowNative.GetCurrentInputMessageSource(out var from); pressedBy = $"{from.DeviceType} {from.OriginId}"; Mouse("press " + e.Button, e); };
            pad.MouseUp += (_, e) => Mouse("let " + e.Button, e);
            pad.MouseMove += (_, e) => Mouse("move", e);
            pad.MouseDoubleClick += (_, e) => Mouse("double", e);
            pad.MouseWheel += (_, e) => { Log("wheel " + e.Delta); ((HandledMouseEventArgs)e).Handled = true; };
            // The wheel goes to the control under the pointer only when Windows is set so; the window hands it on in both cases.
            MouseWheel += (_, e) => Log("wheel " + e.Delta);
            texts.Tick += (_, _) =>
            {
                if (name.TextLength != lengths.name) Log("name " + name.TextLength);
                if (notes.TextLength != lengths.notes) Log("notes " + notes.TextLength);
                lengths = (name.TextLength, notes.TextLength);
            };
            paint.Tick += (_, _) => { step++; patch.BackColor = Color.FromArgb(255, step * 8 % 200, 0); };
        }

        /// The slider as Windows has it, without what WinForms puts over it: 0 to 200, at 10.
        sealed class OldSlider : Control
        {
            const int User = 0x400, AskedForObject = 0x3D;
            public OldSlider() => SetStyle(ControlStyles.UserPaint, false);
            protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ClassName = "msctls_trackbar32"; return p; } }
            protected override void OnHandleCreated(EventArgs e)
            {
                base.OnHandleCreated(e);
                Native.SendMessageTimeout(Handle, User + 8, (IntPtr)1, (IntPtr)200, 0, 100, out _);
                Native.SendMessageTimeout(Handle, User + 5, (IntPtr)1, (IntPtr)10, 0, 100, out _);
            }
            public int Position { get { Native.SendMessageTimeout(Handle, User, IntPtr.Zero, IntPtr.Zero, 0, 100, out var at); return (int)at; } }
            protected override void WndProc(ref Message m) { if (m.Msg == AskedForObject) DefWndProc(ref m); else base.WndProc(ref m); }
        }

        sealed class Pad : Panel
        {
            public Action<string>? Finger;
            protected override void WndProc(ref Message m)
            {
                if (Finger != null && m.Msg is >= 0x245 and <= 0x247) { if (m.Msg != 0x245) Finger(m.Msg == 0x246 ? "finger down" : "finger up"); return; }
                base.WndProc(ref m);
            }
        }
        /// The kind of device and who sent it, as Windows says it, for the last press on the pad.
        string pressedBy = "";

        void Mouse(string what, MouseEventArgs e) { var p = pad.PointToScreen(e.Location); Log($"{what} {p.X},{p.Y}"); }
        void Log(string s) { lock (log) log.Add($"{Clock.Now:0.000000} {s}"); }

        protected override bool ShowWithoutActivation => true;

        string Do(string command)
        {
            var parts = command.Split(new[] { ' ' }, 2);
            var rest = parts.Length > 1 ? parts[1] : "";
            string Place(Control c) { var r = c.RectangleToScreen(c.ClientRectangle); return $"{r.X},{r.Y},{r.Width},{r.Height}"; }
            switch (parts[0])
            {
                case "handle": return ((long)Handle).ToString();
                case "place": return Place(rest switch { "patch" => patch, "pad" => pad, "name" => name, "password" => password, "notes" => notes, "fruits" => fruits, "colour" => colour, _ => this });
                case "log": lock (log) { var all = string.Join("\u0001", log); log.Clear(); return all; }
                case "pressedBy": return pressedBy;
                case "name": return name.Text;
                case "notes": return notes.Text.Replace("\r\n", "\n").Replace("\n", "\u0002");
                // The text control of Windows, as many programs have it. Only for the test that asks for it.
                case "rich": page ??= Page(); if (rest == "") { page.Clear(); page.Focus(); } return page.Text.Replace("\n", "\u0002");
                // The letters as Blender and games get them: from the raw keys, never from the text that Windows makes of them.
                case "raw": if (!raw) raw = Win32.ListenToRawKeys(Handle); { var all = rawText.ToString(); rawText.Clear(); return all; }
                // From now on the pad takes fingers itself, as Chrome does. Windows then makes no mouse messages of them.
                case "fingers": pad.Finger = Log; return "";
                case "volume": return volume.Position.ToString();
                case "choose": fruits.SelectedIndex = int.Parse(rest); return "";
                case "move": Left = int.Parse(rest); return "";
                case "clear": name.Clear(); notes.Clear(); return "";
                // As it was at the start.
                case "reset": name.Clear(); notes.Clear(); remember.Checked = false; fruits.SelectedIndex = 0; colour.SelectedIndex = 0; return "";
                // Text that comes without a key, as a program puts it in.
                case "watch": texts.Start(); return "";
                // What Windows does for the program whose tray icon is clicked.
                case "allow": return Native.AllowSetForegroundWindow(int.Parse(rest)).ToString();
                case "focus": (rest switch { "password" => password, "notes" => notes, "pad" => pad, "remember" => remember, _ => (Control)name }).Focus(); return "";
                case "select": notes.Text = "one two three"; notes.Focus(); notes.Select(4, 3); return "";
                case "title": Text = rest; return "";
                case "paint": paint.Enabled = rest == "on"; if (!paint.Enabled) patch.BackColor = Color.FromArgb(255, 0, 0); return "";
                case "unseen": return Desk.HideFromPictures(Handle).ToString();
                case "seen": return Native.SetWindowDisplayAffinity(Handle, 0).ToString();
                case "hang": BeginInvoke(new Action(() => Thread.Sleep(int.Parse(rest)))); return "";
                case "dialog": BeginInvoke(new Action(() => { using var d = Question(); Log("dialog " + d.ShowDialog(this)); question = null; })); return "";
                // Opens it in the middle of a word.
                case "dialogat": dialogAt = int.Parse(rest); return "";
                case "question": return question == null ? "" : ((long)question.Handle).ToString();
                case "reason": return reason?.Text ?? "";
                case "cancel": question?.Close(); return "";
                case "open": BeginInvoke(new Action(() => { using var d = new OpenFileDialog { InitialDirectory = rest, Title = Title + " chooses", RestoreDirectory = true, Filter = "All|*.*" }; Log("chosen " + d.ShowDialog(this)); })); return "";
                case "menu": file.ShowDropDown(); return "";
                case "nomenu": file.HideDropDown(); return "";
                case "newitem": { var r = file.DropDownItems[0].Bounds; var p = file.DropDown.PointToScreen(new Point(r.X + 20, r.Y + r.Height / 2)); return $"{p.X},{p.Y}"; }
                case "drop": colour.DroppedDown = rest == "on"; return "";
                case "colour": return colour.SelectedIndex.ToString();
                case "ask": asking = Asking.New(rest, Handle); BeginInvoke(new Action(asking.Show)); return "";
                case "asked": return asking?.Do(rest) ?? "none";
                case "giveback": Native.SetForegroundWindow((IntPtr)long.Parse(rest)); return "";
                case "end": BeginInvoke(new Action(Close)); return "";
                default: return "?";
            }
        }

        bool raw;
        readonly System.Text.StringBuilder rawText = new();
        protected override void WndProc(ref Message m) { if (raw && m.Msg == 0xFF) rawText.Append(Win32.RawLetter(m.LParam)); base.WndProc(ref m); }

        RichTextBox? page;
        RichTextBox Page() { var b = new RichTextBox { AccessibleName = "Page", Bounds = new Rectangle(220, 215, 150, 60) }; Controls.Add(b); b.BringToFront(); return b; }

        Form Question()
        {
            var d = new Form { Text = Title + " question", ClientSize = new Size(260, 90), StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog, MinimizeBox = false, MaximizeBox = false, TopMost = true };
            var yes = new Button { Text = "Send it", FlatStyle = FlatStyle.System, DialogResult = DialogResult.OK, Bounds = new Rectangle(20, 50, 90, 28) };
            var no = new Button { Text = "Cancel", FlatStyle = FlatStyle.System, DialogResult = DialogResult.Cancel, Bounds = new Rectangle(130, 50, 90, 28) };
            reason = new TextBox { AccessibleName = "Reason", Bounds = new Rectangle(90, 12, 150, 24) };
            d.Controls.AddRange(new Control[] { new Label { Text = "Really?", Bounds = new Rectangle(20, 15, 60, 20) }, reason, no, yes });
            d.AcceptButton = yes;
            d.CancelButton = no;
            d.ActiveControl = reason;
            return question = d;
        }

        /// `seconds`: whatever happens, it does not stay open longer.
        public static void Run(string pipeName, int seconds = 60)
        {
            Application.EnableVisualStyles();
            using var pipe = new NamedPipeClientStream(".", pipeName, PipeDirection.InOut, PipeOptions.Asynchronous);
            pipe.Connect(5000);
            var window = new TestWindow();
            window.Shown += (_, _) => new Thread(() =>
            {
                var reader = new StreamReader(pipe);
                // Half a letter in the log must not end the window.
                var writer = new StreamWriter(pipe, new System.Text.UTF8Encoding(false)) { AutoFlush = true };
                try { while (reader.ReadLine() is { } line) writer.WriteLine((string)window.Invoke(new Func<string>(() => window.Do(line)))); }
                catch (Exception e) when (e is IOException or InvalidOperationException) { }
                // The test is gone, so nobody needs this window any more.
                try { window.BeginInvoke(new Action(window.Close)); } catch (InvalidOperationException) { }
            }) { IsBackground = true }.Start();
            var last = new System.Windows.Forms.Timer { Interval = seconds * 1000 };
            last.Tick += (_, _) => window.Close();
            last.Start();
            Application.Run(window);
        }
    }
}
