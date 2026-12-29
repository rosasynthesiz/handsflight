import Foundation
import HandsCore
import Observation

/// The pill's state on the main thread. It turns snapshots into drawing state and clicks into `SessionControl` calls.
@MainActor @Observable public final class PillModel {
    public private(set) var state = PillState(mode: .hidden)
    public private(set) var motion = MarkMotion()
    public private(set) var hovered: PillControl?
    public var pressed: PillControl?
    /// Yes or No, while the pill has the keyboard.
    public private(set) var focused: PillControl?
    public private(set) var snapshot = SessionSnapshot()

    @ObservationIgnored public private(set) var meter = LevelMeter()
    @ObservationIgnored public private(set) var desk = ConfirmDesk()
    /// Called after the state or the phase changed: windows and the session's keeper follow it.
    @ObservationIgnored public var changed: () -> Void = {}
    /// Called when a pointer action landed, with a global point.
    @ObservationIgnored public var landed: (CGPoint) -> Void = { _ in }
    /// Turn the listening on and off.
    @ObservationIgnored public var listen: () -> Void = {}
    @ObservationIgnored public var silence: () -> Void = {}
    /// Open the typing field.
    @ObservationIgnored public var type: () -> Void = {}
    /// Open the page of Setup for this problem.
    @ObservationIgnored public var fix: (String) -> Void = { _ in }
    /// The app may know better than the session why something failed.
    @ObservationIgnored public var reword: (String) -> String = { $0 }
    @ObservationIgnored private var reworded: (said: String, words: String)?
    /// Stop was pressed, also when no session runs yet.
    @ObservationIgnored public var stopped: () -> Void = {}
    /// Setup is done: the small pill stays on screen while nobody listens.
    @ObservationIgnored public var ready = false { didSet { if ready != oldValue { refresh(now: Mono.now) } } }
    /// The person chose to type only.
    @ObservationIgnored public var typesOnly = false { didSet { if typesOnly != oldValue { refresh(now: Mono.now) } } }
    /// The button under the pointer was used, so the pill may grow away from it.
    @ObservationIgnored private var clicked = false
    /// Where the pointer was when the button went away from it.
    @ObservationIgnored private var leftAt: CGPoint?
    /// Nothing was started, and the pill says why.
    @ObservationIgnored private var refused = false
    @ObservationIgnored public private(set) var session: SessionControl
    /// When the button was last used, and when a task last ended.
    @ObservationIgnored private var buttonAt = -1.0
    @ObservationIgnored private var taskEndedAt = -1.0
    /// Shorter than this, a second press belongs to the first one.
    private static let twice = 0.7
    /// The phase at the last call of `changed`. A session that starts without the microphone looks the same as none.
    @ObservationIgnored private var toldPhase = Phase.off
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    /// How long a result stays before the pill gets small again. A problem stays longer: it has to be understood.
    @ObservationIgnored var readTime = 8.0
    private static let problemStays = 2.5
    /// How long the pointer rests on the "!" before its words come back.
    @ObservationIgnored var pointTime = 0.3
    @ObservationIgnored private var pointing: Task<Void, Never>?
    /// How long a pointer on the small pill's button keeps it small.
    @ObservationIgnored var holdTime = 1.0
    @ObservationIgnored private var holding: (isOver: Bool, wait: Task<Void, Never>)?
    @ObservationIgnored private var reading: (line: String, wait: Task<Void, Never>)?
    @ObservationIgnored private var readLine: String?
    /// The caption when the question opened. Only a later one is about the question.
    @ObservationIgnored private var captionBefore = ""

    public init(session: SessionControl) { self.session = session; read() }

    /// Moves to a new session, for example after the brain was changed in Setup.
    public func use(_ next: SessionControl) {
        session = next
        refused = false
        apply(SessionSnapshot())
        read()
    }

    private func read() {
        reader?.cancel()
        let stream = session.snapshots()
        reader = Task.detached { [weak self] in
            for await s in stream { await self?.take(s) }
        }
    }

