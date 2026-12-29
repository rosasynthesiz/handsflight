using System;
using System.Drawing;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Interop;
using Forms = System.Windows.Forms;

namespace HandsFlight.Tests
{
    /// The questions that programs ask, each in the way of another toolkit. Only shown by the test window.
    sealed class Asking
    {
        public const string Title = TestWindow.Title + " asks";

        Action show = delegate { }, close = delegate { };
        Func<string, string> act = _ => "?";

        public void Show() => show();
        public string Do(string what) { if (what != "close") return act(what); close(); return ""; }

        public static Asking New(string kind, IntPtr owner)
        {
            var a = new Asking();
            switch (kind)
            {
                case "windows": a.show = () => Win32.MessageBox(owner, "Really?", Title, 0x40001); break;
                case "forms": a.Form(new Forms.Form(), modal: true); break;
                case "forms tool": a.Form(new Forms.Form { Owner = (Forms.Form)Forms.Control.FromHandle(owner) }, modal: false); break;
                case "forms main": a.Form(new Forms.Form { ShowInTaskbar = false }, modal: false); break;
                case "wpf": a.Wpf(IntPtr.Zero, modal: true); break;
                case "wpf owned": a.Wpf(owner, modal: true); break;
                case "wpf main": a.Wpf(IntPtr.Zero, modal: false); break;
            }
            return a;
        }

        /// A part of a window that calls itself a dialog, as newer programs have it.
        sealed class Part : Forms.Panel, IRawElementProviderSimple
        {
            public ProviderOptions ProviderOptions => ProviderOptions.ServerSideProvider;
            public IRawElementProviderSimple HostRawElementProvider => AutomationInteropProvider.HostProviderFromHandle(Handle);
            public object? GetPatternProvider(int pattern) => null;
            public object? GetPropertyValue(int property) => property == Uia.IsDialog ? true : null;
            protected override void WndProc(ref Forms.Message m)
            {
                const int asked = 0x3D;
                if (m.Msg == asked && (int)(long)m.LParam == AutomationInteropProvider.RootObjectId) m.Result = AutomationInteropProvider.ReturnRawElementProvider(Handle, m.WParam, m.LParam, this);
                else base.WndProc(ref m);
            }
        }

        /// Its button is painted by the toolkit, so Windows does not know that Return presses it.
        void Form(Forms.Form f, bool modal)
        {
            f.Text = Title;
            f.ClientSize = new System.Drawing.Size(260, 90);
            f.StartPosition = Forms.FormStartPosition.Manual;
            f.Location = new System.Drawing.Point(250, 250);
            f.TopMost = true;
            var yes = new Forms.Button { Text = "Yes", FlatStyle = Forms.FlatStyle.Flat, Bounds = new Rectangle(20, 50, 90, 28) };
            var reason = new Forms.TextBox { AccessibleName = "Reason", Bounds = new Rectangle(20, 12, 100, 24) };
            var inner = new Forms.TextBox { AccessibleName = "Inner", Bounds = new Rectangle(5, 5, 90, 24) };
            var part = new Part { Bounds = new Rectangle(130, 7, 120, 36) };
            part.Controls.Add(inner);
            f.Controls.AddRange(new Forms.Control[] { reason, part, yes });
            act = what => { (what == "inner" ? inner : reason).Focus(); return ""; };
            if (modal) f.AcceptButton = yes;
            close = f.Close;
            show = () => { if (modal) f.ShowDialog(); else { f.Show(); f.Activate(); } };
        }

        void Wpf(IntPtr owner, bool modal)
        {
            var reason = new TextBox { Text = "hello", Width = 150 };
            AutomationProperties.SetName(reason, "Reason");
            var w = new Window { Title = Title, Content = reason, Width = 300, Height = 200, Left = 250, Top = 250, Topmost = true };
            if (owner != IntPtr.Zero) new WindowInteropHelper(w).Owner = owner;
            w.Loaded += (_, _) => { reason.Focus(); reason.Select(1, 3); };
            act = _ => { reason.Clear(); return ""; };
            close = w.Close;
            show = () => { if (modal) w.ShowDialog(); else { w.Show(); w.Activate(); } };
        }
    }
}
