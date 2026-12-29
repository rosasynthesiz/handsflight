using System;
using System.Collections.Concurrent;
using System.Threading;

namespace HandsFlight
{
    /// What one thread needs to read controls.
    sealed class Reader
    {
        public readonly IUIAutomation2 Uia = HandsFlight.Uia.Create();
        /// All that we want to know of a control, except its value: that may only be asked for once it is known to be no secret.
        public readonly IUIAutomationCacheRequest All;
        public readonly IUIAutomationCondition View;
        public readonly IUIAutomationTreeWalker Up;
        /// Goes up to the page around a control.
        readonly IUIAutomationTreeWalker pages;
        readonly IUIAutomationCacheRequest typeOnly;
        /// Goes up to the next dialog, window or, last of all, the desktop. When nothing fits, Windows says only that it failed.
        readonly IUIAutomationTreeWalker dialogs;
        readonly IUIAutomationCacheRequest dialogOnly;

        static readonly int[] wanted =
        {
            HandsFlight.Uia.Name, HandsFlight.Uia.ControlType, HandsFlight.Uia.BoundingRectangle, HandsFlight.Uia.IsEnabled, HandsFlight.Uia.HasKeyboardFocus, HandsFlight.Uia.IsKeyboardFocusable,
            HandsFlight.Uia.IsPassword, HandsFlight.Uia.IsOffscreen, HandsFlight.Uia.AutomationId, HandsFlight.Uia.ClassName, HandsFlight.Uia.HelpText, HandsFlight.Uia.AcceleratorKey,
            HandsFlight.Uia.LocalizedControlType, HandsFlight.Uia.FrameworkId, HandsFlight.Uia.NativeWindowHandle, HandsFlight.Uia.AriaRole, HandsFlight.Uia.AriaProperties,
            HandsFlight.Uia.HasInvoke, HandsFlight.Uia.HasSelectionItem, HandsFlight.Uia.HasExpandCollapse, HandsFlight.Uia.HasValue, HandsFlight.Uia.HasText, HandsFlight.Uia.HasToggle,
            HandsFlight.Uia.HasRangeValue, HandsFlight.Uia.ValueIsReadOnly, HandsFlight.Uia.ToggleState, HandsFlight.Uia.ExpandState, HandsFlight.Uia.IsSelected, HandsFlight.Uia.RangeValue,
        };

        static readonly object one = new();

        /// Windows refuses when several threads begin at the same moment, and right after signing in, so they begin one after the other and try again.
        public static Reader Begin()
        {
            while (true)
            {
                try { lock (one) return new Reader(); } catch (System.Runtime.InteropServices.COMException) { }
                Thread.Sleep(200);
            }
        }

        Reader()
        {
            System.Runtime.InteropServices.Marshal.ThrowExceptionForHR(Uia.CreateCacheRequest(out All));
            foreach (var p in wanted) All.AddProperty(p);
            Uia.get_ControlViewCondition(out View);
            Uia.get_ControlViewWalker(out Up);
            Uia.CreateCacheRequest(out dialogOnly);
            dialogOnly.AddProperty(HandsFlight.Uia.IsModal);
            Uia.CreatePropertyCondition(HandsFlight.Uia.ControlType, HandsFlight.Uia.Window, out var window);
            Uia.CreatePropertyCondition(HandsFlight.Uia.ClassName, "#32769", out var desktop);
            Uia.CreateOrCondition(window, desktop, out var stops);
            // Windows before 2018 does not know this one.
            if (dialogOnly.AddProperty(HandsFlight.Uia.IsDialog) == 0 && Uia.CreatePropertyCondition(HandsFlight.Uia.IsDialog, true, out var dialog) == 0) Uia.CreateOrCondition(stops, dialog, out stops);
            Uia.CreateTreeWalker(stops, out dialogs);
            Uia.CreateCacheRequest(out typeOnly);
            typeOnly.AddProperty(HandsFlight.Uia.ControlType);
            Uia.CreatePropertyCondition(HandsFlight.Uia.ControlType, HandsFlight.Uia.Document, out var document);
            Uia.CreateOrCondition(document, desktop, out var ends);
            Uia.CreateTreeWalker(ends, out pages);
            // The very first questions of a process take a fifth of a second. Nobody waits for these.
            Uia.GetRootElement(out _);
            Uia.GetFocusedElementBuildCache(All, out _);
        }

