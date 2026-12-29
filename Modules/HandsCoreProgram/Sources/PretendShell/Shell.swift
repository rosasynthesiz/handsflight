import Foundation
import HandsCore
import HandsSim
import HandsWire

/// The other half of HandsFlight, without Windows: starts the real core as its child, speaks the wire with it, and has the practice screen,
/// the pretend person and the pretend model behind it.
public final class PretendShell: SessionControl, @unchecked Sendable {
    public struct Options: Sendable {
        public var looksPerSecond = 15.0
        /// A speech service. The core then hears sound from `mic` instead of being told the words.
        public var speech: String?
        public var privateApps: [String] = []
        /// The model is shown the screen as it changes, over a line that stays open.
        public var live = false
        /// Kinds of questions that get no answer.
        public var mute: Set<String> = []
        public var program = Child.core()
        /// Prints the core's log at the end, and what the pill showed.
        public var talks = false
        public init() {}
    }

    public let child: Child, wire: Wire, mic: PretendMic
    public let model: PretendModel
    private let desk: Desk, options: Options, person: SimPerson, ears: SimEars
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-practice-" + UUID().uuidString)
    private let out = Broadcast<SessionSnapshot>(keep: 64)
    /// Guards the rest, and is held while an event is done: a stop comes before it or after it.
    private let lock = NSLock()
    private var stops = 0, isBlocked = true, phase = Phase.off, tasks: [Task<Void, Never>] = [], looking: Task<Void, Never>?
    private var isSeen = true, isOver = false, mayShow: [String: Bool] = [:], refused: Set<String> = []
    /// Questions of these kinds get an `error`, as from a program that is busy.
    public func refuse(_ kinds: Set<String>) { lock.withLock { refused = kinds } }
    /// How many events came while nothing may be pressed. None of them did anything.
    public private(set) var late = 0
    /// How many groups of events were for a window that was not there any more, and how many events pressed something without naming a window.
    public private(set) var moved = 0, unnamed = 0
    /// For tests: all windows get new numbers.
    public func remakeWindows() { desk.remake() }
    private var cut: (letters: Int, then: @Sendable () -> Void)?
    /// For tests: the next text is cut after so many letters, because the window changes in the middle of it.
    public func cutText(after letters: Int, then: @escaping @Sendable () -> Void) { lock.withLock { cut = (letters, then) } }
    /// For tests: changes the answers about the screen before they are sent, by the kind of the question.
    private var dress: (@Sendable (String, [String: Any]) -> [String: Any])?
    public func dress(_ f: @escaping @Sendable (String, [String: Any]) -> [String: Any]) { lock.withLock { dress = f } }
    private var watcher: (@Sendable (Packet) -> Void)?
    /// For tests: gets every message of the core before it is obeyed.
    public func watch(_ f: @escaping @Sendable (Packet) -> Void) { lock.withLock { watcher = f } }
    public var log: URL { folder.appendingPathComponent("HandsFlight.log") }

    public init(_ p: SimParts, options: Options = Options()) throws {
        self.options = options; person = p.input; ears = p.ears
        desk = Desk(p)
        model = PretendModel(p.brain, scale: p.world.clock.scale, maps: { [desk] in desk.known }, frame: { [desk] in desk.look() })
        child = try Child(options.program)
        wire = child.wire
        mic = PretendMic(wire)
        wire.start({ [weak self] in self?.take($0) }, end: { [weak self] _ in self?.gone() })
        wire.send("hello", ["wire": 1, "version": "0.1.0"])
        var provider = ["name": "Practice", "baseURL": model.url, "model": "practice", "keyName": "PRACTICE_KEY"]
        if options.live { provider["live"] = "practice-live" }
        wire.send("settings", ["provider": provider,
                               "ears": options.speech.map { ["kind": "service", "baseURL": $0, "model": "speech", "keyName": "PRACTICE_KEY"] } ?? ["kind": "words"],
                               "confirmSeconds": 20, "privateApps": options.privateApps, "ownShortcuts": ["ctrl+alt+space"], "folder": folder.path])
    }

    // MARK: what the core says

