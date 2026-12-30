#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// MARK: eyes

public protocol ScreenSource: AnyObject, Sendable {
    func start() async throws
    func stop() async
    /// Newest frame, no waiting.
    func latest() -> ScreenFrame?
    /// Every delivered frame. A slow reader only ever gets the newest one.
    func frames() -> AsyncStream<ScreenFrame>
    /// Returns once the screen has been quiet for `quietMs`, or at `timeoutMs`. The frame is always captured after `after`.
    func settled(after: Double, quietMs: Int, timeoutMs: Int) async -> ScreenFrame?
    /// The lines of what is shown in this part of the screen, for drawing it with a pen. The unit is the longer side of the part.
    /// - Parameter pen: how wide the pen is, as a share of the longer side.
    func lines(in area: CGRect, pen: CGFloat?) async -> [[CGPoint]]
    /// How much dark there is in a part of the screen, in square points of black. nil when it cannot be seen.
    func ink(in area: CGRect) async -> CGFloat?
    /// The empty page or paper around the middle of a box, up to where something else begins. nil when it is not empty there.
    func emptyPage(around box: CGRect) async -> CGRect?
    /// A part of the screen in shades of grey, as sharp as it can be had.
    func grey(of area: CGRect, longer: Int) async -> Grey?
}

// MARK: map of controls

public protocol MapSource: AnyObject, Sendable {
    /// Map of the frontmost window (plus open menus, sheets and popovers). Must respect the time budget.
    func snapshot(budgetMs: Int) async throws -> ScreenMap
    /// Re-reads one control live. nil when it no longer exists.
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement?
    /// Presses through Accessibility without moving the pointer. False when unsupported.
    func press(_ id: Int, in map: ScreenMap) async -> Bool
    func focus(_ id: Int, in map: ScreenMap) async -> Bool
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool
    /// The control under a point, for the safety check on picture-only clicks.
    func element(at point: CGPoint) async -> UIElement?
    /// Live front app, window and keyboard focus. Read right before every typed or pressed key, so it must be quick (under 15 ms).
    func front() async -> Front?
}

public struct Front: Equatable, Sendable {
    public var appName: String, bundleID: String, windowTitle: String
    public var focused: UIElement?
    /// The button Return presses in this window, wherever the focus is.
    public var defaultButton: UIElement?
    /// A dialog on Windows that does not tell which button Return presses. On a Mac every window tells, so nil means that there is none.
    public var hidesDefault = false
    /// Letters in the focused field, and how many of them are selected. Nil when the app does not tell, and for a secret.
    public var letters: Letters?
    public struct Letters: Equatable, Sendable {
        public var all: Int, selected: Int
        public init(all: Int, selected: Int) { self.all = all; self.selected = selected }
    }
    /// The site that a browser shows, such as "mail.google.com". A page chooses its title, but not this. Empty for a page of no site, nil when the browser does not tell.
    public var pageHost: String?
    /// The number of the window on Windows: `GateContext.window`.
    public var window: Int?
    public init(appName: String, bundleID: String, windowTitle: String, focused: UIElement? = nil, defaultButton: UIElement? = nil) {
        self.appName = appName; self.bundleID = bundleID; self.windowTitle = windowTitle; self.focused = focused; self.defaultButton = defaultButton
    }
}

public extension MapSource {
    /// Slow but correct fallback.
    func front() async -> Front? {
        guard let m = try? await snapshot(budgetMs: 120) else { return nil }
        return Front(appName: m.appName, bundleID: m.bundleID, windowTitle: m.windowTitle, focused: m.elements.first { $0.focused })
    }
}

// MARK: hands

public protocol Motor: AnyObject, Sendable {
    /// Throws, with a sentence for the person, when macOS does not let us press and type. It would drop our events without a word.
    func check() throws
    /// Performs exactly one action. Checks for cancellation before each physical event.
    func perform(_ action: Action, map: ScreenMap?) async -> ActionResult
    /// The same, but only as long as this window is the one that gets it. With another one there nothing is pressed, and the answer is `moved`.
    /// - Parameter window: where the press goes, for a drag where it begins. Nil where windows have no numbers.
    func perform(_ action: Action, map: ScreenMap?, window: Int?) async -> ActionResult
    /// Lets go of every held key and button and refuses new work until resume(). Callable from any thread, returns at once.
    func halt()
    func resume()
}

