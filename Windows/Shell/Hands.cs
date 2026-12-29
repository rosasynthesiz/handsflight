using System;
using System.Collections.Generic;
using System.Threading;

namespace HandsFlight
{
    /// Mouse and keyboard events, and the block that a stop puts in front of them.
    sealed unsafe class Hands
    {
        /// Our own events carry this, so that they never count as the person's hand.
        public static readonly IntPtr Mark = (IntPtr)0x48464C54;

        const uint Mouse = 0, Keyboard = 1;
        const uint Move = 1, LeftDown = 2, LeftUp = 4, RightDown = 8, RightUp = 16, MiddleDown = 32, MiddleUp = 64, Wheel = 0x800, SideWheel = 0x1000, WholeDesktop = 0x4000, Absolute = 0x8000;
        const uint Extended = 1, KeyUp = 2, Unicode = 4;

        /// Stops so far, and the number of stops for which input is allowed. Both differ from the moment on that a stop is asked for,
        /// without a lock, so the hook that hears Esc never has to wait for an event that is going out and waits for the hook itself.
        int stops, allowed;

        /// Checking for a stop and sending happen under this one lock. Whoever holds it after a stop knows that nothing more goes out.
        readonly object door = new();
        readonly List<Held> held = new();
        double heldSince;

        readonly struct Held
        {
            public readonly INPUT Up;
            public Held(INPUT up) { Up = up; }
            public bool Is(INPUT o) => Up.type == o.type && (o.type == Mouse
                ? Up.mi.dwFlags == o.mi.dwFlags
                : Up.ki.wVk == o.ki.wVk && (o.ki.wVk != 0 || Up.ki.wScan == o.ki.wScan));
        }

        /// The time of the last event that went out, for tests.
        public double LastEvent { get; private set; }

        public bool Blocked => Volatile.Read(ref allowed) != Volatile.Read(ref stops);

        /// Blocks from this moment on and never waits. `LetGo` has to follow, on another thread than the hook's.
        public int Block() => Interlocked.Increment(ref stops);

        /// Lets go of all that is held. When it returns after a `Block`, no event goes out any more.
        public void LetGo()
        {
            lock (door)
            {
                for (var i = held.Count - 1; i >= 0; i--) Post(held[i].Up);
                held.Clear();
            }
        }

        public void Release()
        {
            Volatile.Write(ref allowed, -1);
            LetGo();
        }

        /// Only when the core has seen every stop. One that is still on its way to the core wins.
        public void Resume(int seen) { if (seen == Volatile.Read(ref stops)) Volatile.Write(ref allowed, seen); }

        /// Something is held down for longer than any step of ours needs.
        public bool HoldsSince(double before) { lock (door) return held.Count > 0 && heldSince < before; }

        /// Where the events go, and which window takes keys. Other ones for tests, which press nothing.
        internal Action<INPUT[]>? Sink;
        internal Func<IntPtr> Focus = Desk.TakesKeys;

        /// Waits until the window has taken the keys so far. False when it had no time for that in this many milliseconds.
        internal Func<int, bool> Taken = Desk.TakesUp;
        /// How long one piece of a text waits for a busy window in all. A window that did not answer in that time is not waited for again
        /// until it does: whatever the core sends next stands in line behind this.
        const int Patience = 400;
        IntPtr? silent;

        /// Whether a press at this point arrives in this window, or in a menu of it that the core knows.
        public Func<IntPtr, int, int, bool> Hits = Desk.IsAt;
        /// Whether what lies at this point is what the core was told about it. For the end of a drag.
        public Func<int, int, bool> IsAsTold = (_, _) => true;
        /// Whether our own pill lies at this point, and what makes it let the pointer through for a moment. What we press for the person is for the window below it.
        internal Func<int, int, bool> IsOurs = (_, _) => false;
        internal Action StepAside = () => { };
        /// Where the button went down, and whether the mouse has moved with it since.
        (int x, int y) began;
        bool dragged;
        public const string Moved = "moved", Stopped = "Stopped.";

        /// What kept the events from going out, or nil. `letters`: how many letters of a text were written before that.
        /// `window`: the one that the rules have looked at. Every press looks once more, right before it goes out, whether it still arrives there.
        public string? Input(List<object?> events, IntPtr? window, out int letters)
        {
            letters = 0;
            // Not behind the door: the thread of the pill may be waiting there itself.
            if (!Blocked && events.Exists(item => item is Obj e && e.Text("t") is "down" or "up" or "scroll" && e.Point("at") is { } p && IsOurs(p.x, p.y))) StepAside();
            var first = true;
            foreach (var item in events)
            {
                if (item is not Obj e) continue;
                lock (door)
                {
                    if (Blocked) return Stopped;
                    // Without a window nobody could check where it arrives.
                    if (window == null && Presses(e)) { LetGo(); return Moved; }
                    // The keys of a shortcut belong together: the first of them can already have changed the window.
                    var fresh = first || !held.Exists(h => h.Up.type == Keyboard);
                    first = false;
                    if (Do(e, fresh ? window : null, window, ref letters)) continue;
                    // The rest is not sent, so nobody would let go of what is down.
                    LetGo();
                    return Blocked ? Stopped : Moved;
                }
            }
            return null;
        }

