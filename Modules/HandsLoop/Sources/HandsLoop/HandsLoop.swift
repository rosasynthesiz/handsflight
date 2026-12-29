#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Joins ears, reflex, brain, gate and hands. All events go through one inbox, so their order is always clear.
public final class HandsLoop: SessionControl, @unchecked Sendable {
    enum Mail: Sendable {
        case ear(EarEvent, Int)
        case submit(String, Int, byHand: Bool)
        /// With the time at which the person asked for it.
        case cut(Why, Double)
        case resume(Int)
        case answer(Bool, UUID)
        case ended(Int, Outcome)
        case expired(UUID)
        /// The person moved the mouse and let go of it. True when the same app is still in front.
        case rested(Bool)
        /// No new words came for a moment after this partial.
        case lull(Heard, Int)
        /// The brain's word on `doubt`: were they meant for us? Nil when it took too long, and with the reason when it could not say.
        case meant(UUID, Bool?, String?)
        case ask(UUID, String, CGRect?, Int, CheckedContinuation<Bool, Never>)
        case dropAsk(UUID)
        /// The ears listen now, or could not start and why. The answer is false when that leaves nothing to do for this session.
        case heardOpen(String?, first: Bool, CheckedContinuation<Bool, Never>)
        case close(CheckedContinuation<Task<Void, Never>?, Never>)
        case remember
        /// The last step of the task that ended then was looked at.
        case learned(Double)
    }
    /// `pause`: the person asked for it. `takeover`: they used the mouse or the keyboard.
    enum Why: Equatable, Sendable {
        case voice, button, close, pause, takeover(Touch?)
        var log: (tag: String, numbers: [String: Double]) {
            switch self {
            case .voice: ("voice", [:])
            case .button: ("button", [:])
            case .close: ("close", [:])
            case .pause: ("pause", [:])
            case .takeover(nil): ("takeover", [:])
            case .takeover(.click): ("takeover click", [:])
            case .takeover(.key): ("takeover key", [:])
            case .takeover(.scroll): ("takeover scroll", [:])
            case .takeover(.move(let far)): ("takeover move", ["points": far.rounded()])
            }
        }
        var isPause: Bool { switch self { case .pause, .takeover: true; default: false } }
    }

    let parts: Parts, cfg: LoopConfig
    let gateSwitch: Switch, board = Board(), console = Console(), hands = Hands()
    let post: AsyncStream<Mail>.Continuation
    private let inbox: AsyncStream<Mail>
    private let lock = NSLock()
    private var tasks: [Task<Void, Never>] = [], reader: Task<Void, Never>?
    /// Opens the microphone and loads the speech model. Done once somebody listens.
    private var opening: Task<Void, any Error>?
    /// `over`: closed, or the start failed. Such a session never opens anything again.
    private var graceUntil = 0.0, soundAt = 0.0, running = false, hearing = false, subscribed = false, over = false

