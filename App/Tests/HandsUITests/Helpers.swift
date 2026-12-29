import Foundation
import HandsCore
@testable import HandsUI

/// Records what the UI asks for.
final class FakeSession: SessionControl, @unchecked Sendable {
    struct Answer: Equatable { var yes: Bool; var id: UUID }
    let out = Broadcast<SessionSnapshot>()
    private let lock = NSLock()
    private var _answers: [Answer] = [], _stops = 0, running = false
    var answers: [Answer] { lock.withLock { _answers } }
    var stops: Int { lock.withLock { _stops } }
    func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }
    /// What `start` leads to, and how long `shutdown` takes.
    var opens = Phase.idle, closing = Duration.zero
    var name = ""
    var log: @Sendable (String) -> Void = { _ in }
    func start() async { await start(deaf: false) }
    func start(deaf: Bool) async {
        lock.withLock { running = true }
        log("start \(name)" + (deaf ? " deaf" : ""))
        var s = SessionSnapshot(phase: opens)
        s.deaf = deaf
        out.send(s)
    }
    /// Like the real one: without a start before it, or a second time, it does nothing.
    func shutdown() async {
        try? await Task.sleep(for: closing)
        if lock.withLock({ defer { running = false }; return running }) { log("end \(name)") }
    }
    func stopNow() { lock.withLock { _stops += 1 } }
    func pause() {}
    func resume() {}
    func answer(_ yes: Bool, to question: UUID) { lock.withLock { _answers.append(.init(yes: yes, id: question)) } }
    func submit(_ text: String, byHand: Bool) { log("submit \(name)\(byHand ? "" : " by a program")") }
}

func asking(_ id: UUID = UUID(), _ text: String = "Send it?", expires: Double) -> SessionSnapshot {
    SessionSnapshot(phase: .confirming, question: .init(id: id, text: text, expires: expires), startedAt: 1)
}

/// macOS and speech services, without either.
final class FakeEars: EarsHelper, @unchecked Sendable {
    struct Broken: LocalizedError { var errorDescription: String? }
    private let lock = NSLock()
    private var known: [HeardLanguage], _asked: [String] = []
    var speech: [SpeechModelInfo] = []
    var fails = false, says = "No internet connection."
    /// As a server that wants a key.
    var refuses = false
    var asked: [String] { lock.withLock { _asked } }
    init(_ known: [HeardLanguage] = [.init(id: "en-IN", name: "English (India)", isReady: true)]) { self.known = known }
    private func note(_ s: String) { lock.withLock { _asked.append(s) } }
    func languages() async -> [HeardLanguage] { lock.withLock { known } }
    func prepare(_ ears: EarsChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        note("get \(ears.language)")
        progress(0.5)
        try? await Task.sleep(for: .milliseconds(30))
        if fails { throw Broken(errorDescription: says) }
        lock.withLock { for i in known.indices where known[i].id == ears.language { known[i].isReady = true } }
    }
    func test(_ ears: EarsChoice) async throws { note("test"); if fails { throw Broken(errorDescription: says) } }
    func models(for ears: EarsChoice) async throws -> [SpeechModelInfo] {
        if refuses { throw KeyRefused() }
        if fails { throw Broken(errorDescription: says) }
        return speech
    }
}

@MainActor func setupModel(_ store: SettingsStore? = nil, probe: FakeProbe = FakeProbe(), lister: FakeLister = FakeLister(), keys: FakeKeys = FakeKeys(),
                           ears: FakeEars = FakeEars(), fetcher: FakeFetcher = FakeFetcher(), programs: FakePrograms = FakePrograms(), jobs: FakeJobs? = nil, mine: [String] = ["en-IN"], notice: String? = nil, taken: @escaping (HotKey) -> Bool = { _ in false }) -> SetupModel {
    SetupModel(store: store ?? scratchStore(), probe: probe, lister: lister, keys: keys, ears: ears, fetcher: fetcher, programs: programs, jobs: jobs, notice: notice, mine: mine, taken: taken)
}

final class FakePrograms: ProgramKeeper, @unchecked Sendable {
    private let lock = NSLock()
    private var _here = false, _did: [String] = []
    var here: Bool { get { lock.withLock { _here } } set { lock.withLock { _here = newValue } } }
    var did: [String] { lock.withLock { _did } }
    func isHere(_ p: BrainChoice.LocalProgram) -> Bool { here }
    func open(_ p: BrainChoice.LocalProgram) { lock.withLock { _did.append("open " + p.name) } }
    func get(_ p: BrainChoice.LocalProgram) { lock.withLock { _did.append("get " + p.name) } }
}

/// A download that goes on only when a test says so.
final class FakeFetcher: ModelFetcher, @unchecked Sendable {
    struct Broken: LocalizedError { var errorDescription: String? { "The download stopped." } }
    private let lock = NSLock()
    private var _asked: [String] = [], _ended = 0, out: AsyncThrowingStream<FetchProgress, any Error>.Continuation?
    var asked: [String] { lock.withLock { _asked } }
    var ended: Int { lock.withLock { _ended } }
    func fetch(_ model: String, from brain: BrainChoice) -> AsyncThrowingStream<FetchProgress, any Error> {
        AsyncThrowingStream { c in
            lock.withLock { _asked.append(model + " " + brain.address); out = c }
            c.onTermination = { _ in self.lock.withLock { self._ended += 1 } }
        }
    }
    func got(_ done: Int64, of total: Int64) { lock.withLock { out }?.yield(.init(done: done, total: total)) }
    func finish(_ error: (any Error)? = nil) { lock.withLock { out }?.finish(throwing: error) }
}

extension FakeLister { static let ollama = FakeLister(names: [BrainChoice().model, "qwen3.5-vl:8b"]) }

/// Permissions that a test can give and take away.
final class Allowed: @unchecked Sendable {
    private let lock = NSLock()
    private var kept = Set(Permission.allCases)
    var now: Set<Permission> { get { lock.withLock { kept } } set { lock.withLock { kept = newValue } } }
    var probe: FakeProbe { FakeProbe { self.now } }
}

/// Settings that live in memory only.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Data] = [:]
    override func data(forKey key: String) -> Data? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value as? Data }
}
@MainActor func scratchStore() -> SettingsStore { SettingsStore(MemoryDefaults()) }

/// Waits for something that another task does.
@MainActor func soon(_ limit: Double = 2, _ done: () -> Bool) async -> Bool {
    let end = Mono.now + limit
    while !done() { if Mono.now > end { return false }; try? await Task.sleep(for: .milliseconds(2)) }
    return true
}
