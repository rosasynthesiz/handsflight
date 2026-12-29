using System;
using System.Collections.Concurrent;
using System.Threading;

namespace HandsFlight
{
    enum Sort { Key, Button, Wheel, Move }

    /// What one input event means. `Far` counts only for moves.
    readonly struct Touch
    {
        public readonly string Did;
        public readonly double Far;
        public readonly bool EscapeTwice;
        public Touch(string did, double far = 0, bool escapeTwice = false) { Did = did; Far = far; EscapeTwice = escapeTwice; }
    }

    /// Decides what one input event means, as on the Mac. Keeps times and distances, never which keys were pressed.
    struct Judge
    {
        /// Mouse travel that counts as the person's hand rather than desk vibration, in pixels of a screen without scaling.
        const double TravelThreshold = 12;
        /// The threshold has to be reached in this time. A worn sensor drifts for ever, but slowly.
        const double TravelTime = 0.5;
        /// A pause this long starts a new movement.
        const double TravelGap = 0.3;
        const double TouchEvery = 0.3;
        const double EscapeWindow = 1.0;
        public const int Escape = 0x1B;

        /// The movement that is going on: its last piece since `since`, all of it, and what was told of it.
        double dx, dy, since, far, told, lastMove, lastTold, lastTouch, lastEscape;

        public static Judge New() => new() { lastMove = double.NegativeInfinity, lastTold = double.NegativeInfinity, lastTouch = double.NegativeInfinity, lastEscape = double.NegativeInfinity };

        /// `x`, `y`: how far the hand moved the mouse. The pointer itself also jumps when we or a program put it somewhere.
        /// `scale`: how many of these pixels are one on a screen without scaling, so that a hand counts the same everywhere.
        public Touch? Of(Sort sort, bool ours, double now, int key = 0, bool repeated = false, double x = 0, double y = 0, double scale = 1)
        {
            if (ours) return null;
            if (sort == Sort.Move) return Moved(x / scale, y / scale, now);
            var twice = false;
            if (sort == Sort.Key && key == Escape && !repeated)
            {
                twice = now - lastEscape <= EscapeWindow;
                lastEscape = twice ? double.NegativeInfinity : now;
            }
            var tell = now - lastTouch >= TouchEvery;
            if (tell) lastTouch = now;
            var did = sort == Sort.Key ? "key" : sort == Sort.Wheel ? "scroll" : "click";
            return tell || twice ? new Touch(tell ? did : "", 0, twice) : null;
        }

        /// Tells of a movement at once, again each time it has gone twice as far, and as long as it goes on.
        Touch? Moved(double x, double y, double now)
        {
            if (now - lastMove > TravelGap) { dx = dy = far = told = 0; since = now; }
            lastMove = now;
            if (now - since > TravelTime) { dx = dy = 0; since = now; }
            dx += x;
            dy += y;
            var went = Math.Sqrt(dx * dx + dy * dy);
            if (went < TravelThreshold) return null;
            far += went;
            dx = dy = 0;
            since = now;
            if (far < told * 2 && now - lastTold < TouchEvery) return null;
            told = far;
            lastTold = now;
            return new Touch("move", far);
        }
    }

    /// Sees every key, click and move before the programs do. The hooks only look, except for our own events after a stop.
    sealed unsafe class Person : IDisposable
    {
        const int KeyHook = 13, MouseHook = 14;
        const uint KeyDown = 0x100, SysKeyDown = 0x104, MouseMove = 0x200, MouseWheel = 0x20A, MouseSideWheel = 0x20E;
        const uint LeftDown = 0x201, LeftUp = 0x202, RightDown = 0x204, RightUp = 0x205, MiddleDown = 0x207, MiddleUp = 0x208, SideDown = 0x20B, SideUp = 0x20C;

        readonly Hands hands;
        readonly Pump pump;
        readonly Action<Touch> touched;
        readonly Action escaped;
        readonly Native.HookProc onKey, onMouse;
        readonly BlockingCollection<Touch> found = new();
        Judge judge = Judge.New();
        IntPtr keyHook, mouseHook;
        volatile bool refused;
        bool escapeIsDown;
        double lastSeen = Clock.Now, lastFinger = Clock.Now, lastHooked, scale = 1, scaledAt = double.NegativeInfinity;

        /// `escaped` runs inside the hook and must not wait for anything. `touched` runs on a thread of its own.
        public Person(Hands hands, Action<Touch> touched, Action escaped)
        {
            this.hands = hands;
            this.touched = touched;
            this.escaped = escaped;
            onKey = Key;
            onMouse = MouseEvent;
            new Thread(() => { foreach (var t in found.GetConsumingEnumerable()) this.touched(t); }) { IsBackground = true, Name = "hands.person.tell" }.Start();
            pump = new Pump("hands.person", messages: true, ThreadPriority.Highest, Check, HasGlass ? 0.25 : 1);
            pump.Do(Hook);
        }

        /// The window says which places are its own and whether it has the keyboard. A click or a key meant for it is no wish to take over.
        public static Func<int, int, bool> OurPlace = (_, _) => false;
        public static Func<bool> OurKeys = () => false;
        /// When a finger last touched a window of ours. That is no wish to take over either.
        public static double OurFinger = double.NegativeInfinity;
        /// A screen that takes fingers or a pen is there and ready.
        public static bool HasGlass = (Native.GetSystemMetrics(94) & 0x80) != 0 && (Native.GetSystemMetrics(94) & 0xF) != 0;

        /// Windows did not set the hooks: Esc twice does not stop, and the person's hand is not seen. Tried again until it works.
        public bool Refused => refused;