    // Touched only by the inbox reader.
    var runner: Task<Void, Never>?, runID = 0, permit: Permit?
    var work: Work?, waiting = false, closed = false
    var paused = false { didSet { if !paused { rest?.cancel(); rest = nil } } }
    /// Waits for the person's hand to rest, when they only moved the mouse.
    var rest: Task<Void, Never>? { didSet { hands.rest = rest != nil } }
    var pausedBy = Why.pause, pausedAt = 0.0
    /// The Pause button, also when "stop" had ended the task a moment before.
    var pressedPauseAt = 0.0
    /// Set when a run ended by itself because of a stop whose message is still on its way.
    var interrupted = false
    /// A stop spoken in the middle of a sentence must not swallow the rest of that sentence.
    var bridge: (from: Int, to: Int, utterance: Int)?
    /// `wasStopped`: the person ended it. What is said next may well be for somebody else.
    var last: (work: Work, end: String, at: Double, wasStopped: Bool)?
    /// What a stop or our own end left unfinished. Only the person's words or the play button take it up.
    var left: (work: Work, at: Double)? { didSet { board.update { [can = left != nil] in $0.canGoOn = can } } }
    /// The last task, for "remember that".
    var lesson: Lesson? { didSet { board.update { [can = lesson?.job != nil] in $0.canRemember = can } } }
    var lastDone: Work?
    var utterance = -1, ignoreThrough = -1
    /// When the voice of each of the last utterances began, and when the person last pressed Stop.
    var voices: [Int: Double] = [:], stoppedAt = 0.0
    /// When the ears began to listen, or a small step such as a scroll was done.
    var openedAt = 0.0
    /// A stop or pause obeyed in the middle of an utterance, with the last word heard by then.
    var brake: (utterance: Int, word: String, isPause: Bool)?
    private var usedAt = 0.0
    /// "Just a second" has paused the hands. When the whole sentence was for somebody else, they go on by themselves.
    var pausedIn: Int?, goesOnAfter: UUID?
    var early: (text: String, utterance: Int)?, earlyCount = 0, lastPartial = "", prepared: [Action] = []
    /// Words that could be talk between people, in the order they were said. The brain is asked about each, and nothing happens until it answers.
    var doubts: [Doubt] = []
    struct Doubt {
        /// A pause in the middle of a sentence makes two of it, and they are judged together.
        let id: UUID, said: [Sentence]
        var epoch: Int
        /// The task they would be: its run already thinks, and holds everything back. Only one of them has it.
        let guess: (work: Work, run: Int)?, asking: [Task<Void, Never>]
        /// Clear words that these softer ones may belong to. Those are judged on their own, and decide first.
        let after: UUID?
        /// Said during a task or right after it, so most likely about it.
        let isNearTask: Bool
        /// The task that was open when they were said.
        let task: Work?
        /// The brain has said yes, and only `after` is still missing.
        var isAgreed = false
        /// The answer takes long. The rest goes on without it.
        var isLate = false
        var text: String { Words.joined(said) }
        var spokenAt: Double { said.last!.at }
        var isFaint: Bool { said.last!.isFaint }
    }
    /// Talk that was not for us. It may turn out to be the first half of the next request.
    var overheard: (text: String, at: Double)?
    /// Words are coming in and their final form is not known yet.
    var talking = false
    /// A television does not stop talking. Its words hold the hands back only until then.
    var talkUntil = 0.0
    var isListening: Bool { talking && Mono.now < talkUntil }
    /// Since when the room talks without a real pause and nothing of it was for us, and when it was heard last.
    var roomSince = 0.0, roomHeard = 0.0
    /// It has gone on for long, so the hands do not wait for it any more. Each sentence is still judged.
    var isRoomLoud: Bool { Mono.now - roomSince > cfg.talkSeconds && Mono.now - roomHeard < cfg.roomPause }
    func roomTalks(from: Double, to: Double) {
        if from - roomHeard > cfg.roomPause { roomSince = from }
        roomHeard = max(roomHeard, to)
    }
    /// The brain is asked once more about a single sentence, and no doubt waits for the answer.
    var asides: [Task<Void, Never>] = []
    /// The words being handled were typed, so they are meant for us.
    var typed = false
    /// The brain could not be reached or refused the last time. Until it answers again nothing is tried before the final words.
    var brainDown = false
    /// All money spent before this task.
    var spentBefore: Double?
    /// The message "Not for me", while it shows.
    var notForMe: Int?
    /// The utterance the head start listens to.
    var guessOf = -1
    /// `more` counts how often the person got more time to answer.
    var question: (id: UUID, text: String, shown: Double, expires: Double, more: Int, run: Int, reply: CheckedContinuation<Bool, Never>)?

    public init(parts: Parts, config: LoopConfig = LoopConfig()) {
        FineTimer.start()
        self.parts = parts; cfg = config; gateSwitch = Switch(parts.motor)
        (inbox, post) = AsyncStream.makeStream(of: Mail.self, bufferingPolicy: .unbounded)
    }

    // MARK: outside calls

    public func snapshots() -> AsyncStream<SessionSnapshot> { board.stream() }
    public var state: SessionSnapshot { board.current }

    public func start() async { await start(deaf: false) }

    public func start(deaf: Bool) async {
        let (first, ears) = lock.withLock { () -> (Bool, Task<Void, any Error>?) in
            if over { return (false, nil) }
            let first = !running
            running = true
            if deaf || hearing { return (first, nil) }
            hearing = true
            // At the same time as the rest: the person starts talking right after the click.
            opening = Task { try await listen() }
            return (first, opening)
        }
        guard first || ears != nil else { return }
        if ears != nil { board.update { $0.opening = true } }
        if first {
            do { try await wake() } catch { return await giveUp(Runner.plain(error)) }
            board.update { if $0.phase == .off { $0.phase = .idle; $0.problem = nil }; $0.deaf = deaf }
        }
        if let ears {
            var problem: String?
            do { try await ears.value } catch { problem = Runner.plain(error, or: "Listening didn't start. Please turn it on again.") }
            let goesOn = await withCheckedContinuation { mail(.heardOpen(problem, first: first, $0), else: $0, false) }
            if let problem {
                if !goesOn, isOpen { await giveUp(problem) }
                return
            }
        }
        if first, isRunning { await parts.brain.warm() }
    }