        /// Whether something around this control, or itself, calls itself a dialog. One question, however deep it lies. True when nobody can say.
        public bool IsInDialog(IUIAutomationElement e)
        {
            if (dialogs.NormalizeElementBuildCache(e, dialogOnly, out var around) != 0 || around == null) return true;
            bool Has(int p) => around.GetCachedPropertyValue(p, out var x) == 0 && x is true;
            return Has(HandsFlight.Uia.IsDialog) || Has(HandsFlight.Uia.IsModal);
        }

        /// Whether a control of a browser is its own and not one of the page. False when nobody can say.
        public bool IsOutsideOfPages(IUIAutomationElement e) =>
            pages.NormalizeElementBuildCache(e, typeOnly, out var around) == 0 && around != null && around.get_CachedControlType(out var type) == 0 && type != HandsFlight.Uia.Document;
    }

    /// A thread that asks other programs. When one of them hangs, the thread is left behind and a new one takes its place,
    /// so a hanging program never holds up more than the question about itself.
    sealed class Lane : Lane<Reader> { public Lane(string name) : base(name, Reader.Begin, ApartmentState.MTA) { } }

    /// `R`: what the thread needs for its questions. It is made there and never leaves it.
    class Lane<R>
    {
        /// So many left behind mean that everything hangs.
        const int MostStuck = 8;

        sealed class Worker
        {
            public readonly BlockingCollection<Action<R>> Jobs = new();
            public volatile bool Busy;
        }

        readonly string name;
        readonly Func<R> make;
        readonly ApartmentState apartment;
        Worker worker;
        /// Made as soon as an answer is late, because a new thread needs a while before it can ask: that must not come out of the time of the
        /// next question. When the late one ends after all, it goes on and this one waits.
        Worker? spare;
        int stuck;

        public Lane(string name, Func<R> make, ApartmentState apartment) { this.name = name; this.make = make; this.apartment = apartment; worker = Begin(); }

        Worker Begin()
        {
            var w = new Worker();
            var t = new Thread(() =>
            {
                var reader = make();
                foreach (var job in w.Jobs.GetConsumingEnumerable()) job(reader);
            }) { IsBackground = true, Name = name, Priority = ThreadPriority.AboveNormal };
            t.SetApartmentState(apartment);
            t.Start();
            return w;
        }

        /// Starts something that a later `Run` waits for. `work` has to end by itself and to handle what goes wrong.
        public bool Begin(Action<R> work) { if (worker.Busy) return false; worker.Jobs.Add(work); return true; }

        /// False when the answer took too long. The work may still go on then, and what it finds is for nobody. One caller at a time.
        public bool Run<T>(double seconds, Func<R, T> work, out T result)
        {
            result = default!;
            if (seconds <= 0) return false;
            if (worker.Busy)
            {
                if (Volatile.Read(ref stuck) >= MostStuck) return false;
                Interlocked.Increment(ref stuck);
                worker.Jobs.Add(_ => Interlocked.Decrement(ref stuck));
                worker.Jobs.CompleteAdding();
                worker = spare ?? Begin();
                spare = null;
            }
            var mine = worker;
            var gate = new object();
            var done = false;
            T found = default!;
            Exception? problem = null;
            mine.Busy = true;
            mine.Jobs.Add(r =>
            {
                T now = default!;
                Exception? e = null;
                try { now = work(r); } catch (Exception x) { e = x; }
                lock (gate) { found = now; problem = e; mine.Busy = false; done = true; Monitor.PulseAll(gate); }
            });
            var end = Clock.Now + seconds;
            lock (gate)
                while (!done)
                {
                    var left = (int)Math.Ceiling((end - Clock.Now) * 1000);
                    if (left <= 0) { spare ??= Begin(); return false; }
                    Monitor.Wait(gate, left);
                }
            // A control that dies while we read it is no fault of ours.
            if (problem is System.Runtime.InteropServices.COMException or InvalidCastException) return false;
            if (problem != null) throw new InvalidOperationException("reading controls", problem);
            result = found;
            return true;
        }
    }
}
