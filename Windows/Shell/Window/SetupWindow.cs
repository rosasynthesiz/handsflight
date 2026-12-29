using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace HandsFlight
{
    /// The window around the pages.
    sealed class SetupWindow
    {
        [DllImport("dwmapi")] static extern int DwmSetWindowAttribute(IntPtr window, int what, ref int value, int size);

        readonly SetupModel model;
        readonly PillModel pill;
        readonly Action listen, type, closed;
        readonly DispatcherTimer frames = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(33) };
        readonly DispatcherTimer looks = new() { Interval = TimeSpan.FromSeconds(2) };
        Window? window;
        SetupView? view;
        bool allowed, waited;

        public bool IsOpen => window != null;
        public IntPtr Handle { get; private set; }

        public SetupWindow(SetupModel model, PillModel pill, Action listen, Action type, Action closed)
        {
            this.model = model;
            this.pill = pill;
            this.listen = listen;
            this.type = type;
            this.closed = closed;
            frames.Tick += (_, _) => view?.Animate();
            looks.Tick += (_, _) => Look();
            model.Changed = Draw;
        }

        public void Show()
        {
            if (window == null)
            {
                view = new SetupView(model, () => pill.Snapshot, listen, type) { Dark = Comfort.IsDark() };
                window = new Window
                {
                    // On a small screen with large letters the page can be scrolled.
                    Title = "HandsFlight Setup", Content = new ScrollViewer { Content = view, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false },
                    MaxHeight = SystemParameters.WorkArea.Height, SizeToContent = SizeToContent.WidthAndHeight, ResizeMode = ResizeMode.CanMinimize,
                    WindowStartupLocation = WindowStartupLocation.CenterScreen, UseLayoutRounding = true,
                    Icon = Tray.Picture(PillMode.Asking, Ink.Ivory, 64),
                };
                window.SourceInitialized += (_, _) =>
                {
                    Handle = new WindowInteropHelper(window).Handle;
                    // The model has no business in Setup, and what it cannot press it need not see.
                    if (!Floating.Seen) Desk.HideFromPictures(Handle);
                    var dark = view.Dark ? 1 : 0;
                    // A dark title bar over a dark page. Older versions of Windows say no and keep theirs.
                    DwmSetWindowAttribute(Handle, 20, ref dark, 4);
                };
                window.PreviewKeyDown += Record;
                window.Closing += (object? _, CancelEventArgs _) =>
                {
                    window = null;
                    Handle = IntPtr.Zero;
                    view = null;
                    frames.Stop();
                    looks.Stop();
                    closed();
                };
                allowed = model.MicrophoneAllowed;
                view.Draw();
                window.Show();
                frames.Start();
                looks.Start();
            }
            else view!.Draw();
            window.WindowState = WindowState.Normal;
            window.Activate();
        }

        public void Draw()
        {
            if (view == null) return;
            view.Dark = Comfort.IsDark();
            view.Draw();
        }

        /// Some things change outside: the program that runs models, and what Windows allows.
        void Look()
        {
            if (model.Aside != SetupModel.Page.None) return;
            if (waited != model.FetchWaits) { waited = !waited; if (model.Step == SetupStep.Model) Draw(); }
            if (model.Step == SetupStep.Microphone && allowed != model.MicrophoneAllowed) { allowed = !allowed; Draw(); }
            if (model.Step is SetupStep.Model or SetupStep.TryIt && model.Brain.IsLocal && model.List != ModelList.Loading) model.LoadModels(true);
        }

        /// While a shortcut is recorded, every key is for it.
        void Record(object sender, KeyEventArgs e)
        {
            if (model.Recording == null) return;
            var key = e.Key == Key.System ? e.SystemKey : e.Key;
            if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin or Key.Tab) return;
            var m = Keyboard.Modifiers;
            var mods = ((m & ModifierKeys.Control) != 0 ? HotKey.Ctrl : 0) | ((m & ModifierKeys.Alt) != 0 ? HotKey.Alt : 0)
                | ((m & ModifierKeys.Shift) != 0 ? HotKey.Shift : 0) | ((m & ModifierKeys.Windows) != 0 ? HotKey.Win : 0);
            e.Handled = true;
            model.Pressed(KeyInterop.VirtualKeyFromKey(key), mods);
        }

        public void Close() => window?.Close();
    }
}