        /// Which keys the person's keyboard has for a letter, or nil. Another one for tests, which know no keyboard.
        internal Func<char, (int vk, bool shift, bool altGr, bool accent)?> Strokes = c => Keys.SomethingIsHeld ? null : Keys.Typed(c, Keys.Layout(), Keys.CapsLock);
        /// What the last letter that went out as a key still holds down.
        readonly Stack<INPUT> pressed = new();

        /// Presses a letter as a person does, for programs that look at the key and not at the letter, such as Blender and games.
        void Press((int vk, bool shift, bool altGr, bool accent) k)
        {
            const int Shift = 0x10, RightAlt = 0xA5, Space = 0x20;
            var with = new List<int>();
            if (k.shift) with.Add(Shift);
            // Windows itself adds the Ctrl that belongs to AltGr.
            if (k.altGr) with.Add(RightAlt);
            foreach (var vk in with) Down(vk);
            Down(k.vk);
            if (!k.accent) return;
            for (; pressed.Count > 0; pressed.Pop()) { Post(pressed.Peek()); Forget(pressed.Peek()); }
            Down(Space);

            void Down(int vk) { Post(Key(vk, true)); Hold(Key(vk, false)); pressed.Push(Key(vk, false)); }
        }

        /// What we do not hold is not let go either: in a menu that has come up meanwhile, letting go alone chooses something.
        bool Holds(INPUT up) => held.Exists(h => h.Is(up));

        bool TakesKeys(IntPtr? window) => window is not { } w || Focus() == w;

        static bool Presses(Obj e) => e.Text("t") switch { "down" => true, "key" or "text" => e.Flag("down"), _ => false };

        /// False when the window is another one by now, and then this event is not sent. `keys`: the window to look for before a key.
        bool Do(Obj e, IntPtr? keys, IntPtr? window, ref int letters)
        {
            var at = e.Point("at");
            switch (e.Text("t"))
            {
                case "move":
                case "drag":
                    if (at != null) Post(MoveTo(at.Value));
                    dragged |= e.Text("t") == "drag";
                    break;
                case "down":
                    if (window is { } w)
                    {
                        if (at == null && Native.GetCursorPos(out var here)) at = (here.x, here.y);
                        if (at is not { } spot || !Hits(w, spot.x, spot.y)) return false;
                    }
                    // Together, so that nothing comes between the way there and the press.
                    if (at != null) Post(MoveTo(at.Value), Button(e.Text("b"), true)); else Post(Button(e.Text("b"), true));
                    if (at != null) began = at.Value;
                    dragged = false;
                    Hold(Button(e.Text("b"), false));
                    break;
                case "up":
                    if (!Holds(Button(e.Text("b"), false))) break;
                    // Something else lies there by now, and the thing would fall into it. Back where it came from, it falls on itself.
                    if (window is { } own && dragged && at is { } end && !Hits(own, end.x, end.y) && !IsAsTold(end.x, end.y)) { Post(MoveTo(began)); return false; }
                    if (at != null) Post(MoveTo(at.Value));
                    Post(Button(e.Text("b"), false));
                    Forget(Button(e.Text("b"), false));
                    break;
                case "scroll":
                    // The wheel turns whatever is under the pointer.
                    if (at != null && !(Native.GetCursorPos(out var p) && p.x == at.Value.x && p.y == at.Value.y)) Post(MoveTo(at.Value));
                    var by = e.Point("by") ?? (0, 0);
                    if (by.y != 0) Post(Turn(Wheel, by.y));
                    // On the wire left is positive, for Windows right is.
                    if (by.x != 0) Post(Turn(SideWheel, -by.x));
                    break;
                case "key":
                    var vk = e.Int("vk");
                    if (vk is <= 0 or > 254) break;
                    if (e.Flag("down")) { var key = Key(vk, true); if (!TakesKeys(keys)) return false; Post(key); Hold(Key(vk, false)); }
                    else if (Holds(Key(vk, false))) { Post(Key(vk, false)); Forget(Key(vk, false)); }
                    break;
                case "text":
                    // The last letter is let go by the message that follows; programs take one that is held for several.
                    // Some look up which letter it is only when they get to it, and then all that are waiting become the newest one: in a
                    // Notepad that had just opened, "morning" was "ggggggg". So each letter waits until the one before is taken.
                    var s = e.Text("s");
                    var enough = Clock.Now + (silent != null && silent == window ? 0 : Patience / 1000.0);
                    var waits = true;
                    for (var i = 0; i < s.Length; i++)
                    {
                        if (waits && e.Flag("down") && !(i > 0 && char.IsLowSurrogate(s[i])))
                        {
                            var taken = false;
                            while (!Blocked && !(taken = Taken(20)) && Clock.Now < enough) { }
                            waits = taken;
                            if (taken && silent != null) enough = Clock.Now + Patience / 1000.0;
                            silent = taken ? null : window;
                        }
                        var last = i == s.Length - 1;
                        if (e.Flag("down"))
                        {
                            // A window can come to the front in the middle of a word, and a stop can come when Windows has dropped our
                            // watch on the keyboard. The two halves of one letter stay together.
                            if (!(i > 0 && char.IsLowSurrogate(s[i])) && (Blocked || !TakesKeys(window))) return false;
                            letters++;
                            if (e.Flag("key") && s.Length == 1 && Strokes(s[i]) is { } keysOfIt) { Press(keysOfIt); continue; }
                            Post(Letter(s[i], true));
                            if (last) Hold(Letter(s[i], false)); else Post(Letter(s[i], false));
                        }
                        else if (last)
                        {
                            if (Holds(Letter(s[i], false))) { Post(Letter(s[i], false)); Forget(Letter(s[i], false)); }
                            for (; pressed.Count > 0; pressed.Pop()) if (Holds(pressed.Peek())) { Post(pressed.Peek()); Forget(pressed.Peek()); }
                        }
                    }
                    break;
            }
            return true;
        }