    /// Everything but the ears.
    private func wake() async throws {
        gateSwitch.cut()
        lock.withLock { reader = Task { [weak self, inbox] in for await m in inbox { self?.handle(m) } } }
        try parts.motor.check()
        do { try await parts.eyes.start() }
        catch { throw Trouble(Runner.plain(error, or: "I can't see the screen yet. Please turn listening on again.")) }
        if let person = parts.person, isRunning {
            let s = person.events()
            do { try person.start() }
            catch { throw Trouble(Runner.plain(error, or: "I can't notice your keyboard and mouse yet. Please turn listening on again.")) }
            spawn { [weak self] in for await e in s { self?.person(e) } }
        }
        if let watching = parts.watching, isRunning { spawn { [board] in for await on in watching { board.update { $0.watching = on } } } }
        // Shut down while starting: nothing may be watched or heard after that.
        if !isRunning { throw CancellationError() }
    }

    private func listen() async throws {
        guard let ears = parts.ears else { return }
        if lock.withLock({ defer { subscribed = true }; return !subscribed }) {
            let s = ears.events()
            spawn { [weak self] in
                for await e in s {
                    guard let self else { return }
                    if case .level(let l) = e { self.sound(l); continue }
                    self.post.yield(.ear(e, self.gateSwitch.now))
                }
            }
        }
        do {
            try Task.checkCancellation()
            try await ears.start()
            // The start failed or ended meanwhile.
            if Task.isCancelled || !isOpen { throw CancellationError() }
        } catch {
            await ears.stop()
            throw error
        }
    }

    /// After a failed start nothing may stay open, whatever failed and however far the rest had come.
    private func giveUp(_ why: String) async {
        lock.withLock { over = true }
        _ = await close()
        if isRunning { board.update { $0.phase = .failed; $0.problem = why; $0.opening = false } }
        parts.person?.stop()
        parts.brain.close()
        await deafen()
        await parts.eyes.stop()
    }

    /// Closes the microphone. A "stop" that comes while it is just opening is lost, so the opening is ended first.
    private func deafen() async {
        let o = lock.withLock { opening }
        o?.cancel()
        _ = await o?.result
        await parts.ears?.stop()
    }

    /// Ends the work and takes no more. What it returns may still be winding down.
    private func close() async -> Task<Void, Never>? {
        await withCheckedContinuation { mail(.close($0), else: $0, nil) }
    }
    /// A letter that wants an answer. After the end nobody reads it.
    private func mail<T>(_ m: Mail, else c: CheckedContinuation<T, Never>, _ none: T) {
        if case .terminated = post.yield(m) { c.resume(returning: none) }
    }

    public func shutdown() async {
        gateSwitch.cut()
        guard lock.withLock({ over = true; if !running { return false }; running = false; return true }) else { return }
        let run = await close()
        parts.person?.stop()
        // Before waiting for the run: an action that hangs must not keep the microphone open.
        await deafen()
        await run?.value
        parts.brain.close()
        await parts.eyes.stop()
        post.finish()
        let (t, last) = lock.withLock { defer { tasks = [] }; return (tasks, reader) }
        for x in t { x.cancel(); await x.value }
        await last?.value
        board.update { $0 = SessionSnapshot() }
        board.finish()
    }

    public func stopNow() { gateSwitch.cut(); post.yield(.cut(.button, Mono.now)) }
    public func pause() { gateSwitch.cut(); post.yield(.cut(.pause, Mono.now)) }
    public func resume() { grace(); post.yield(.resume(gateSwitch.now)) }
    public func answer(_ yes: Bool, to q: UUID) { grace(); post.yield(.answer(yes, q)) }
    public func remember() { grace(); post.yield(.remember) }
    public func submit(_ text: String, byHand: Bool) { grace(); post.yield(.submit(text, gateSwitch.now, byHand: byHand)) }