extension Motor {
    public func check() throws {}
    public func perform(_ action: Action, map: ScreenMap?, window: Int?) async -> ActionResult { await perform(action, map: map) }
}

/// What a person's hand did with the mouse or the keyboard.
public enum Touch: Equatable, Sendable {
    case click, key, scroll
    /// The mouse went this many points in one go, and nothing was pressed.
    case move(Double)
}

public enum UserInputEvent: Equatable, Sendable {
    /// Real mouse or keyboard use by the person (never our own events).
    case tookOver
    /// Esc twice within one second.
    case escapeTwice
    /// The same as `tookOver`, from a source that can tell what it was.
    case touched(Touch)
}

public protocol UserInputSource: AnyObject, Sendable {
    func start() throws
    func stop()
    func events() -> AsyncStream<UserInputEvent>
}

// MARK: ears

public struct Heard: Equatable, Sendable {
    public var utterance: Int
    public var text: String
    /// Monotonic time of the last voiced audio in this text.
    public var speechEnd: Double
    /// Monotonic time this event was made.
    public var time: Double
    /// Much quieter than the requests before it: maybe a television, maybe the person from further away.
    public var isFaint: Bool
    public init(utterance: Int, text: String, speechEnd: Double, time: Double, isFaint: Bool = false) {
        self.utterance = utterance; self.text = text; self.speechEnd = speechEnd; self.time = time; self.isFaint = isFaint
    }
}

public enum EarEvent: Equatable, Sendable {
    case ready
    /// `time` is when the voice began, not the sound around it.
    case speechStarted(utterance: Int, time: Double)
    /// Text so far. Later partials replace earlier ones.
    case partial(Heard)
    /// Exactly one per utterance that had words.
    case final(Heard)
    /// Speech ended but no words were found.
    case nothing(utterance: Int)
    case level(Float)
    /// Something the person should know. The ears go on.
    case notice(String)
    /// The ears have stopped and closed the microphone.
    case failed(String)
}

public protocol Ears: AnyObject, Sendable {
    func start() async throws
    func stop() async
    func events() -> AsyncStream<EarEvent>
}

// MARK: brain

public struct Turn: Equatable, Sendable, Codable {
    public enum Who: String, Sendable, Codable { case user, hands, note }
    public var who: Who
    public var text: String
    public init(_ who: Who, _ text: String) { self.who = who; self.text = text }
}

public struct BrainRequest: @unchecked Sendable {
    /// What the person asked, in their words.
    public var goal: String
    /// Append-only history for this task: steps taken, results, corrections.
    public var history: [Turn]
    public var frame: ScreenFrame?
    public var map: ScreenMap?
    /// False while nobody knows yet whether the words were for us. Then this one picture is all that may be seen.
    public var isCertain: Bool
    public init(goal: String, history: [Turn] = [], frame: ScreenFrame? = nil, map: ScreenMap? = nil, isCertain: Bool = true) {
        self.goal = goal; self.history = history; self.frame = frame; self.map = map; self.isCertain = isCertain
    }
}

public struct Usage: Equatable, Sendable, Codable {
    public var inputTokens: Int, cachedTokens: Int, outputTokens: Int
    public var usd: Double
    public init(inputTokens: Int = 0, cachedTokens: Int = 0, outputTokens: Int = 0, usd: Double = 0) {
        self.inputTokens = inputTokens; self.cachedTokens = cachedTokens; self.outputTokens = outputTokens; self.usd = usd
    }
}

public enum BrainEvent: Equatable, Sendable {
    /// Emitted the moment its line is complete, while later lines are still being written.
    case action(Action)
    /// A line that could not be read. The loop asks again; it never guesses.
    case unreadable(String)
    case finished(Usage)
}

/// A brain error that says whether trying again could help. A lost line could; a money limit could not.
public protocol RetryHint: Error {
    var worthRetry: Bool { get }
    /// For the log: what went wrong in our own words, never the server's.
    var kind: String { get }
}
extension RetryHint { public var kind: String { "error" } }

public enum Verdict: Equatable, Sendable {
    case success
    case notYet(String)
    case unknown(String)
}