        void Hold(INPUT up) { if (held.Count == 0) heldSince = Clock.Now; if (!held.Exists(h => h.Is(up))) held.Add(new Held(up)); }
        void Forget(INPUT up) => held.RemoveAll(h => h.Is(up));

        void Post(params INPUT[] events)
        {
            for (var i = 0; i < events.Length; i++) if (events[i].type == Mouse) events[i].mi.dwExtraInfo = Mark; else events[i].ki.dwExtraInfo = Mark;
            LastEvent = Clock.Now;
            if (Sink != null) Sink(events);
            // Windows takes none while another program holds all input for a moment.
            else fixed (INPUT* e = events)
                for (int sent = 0, tries = 0; sent < events.Length && tries < 5; tries++)
                {
                    if (tries > 0) System.Threading.Thread.Sleep(2);
                    sent += (int)Native.SendInput((uint)(events.Length - sent), e + sent, sizeof(INPUT));
                }
            LastEvent = Clock.Now;
        }

        /// Windows lets a program come to the front only when the last input came from it. A move by nothing is such an input.
        public bool Nudge()
        {
            lock (door)
            {
                if (Blocked) return false;
                Post(new INPUT { type = Mouse, mi = { dwFlags = Move } });
                return true;
            }
        }

        // MARK: one event

        static INPUT MoveTo((int x, int y) p)
        {
            // All screens together, which begin left of or above zero when a second screen stands there.
            int left = Native.GetSystemMetrics(76), top = Native.GetSystemMetrics(77), width = Native.GetSystemMetrics(78), height = Native.GetSystemMetrics(79);
            return new INPUT { type = Mouse, mi = { dx = Scaled(p.x - left, width), dy = Scaled(p.y - top, height), dwFlags = Move | Absolute | WholeDesktop } };
        }

        /// Windows wants 0 to 65535 for the whole width. The middle of the pixel survives its rounding in both directions.
        internal static int Scaled(int at, int size)
        {
            size = Math.Max(size, 1);
            at = Math.Min(Math.Max(at, 0), size - 1);
            return (int)((2L * at + 1) * 65536 / (2L * size));
        }

        static INPUT Button(string name, bool down)
        {
            // Windows swaps the buttons of a left-handed mouse behind us, so we swap them back.
            var right = name == "right" != (Native.GetSystemMetrics(23) != 0 && name != "middle");
            var flags = name == "middle" ? (down ? MiddleDown : MiddleUp) : right ? (down ? RightDown : RightUp) : (down ? LeftDown : LeftUp);
            return new INPUT { type = Mouse, mi = { dwFlags = flags } };
        }

        static INPUT Turn(uint wheel, int pixels) => new() { type = Mouse, mi = { mouseData = WheelUnits(pixels), dwFlags = wheel } };

        internal static int WheelUnits(int pixels) => (int)Math.Round(pixels * 1.2, MidpointRounding.AwayFromZero);

        static INPUT Key(int vk, bool down)
        {
            var scan = Native.MapVirtualKeyEx((uint)vk, 0, Keys.Layout());
            return new INPUT { type = Keyboard, ki = { wVk = (ushort)vk, wScan = (ushort)scan, dwFlags = (Keys.IsExtended(vk) ? Extended : 0) | (down ? 0 : KeyUp) } };
        }

        static INPUT Letter(char c, bool down) => new() { type = Keyboard, ki = { wScan = c, dwFlags = Unicode | (down ? 0 : KeyUp) } };
    }
}