    // MARK: helpers for the outside

    private var isRunning: Bool { lock.withLock { running } }
    private var isOpen: Bool { lock.withLock { running && !over } }
    private func spawn(_ f: @escaping @Sendable () async -> Void) { lock.lock(); if !over { tasks.append(Task(operation: f)) }; lock.unlock() }
    private func sound(_ level: Float) {
        lock.withLock { soundAt = Mono.now }
        board.update { $0.level = level }
        board.lose(nil)
    }
    private var isSilent: Bool { lock.withLock { hearing && Mono.now - soundAt > 0.2 } }
    private func grace() { lock.lock(); graceUntil = Mono.now + cfg.takeoverGrace; lock.unlock() }
    private struct Trouble: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    private func person(_ e: UserInputEvent) {
        switch e {
        case .escapeTwice: stopNow()
        case .tookOver: touched(nil)
        case .touched(let t): touched(t)
        }
    }

    /// They clicked, typed or scrolled since then.
    func hasUsed(since t: Double) -> Bool { lock.withLock { usedAt > t } }
    private func touched(_ t: Touch?) {
        // While a question is open the person is expected to use the mouse.
        let now = board.current, works = [.thinking, .acting].contains(now.phase) && !now.unsure
        guard lock.withLock({ Mono.now > graceUntil }) else { return }
        if case .move = t {} else { lock.withLock { usedAt = Mono.now } }
        guard works || hands.rest else {
            // For words that are not final or still judged nothing is done yet, so nothing has to stop. But what was seen for them may be
            // somewhere else now.
            if case .move = t { return }
            if board.activeRun != 0, now.phase != .confirming { stirred(t ?? .click, holds: true) }
            return
        }
        // No hand of ours is under way, so they only read on. In the middle of typing or clicking it is a takeover.
        if let t, [.scroll, .key].contains(t), !hands.areActing { return stirred(t) }
        if case .move(let way) = t {
            // The mouse alone changes nothing on the screen, so the next action only waits. One that uses the pointer or the keyboard
            // right now ends, or the two hands would fight.
            let far = way >= cfg.nudgePoints
            hands.moved(far ? cfg.restSeconds : cfg.nudgeSeconds, far: far)
            guard far, hands.areActing else { return Trace.shared.mark("nudge", ["points": way.rounded()]) }
        }
        takeover(t)
    }
    func takeover(_ t: Touch?) { gateSwitch.cut(); post.yield(.cut(.takeover(t), Mono.now)) }

    /// The work waits until they are done, as for the mouse. Letters for a field are the person's own text, and then it waits for a word.
    /// Where an app does not tell what has the focus, a key may be such a letter.
    /// - Parameter holds: the work may not do anything yet, so no letter of theirs is in its way.
    private func stirred(_ t: Touch, holds: Bool = false) {
        hands.stir(t == .click ? cfg.nudgeSeconds : cfg.restSeconds, t)
        Trace.shared.mark("nudge", tag: t == .key ? "key" : t == .scroll ? "scroll" : "click")
        let epoch = gateSwitch.now
        Task { [weak self, hands, map = parts.map] in
            guard !holds else { return }
            let front = await map.front()
            hands.began(in: front?.bundleID)
            guard let self, t == .key, front?.focused.map({ $0.role == "field" || $0.multiline }) ?? true, gateSwitch.now == epoch else { return }
            takeover(t)
        }
    }

    // MARK: inbox

    private func handle(_ m: Mail) {
        if closed {
            switch m {
            case .ask(_, _, _, _, let reply), .heardOpen(_, _, let reply): reply.resume(returning: false)
            case .close(let reply): reply.resume(returning: nil)
            default: break
            }
            return
        }
        switch m {
        case .ear(let e, let epoch): hear(e, epoch)
        case .submit(let t, let epoch, let byHand): if byHand || question == nil { said(t, epoch, from: Mono.now, to: Mono.now, utterance: nil) }
        case .cut(let why, let at):
            if why == .pause { pressedPauseAt = at }
            cut(why, at: at)
        case .resume(let epoch): carryOn(epoch, "button")
        case .rested(let same): rested(same)
        case .answer(let yes, let id): settleQuestion(yes, id: id)
        case .expired(let id): if let q = question, Mono.now >= q.expires { settleQuestion(false, id: id) }
        case .lull(let h, let epoch): if h.utterance == utterance, Words.same(h.text, lastPartial) { guess(h, epoch) }
        case .meant(let id, let yes, let problem): settleDoubt(id, yes, problem)
        case .ask(let id, let text, let place, let run, let reply): open(id, text, place, run, reply)
        case .heardOpen(let problem, let first, let reply): reply.resume(returning: heardOpen(problem, first))
        case .close(let reply): let r = runner; cut(.close); closed = true; reply.resume(returning: r)
        case .dropAsk(let id): settleQuestion(false, id: id, resumePhase: false)
        case .ended(let id, let o): ended(id, o)
        case .remember: keepLast()
        case .learned(let at): learned(at)
        }
    }