    /// Checked on the main thread, so that nothing from an old session is drawn after `use`.
    private func take(_ s: SessionSnapshot) {
        if Task.isCancelled || (refused && s.phase == .off && !s.opening) { return }
        refused = false
        apply(s)
    }

    /// Says why nothing was started, each time anew. The reason stays until a session has something to say.
    public func refuse(_ why: String) {
        refused = true
        forgetReading()
        apply(SessionSnapshot(phase: .failed, problem: why))
        refresh(now: Mono.now)
    }

    public func apply(_ said: SessionSnapshot, now: Double = Mono.now) {
        let s = inOurWords(said)
        // Said out loud: "stop listening".
        if s.wantsSilence, !snapshot.wantsSilence { snapshot.wantsSilence = true; return silence() }
        meter.push(s.level, at: now)
        let old = snapshot
        // Started by a shortcut or the menu while the pointer rests on the button: nobody is about to press it.
        if !Self.isOn(old) && Self.isOn(s) || old.deaf && !s.deaf { clicked = true }
        if s.question?.id != old.question?.id { captionBefore = s.caption }
        desk.show(s.phase == .confirming ? s.question : nil, now: now)
        let late = desk.expire(now: now)
        settle(late)
        if s.steps != old.steps { motion.beat = now }
        if let p = s.point, p != old.point || s.steps != old.steps { landed(p) }
        var quietly = s
        quietly.level = 0
        if quietly != old || late != nil { snapshot = quietly; refresh(now: now) }
    }

    /// Asked once for each problem, so its words do not change while they are read.
    private func inOurWords(_ s: SessionSnapshot) -> SessionSnapshot {
        guard let p = s.problem else { reworded = nil; return s }
        if reworded?.said != p { reworded = (p, reword(p)) }
        var s = s
        if s.caption == p { s.caption = reworded!.words }
        s.problem = reworded!.words
        return s
    }

    private static func isOn(_ s: SessionSnapshot) -> Bool { s.opening || ![.off, .failed].contains(s.phase) }

    // MARK: what the person does

    /// Ends the task and closes the card. Works in every state, even when the pill believes that nothing runs.
    public func stop() { session.stopNow(); stopped() }

    /// The Stop button: ends the task, or the listening when there is no task. A press meant for a task that has just ended,
    /// or the second half of a double click, does not turn the listening off.
    public func stopButton(now: Double = Mono.now) {
        let listeningOnly = !state.stopEndsTask && now - taskEndedAt > Self.twice && now - buttonAt > Self.twice
        buttonAt = now
        clicked = true
        stop()
        if listeningOnly { silence() }
        refresh(now: now)
    }

    public func startButton(now: Double = Mono.now) {
        guard now - buttonAt > Self.twice else { return }
        buttonAt = now
        clicked = true
        listen()
        refresh(now: now)
    }

    /// - Parameter place: where the pointer is. When the pill moved away from a resting pointer and comes back, that is no new visit.
    public func hover(_ c: PillControl?, at place: CGPoint? = nil) {
        if c == nil { leftAt = place } else if hovered == nil, place == nil || place != leftAt { clicked = false }
        hovered = c
        pointing?.cancel()
        if c == .grip, state.hasMore, place == nil || place != leftAt {
            pointing = Task { [weak self, pointTime] in
                try? await Task.sleep(for: .seconds(pointTime))
                if !Task.isCancelled { self?.readAgain() }
            }
        }
        refresh(now: Mono.now)
    }

    /// The words of a problem come back when somebody points at its "!" or clicks it.
    public func readAgain() {
        guard state.hasMore else { return }
        forgetReading()
        refresh(now: Mono.now)
    }

    public func resume() { session.resume() }
    public func remember() { session.remember() }

    public func answer(_ yes: Bool, to id: UUID, now: Double = Mono.now) {
        settle(desk.answer(yes, to: id, now: now))
        refresh(now: now)
    }

