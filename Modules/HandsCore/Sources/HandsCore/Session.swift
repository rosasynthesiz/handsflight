#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum Phase: String, Sendable, Codable {
    case off, idle, hearing, thinking, acting, confirming, paused, failed
}

/// Everything the app window needs to draw. The UI never decides anything on its own.
public struct SessionSnapshot: Equatable, Sendable {
    public var phase: Phase
    /// Live words from the person.
    public var heard: String
    /// One short line about what is happening now.
    public var caption: String
    /// Set only in .confirming. The answer must carry this id back.
    public var question: Question?
    public var level: Float
    public var steps: Int
    /// Monotonic start of the running task; nil when none.
    public var startedAt: Double?
    public var usd: Double
    /// Where the last pointer action landed, global points.
    public var point: CGPoint?
    public var problem: String?
    /// Words that stay on the screen until the person closes them or asks for something else.
    public var note: Note?
    /// The words being heard or thought about may not be meant for us. The pill stays small.
    public var unsure = false
    /// The person said to stop listening. The app ends the session.
    public var wantsSilence = false
    /// Started for a typed request: the microphone is closed.
    public var deaf = false
    /// The microphone is on, but the speech model still loads. What is said now is kept and answered later.
    public var opening = false
    /// The microphone is on, but no sound comes from it. The message about that stays until sound comes again.
    public var silent = false
    /// A task ended before it was done, and `resume` takes it up again.
    public var canGoOn = false
    /// A live model is shown the screen as it changes.
    public var watching = false
    /// What the task that just ended took: "4.2 s · $0.0002". Empty as soon as something else is shown.
    public var receipt = ""
    /// The task that ended last can be remembered: `remember`.
    public var canRemember = false
    /// The task that runs, or the one that ended last, is a remembered one, and no model works on it.
    public var fromMemory = false
    public struct Note: Equatable, Sendable {
        public enum Kind: Sendable { case answer, question }
        public var id: UUID
        public var kind: Kind
        public var text: String
        /// For a question: what we understood, so that a misheard word is easy to see.
        public var heard: String
        /// The place on the screen the words are about, global points.
        public var place: CGRect?
        public init(id: UUID = UUID(), _ kind: Kind, _ text: String, heard: String = "", place: CGRect? = nil) {
            self.id = id; self.kind = kind; self.text = text; self.heard = heard; self.place = place
        }
    }
    public struct Question: Equatable, Sendable {
        public var id: UUID
        public var text: String
        /// The words that count as a clear yes, such as "yes, send".
        public var say: String
        /// Monotonic time after which the question counts as "no".
        public var expires: Double
        /// The control that the question is about, global points. The card stays clear of it.
        public var place: CGRect?
        public init(id: UUID = UUID(), text: String, say: String = "yes", expires: Double) { self.id = id; self.text = text; self.say = say; self.expires = expires }
    }
    public init(phase: Phase = .off, heard: String = "", caption: String = "", question: Question? = nil, level: Float = 0,
                steps: Int = 0, startedAt: Double? = nil, usd: Double = 0, point: CGPoint? = nil, problem: String? = nil,
                note: Note? = nil, unsure: Bool = false) {
        self.phase = phase; self.heard = heard; self.caption = caption; self.question = question; self.level = level
        self.steps = steps; self.startedAt = startedAt; self.usd = usd; self.point = point; self.problem = problem
        self.note = note; self.unsure = unsure
    }
}

public protocol SessionControl: AnyObject, Sendable {
    func snapshots() -> AsyncStream<SessionSnapshot>
    func start() async
    /// `deaf`: for a typed request, without the microphone. Starting a deaf session again with `deaf: false` opens it.
    func start(deaf: Bool) async
    /// Ends everything: hands let go first, then brain, then ears.
    func shutdown() async
    /// Stops the running task at once, closes any note and keeps listening. Callable from any thread.
    func stopNow()
    func pause()
    func resume()
    func answer(_ yes: Bool, to question: UUID)
    /// Typed request, treated exactly like a final spoken one.
    /// - Parameter byHand: the person pressed Return. What another program has typed can be a request, but it never answers a question.
    func submit(_ text: String, byHand: Bool)
    /// Has the task that ended last remembered, like the words "remember that".
    func remember()
}

extension SessionControl {
    public func start(deaf: Bool) async { await start() }
    public func submit(_ text: String) { submit(text, byHand: true) }
    public func remember() {}
}