    /// False when the ears could not start and there is nothing else to do.
    private func heardOpen(_ problem: String?, _ first: Bool) -> Bool {
        if let problem {
            earsEnded(problem)
            closed = first && !live && !paused && !waiting && doubts.isEmpty
            return !closed
        }
        // They may have ended again by now.
        guard lock.withLock({ hearing }) else { return true }
        openedAt = Mono.now
        board.update {
            $0.opening = false; $0.deaf = false
            if $0.startedAt == nil { $0.problem = nil }
            if $0.phase == .idle, $0.startedAt == nil, $0.note == nil { $0.caption = "Listening. Say what to do." }
        }
        return true
    }

    /// Nobody listens any more. A task goes on, and listening can be turned on again.
    private func earsEnded(_ why: String) {
        dropGuess(); lastPartial = ""; talking = false; release()
        // The next ears count their utterances from the beginning. `stoppedAt` stays: words from before a Stop stay unheard.
        utterance = -1; ignoreThrough = -1; guessOf = -1; voices = [:]; brake = nil; bridge = nil; early = nil
        lock.withLock { hearing = false }
        board.lose(nil)
        board.update { [paused] in
            $0.deaf = true; $0.opening = false; $0.level = 0; $0.problem = why
            if $0.phase == .hearing { $0.phase = paused ? .paused : .idle; $0.unsure = false }
        }
    }

    /// Shows a short message for a moment. What it covers goes on.
    @discardableResult func flash(_ text: String, _ seconds: Double) -> Int {
        let id = board.cover(text)
        Task { [board] in try? await Task.sleep(for: .seconds(seconds)); board.uncover(id) }
        return id
    }

    private func hear(_ e: EarEvent, _ epoch: Int) {
        switch e {
        case .ready, .level: break
        case .notice(let what):
            flash(what, cfg.noticeSeconds)
            // A microphone sends something all the time, also when nobody talks. Without it the message is about the
            // microphone itself, and stays.
            Task { try? await Task.sleep(for: .milliseconds(300)); if isSilent { board.lose(what) } }
        case .failed(let why): earsEnded(why)
        case .speechStarted(let u, let t):
            // A head start stays: the final words of the utterance before may still be on their way.
            utterance = u; earlyCount = 0; lastPartial = ""; talking = false
            voices[u] = t; voices = voices.filter { $0.key > u - 8 }
            // While the ears load they keep what is said, so it can arrive long after a Stop.
            if t <= stoppedAt { ignoreThrough = max(ignoreThrough, u); return }
            if !live, question == nil { board.update { [waiting] in $0.phase = .hearing; $0.heard = ""; $0.unsure = !waiting } }
        case .partial(let h):
            guard h.utterance == utterance, h.utterance > ignoreThrough else { return }
            partial(h, epoch)
        case .final(let h):
            guard h.utterance > ignoreThrough, let began = voices[h.utterance] else { return }
            Trace.shared.mark("final", ["ms": Mono.ms(since: h.speechEnd)])
            board.update { $0.heard = h.text }
            // No words after all.
            if h.text.allSatisfy(\.isWhitespace) { return nothing(h.utterance) }
            said(h.text, epoch, from: began, to: h.speechEnd, utterance: h.utterance, isFaint: h.isFaint)
        case .nothing(let u):
            nothing(u)
        }
    }

    /// A sound that was no talk.
    private func nothing(_ u: Int) {
        if u >= guessOf { dropGuess() }
        guard u == utterance else { return }
        lastPartial = ""; talking = false
        release()
        quiet()
    }