        public void Dispose()
        {
            pump.Do(Unhook);
            pump.End(500);
            found.CompleteAdding();
        }

        void Hook()
        {
            Unhook();
            var module = Native.GetModuleHandle(null);
            keyHook = Native.SetWindowsHookEx(KeyHook, onKey, module, 0);
            mouseHook = Native.SetWindowsHookEx(MouseHook, onMouse, module, 0);
            refused = keyHook == IntPtr.Zero || mouseHook == IntPtr.Zero;
            lastHooked = Clock.Now;
        }

        void Unhook()
        {
            if (keyHook != IntPtr.Zero) Native.UnhookWindowsHookEx(keyHook);
            if (mouseHook != IntPtr.Zero) Native.UnhookWindowsHookEx(mouseHook);
            keyHook = mouseHook = IntPtr.Zero;
        }

        /// Windows takes away a hook that once was too slow, without a word. Input that we did not see shows it.
        void Check()
        {
            if (refused) { if (Clock.Now - lastHooked > 5) Hook(); return; }
            var info = new LASTINPUTINFO { cbSize = 8 };
            if (!Native.GetLastInputInfo(ref info)) return;
            var ago = unchecked((uint)Environment.TickCount - info.dwTime) / 1000.0;
            LookForFinger(Clock.Now - ago);
            if (Clock.Now - ago > lastSeen + 1 && Clock.Now - lastHooked > 5) { Hook(); lastSeen = Clock.Now; }
        }

        /// Chrome, Edge and the apps from the Store take fingers and pens themselves, and then no hook hears of them. What shows it is an input that came by neither.
        /// `last`: when the last input of any kind came, to about 16 ms.
        void LookForFinger(double last)
        {
            // It may be on its way to the hooks still.
            if (!HasGlass || Clock.Now - last < 0.05 || last < lastFinger + 0.05 || last < Math.Max(lastSeen, hands.LastEvent) + 0.1) return;
            lastFinger = last;
            if (last > OurFinger + 0.5) Tell(new Touch("click"));
        }

        IntPtr Key(int code, IntPtr wParam, IntPtr lParam)
        {
            if (code >= 0)
            {
                var now = lastSeen = Clock.Now;
                var e = *(KBDLLHOOKSTRUCT*)lParam;
                var ours = e.dwExtraInfo == Hands.Mark;
                var down = (uint)wParam is KeyDown or SysKeyDown;
                // PowerToys and AutoHotkey take a key away and send another one with a sign of theirs. In place of ours, it is not the person's either.
                const uint injected = 0x10;
                ours |= e.vkCode != Judge.Escape && (e.flags & injected) != 0 && e.dwExtraInfo != IntPtr.Zero && now - hands.LastEvent < 0.05;
                // An event of ours that was already on its way when the person said stop.
                if (ours && down && hands.Blocked) return (IntPtr)1;
                var key = (int)e.vkCode;
                // No keyboard sends 0 or 255. Windows sends such keys itself, for example when a screen reader chooses in a list.
                if (down && key is > 0 and < 0xFF && !IsModifier(key) && (key == Judge.Escape || !OurKeys())) Tell(judge.Of(Sort.Key, ours, now, key, repeated: key == Judge.Escape && escapeIsDown));
                if (!ours && key == Judge.Escape) escapeIsDown = down;
            }
            return Native.CallNextHookEx(IntPtr.Zero, code, wParam, lParam);
        }

        IntPtr MouseEvent(int code, IntPtr wParam, IntPtr lParam)
        {
            if (code >= 0)
            {
                var now = lastSeen = Clock.Now;
                var e = *(MSLLHOOKSTRUCT*)lParam;
                var ours = e.dwExtraInfo == Hands.Mark;
                var message = (uint)wParam;
                if (ours && hands.Blocked && message is not (LeftUp or RightUp or MiddleUp or SideUp)) return (IntPtr)1;
                if (!ours && OurPlace(e.pt.x, e.pt.y)) return Native.CallNextHookEx(IntPtr.Zero, code, wParam, lParam);
                switch (message)
                {
                    case MouseMove:
                        // The hook comes before the move, so the pointer still stands where it was.
                        if (!ours && Native.GetCursorPos(out var p)) Tell(judge.Of(Sort.Move, false, now, x: e.pt.x - p.x, y: e.pt.y - p.y, scale: Scale(p, now)));
                        break;
                    case MouseWheel:
                    case MouseSideWheel:
                        if (e.mouseData >> 16 != 0) Tell(judge.Of(Sort.Wheel, ours, now));
                        break;
                    case LeftDown:
                    case RightDown:
                    case MiddleDown:
                    case SideDown:
                        Tell(judge.Of(Sort.Button, ours, now));
                        break;
                }
            }
            return Native.CallNextHookEx(IntPtr.Zero, code, wParam, lParam);
        }

        /// The scaling of the screen with the pointer. A mouse sends up to a thousand moves a second, so it is not asked each time.
        double Scale(POINT at, double now)
        {
            if (now - scaledAt < 0.25) return scale;
            scaledAt = now;
            return scale = Native.GetDpiForMonitor(Native.MonitorFromPoint(at, 2), 0, out var dpi, out _) == 0 && dpi > 0 ? dpi / 96.0 : 1;
        }

        void Tell(Touch? touch)
        {
            if (touch is not { } t) return;
            if (t.EscapeTwice) escaped();
            if (t.Did != "") found.Add(t);
        }

        /// Alone they do nothing, and resting a finger on one is no wish to take over.
        static bool IsModifier(int vk) => vk is 0x10 or 0x11 or 0x12 or 0x14 or 0x5B or 0x5C or (>= 0xA0 and <= 0xA5);
    }
}
