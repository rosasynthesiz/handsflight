#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// Every coordinate in this package is a GLOBAL POINT with a top-left origin:
// the space CGEvent and the Accessibility API use. Image pixels are converted once, in ScreenFrame.

public enum MouseButton: String, Codable, Sendable { case left, right }
public enum ScrollDirection: String, Codable, Sendable { case up, down, left, right }

public enum Target: Equatable, Hashable, Sendable, Codable {
    /// Numbered control from the ScreenMap the brain was shown.
    case element(Int)
    /// Global point.
    case point(CGPoint)
}

/// Local rule that runs with no model call: when the trigger shows up, do the action at once.
public struct WatchRule: Equatable, Sendable, Codable {
    public enum Trigger: Equatable, Sendable, Codable {
        /// A control whose label contains this text appears (case-insensitive).
        case label(String)
        /// Any visible change inside this global rect.
        case change(CGRect)
        /// A colour (0...255 each) covers at least `minPixels` image pixels inside the rect.
        case color(r: Int, g: Int, b: Int, tolerance: Int, minPixels: Int, in: CGRect)
    }
    public enum Response: String, Equatable, Sendable, Codable { case click, tell }
    public var trigger: Trigger
    public var response: Response
    /// Fires this many times, then ends. Always bounded.
    public var maxFires: Int
    public var timeoutMs: Int
    public init(trigger: Trigger, response: Response, maxFires: Int = 1, timeoutMs: Int = 60_000) {
        self.trigger = trigger; self.response = response
        self.maxFires = max(1, min(maxFires, 200)); self.timeoutMs = max(100, min(timeoutMs, 600_000))
    }
}

public enum Action: Equatable, Sendable, Codable {
    case click(Target, button: MouseButton = .left, count: Int = 1)
    case hover(Target)
    case drag(from: Target, to: Target)
    /// One line with the button held down, a smooth curve through all the points: a pen, a brush or an eraser.
    case draw([CGPoint])
    /// The picture in the first place on the screen, drawn with the pen in the second one.
    case trace(CGRect, onto: CGRect)
    case scroll(ScrollDirection, amount: Int, at: Target?)
    /// Type into whatever has keyboard focus.
    case type(String)
    /// Focus the field and replace its content.
    case fill(Target, String)
    /// "cmd+shift+s", "return", "esc", "down".
    case key(String)
    case openApp(String)
    case openURL(String)
    case focusWindow(String)
    case wait(milliseconds: Int)
    case watch(WatchRule)
    /// Short caption for the user.
    case say(String)
    /// The brain needs an answer before going on. Ends the turn.
    case ask(String)
    /// The task is finished. Ends the turn.
    case done(String)
    /// Words for the person to read: the answer to a question. Ends the turn.
    case answer(String)
    /// Rings a place on the screen and says what to do there, without touching it. Ends the turn.
    case show(Target, String)
    /// The words were not meant for us.
    case ignore

    /// Where the button goes down and where it comes up, for what holds it down on the way.
    public var pull: (from: Target, to: Target)? {
        switch self {
        case .drag(let from, let to): return (from, to)
        case .draw(let points): return points.first.flatMap { a in points.last.map { (.point(a), .point($0)) } }
        // Every line begins and ends on the page.
        case .trace(_, let page): let p = Target.point(CGPoint(x: page.midX, y: page.midY)); return (p, p)
        default: return nil
        }
    }

    /// Words used in traces and captions. Never contains typed text.
    public var kind: String {
        switch self {
        case .click(_, let b, let n): return b == .right ? "right-click" : (n > 1 ? "double-click" : "click")
        case .hover: return "hover"
        case .drag: return "drag"
        case .draw: return "draw"
        case .trace: return "trace"
        case .scroll: return "scroll"
        case .type: return "type"
        case .fill: return "fill"
        case .key: return "key"
        case .openApp: return "open-app"
        case .openURL: return "open-url"
        case .focusWindow: return "focus-window"
        case .wait: return "wait"
        case .watch: return "watch"
        case .say: return "say"
        case .ask: return "ask"
        case .done: return "done"
        case .answer: return "answer"
        case .show: return "show"
        case .ignore: return "ignore"
        }
    }

    /// True when the action changes nothing on the Mac.
    public var isTalkOnly: Bool {
        switch self {
        case .say, .ask, .done, .wait, .answer, .show, .ignore: return true
        default: return false
        }
    }

    /// The only actions allowed before the user has finished speaking: easy to undo, nothing is entered or pressed.
    public var isSafeEarly: Bool {
        switch self {
        case .openApp, .focusWindow, .scroll, .hover, .say, .wait: return true
        default: return false
        }
    }
}

public struct ActionResult: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case ok
        /// The numbered control is gone or changed; look again.
        case stale
        case failed(String)
        /// Stopped by the user or by Stop.
        case cancelled
        /// Another window lies there now than the one that the rules looked at. Nothing was pressed.
        case moved
    }
    public var outcome: Outcome
    /// Where the pointer action landed, for the overlay.
    public var point: CGPoint?
    /// Monotonic milliseconds spent performing.
    public var ms: Double
    /// "ax" or "event": which route did the work.
    public var route: String
    /// What of the text is there, when the window changed in the middle of it. Nil when that is not what happened.
    public var written: String?
    public init(_ outcome: Outcome, point: CGPoint? = nil, ms: Double = 0, route: String = "") {
        self.outcome = outcome; self.point = point; self.ms = ms; self.route = route
    }
    public var isOK: Bool { outcome == .ok }
}