    private func take(_ p: Packet) {
        let f = p.fields
        lock.withLock { watcher }?(p)
        switch p.kind {
        case "hello": break
        case "state": show(Self.snapshot(f))
        case "input": lock.withLock {
                let events = f.list("e"), window = f.int("win")
                if window == nil { unnamed += events.filter { $0.text("t") == "down" || $0.isOn("down") }.count }
                if isBlocked { late += events.count; return wire.refuse(p, "stopped") }
                // Looked at once more right before the first event.
                if let window, window != desk.window { moved += 1; return wire.refuse(p, "moved") }
                if window != nil, let (letters, then) = cut, let text = events.first(where: { $0.text("t") == "text" })?.text("s"), text.utf16.count > letters {
                    cut = nil; moved += 1
                    desk.press(Fields(["t": "text", "s": String(text.prefix(letters)), "down": true]))
                    then()
                    return wire.reply(p, ["error": "moved", "letters": letters])
                }
                for e in events { desk.press(e) }
                wire.reply(p)
            }
        case "activate": lock.withLock { if isBlocked { late += 1 } else { desk.activate(f.text("app")) } }
        case "release": lock.withLock { isBlocked = true; desk.letGo() }
        // A core that has not heard of every stop yet may not go on.
        case "resume": lock.withLock { if f.int("stops") == stops { isBlocked = false } }
        case "seen": lock.withLock { isSeen = true }
        case "eyes":
            look(f.isOn("on"))
            wire.reply(p)
        case "mic":
            mic.turn(f.isOn("on"))
            wire.reply(p, ["rate": 16000])
        case "clipboardRestore": desk.putBack(f)
        case "jpeg": wire.reply(p, bytes: [0xFF, 0xD8, 0xFF, 0xD9])
        case _ where p.id == nil || options.mute.contains(p.kind): break
        case _ where lock.withLock({ refused.contains(p.kind) }): wire.refuse(p, "It does not answer.")
        default:
            Task { [self] in
                do {
                    // The names in our tables are those of Windows, on a Mac too.
                    try await OS.$here.withValue(.windows) {
                        let isPrivate = desk.isAboutScreen(p) ? await !mayLook() : false
                        let answer = try await desk.answer(p, mayMove: lock.withLock { !isBlocked }, isPrivate: isPrivate)
                        wire.reply(p, lock.withLock { dress }?(p.kind, answer) ?? answer)
                    }
                } catch { wire.refuse(p, (error as? Desk.Refusal)?.why ?? "\(error)") }
            }
        }
    }

    private func gone() {
        lock.withLock { isBlocked = true; desk.letGo(); isOver = true }
        mic.turn(false)
        show(SessionSnapshot())
    }
    private func show(_ s: SessionSnapshot) {
        lock.withLock { phase = s.phase }
        if options.talks { print(String(format: "%.3f", Mono.now), "pill", s.phase, [s.heard, s.caption, s.question?.text ?? "", s.note?.text ?? "", s.problem ?? ""].filter { !$0.isEmpty }.joined(separator: " | ")) }
        out.send(s)
    }

    /// Asked once for each program and title. Without an answer nothing is shown.
    private func mayLook() async -> Bool {
        let (program, title) = desk.front, name = program + "\n" + title
        if let known = lock.withLock({ mayShow[name] }) { return known }
        guard let ok = try? await wire.ask("mayLook", ["program": program, "title": title], within: 2).fields.isOn("ok") else { return false }
        lock.withLock { mayShow[name] = ok }
        return ok
    }

    private func look(_ on: Bool) {
        let task = on ? Task.detached { [self] in
            var sent: UInt64?
            while !Task.isCancelled {
                let isPrivate = await !mayLook()
                if let f = desk.look() {
                    // A private window is black in the picture. Here that is the whole screen.
                    let seq = isPrivate ? 0 : f.seq
                    if seq == sent { wire.send("still", ["time": f.time]) } else if lock.withLock({ isSeen }) {
                        lock.withLock { isSeen = false }
                        sent = seq
                        let size = [f.image.width, f.image.height]
                        wire.send("frame", Fields.filled(["seq": Int(seq), "time": f.time, "size": size, "area": Fields.list(f.bounds), "dirty": isPrivate ? nil : f.changedRect.flatMap(Fields.list).map { [$0] }]),
                                  bytes: isPrivate ? [UInt8](repeating: 0, count: size[0] * size[1] * 4) : Desk.bytes(f.image))
                    }
                }
                try? await Task.sleep(for: .seconds(1 / options.looksPerSecond))
            }
        } : nil
        lock.withLock { looking?.cancel(); looking = task; isSeen = true }
    }