    /// True when the key belonged to the question.
    @discardableResult public func key(_ code: UInt16, now: Double = Mono.now) -> Bool {
        guard let q = desk.question, let yes = ConfirmDesk.answer(forKeyCode: code) else { return false }
        answer(yes, to: q.id, now: now)
        return true
    }

    // MARK: the keyboard, only while the pill has it

    /// Starts on No, so that Return alone never agrees.
    public func focusQuestion() { focused = desk.question == nil ? nil : .no }
    public func dropFocus() { if focused != nil { focused = nil } }

    /// Tab and the arrows move, Return and Space press. A yes counts only when a real key was pressed.
    @discardableResult public func focusedKey(_ code: UInt16, isReal: Bool, now: Double = Mono.now) -> Bool {
        guard let q = desk.question, let at = focused else { return false }
        switch code {
        case 48, 123, 124: focused = at == .no ? .yes : .no
        case 36, 49, 76:
            if at == .yes, !isReal { return false }
            answer(at == .yes, to: q.id, now: now)
        default: return key(code, now: now)
        }
        return true
    }

    private func settle(_ a: ConfirmDesk.Answer?) {
        if let a { session.answer(a.yes, to: a.id) }
    }

    /// The small pill's button stays under a resting pointer. What the person must read comes first.
    private var holds: Bool {
        state.isCompact && !clicked && [.stop, .start, .type].contains(hovered) && !snapshot.opening && snapshot.problem == nil && snapshot.phase != .failed
    }

    /// True while the pill still waits with its words. After a moment nobody was about to press, and it opens.
    private func hold(_ wanted: Bool) -> Bool {
        guard wanted else { holding?.wait.cancel(); holding = nil; return false }
        if holding == nil {
            holding = (false, Task { [weak self, holdTime] in
                try? await Task.sleep(for: .seconds(holdTime))
                guard !Task.isCancelled, let self else { return }
                holding?.isOver = true
                refresh(now: Mono.now)
            })
        }
        return holding?.isOver == false
    }

    private func refresh(now: Double) {
        if desk.question == nil { dropFocus() }
        if snapshot.opening || (snapshot.phase != .idle && snapshot.startedAt != nil) { readLine = nil }
        let words = snapshot.problem ?? snapshot.caption
        func state(held: Bool) -> PillState {
            PillState(snapshot, closed: desk.closed, read: readLine == words,
                      hint: snapshot.caption == captionBefore ? "" : snapshot.caption, ready: ready,
                      held: held, typesOnly: typesOnly)
        }
        var next = state(held: false)
        if hold(!next.isCompact && holds) { next = state(held: true) }
        waitForExpiry(now: now)
        waitForReading([.idle, .failed].contains(snapshot.phase) && next.note == nil && !next.line.isEmpty && !snapshot.silent ? words : nil)
        if self.state.stopEndsTask, !next.stopEndsTask { taskEndedAt = now }
        guard next != self.state || snapshot.phase != toldPhase else { return }
        toldPhase = snapshot.phase
        if next != self.state { motion.go(next.mode, at: now); self.state = next }
        changed()
    }

    /// The session never clears its last caption, so the pill puts it away.
    private func waitForReading(_ line: String?) {
        guard line != reading?.line else { return }
        reading?.wait.cancel()
        reading = nil
        guard let line else { return }
        let time = readTime * (snapshot.problem == nil ? 1 : Self.problemStays)
        reading = (line, Task { [weak self] in
            // Its button does not vanish under the pointer.
            repeat { try? await Task.sleep(for: .seconds(time)) } while !Task.isCancelled && [.fix, .resume, .remember].contains(self?.hovered)
            guard !Task.isCancelled, let self else { return }
            readLine = line
            refresh(now: Mono.now)
        })
    }

    private func forgetReading() { waitForReading(nil); readLine = nil }

    private func waitForExpiry(now: Double) {
        expiry?.cancel()
        guard let q = desk.question else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, q.expires - now)))
            guard !Task.isCancelled, let self else { return }
            let t = max(Mono.now, q.expires)
            self.settle(self.desk.expire(now: t))
            self.refresh(now: t)
        }
    }
}