public protocol Brain: AnyObject, Sendable {
    var name: String { get }
    /// Fast path: no thinking, streamed one-line actions. Cancelling the consuming task stops the request.
    func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error>
    /// Slow path: did the task really finish? Runs after acting, never before.
    func check(_ request: BrainRequest) async throws -> Verdict
    /// Are these words for us, or talk between people? Only the words are sent, no picture. `after` is what we last asked or did.
    func meant(_ words: String, after: String) async throws -> Bool
    /// Opens the connection early so the first real request is quick.
    func warm() async
    /// A request is on its way that will need the brain. Nothing of it may be sent yet.
    func prepare()
    /// No step is under way any more: the work is done, waits or was stopped. A brain that watches the screen looks away.
    func rest()
    /// The session is over.
    func close()
}

public extension Brain {
    func meant(_ words: String, after: String) async throws -> Bool { true }
    func prepare() {}
    func rest() {}
    func close() {}
}

// MARK: reflex (no model)

public enum ControlWord: String, Equatable, Sendable {
    case stop, pause, resume, yes, no, undo
    /// Stop listening.
    case sleep
    /// "Remember that" and "forget that", about the task that has just ended.
    case remember, forget
}

/// What words said while a question is open mean for it.
public enum Answer: Equatable, Sendable {
    case yes, no
    /// It could be a yes, but not a clear enough one for what is asked, or it was not meant for us.
    case unclear
    /// Not an answer at all: a correction or something new.
    case other
}

/// Who words seem to be for, judged without a model.
public enum Address: Equatable, Sendable {
    /// They ask for something to be done.
    case request
    /// They could be talk between people, or a question.
    case unsure
    /// Only sounds and small words. Nobody asked for anything.
    case noise
}

public enum ReflexResult: Equatable, Sendable {
    case none
    case control(ControlWord)
    /// Complete answer to the request: no brain needed.
    case act([Action])
    /// Safe head start while the brain works on the rest.
    case prepare([Action])
}

public protocol Reflex: Sendable {
    func match(_ text: String, isFinal: Bool, map: ScreenMap?) -> ReflexResult
    /// A looser test for "stop", asked only while a task is running: there a missed stop is worse than a false one.
    func urgentStop(_ text: String, isFinal: Bool) -> Bool
    /// "No stop, make it blue": what they ask for behind the stop. "Stop the music" is a wish as a whole. Nil when stopping is all they want.
    func wish(behindStop text: String) -> String?
    /// "Pause, I need to answer the phone": they want us to wait, and the rest only says why.
    func pausing(_ text: String) -> Pausing?
    /// "Wait! Close the window!", "no, close it": what stands behind the word may be for somebody in the room.
    func holding(_ text: String) -> Holding?
    func address(_ text: String) -> Address
    /// Every word belongs to work on a computer: "make it bigger", "close this tab". A door, a name or "tomorrow" does not.
    /// While the person still talks, "send it" could go on with "to your mother", so there it must name a thing or a look.
    func isForComputer(_ text: String, isFinal: Bool) -> Bool
    /// `question` is the text the gate asked with.
    func answer(_ text: String, to question: String) -> Answer
    /// What to say for a clear yes to this question, such as "yes, send".
    func phrase(for question: String) -> String
    /// Installed apps that the words name, by their exact names.
    func apps(in text: String) -> [String]
    /// The same apps, with their place in the wish.
    func named(in text: String) -> [NamedApp]
    /// How far a wish to close something goes: "close this window", "close all windows", "quit".
    /// - Parameter named: it names the app in front. "Close Notes" is the app, and "close the Notes window" is not.
    func reach(ofClosing text: String, named: Bool) -> Closing.Reach
    /// It says to close or quit something, whatever else it says.
    func closes(_ text: String) -> Bool
}

/// An app that a wish names. In "copy this and open Notes" it comes with a later step, and the words ask to open it.
public struct NamedApp: Equatable, Sendable {
    public var name: String, isLater: Bool, isOpened: Bool
    public init(_ name: String, isLater: Bool = false, isOpened: Bool = false) { self.name = name; self.isLater = isLater; self.isOpened = isOpened }
}

/// Why they want us to wait: they are busy, or they say something about the work that is good to know when it goes on.
public enum Pausing: Sendable { case busy, remark }

/// A sentence that begins with "wait" or "no".
public struct Holding: Sendable, Equatable {
    /// `.pause` or `.no`.
    public var word: ControlWord
    /// It closes something and does not say that this is on the Mac.
    public var closesAtHome: Bool
    public init(_ word: ControlWord, closesAtHome: Bool) { self.word = word; self.closesAtHome = closesAtHome }
}