    static func snapshot(_ f: Fields) -> SessionSnapshot {
        var s = SessionSnapshot(phase: Phase(rawValue: f.text("phase")) ?? .off, heard: f.text("heard"), caption: f.text("caption"), level: Float(f.number("level") ?? 0),
                                steps: f.int("steps") ?? 0, startedAt: f.number("startedAt"), usd: f.number("usd") ?? 0, point: f.point("at"), problem: f.string("problem"), unsure: f.isOn("unsure"))
        s.question = f.inner("question").flatMap { q in
            UUID(uuidString: q.text("id")).map { .init(id: $0, text: q.text("text"), say: q.text("say"), expires: q.number("expires") ?? 0) }
        }
        s.note = f.inner("note").flatMap { n in
            UUID(uuidString: n.text("id")).map { .init(id: $0, n.text("kind") == "answer" ? .answer : .question, n.text("text"), heard: n.text("heard"), place: n.area("area")) }
        }
        s.wantsSilence = f.isOn("wantsSilence"); s.deaf = f.isOn("deaf"); s.opening = f.isOn("opening"); s.silent = f.isOn("silent"); s.canGoOn = f.isOn("canGoOn")
        s.canRemember = f.isOn("canRemember"); s.fromMemory = f.isOn("fromMemory")
        return s
    }

    // MARK: what the person does

    public func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }
    public func start() async { await start(deaf: false) }
    public func start(deaf: Bool) async {
        let words = ears.events(), touches = person.events()
        lock.withLock {
            tasks += [
                Task { [wire] in for await e in words { if let f = Self.fields(e) { wire.send("heard", f) } } },
                Task { [weak self] in
                    for await e in touches {
                        switch e {
                        case .escapeTwice: self?.stop("escape")
                        case .tookOver: self?.wire.send("person", ["did": "click"])
                        case .touched(.move(let far)): self?.wire.send("person", ["did": "move", "far": far])
                        case .touched(let t): self?.wire.send("person", ["did": "\(t)"])
                        }
                    }
                },
            ]
        }
        wire.send("session", Fields.filled(["on": true, "deaf": deaf]))
        let end = Mono.now + 15
        while lock.withLock({ phase == .off && !isOver }), Mono.now < end { try? await Task.sleep(for: .milliseconds(2)) }
    }

    private static func fields(_ e: EarEvent) -> [String: Any]? {
        func heard(_ kind: String, _ h: Heard) -> [String: Any] {
            Fields.filled(["e": kind, "utterance": h.utterance, "text": h.text, "speechEnd": h.speechEnd, "time": h.time, "faint": h.isFaint])
        }
        return switch e {
        case .speechStarted(let n, let t): ["e": "started", "utterance": n, "time": t]
        case .partial(let h): heard("partial", h)
        case .final(let h): heard("final", h)
        case .nothing(let n): ["e": "nothing", "utterance": n]
        default: nil
        }
    }

    /// The shell stops by itself, and only then tells the core.
    public func stop(_ why: String) {
        lock.withLock {
            isBlocked = true; stops += 1; desk.letGo()
            wire.send("stopped", ["why": why])
        }
    }
    public func stopNow() { stop("button") }
    public func pause() { wire.send("do", ["what": "pause"]) }
    public func resume() { wire.send("do", ["what": "resume"]) }
    public func remember() { wire.send("do", ["what": "remember"]) }
    public func answer(_ yes: Bool, to question: UUID) { wire.send("do", Fields.filled(["what": "answer", "question": question.uuidString, "yes": yes])) }
    public func submit(_ text: String, byHand: Bool = true) { wire.send("do", ["what": "submit", "text": text, "byHand": byHand]) }

    public func shutdown() async {
        wire.send("session")
        let end = Mono.now + 3
        while lock.withLock({ phase != .off && !isOver }), Mono.now < end { try? await Task.sleep(for: .milliseconds(5)) }
        lock.withLock { looking?.cancel(); for t in tasks { t.cancel() }; tasks = [] }
        wire.finish(within: 1)
        child.closeInput()
        if await child.exitCode(within: 3) != 0 {
            FileHandle.standardError.write(Data("The core did not end well: \(child.process.isRunning ? "it still runs" : "code \(child.process.terminationStatus)")\n".utf8))
            child.kill()
        }
        if options.talks { print((try? String(contentsOf: log, encoding: .utf8)) ?? "no log") }
        try? FileManager.default.removeItem(at: folder)
    }
}
