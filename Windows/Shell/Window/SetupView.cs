using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace HandsFlight
{
    /// One question per page: what it is about, one reason, one thing to do.
    sealed class SetupView : Grid
    {
        public const double Wide = 620, High = 492, ContentWide = Wide - 96;
        /// The acts of the welcome picture and how long each one stays.
        static readonly (Snapshot s, double time)[] acts =
        {
            (new Snapshot { Phase = Phase.Idle }, 1.2),
            (new Snapshot { Phase = Phase.Hearing }, 0.5),
            (new Snapshot { Phase = Phase.Hearing, Heard = "Open" }, 0.35),
            (new Snapshot { Phase = Phase.Hearing, Heard = "Open Notepad" }, 0.9),
            (new Snapshot { Phase = Phase.Thinking, Heard = "Open Notepad", StartedAt = 0 }, 0.9),
            (new Snapshot { Phase = Phase.Acting, Caption = "Opening Notepad", StartedAt = 0 }, 2.2),
            (new Snapshot { Phase = Phase.Idle, Caption = "Notepad is open" }, 2.4),
        };
        /// The act that tells the story by itself: first to be drawn, and the only one without motion.
        const int Best = 5;

        readonly SetupModel model;
        readonly Func<Snapshot> snapshot;
        readonly Action listen, type;
        readonly ContentControl page = new() { Focusable = false, IsTabStop = false, VerticalContentAlignment = VerticalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch };
        readonly Grid footer = new() { Height = 40 };
        Parts p = new(new Paper(false));
        public bool Dark;
        /// Previews are still pictures.
        public bool Still;

        /// The welcome picture, while it is on screen.
        PillView? stage;
        UIElement? stagePage;
        MarkMotion stageMotion = new(PillMode.Acting);
        int act = Best;
        double actEnds;

        public SetupView(SetupModel model, Func<Snapshot> snapshot, Action listen, Action type)
        {
            this.model = model;
            this.snapshot = snapshot;
            this.listen = listen;
            this.type = type;
            Width = Wide;
            Height = High;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal);
            var all = new DockPanel { Margin = new Thickness(48, 32, 48, 24) };
            DockPanel.SetDock(footer, Dock.Bottom);
            footer.Margin = new Thickness(0, 14, 0, 0);
            all.Children.Add(footer);
            all.Children.Add(page);
            Children.Add(all);
        }

        public void Draw()
        {
            var held = Keyboard.FocusedElement as FrameworkElement;
            var name = held != null && IsAncestorOf(held) ? AutomationProperties.GetName(held) : null;
            var caret = (held as TextBox)?.CaretIndex;
            p = new Parts(new Paper(Dark));
            Background = Ink.Paint(p.Paper.Ground);
            stage = null;
            page.Content = model.Barred != "" ? Titled("It cannot work like this.", model.Barred) : model.Aside switch
            {
                SetupModel.Page.Privacy => Privacy(),
                SetupModel.Page.Notice => Notice(),
                SetupModel.Page.Shortcuts => Shortcuts(),
                SetupModel.Page.Jobs => Jobs(),
                _ => Current(),
            };
            DrawFooter();
            if (name is not { Length: > 0 }) return;
            // The same thing keeps the keyboard when the page is drawn again.
            UpdateLayout();
            if (Find(this, name) is not { } again) return;
            again.Focus();
            if (again is TextBox box && caret is { } at) box.CaretIndex = Math.Min(at, box.Text.Length);
        }

        static FrameworkElement? Find(DependencyObject from, string name)
        {
            for (var i = 0; i < VisualTreeHelper.GetChildrenCount(from); i++)
            {
                var child = VisualTreeHelper.GetChild(from, i);
                if (child is FrameworkElement { Focusable: true } f && AutomationProperties.GetName(f) == name) return f;
                if (Find(child, name) is { } found) return found;
            }
            return null;
        }

        // MARK: the footer

        /// Where somebody can buy the makers a coffee. Opened only by a click, and mentioned nowhere else in the app.
        const string SupportPage = "https://buymeacoffee.com/rosasynthesiz";

        public static string NoticeFile => Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "NOTICE.txt");

        void DrawFooter()
        {
            footer.Children.Clear();
            var left = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left };
            var right = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            void Put(StackPanel side, FrameworkElement what)
            {
                if (side.Children.Count > 0) what.Margin = new Thickness(20, 0, 0, 0);
                what.VerticalAlignment = VerticalAlignment.Center;
                side.Children.Add(what);
            }
            footer.Children.Add(left);
            footer.Children.Add(right);
            if (model.Barred != "")
            {
                var quit = p.Main("Close HandsFlight", model.Quit);
                quit.IsDefault = true;
                Put(right, quit);
                return;
            }
            if (model.Aside != SetupModel.Page.None)
            {
                if (model.Aside == SetupModel.Page.Jobs && model.Jobs is { Count: > 1 } jobs)
                    Put(left, p.Quiet(model.AsksToForgetAll ? $"Yes, remove all {jobs.Count}" : "Remove all", model.ForgetAllJobs));
                var done = p.Main("Done", model.CloseAside);
                done.IsDefault = true;
                Put(right, done);
                return;
            }
            var step = model.Step;
            if (step == SetupStep.Welcome)
            {
                Put(left, p.Quiet("Privacy", () => model.Aside = SetupModel.Page.Privacy));
                Put(left, p.Quiet("Shortcuts", () => model.Aside = SetupModel.Page.Shortcuts));
            }
            else
            {
                if (model.Number > 1) Put(left, p.Quiet("Back", model.Back));
                if (model.Quick && step is SetupStep.Model or SetupStep.Ears && model.IsLast && model.SomethingCosts) Put(left, p.Quiet("Spending limit", model.OpenLimits));
            }
            if (!model.Quick) Put(right, p.Small($"{model.Number} of {model.Steps.Count}"));
            Button Default(string words, Action act) { var b = p.Main(words, act); b.IsDefault = true; return b; }
            if (step == SetupStep.Microphone && !model.MicrophoneAllowed)
            {
                Put(right, p.Quiet("Later", model.Next));
                Put(right, Default("Open Settings", model.OpenMicrophoneSettings));
                return;
            }
            if (step == SetupStep.TryIt && !model.HasWorked) { Put(right, p.Quiet("Later", model.Next)); return; }
            if (model.CanSkip) Put(right, p.Quiet("Later", model.Skip));
            if (model.Need is { } need)
            {
                var program = model.Brain.Program?.Name ?? "";
                if (need == HandsFlight.Need.Get) Put(right, Default("Get " + program, () => model.Meet(need)));
                else if (need == HandsFlight.Need.Open) Put(right, Default("Open " + program, () => model.Meet(need)));
                // Something this large starts only from a click, never from Return.
                else Put(right, p.Main("Download", () => model.Meet(need), $"Download {BrainChoice.FirstName}, {BrainChoice.FirstSize}"));
                return;
            }
            var next = Default(!model.IsLast ? "Continue" : model.Quick ? "Done" : "Finish", model.Next);
            next.IsEnabled = model.CanContinue;
            next.Opacity = next.IsEnabled ? 1 : 0.35;
            Put(right, next);
        }

        // MARK: the pages

        FrameworkElement Current() => model.Step switch
        {
            SetupStep.Welcome => Titled("Say it, and your computer does it.", "In your own words. HandsFlight clicks and types for you.", Stage()),
            SetupStep.Microphone => Microphone(),
            SetupStep.Ears => Ears(),
            SetupStep.Brain => Brain(),
            SetupStep.Model => Models(),
            SetupStep.Limits => Limits(),
            _ => Try(),
        };

        /// `rest` gets the room that is left; else the parts follow each other.
        FrameworkElement Titled(string title, string reason, params UIElement?[] content) => Titled(title, p.Text(reason, TextSize.Body, p.Paper.Quiet), content);

        FrameworkElement Titled(string title, TextBlock reason, params UIElement?[] content)
        {
            reason.Margin = new Thickness(0, 6, 0, 0);
            var head = Parts.Stack(0, p.Header(title), reason);
            var body = Parts.Stack(14, content);
            body.Margin = new Thickness(0, 28, 0, 0);
            return Parts.Stack(0, head, body);
        }

        FrameworkElement Stage()
        {
            var shape = new System.Windows.Rect(0, 0, ContentWide, 232);
            var canvas = new Canvas { Width = shape.Width, Height = shape.Height, Background = Ink.Paint(p.Paper.Well), Clip = new RectangleGeometry(shape, 16, 16) };
            var lines = Parts.Stack(12, new[] { p.Text("Notepad", TextSize.Body, weight: FontWeights.SemiBold) }.Cast<UIElement>()
                .Concat(new[] { 250.0, 310, 190 }.Select(w => (UIElement)new Border { Width = w, Height = 6, CornerRadius = new CornerRadius(3), Background = Ink.Paint(p.Paper.Ink_, 0.13), HorizontalAlignment = HorizontalAlignment.Left })).ToArray());
            lines.Margin = new Thickness(20);
            var sheet = new Border { Width = 380, Height = 240, CornerRadius = new CornerRadius(12), Background = Ink.Paint(p.Paper.Raised), BorderBrush = Ink.Paint(p.Paper.Line), BorderThickness = new Thickness(1), Child = lines };
            Canvas.SetLeft(sheet, (ContentWide - 380) / 2);
            Canvas.SetTop(sheet, 232 - 240 + 58);
            canvas.Children.Add(sheet);
            stagePage = sheet;
            stage = new PillView { FrozenAt = Still ? 0.3 : null };
            Canvas.SetLeft(stage, (ContentWide - PillLayout.PanelW) / 2);
            Canvas.SetTop(stage, 232 + 22 - PillLayout.PanelH);
            canvas.Children.Add(stage);
            var edge = new Border { BorderBrush = Ink.Paint(p.Paper.Line), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(16), IsHitTestVisible = false, Width = ContentWide, Height = 232 };
            canvas.Children.Add(edge);
            act = Best;
            actEnds = Clock.Now + acts[act].time;
            stageMotion = new MarkMotion(PillMode.Acting);
            ShowAct();
            // Nothing in the picture is a button.
            canvas.IsHitTestVisible = false;
            var picture = new Picture { Child = canvas };
            AutomationProperties.SetName(picture, "Example: you say Open Notepad, and Notepad opens.");
            return picture;
        }

        void ShowAct()
        {
            var state = PillState.Of(acts[act].s);
            stageMotion.Go(state.Mode, Clock.Now);
            stage!.Show(state, stageMotion, t => act is 2 or 3 ? 0.35 + 0.3 * Math.Abs(Math.Sin(t * 7.3) * Math.Sin(t * 3.1)) : 0);
            stagePage!.Visibility = act >= 5 ? Visibility.Visible : Visibility.Hidden;
        }

        /// Call often while the window is open: it moves the welcome picture.
        public void Animate()
        {
            if (stage == null || Comfort.ReduceMotion) return;
            if (Clock.Now >= actEnds)
            {
                act = (act + 1) % acts.Length;
                actEnds = Clock.Now + acts[act].time;
                ShowAct();
            }
            else stage.Draw();
        }

        public bool Moves => stage != null && !Comfort.ReduceMotion;

        FrameworkElement Microphone()
        {
            var allowed = model.MicrophoneAllowed;
            var tile = new Border { Width = 48, Height = 48, CornerRadius = new CornerRadius(11), Background = Ink.Paint(Ink.Night), Child = new Image { Width = 30, Height = 30, Source = Tray.Picture(PillMode.Rest, Ink.Ivory, 60) } };
            var words = Parts.Stack(0, p.Text("HandsFlight", TextSize.Body, weight: FontWeights.SemiBold), p.Text("Microphone", TextSize.Body, p.Paper.Quiet));
            var state = p.Text(allowed ? "Allowed" : "Not allowed yet", TextSize.Body, allowed ? p.Paper.Ink_ : p.Paper.Quiet, allowed ? FontWeights.SemiBold : FontWeights.Normal);
            state.VerticalAlignment = VerticalAlignment.Center;
            var inner = Parts.Fill(Parts.Side(16, tile, words), state);
            inner.Margin = new Thickness(20);
            return Titled("May it hear you?", model.Ears.WhatLeaves, p.Card(inner),
                allowed ? null : p.Small("Turn the microphone on for apps in Windows Settings. This page notices by itself."));
        }

        // MARK: ears

        FrameworkElement Ears()
        {
            var e = model.Ears;
            var reason = p.Text(model.Why != "" ? model.Why : e.WhatLeaves, TextSize.Body, p.Paper.Quiet);
            var tiles = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Margin = new Thickness(-4, 0, -4, 0) };
            foreach (var kind in new[] { EarsKind.Own, EarsKind.Service, EarsKind.Off })
            {
                var k = kind;
                var title = new EarsChoice { Kind = k }.Title;
                var t = p.Text(title, TextSize.Body, k == e.Kind ? p.Paper.Ink_ : p.Paper.Quiet, FontWeights.SemiBold);
                t.HorizontalAlignment = HorizontalAlignment.Center;
                t.VerticalAlignment = VerticalAlignment.Center;
                t.Margin = new Thickness(0, 12, 0, 12);
                var b = p.Choice(p.Card(t, k == e.Kind), title, "ears", k == e.Kind, () => model.Pick(k), 16);
                b.Margin = new Thickness(4, 0, 4, 0);
                tiles.Children.Add(b);
            }
            if (e.Kind == EarsKind.Off) return Titled("How should it listen?", reason, tiles, p.Small($"Press {model.TypeKey.Shown} anywhere and type what you want done."));

            var own = e.Kind == EarsKind.Own;
            var keyName = e.KeyName;
            var (line, kind_) = model.KeyState(keyName);
            var hint = p.Small("");
            hint.VerticalAlignment = VerticalAlignment.Center;
            var test = p.Quiet("Test", model.TryEars, true, "Test the hearing");
            string Tried() => model.EarsTrial switch
            {
                Trial.Running => "Sending one second of sound.",
                Trial.Works => "It answers. You can go on.",
                Trial.Failed => model.EarsTrialError,
                _ => "Press Test to see if it answers.",
            };
            void Hint()
            {
                hint.Text = own
                    ? e.Address == "" ? "For example whisper.cpp, Speaches or LocalAI. EARS.md in the project shows how."
                        : e.Url == null ? "Use http:// for this computer and your home network, and https:// for all others." : Tried()
                    : e.Url == null ? "The address must start with https://."
                        : e.NeedsKey && !model_HasKey(e) ? "Get a key, copy it, then press Paste. It is like a password."
                        : e.Model == "" ? "Type the name of the speech model." : Tried();
                reason.Text = model.Why != "" ? model.Why : e.WhatLeaves;
                test.Visibility = model.EarsAreReady ? Visibility.Visible : Visibility.Hidden;
                test.IsEnabled = model.EarsTrial != Trial.Running;
            }
            var address = p.Field("Address", e.Address, t => { model.SetEarsAddress(t); Hint(); DrawFooter(); }, "http://localhost:8000/v1");
            Later(address);
            var language = LanguageButton();
            var name = p.Field("Model", e.Model, t => { model.SetEarsModel(t); Hint(); DrawFooter(); }, own ? "If your server needs one" : "Type its name");
            var rows = Parts.Stack(0,
                p.Row("Address", address),
                p.Row("Key", Key(line, kind_, own ? "If your server needs one" : "Not added yet", !own && e.NeedsKey, () => model.Paste(keyName, e.NeedsKey, own ? 6 : 16))),
                p.Row("Model", Parts.Fill(name, language), last: true));
            Hint();
            return Titled("How should it listen?", reason, tiles, p.Card(rows), Parts.Fill(hint, test));
        }

        bool model_HasKey(EarsChoice e) => model.KeyState(e.KeyName).kind is not (KeyLine.None or KeyLine.Bad);

        /// What a new address changes elsewhere on the page is drawn when the field is left.
        void Later(Grid field)
        {
            var box = field.Children.OfType<TextBox>().First();
            var was = box.Text;
            box.LostKeyboardFocus += (_, _) =>
            {
                if (box.Text == was) return;
                was = box.Text;
                // Another address is another service, and it may know this key or not.
                Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => { model.JudgeKey(); Draw(); }));
            };
        }

        /// Short requests are heard much better when the model does not have to guess the language.
        Button LanguageButton()
        {
            var id = model.Ears.Language;
            Button button = null!;
            button = p.Quiet(EarsChoice.LanguageName(id), () =>
            {
                var menu = new ContextMenu { PlacementTarget = button, MaxHeight = 320 };
                var mine = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
                var all = EarsChoice.Spoken.Contains(mine) || mine.Length != 2 ? EarsChoice.Spoken : EarsChoice.Spoken.Concat(new[] { mine }).ToArray();
                foreach (var l in new[] { "", mine }.Concat(all.Where(x => x != mine).OrderBy(EarsChoice.LanguageName, StringComparer.CurrentCulture)).Where(x => x == "" || all.Contains(x)))
                {
                    var choice = l;
                    var item = new System.Windows.Controls.MenuItem { Header = EarsChoice.LanguageName(l), IsChecked = l == id };
                    item.Click += (_, _) => model.SetLanguage(choice);
                    menu.Items.Add(item);
                }
                menu.IsOpen = true;
            }, underlined: true, name: "The language you speak");
            return button;
        }

        /// What the key row says, and the button that takes a key from the clipboard. A key is never shown again.
        UIElement Key(string line, KeyLine kind, string empty, bool link, Action paste)
        {
            var words = p.Text(line == "" ? empty : line, TextSize.Body, line == "" ? p.Paper.Quiet : kind == KeyLine.Bad ? p.Paper.Accent : p.Paper.Ink_);
            words.VerticalAlignment = VerticalAlignment.Center;
            // A message of two lines stays clear of the edge of its row.
            words.Margin = new Thickness(0, 6, 8, 6);
            var get = link && kind is (KeyLine.None or KeyLine.Bad) ? p.Quiet("Get a key", () => model.OpenPage("https://openrouter.ai/settings/keys"), underlined: true) : null;
            var t = p.Text("Paste", TextSize.Body, p.Paper.ButtonInk, FontWeights.SemiBold);
            var button = p.Press(t, "Paste your key", paste, 13);
            button.Background = Ink.Paint(p.Paper.ButtonGround);
            button.Padding = new Thickness(12, 1, 12, 1);
            button.VerticalAlignment = VerticalAlignment.Center;
            return Parts.Fill(words, get, button);
        }

        // MARK: brain

        FrameworkElement Brain()
        {
            var b = model.Brain;
            var (line, kind) = model.KeyState(b.KeyName);
            string Reason() => model.Brain.Url == null ? "The address must start with https://. For this computer, http:// is fine too."
                : model.Brain.NeedsKey && model.KeyState(model.Brain.KeyName).kind is (KeyLine.None or KeyLine.Bad) ? "Get a key, copy it, then press Paste. It is like a password." : "You can change this at any time.";
            var reason = p.Text(Reason(), TextSize.Body, p.Paper.Quiet);
            UIElement Big(string title, string detail, bool chosen, Action pick)
            {
                var mark = new Grid { Width = 16, Height = 16, VerticalAlignment = VerticalAlignment.Center };
                mark.Children.Add(new System.Windows.Shapes.Ellipse { Fill = Ink.Paint(chosen ? p.Paper.Accent : Colors.Transparent), Stroke = Ink.Paint(chosen ? p.Paper.Accent : p.Paper.Quiet), StrokeThickness = 1.5 });
                if (chosen) mark.Children.Add(new System.Windows.Shapes.Path { Data = Geometry.Parse("M4,8.2 L7,11 L12,5.5"), Stroke = Ink.Paint(p.Paper.Raised), StrokeThickness = 1.8 });
                var inner = Parts.Stack(4, Parts.Fill(p.Text(title, TextSize.Body, weight: FontWeights.SemiBold), mark), p.Small(detail));
                inner.Margin = new Thickness(16);
                var holder = new Border { Child = inner, MinHeight = 108 };
                return p.Choice(p.Card(holder, chosen), $"{title}. {detail}", "where", chosen, pick, 16);
            }
            var two = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Margin = new Thickness(-7, 0, -7, 0) };
            foreach (var (title, detail, cloud) in new[]
            {
                ("On this computer", "Free. What it sees stays on this computer. Needs a free app: Ollama or LM Studio.", false),
                ("In the cloud", "Quicker and smarter. You pay a company online, up to your limit.", true),
            })
            {
                var c = cloud;
                var big = (FrameworkElement)Big(title, detail, model.UsesCloud == c, () => model.UseCloud(c));
                big.Margin = new Thickness(7, 0, 7, 0);
                two.Children.Add(big);
            }
            const string other = "Other";
            var places = model.UsesCloud ? new[] { "OpenRouter" } : LocalProgram.All.Select(x => x.Name).ToArray();
            var chosenPlace = model.ShowsAddress ? other : b.Program?.Name ?? b.Name;
            var tabs = p.Tabs("app", places.Concat(new[] { other }).ToArray(), chosenPlace, n =>
            {
                if (n == other) model.UseOther();
                else if (LocalProgram.All.FirstOrDefault(x => x.Name == n) is { } program) model.Use(program);
                else model.UseOpenRouter();
            });
            var rows = new List<UIElement> { p.Row(model.UsesCloud ? "Service" : "App", tabs, !model.UsesCloud && !model.ShowsAddress) };
            if (model.ShowsAddress)
            {
                var address = p.Field("Address", b.Address, t => { model.SetAddress(t); reason.Text = Reason(); DrawFooter(); });
                Later(address);
                rows.Add(p.Row("Address", address, !model.UsesCloud));
            }
            if (model.UsesCloud) rows.Add(p.Row("Key", Key(line, kind, "Not added yet", b.IsOpenRouter, () => model.Paste(model.Brain.KeyName, model.Brain.IsOpenRouter)), last: true));
            return Titled("Where should it think?", reason, two, p.Card(Parts.Stack(0, rows.ToArray())));
        }

        // MARK: the model

        FrameworkElement Models()
        {
            if (model.Need is HandsFlight.Need.Get or HandsFlight.Need.Open) return Program(model.Need == HandsFlight.Need.Open);
            return model.IsAboutFirstModel ? First() : Choice();
        }

        /// Without its program there is no model on this computer. It is the one thing to do first.
        FrameworkElement Program(bool here)
        {
            var program = model.Brain.Program!;
            var inner = Parts.Stack(4, p.Text(program.Name, TextSize.Body, weight: FontWeights.SemiBold), p.Small(here ? "Not running yet" : "Not on this computer yet"));
            inner.Margin = new Thickness(20);
            return Titled($"First, {(here ? "open" : "get")} {program.Name}.", "It is a free app that runs the model on this computer.", p.Card(inner),
                p.Small((here ? "" : "Install it, then open it. ") + (program == LocalProgram.Ollama ? "" : "Start the server in it. ") + "This page notices by itself."));
        }

        /// The first model for this computer: what it is, how large, and how far it has come.
        UIElement FirstModel(bool hasButton)
        {
            var words = Parts.Stack(4, p.Text(BrainChoice.FirstName, TextSize.Body, weight: FontWeights.SemiBold));
            void Add(FrameworkElement e) { e.Margin = new Thickness(0, 4, 0, 0); words.Children.Add(e); }
            if (model.Fetching)
            {
                Add(p.Small(model.FetchWords));
                var bar = new ProgressBar { Height = 6, Minimum = 0, Maximum = 1, Value = model.FetchShare, BorderThickness = new Thickness(0), Background = Ink.Paint(p.Paper.Well), Foreground = Ink.Paint(p.Paper.Accent) };
                var parts = new FrameworkElementFactory(typeof(Border), "PART_Track");
                parts.SetValue(Border.BackgroundProperty, Ink.Paint(p.Paper.Well));
                parts.SetValue(Border.CornerRadiusProperty, new CornerRadius(3));
                var filled = new FrameworkElementFactory(typeof(Border), "PART_Indicator");
                filled.SetValue(Border.BackgroundProperty, Ink.Paint(p.Paper.Accent));
                filled.SetValue(Border.CornerRadiusProperty, new CornerRadius(3));
                filled.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Left);
                parts.AppendChild(filled);
                bar.Template = new ControlTemplate(typeof(ProgressBar)) { VisualTree = parts };
                AutomationProperties.SetName(bar, "Download");
                Add(bar);
            }
            else if (model.Fetched) Add(p.Small("Ready"));
            else if (model.FetchError != "") Add(p.Text(model.FetchError, TextSize.Small));
            else Add(p.Small(BrainChoice.FirstSize));
            var button = model.Fetching ? p.Quiet("Cancel", model.CancelDownload, true, "Cancel the download")
                : hasButton && !model.Fetched ? p.Quiet("Download", model.GetModel, true, $"Download {BrainChoice.FirstName}, {BrainChoice.FirstSize}") : null;
            var inner = Parts.Fill(words, button);
            inner.Margin = new Thickness(20);
            return p.Card(inner);
        }

        FrameworkElement First()
        {
            var (title, reason) = model.Fetching
                ? ("The model is on its way.", model.IsLast ? "You can close this window. The model is used as soon as it is here." : "Go on with Setup. The download continues by itself.")
                : model.Fetched ? ("The model is here.", "It does the thinking, free and only on this computer.")
                : ("May it download a model?", "The model does the thinking. It is free and stays on this computer.");
            UIElement? line = null;
            if (model.Need == HandsFlight.Need.Download)
            {
                var copy = "ollama pull " + BrainChoice.FirstModel;
                var code = new TextBox { Text = copy, IsReadOnly = true, Background = Brushes.Transparent, BorderThickness = new Thickness(0), FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = TextSize.Small.Size, Foreground = Ink.Paint(p.Paper.Ink_), VerticalAlignment = VerticalAlignment.Center };
                AutomationProperties.SetName(code, "The line");
                Button button = null!;
                button = p.Quiet("Copy", () =>
                {
                    try { Clipboard.SetText(copy); ((TextBlock)button.Content).Text = "Copied"; }
                    // Another program may hold the clipboard just now.
                    catch (System.Runtime.InteropServices.ExternalException) { }
                }, true, "Copy the line", TextSize.Small);
                var row = Parts.Fill(code, button);
                row.Margin = new Thickness(14, 0, 14, 0);
                line = Parts.Stack(8, p.Small("Or copy this line into Terminal."), new Border { Height = 34, CornerRadius = new CornerRadius(10), Background = Ink.Paint(p.Paper.Well), Child = row });
            }
            var needs = !model.Fetched && model.FirstNeeds != "" ? p.Small(model.FirstNeeds) : null;
            return Titled(title, reason, FirstModel(false), needs, line);
        }

        string Which()
        {
            var b = model.Brain;
            if (!b.IsLocal) return (b.IsOpenRouter ? "The most used are at the top. " : "") + "Prices are for about 100 steps.";
            if (b.Program is not { } program) return "The models on this computer.";
            return model.List == ModelList.Failed ? $"{program.Name} is a free app that runs models on this computer." : $"The models in {program.Name} on this computer.";
        }

        FrameworkElement Choice()
        {
            var b = model.Brain;
            var cloud = !b.IsLocal;
            var list = new Grid { MinHeight = 104 };
            var rows = new List<UIElement>();
            var searches = model.List == ModelList.Ready && (cloud || model.Models.Count > 8 || model.Search != "");
            var tabs = new ContentControl { Focusable = false, IsTabStop = false, VerticalAlignment = VerticalAlignment.Center };
            void Tabs()
            {
                tabs.Content = p.Tabs("show", new[] { "Quick", "Free", "All" }, model.Search == "" ? model.Show.ToString() : null, n =>
                {
                    model.Show = (Show)Enum.Parse(typeof(Show), n);
                    model.Search = "";
                    Draw();
                });
            }
            void Fill()
            {
                list.Children.Clear();
                void Message(string words)
                {
                    var t = p.Text(words, TextSize.Body, p.Paper.Quiet);
                    t.HorizontalAlignment = HorizontalAlignment.Center;
                    t.VerticalAlignment = VerticalAlignment.Center;
                    list.Children.Add(t);
                }
                void Failed(string why)
                {
                    var t = p.Text(why, TextSize.Body);
                    t.TextAlignment = TextAlignment.Center;
                    var again = p.Quiet("Try again", () => model.LoadModels(), true);
                    var get = b.Program is { } program ? p.Quiet("Get " + program.Name, () => model.OpenPage(program.Page), true) : null;
                    var buttons = Parts.Side(20, again, get);
                    buttons.HorizontalAlignment = HorizontalAlignment.Center;
                    var s = Parts.Stack(8, t, buttons);
                    s.Margin = new Thickness(20, 0, 20, 0);
                    s.VerticalAlignment = VerticalAlignment.Center;
                    list.Children.Add(s);
                }
                switch (model.List)
                {
                    case ModelList.Loading:
                    case ModelList.Closed: Message("Getting the list"); break;
                    case ModelList.Empty: Failed($"{b.Program?.Name ?? b.Name} has no model yet." + (cloud ? " Try again later, or use another service." : " Download one there, then try again.")); break;
                    case ModelList.Failed: Failed(model.ListError); break;
                    default:
                        if (model.Shown.Count == 0) Message("Nothing found");
                        else list.Children.Add(ModelRows(cloud));
                        break;
                }
            }
            var live = (cloud || model.CanContinue) && (model.LiveModels.Count > 0 || b.LiveModel != "");
            // With the row for watching live, the list gives up room and the rows come closer.
            var height = live ? 115.0 : 150.0;
            if (searches)
            {
                var search = p.Field("Search models", model.Search, t => { model.Search = t; Tabs(); Fill(); }, "Search");
                Tabs();
                var head = Parts.Fill(search, cloud ? tabs : null);
                head.Margin = new Thickness(20, 0, 20, 0);
                head.Height = live ? 40 : 45;
                rows.Add(head);
                rows.Add(p.Rule());
            }
            if (b.IsOpenRouter)
            {
                var words = Parts.Stack(0, p.Text("Only services that keep nothing", TextSize.Body), p.Small("What you send is not stored there. Free models usually need this off."));
                var toggle = p.Switch(words, "Only services that keep nothing", b.PrivateOnly, model.SetPrivateOnly);
                toggle.Margin = new Thickness(20, live ? 4 : 8, 20, live ? 4 : 8);
                list.Height = searches ? height : height + 46;
                rows.Add(list);
                rows.Add(p.Rule());
                rows.Add(toggle);
            }
            else
            {
                var downloads = !cloud && model.List == ModelList.Ready && (model.CanDownload && (model.Fetching || !model.CanContinue) || model.Fetched);
                list.Height = downloads ? 112 : (searches ? 208 : 240) - (live ? 52 : 0);
                rows.Add(list);
            }
            if (live)
            {
                rows.Add(p.Rule());
                rows.Add(LiveRow());
            }
            Fill();
            UIElement? below = null, extra = null;
            if (cloud) below = p.Small(model.LiveWords ?? model.Chosen);
            else if (model.List == ModelList.Ready)
            {
                if (!model.CanContinue) below = p.Small(b.IsPassedOn ? $"\u201C{b.Model}\u201D runs on somebody else\u2019s computer. Choose another one here." : "Choose a model from the list, or get this one.");
                if (model.CanDownload && (model.Fetching || !model.CanContinue)) extra = FirstModel(true);
                else if (model.Fetched) extra = FirstModel(false);
            }
            if (model.CanContinue)
            {
                var test = p.Quiet("Test", model.Try, true);
                test.IsEnabled = model.Trial != Trial.Running;
                var said = model.Trial switch { Trial.Running => "Asking one small question.", Trial.Works => "It answers. You can go on.", Trial.Failed => model.TrialError, _ => cloud || model.LiveWords != null ? model.LiveWords ?? model.Chosen : "Press Test to see if it answers." };
                var line = p.Small(said);
                line.VerticalAlignment = VerticalAlignment.Center;
                // One line in place of the note: the page has no room for two.
                below = Parts.Fill(line, test);
            }
            var all = Titled("Which model?", Which(), p.Card(Parts.Stack(0, rows.ToArray())), below, extra);
            // The words under the card take two lines then, and they must not be cut off.
            if (live)
            {
                ((FrameworkElement)((Panel)all).Children[1]).Margin = new Thickness(0, 16, 0, 0);
                if (below is FrameworkElement note) note.Margin = new Thickness(0, 10, 0, 0);
            }
            return all;
        }

        /// The switch for a model that watches the screen, and which one.
        UIElement LiveRow()
        {
            const string title = "Watch the screen live", what = "It also sees what happens between two steps.";
            var chosen = model.Brain.LiveModel;
            var offered = model.LiveModels;
            Button? which = null;
            if (chosen != "" && (offered.Count > 1 || chosen != LiveModel.Same))
            {
                // Before the list is there, only the name that was saved is known.
                var shown = offered.FirstOrDefault(m => m.Id == chosen)?.Name ?? (chosen == LiveModel.Same ? "Same model" : chosen);
                which = p.Quiet(shown, () =>
                {
                    var menu = new ContextMenu { PlacementTarget = which };
                    foreach (var m in model.LiveModels)
                    {
                        var id = m.Id;
                        var item = new System.Windows.Controls.MenuItem { Header = m.Name, IsChecked = id == chosen };
                        item.Click += (_, _) => model.WatchWith(id);
                        menu.Items.Add(item);
                    }
                    menu.IsOpen = true;
                }, underlined: true, name: "Live model");
                AutomationProperties.SetHelpText(which, shown);
                var text = (TextBlock)which.Content;
                text.TextWrapping = TextWrapping.NoWrap;
                text.TextTrimming = TextTrimming.CharacterEllipsis;
                which.MaxWidth = 170;
            }
            var toggle = p.Switch(null, title, chosen != "", on => model.WatchWith(on ? model.LiveModels.FirstOrDefault()?.Id : null));
            AutomationProperties.SetHelpText(toggle, what);
            var row = Parts.Fill(Parts.Stack(0, p.Text(title, TextSize.Body), p.Small(what)), which, toggle);
            row.Margin = new Thickness(20, 4, 20, 4);
            return row;
        }

        /// One stop for Tab; the arrows move in it.
        UIElement ModelRows(bool cloud)
        {
            var box = new ListBox
            {
                BorderThickness = new Thickness(0), Background = Brushes.Transparent, Padding = new Thickness(0, 6, 0, 6), HorizontalContentAlignment = HorizontalAlignment.Stretch,
                FocusVisualStyle = null,
            };
            ScrollViewer.SetHorizontalScrollBarVisibility(box, ScrollBarVisibility.Disabled);
            AutomationProperties.SetName(box, "Models");
            p.ThinBars(box.Resources);
            KeyboardNavigation.SetTabNavigation(box, KeyboardNavigationMode.Once);
            var shape = new FrameworkElementFactory(typeof(Border), "row");
            shape.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            shape.SetValue(Border.BorderThicknessProperty, new Thickness(2));
            shape.SetValue(Border.BorderBrushProperty, Brushes.Transparent);
            shape.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
            shape.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
            var template = new ControlTemplate(typeof(ListBoxItem)) { VisualTree = shape };
            var focused = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
            focused.Setters.Add(new Setter(Border.BorderBrushProperty, Ink.Paint(p.Paper.Accent), "row"));
            template.Triggers.Add(focused);
            foreach (var m in model.Shown)
            {
                var chosen = model.Brain.Model == m.Id;
                var dot = new System.Windows.Shapes.Ellipse { Width = 8, Height = 8, Fill = Ink.Paint(chosen ? p.Paper.Accent : Colors.Transparent), Margin = new Thickness(10, 0, 12, 0) };
                var name = p.Text(m.Shown, TextSize.Body, weight: chosen ? FontWeights.SemiBold : FontWeights.Normal);
                name.TextWrapping = TextWrapping.NoWrap;
                name.TextTrimming = TextTrimming.CharacterEllipsis;
                var line = new DockPanel { Height = 32, Margin = new Thickness(0, 0, 14, 0) };
                DockPanel.SetDock(dot, Dock.Left);
                line.Children.Add(dot);
                if (cloud)
                {
                    var price = p.Text(m.Price, TextSize.Body, p.Paper.Quiet);
                    price.Width = 70;
                    price.TextAlignment = TextAlignment.Right;
                    price.VerticalAlignment = VerticalAlignment.Center;
                    DockPanel.SetDock(price, Dock.Right);
                    line.Children.Add(price);
                    if (m.Extra is { } extra)
                    {
                        var x = p.Small(extra);
                        x.VerticalAlignment = VerticalAlignment.Center;
                        DockPanel.SetDock(x, Dock.Right);
                        line.Children.Add(x);
                    }
                }
                name.VerticalAlignment = VerticalAlignment.Center;
                line.Children.Add(name);
                var item = new ListBoxItem { Content = line, Template = template, Tag = m, IsSelected = chosen, FocusVisualStyle = null };
                AutomationProperties.SetName(item, cloud ? $"{m.Shown}, {m.Price}{(m.Extra is { } more ? ", " + more : "")}" : m.Shown);
                box.Items.Add(item);
            }
            box.SelectionChanged += (_, _) => { if (box.SelectedItem is ListBoxItem { Tag: ModelInfo m } && m.Id != model.Brain.Model) model.Choose(m); };
            box.Loaded += (_, _) => { if (box.SelectedItem != null) box.ScrollIntoView(box.SelectedItem); };
            return box;
        }

        // MARK: money

        FrameworkElement Limits()
        {
            var b = model.Brain;
            // Thinking on this computer is free; then only the hearing costs something, and that has no tasks.
            var perTask = !b.IsLocal;
            var names = (b.IsLocal ? Enumerable.Empty<string>() : new[] { b.Name }).Concat(model.Ears.Costs ? new[] { model.Ears.ServiceName } : Array.Empty<string>()).Distinct().ToList();
            var payee = names.Count == 1 ? names[0] : "the services";
            var note = p.Small("");
            void Note() => note.Text = model.Brain.LimitsMakeSense ? $"US dollars, as {payee} charges them."
                : perTask ? "The day limit must be at least as large as the task limit, and both above zero." : "The limit must be above zero.";
            UIElement Amount(string label, bool task)
            {
                var value = task ? b.UsdPerTask : b.UsdPerDay;
                var field = p.Field($"{label}, US dollars", value.ToString("0.00", CultureInfo.CurrentCulture), t =>
                {
                    model.SetLimit(task, Dollars.Read(t));
                    Note();
                    DrawFooter();
                }, size: TextSize.Large, weight: FontWeights.SemiBold);
                var dollar = p.Text("$", TextSize.Large);
                dollar.Margin = new Thickness(0, 0, 4, 0);
                var line = new DockPanel();
                DockPanel.SetDock(dollar, Dock.Left);
                line.Children.Add(dollar);
                line.Children.Add(field);
                var inner = Parts.Stack(6, p.Small(label), line);
                inner.Margin = new Thickness(20);
                return p.Card(inner);
            }
            var two = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Margin = new Thickness(-8, 0, -8, 0) };
            foreach (var (label, task) in new[] { ("For one task", true), ("For one day", false) })
            {
                if (task && !perTask) continue;
                var card = (FrameworkElement)Amount(label, task);
                card.Margin = new Thickness(8, 0, 8, 0);
                two.Children.Add(card);
            }
            Note();
            return Titled("How much may it spend?", "It stops when a limit is reached." + (model.Ears.Costs ? "" : " Simple commands cost nothing."), two, note);
        }

        // MARK: the try

        FrameworkElement Try()
        {
            var typing = model.Ears.Kind == EarsKind.Off;
            var missing = model.StillMissing;
            var blocked = missing.Any(m => m.Step == SetupStep.Microphone);
            var title = blocked ? "Almost ready." : model.HasWorked ? "It works." : typing ? "Type \u201COpen Calculator\u201D." : "Say \u201COpen Calculator\u201D.";
            var reason = blocked ? "HandsFlight can start when this is done." : model.HasWorked ? $"Press {(typing ? model.TypeKey : model.Listen).Shown} anywhere to ask for more." : "Or ask for anything else, in your own words.";
            UIElement? still = null;
            if (missing.Count > 0)
            {
                var rows = new List<UIElement>();
                foreach (var m in missing)
                {
                    var step = m.Step;
                    var words = p.Text(m.Words, TextSize.Body);
                    words.VerticalAlignment = VerticalAlignment.Center;
                    var row = Parts.Fill(words, p.Quiet(m.Action, () => model.Open(step), true, $"{m.Action}. {m.Words}"));
                    row.Margin = new Thickness(20, 13, 20, 13);
                    if (rows.Count > 0) rows.Add(p.Rule(20));
                    rows.Add(row);
                }
                still = p.Card(Parts.Stack(0, rows.ToArray()));
            }
            UIElement? card = null;
            if (!blocked)
            {
                var s = snapshot();
                var inside = new StackPanel { Margin = new Thickness(24), VerticalAlignment = VerticalAlignment.Center };
                void Large(string words, Color? colour = null)
                {
                    var t = p.Text(words, TextSize.Large, colour, FontWeights.Medium);
                    t.MaxHeight = TextSize.Large.Line * 3;
                    t.TextTrimming = TextTrimming.CharacterEllipsis;
                    inside.Children.Add(t);
                }
                Button Start(bool again)
                {
                    var words = typing ? "Type a request" : again ? "Try again" : "Start listening";
                    var act = typing ? type : listen;
                    var b = model.HasWorked ? p.Quiet(words, act, true) : p.Main(words, act);
                    b.HorizontalAlignment = HorizontalAlignment.Left;
                    b.IsDefault = !model.HasWorked;
                    return b;
                }
                var (trouble, on) = Trouble(s);
                var idle = s.Phase == Phase.Idle && s.StartedAt == null;
                if (trouble != null)
                {
                    inside.Children.Add(p.Text(SetupWords.Here(trouble), TextSize.Body));
                    var page = model.PageFor(trouble);
                    FrameworkElement below;
                    if (page is { } where && where != SetupStep.Welcome)
                    {
                        var fix = p.Main(SetupWords.Action(where), () => model.Open(where));
                        fix.IsDefault = true;
                        below = Parts.Side(20, fix, p.Quiet("Try again", typing ? type : listen));
                    }
                    else if (on && !typing) below = p.Text("Listening. Say it again when you like.", TextSize.Body, p.Paper.Quiet);
                    else below = Start(true);
                    below.Margin = new Thickness(0, 16, 0, 0);
                    inside.Children.Add(below);
                }
                else if (s.Opening) Large("Speak now. Still getting ready.", p.Paper.Quiet);
                else if (s.Phase == Phase.Off || (s.Deaf && idle && s.Heard == "")) inside.Children.Add(Start(false));
                else if (s.Heard == "")
                {
                    if (s.Deaf || s.Phase is not (Phase.Idle or Phase.Hearing)) Large(s.Caption == "" ? "Working" : s.Caption);
                    else Large(typing ? "Ready" : "Listening", p.Paper.Quiet);
                }
                else
                {
                    Large(s.Heard);
                    if (s.Caption != "") { var c = p.Text(s.Caption, TextSize.Body, p.Paper.Quiet); c.Margin = new Thickness(0, 6, 0, 0); inside.Children.Add(c); }
                }
                card = p.Card(new Border { MinHeight = 150, Child = inside });
            }
            return Titled(title, reason, still, card);
        }

        /// What went wrong, and whether it still listens, so that there is nothing to start again.
        static (string?, bool) Trouble(Snapshot s)
        {
            var idle = s.Phase == Phase.Idle && s.StartedAt == null;
            if (s.Problem != "" && (idle || s.Phase == Phase.Failed)) return (s.Problem, s.Phase == Phase.Idle && !s.Deaf);
            return s.Phase == Phase.Failed ? ("Something went wrong. Try again.", false) : (null, false);
        }

        // MARK: the pages beside the steps

        FrameworkElement Privacy()
        {
            var facts = new PrivacyFacts(model.Brain, model.Ears);
            var all = new StackPanel { Margin = new Thickness(0, 0, 12, 24) };
            void Part(string title, List<string> lines)
            {
                var head = p.Header(title);
                head.Margin = new Thickness(0, all.Children.Count > 0 ? 30 : 0, 0, 8);
                all.Children.Add(head);
                all.Children.Add(Parts.Stack(12, lines.Select(l => (UIElement)p.Text(l, TextSize.Body)).ToArray()));
            }
            Part("What leaves this computer", facts.Leaves);
            Part("What is never read or sent", facts.Never);
            Part("What stays here", facts.Stays);
            var rule = p.Rule();
            rule.Margin = new Thickness(0, 32, 0, 10);
            all.Children.Add(rule);
            var notice = File.Exists(NoticeFile) ? p.Quiet("Acknowledgements", () => model.Aside = SetupModel.Page.Notice, size: TextSize.Small) : null;
            var support = p.Quiet("Support HandsFlight", () => model.OpenPage(SupportPage), size: TextSize.Small);
            AutomationProperties.SetHelpText(support, "Opens a page in your browser");
            var made = p.Small("Made by Rosa Synthesiz");
            made.VerticalAlignment = VerticalAlignment.Center;
            all.Children.Add(Parts.Fill(Parts.Side(20, notice, support), made));
            var scroll = p.Scroll(all);
            // The keyboard can scroll it.
            scroll.Focusable = true;
            AutomationProperties.SetName(scroll, "Privacy");
            scroll.OpacityMask = new LinearGradientBrush(new GradientStopCollection { new(Colors.Black, 0), new(Colors.Black, 0.93), new(Colors.Transparent, 1) }, 90);
            return scroll;
        }

        /// The tasks that run again without a model.
        FrameworkElement Jobs()
        {
            var jobs = model.Jobs;
            var all = new DockPanel();
            var head = Titled("Tasks it knows by heart.", jobs is { Count: 0 }
                ? "When a task has worked, click the bookmark beside it, or say \u201Cremember that\u201D."
                : "Say or type one of these again, and it runs at once, without a model.");
            DockPanel.SetDock(head, Dock.Top);
            all.Children.Add(head);
            if (model.JobNote != "")
            {
                var note = p.Small(model.JobNote);
                note.Margin = new Thickness(0, 10, 0, 0);
                DockPanel.SetDock(note, Dock.Bottom);
                all.Children.Add(note);
            }
            if (jobs is not { Count: > 0 })
            {
                FrameworkElement empty;
                if (jobs == null) empty = p.Small(model.JobNote == "" ? "Getting the list" : "");
                else
                {
                    var words = p.Text("The next time you ask for the same, it runs at once, without a model.", TextSize.Body, p.Paper.Quiet);
                    words.Margin = new Thickness(20);
                    empty = p.Card(words);
                }
                empty.Margin = new Thickness(0, 28, 0, 0);
                empty.VerticalAlignment = VerticalAlignment.Top;
                all.Children.Add(empty);
                return all;
            }
            var rows = new List<UIElement>();
            foreach (var job in jobs)
            {
                if (rows.Count > 0) rows.Add(p.Rule(20));
                rows.Add(JobRow(job));
            }
            var card = p.Card(Parts.Stack(0, rows.ToArray()));
            // Room inside the scrolled part for the card's shadow.
            card.Margin = new Thickness(24, 8, 24, 24);
            card.VerticalAlignment = VerticalAlignment.Top;
            var scroll = p.Scroll(card);
            scroll.Margin = new Thickness(-24, 20, -24, 0);
            scroll.OpacityMask = new LinearGradientBrush(new GradientStopCollection { new(Colors.Black, 0), new(Colors.Black, 0.93), new(Colors.Transparent, 1) }, 90);
            all.Children.Add(scroll);
            return all;
        }

        UIElement JobRow(Job job)
        {
            var words = p.Text(job.Words, TextSize.Body);
            words.MaxHeight = TextSize.Body.Line * 2;
            words.TextTrimming = TextTrimming.CharacterEllipsis;
            var text = Parts.Stack(0, words, p.Small(job.About));
            text.VerticalAlignment = VerticalAlignment.Center;
            var mark = new TextBlock { Text = "\uE8BB", FontFamily = Letters.Icons, FontSize = 11, Foreground = Ink.Paint(p.Paper.Quiet), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            var box = new Grid { Width = 32, Height = 32 };
            box.Children.Add(mark);
            var remove = p.Press(box, $"Remove \u201C{job.Words}\u201D", () => model.Forget(job));
            remove.ToolTip = "Remove";
            remove.VerticalAlignment = VerticalAlignment.Center;
            var row = Parts.Fill(text, remove);
            row.Margin = new Thickness(20, 10, 10, 10);
            return row;
        }

        FrameworkElement Notice()
        {
            var text = "";
            try { text = File.ReadAllText(NoticeFile); }
            catch (IOException) { }
            var head = p.Header("Acknowledgements");
            head.Margin = new Thickness(0, 0, 0, 14);
            var d = new DockPanel();
            DockPanel.SetDock(head, Dock.Top);
            d.Children.Add(head);
            var scroll = p.Scroll(p.Small(text));
            scroll.Focusable = true;
            d.Children.Add(scroll);
            return d;
        }

        FrameworkElement Shortcuts()
        {
            UIElement Row(string label, SetupModel.Slot slot, HotKey key)
            {
                var recording = model.Recording == slot;
                var line = Parts.Fill(p.Text(label, TextSize.Body), p.Text(recording ? "Press keys" : key.Shown, TextSize.Body, recording ? p.Paper.Accent : p.Paper.Ink_, FontWeights.SemiBold));
                line.Margin = new Thickness(20, 0, 20, 0);
                var holder = new Border { Height = 54, Child = line };
                ((FrameworkElement)line).VerticalAlignment = VerticalAlignment.Center;
                var b = p.Press(holder, $"{label}, {key.Shown}", () => model.Record(slot), 12);
                AutomationProperties.SetHelpText(b, "Press to change");
                return b;
            }
            var note = model.Recording != null && model.KeyNote == "" ? "Esc keeps the old one." : model.TakenNote;
            return Titled("Three shortcuts, from anywhere.", "Click one, then press the keys you want.",
                p.Card(Parts.Stack(0, Row("Listening on or off", SetupModel.Slot.Listen, model.Listen), p.Rule(20), Row("Type a request", SetupModel.Slot.Type, model.TypeKey), p.Rule(20), Row("Stop the task", SetupModel.Slot.Stop, model.Stop))),
                p.Small(note == "" ? " " : note));
        }
    }

    /// One thing for a screen reader, however many parts it is drawn from.
    sealed class Picture : Border
    {
        protected override System.Windows.Automation.Peers.AutomationPeer OnCreateAutomationPeer() => new Peer(this);
        sealed class Peer : System.Windows.Automation.Peers.FrameworkElementAutomationPeer
        {
            public Peer(FrameworkElement owner) : base(owner) { }
            protected override System.Windows.Automation.Peers.AutomationControlType GetAutomationControlTypeCore() => System.Windows.Automation.Peers.AutomationControlType.Image;
            protected override bool IsControlElementCore() => true;
            protected override List<System.Windows.Automation.Peers.AutomationPeer> GetChildrenCore() => new();
        }
    }
}