    private func partial(_ h: Heard, _ epoch: Int) {
        board.update { $0.heard = h.text }
        let r = parts.reflex.match(h.text, isFinal: false, map: nil)
        if r == .control(.stop) || isUrgentStop(h.text, isFinal: false) {
            // "Stop the music" is a wish of its own when we did nothing that could be stopped.
            let had = isUnderWay || question != nil || left.map { Mono.now - $0.at < cfg.noticeSeconds } ?? false
            let now = gateSwitch.cut(); bridge = (now - 1, now, h.utterance)
            cut(.voice); if had { brake = (h.utterance, Words.list(h.text).last ?? "", false) }
            return
        }
        if case .control(.pause) = r {
            // "One moment", "one moment please": the words of one sentence come one by one.
            let isAside = paused ? pausedIn == h.utterance : Words.isShortWhile(h.text)
            gateSwitch.cut(); cut(.pause)
            if paused { brake = (h.utterance, Words.list(h.text).last ?? "", true); if isAside { pausedIn = h.utterance } }
            return
        }
        talking = true
        if question != nil || isEcho(h.text, of: h.utterance) { return }
        let isRequest = address(h.text, at: h.time, isFaint: h.isFaint) == .request
        let began = voices[h.utterance] ?? h.time
        roomTalks(from: began, to: h.time)
        talkUntil = isRequest || (!h.isFaint && (Words.corrects(h.text) || Words.forbids(h.text))) ? began + cfg.wishSeconds : roomSince + (!h.isFaint && roomSince >= began ? cfg.sentenceSeconds : cfg.talkSeconds)
        if !live || isHeadStart { board.update { [waiting] in $0.phase = .hearing; $0.unsure = !isRequest && !waiting } }
        if live, !isHeadStart {
            // The person is talking over a running task. Nothing risky happens until we know what they said.
            if isListening { permit?.set(.safe) } else { release() }
            return
        }
        let settled = h.time - h.speechEnd >= cfg.headStartQuiet || Words.same(h.text, lastPartial)
        lastPartial = h.text
        guard !paused, !waiting else { return }
        if !settled {
            let post = self.post, wait = cfg.headStartLull
            Task { try? await Task.sleep(for: .seconds(wait)); post.yield(.lull(h, epoch)) }
        }
        // "Open Notes" can still go on with "only when I say so". In "open Notes and write" it is one step of more.
        if case .prepare(let acts) = r, early == nil, !(acts.contains(where: Self.goesElsewhere) && isWhole(h.text)) {
            let new = acts.filter { $0.isSafeEarly && !prepared.contains($0) }
            if !new.isEmpty { return startHeadStart(h, epoch, script: new) }
        }
        if settled { guess(h, epoch) }
    }

    /// Starts the brain on words that have stopped changing.
    private func guess(_ h: Heard, _ epoch: Int) {
        guard question == nil, !paused, !waiting, !brainDown, !live || isHeadStart, h.utterance > ignoreThrough else { return }
        guard cfg.headStart, earlyCount < cfg.maxHeadStarts, h.text.split(separator: " ").count >= 2, address(h.text, at: h.time, isFaint: h.isFaint) == .request else { return }
        if let e = early, Words.same(e.text, h.text) { return }
        // Nor may a remembered task become one of the model.
        if isWhole(h.text) || parts.jobs?.begins(with: h.text) == true { return }
        startHeadStart(h, epoch, script: nil)
    }
    /// The words so far are a simple command with nothing after it.
    private func isWhole(_ text: String) -> Bool {
        switch parts.reflex.match(text, isFinal: true, map: nil) {
        case .act, .control(.remember), .control(.forget): true
        default: false
        }
    }

    /// Runs with a permit that lets only easy-to-undo actions through.
    private func startHeadStart(_ h: Heard, _ epoch: Int, script: [Action]?) {
        let done = isHeadStart ? doneSoFar : [], tape = isHeadStart ? work?.tape : nil
        // All guesses on one utterance and the task they lead to share one money limit.
        if !isHeadStart { newTask() }
        endRun()
        guessOf = h.utterance
        if let script { prepared += script } else { early = (h.text, h.utterance); earlyCount += 1 }
        let w = Work([Sentence(h.text, at: voices[h.utterance] ?? h.time, end: h.speechEnd, isFaint: h.isFaint, in: parts.map)], history: before() + done, script: script, spent: spentBefore, tape: tape ?? Tape(touches: hands.touches))
        work = w
        begin(w, epoch, .safe, script: script)
    }
}