public extension Reflex {
    func urgentStop(_ text: String, isFinal: Bool) -> Bool { false }
    func wish(behindStop text: String) -> String? { nil }
    func pausing(_ text: String) -> Pausing? { nil }
    func holding(_ text: String) -> Holding? { nil }
    func address(_ text: String) -> Address { .request }
    func isForComputer(_ text: String, isFinal: Bool) -> Bool { false }
    func answer(_ text: String, to question: String) -> Answer {
        switch match(text, isFinal: true, map: nil) { case .control(.yes): .yes; case .control(.remember), .control(.forget): .other; case .control: .no; default: .other }
    }
    func phrase(for question: String) -> String { "yes" }
    func apps(in text: String) -> [String] { [] }
    func named(in text: String) -> [NamedApp] { apps(in: text).map { NamedApp($0) } }
    func reach(ofClosing text: String, named: Bool) -> Closing.Reach { named ? .app : .window }
    func closes(_ text: String) -> Bool { false }
}

// MARK: safety

public enum GateDecision: Equatable, Sendable {
    case allow
    /// Needs a clear yes for exactly this action. `question` is short and names what will happen.
    case confirm(question: String)
    case block(reason: String)
}

public struct GateContext: Sendable {
    public var goal: String
    /// The app that was in front when the person asked. "Make it red" is about that one.
    public var askedIn = ""
    public var appName: String
    public var bundleID: String
    public var windowTitle: String
    /// The control the action will hit, resolved live.
    public var element: UIElement?
    /// What has keyboard focus, for type and Return.
    public var focused: UIElement?
    /// The button Return presses in this window, wherever the focus is.
    public var defaultButton: UIElement?
    /// Return may press a button here that nobody can name: `Front.hidesDefault`.
    public var hidesDefault = false
    /// How many letters the action would wipe out that this task did not write.
    public var replaces: Int?
    /// How many letters the field with the focus has. Nil when nobody knows.
    public var letters: Int?
    /// The site that a browser shows, from its address and not from the title, which the page chooses. Empty for a page of no site, nil when nobody knows.
    public var pageHost: String?
    /// The bundle ID of the app that a dragged thing comes from, with the title behind it when that is another window of the same app. Nil when nobody looked.
    public var draggedFrom: String?
    /// What went into Blender by hand: `BlenderCode.Typed.value`. Nil when nobody kept it.
    public var typed: String?
    /// The site that was open when the person asked. Nil when nobody knows, or when it was no browser.
    public var askedHost: String?
    /// Where the last copy was made, when a task made it, and whether that was an earlier task. More than one place when nobody can tell which copy worked.
    /// Never what was copied.
    public var copiedIn: [(app: String, bundleID: String, host: String?, before: Bool)] = []
    /// The links that this task has opened so far.
    public var opened: [String] = []
    /// Letters and numbers that this task has pressed one by one, such as on a keypad, since the person last said yes to one. A space between two.
    /// "|" stands for a sign of a calculator between them.
    public var tapped = ""
    /// What this task has typed right before, into the same place.
    public var written = ""
    /// The addresses that this task has typed, wherever that was.
    public var wrote: [String] = []
    /// The number of the window that all of this is about, and of the one in which a drag begins. Another window can come up between the look and
    /// the press, so the press goes only to this one, and so does a yes. Only on Windows.
    public var window: Int?, draggedOut: Int?
    /// The row whose menu is open.
    public var menuOf: UIElement?
    /// The row that was clicked last in this window, while no key has moved the choice since. Nil when nobody knows.
    public var chosen: UIElement?
    /// All rows that the Explorer shows, by which a name in its address bar can mean one of them. Only on Windows.
    public var shown: [UIElement] = []
    public init(goal: String, appName: String = "", bundleID: String = "", windowTitle: String = "",
                element: UIElement? = nil, focused: UIElement? = nil, defaultButton: UIElement? = nil) {
        self.goal = goal; self.appName = appName; self.bundleID = bundleID; self.windowTitle = windowTitle
        self.element = element; self.focused = focused; self.defaultButton = defaultButton
    }
}

public protocol Gate: Sendable {
    func review(_ action: Action, _ context: GateContext) -> GateDecision
    /// False for apps and windows the user never wants looked at or sent to a model.
    func mayLook(bundleID: String, windowTitle: String) -> Bool
}

// MARK: voice out

public protocol Speaker: AnyObject, Sendable {
    func say(_ text: String) async
    func stop()
}
