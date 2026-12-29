import Foundation
import HandsCore

public enum PillMode: String, CaseIterable, Sendable {
    /// `off` is the small pill while nobody listens; `hidden` is no pill at all.
    case hidden, off, rest, hearing, thinking, acting, asking, paused, problem
}

public enum PillControl: String, CaseIterable, Sendable {
    case grip, resume, stop, start, type, yes, no, close
    /// The bookmark: next time without a model.
    case remember
    /// "Open Setup", under a problem that Setup can put right.
    case fix
}

/// What the pill shows for one snapshot. The voice level is kept apart, so words are not laid out again 60 times a second.
public struct PillState: Equatable, Sendable {
    public var mode: PillMode
    public var line: String
    /// True for our own placeholder words, which are drawn dimmer than live words and captions.
    public var lineIsQuiet: Bool
    public var question: SessionSnapshot.Question?
    /// Words for the person to read, on a card of their own.
    public var note: SessionSnapshot.Note?
    public var taskRuns: Bool
    /// A model is shown the screen as it changes. The person must always see that.
    public var watched = false
    /// What the task took, beside its last words. Empty when both do not fit.
    public var receipt = ""
    /// The task that has just ended can be remembered.
    var canRemember = false
    /// What the Stop button ends: the task, or else the listening.
    public var stopEndsTask = false
    /// Kept small although there is something to say: talk that may not be meant for us, or a pointer resting on the button.
    private var small = false
    private var listens = true
    /// The person chose to type only, so the button opens the typing field.
    private var typesOnly = false
    private var fixable = false
    /// The last task ended before it was done.
    private var canGoOn = false
    /// What VoiceOver says for the question or the problem.
    public private(set) var spoken: String?

    public init(mode: PillMode, line: String = "", lineIsQuiet: Bool = false, question: SessionSnapshot.Question? = nil,
                note: SessionSnapshot.Note? = nil, taskRuns: Bool = false) {
        self.mode = mode; self.line = line; self.lineIsQuiet = lineIsQuiet; self.question = question; self.note = note; self.taskRuns = taskRuns
    }

    /// - Parameters:
    ///   - closed: a question already answered here; its card goes away at once, before the session reports back.
    ///   - read: the resting words were on screen long enough, so only the small mark stays.
    ///   - hint: what the session says about the open question, for example that the yes came too early.
    ///   - ready: Setup is done, so the small pill stays when nobody listens.
    ///   - held: the pointer is on the small pill's button, which must not move away from it.
    ///   - typesOnly: the person chose to do without the microphone.
    public init(_ s: SessionSnapshot, closed: UUID? = nil, read: Bool = false, hint: String = "", ready: Bool = false, held: Bool = false,
                typesOnly: Bool = false) {
        let caption = s.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let heard = s.heard.trimmingCharacters(in: .whitespacesAndNewlines)
        func show(_ mode: PillMode, _ words: String, else quiet: String) {
            self.mode = mode
            line = words.isEmpty ? quiet : words
            lineIsQuiet = words.isEmpty
        }
        self.init(mode: ready ? .off : .hidden)
        let doubtful = s.unsure && [.hearing, .thinking].contains(s.phase)
        let mute = s.silent ? "No sound from the microphone. " : "", mayTalk = !s.deaf && !s.silent
        func trouble(_ words: String) {
            show(.problem, read ? "" : SetupStep.here(words), else: read || !words.isEmpty ? "" : "Something went wrong")
            spoken = words
            fixable = SetupStep.fixing(words) != nil
        }
        // Talk next to a paused task does not hide that it is paused.
        switch doubtful && s.startedAt != nil ? .paused : s.phase {
        case .off where s.opening, .idle where s.opening && s.note == nil && s.problem == nil:
            show(.hearing, "", else: "Speak now. Still getting ready.")
        case .off: break
        case .idle where s.note?.kind == .question: show(.asking, mute.isEmpty ? "" : mute + "Type your answer.", else: "")
        case .idle where s.deaf && s.note == nil && s.problem == nil && (read || caption.isEmpty): break
        // A task that failed ends here too, with its reason in `problem`.
        case .idle where s.problem != nil: trouble(s.problem!)
        case .idle: show(.rest, read || s.note != nil ? "" : caption, else: "")
        case .hearing: show(.hearing, heard, else: "Listening")
        case .thinking: show(.thinking, caption.isEmpty ? heard : caption, else: "Thinking")
        case .acting: show(.acting, caption, else: "Working")
        // Some pauses end by themselves. For the others the person must know that a word is not heard.
        case .paused where s.silent && (caption.isEmpty || caption.contains(Self.play)): show(.paused, mute + Self.play, else: "")
        case .paused: show(.paused, caption, else: "Paused. " + Self.play)
        case .failed: trouble(s.problem ?? "")
        case .confirming:
            if let q = s.question, q.id != closed {
                // Nobody can say yes to a closed microphone.
                let how = mute + (mayTalk ? "Say “\(q.say)” or click Yes" : "Click Yes or No")
                show(.asking, hint, else: how)
                question = q
                spoken = "\(q.text) \(how). No answer means no."
            } else {
                show(.thinking, "", else: "One moment")
            }
        }
        let overheard = doubtful && s.startedAt == nil
        taskRuns = s.phase != .off && (s.startedAt != nil || ([.thinking, .acting, .confirming].contains(s.phase) && !overheard))
        stopEndsTask = taskRuns && mode != .hearing
        listens = s.opening || (![.off, .failed].contains(s.phase) && (!s.deaf || taskRuns))
        if let n = s.note, s.phase != .confirming, s.phase != .off {
            note = n
            if !s.silent, s.phase == .idle || overheard { line = n.heard.isEmpty ? "" : "You asked: " + n.heard; lineIsQuiet = true }
        }
        canGoOn = s.canGoOn && s.phase == .idle
        self.typesOnly = typesOnly
        watched = s.watching && [.thinking, .acting, .hearing].contains(mode)
        small = (overheard && !watched) || held
        canRemember = s.canRemember && mode == .rest && note == nil && !canGoOn && !line.isEmpty && !lineIsQuiet && !small
        receipt = mode == .rest && note == nil && !line.isEmpty && !lineIsQuiet ? s.receipt : ""
        // The words come first. Where both do not fit, the receipt is left out.
        if !receipt.isEmpty, PillLayout.allLines(self) > PillLayout.most(self) { receipt = "" }
    }

    /// The loop ends its own words with this when a word would not be heard.
    private static let play = "Click play to go on."

    /// The open card, and the place on the screen that it is about.
    var card: UUID? { question?.id ?? note?.id }
    var place: CGRect? { question == nil ? note?.place : question?.place }

    /// Only the marks and the button are on screen.
    public var isCompact: Bool {
        guard question == nil, note == nil else { return false }
        return mode == .off || small || ((mode == .rest || mode == .problem) && line.isEmpty && !taskRuns)
    }

    /// Only the "!" of a problem is left, and its words can come back.
    var hasMore: Bool { isCompact && mode == .problem }

    public var controls: [PillControl] {
        guard mode != .hidden else { return [] }
        var c: [PillControl] = [.grip, mode == .off || !listens ? (typesOnly ? .type : .start) : .stop]
        if mode == .paused || (canGoOn && note == nil && !fixable && !isCompact) { c.append(.resume) }
        if canRemember { c.append(.remember) }
        if question != nil { c += [.yes, .no] }
        if note != nil { c.append(.close) }
        if fixable, note == nil, !isCompact { c.append(.fix) }
        return c
    }
}
