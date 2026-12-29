import Foundation
import HandsCore
@testable import HandsEars

/// A model with made words. It answers at once, so all times are those of the ears alone.
final class ScriptedModel: Transcriber, @unchecked Sendable {
    struct Call { var segment: Int, audio: [Float], isLast: Bool }
    let isLive: Bool, asksEarly: Bool
    var answer: @Sendable (Call) -> String
    private(set) var calls: [Call] = []
    init(isLive: Bool = true, asksEarly: Bool = false, _ answer: @escaping @Sendable (Call) -> String = { _ in "open notes" }) {
        self.isLive = isLive; self.asksEarly = asksEarly; self.answer = answer
    }
    func start() async throws {}
    func stop() {}
    func onExit(_ handler: @escaping @Sendable () -> Void) {}
    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        calls.append(Call(segment: segment, audio: audio, isLast: isLast))
        return answer(calls.last!)
    }
}

/// The first question gets no answer or an error, all others are answered.
final class FailingFirst: Transcriber, @unchecked Sendable {
    let isLive = false, asksEarly = true, hangs: Bool
    private let lock = NSLock()
    private var asked = 0, started = 0
    init(hangs: Bool) { self.hangs = hangs }
    var starts: Int { lock.withLock { started } }
    func start() async throws { lock.withLock { started += 1 } }
    func stop() {}
    func onExit(_ handler: @escaping @Sendable () -> Void) {}
    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        let first = lock.withLock { asked += 1; return asked == 1 }
        guard first else { return "open notes and calculator" }
        if hangs { try await Task.sleep(for: .seconds(60)) }
        throw EarsError("The speech service is busy right now.", mayPass: true)
    }
}

/// The core with a clock of its own: 20 ms pass with each chunk, however long the test needs for it.
final class VirtualEars {
    let model: ScriptedModel
    let core: EarsCore
    private(set) var log: [(event: EarEvent, at: Double)] = []
    private(set) var now = 0.0
    private let events = Broadcast<EarEvent>(keep: 100_000)
    private var reader: AsyncStream<EarEvent>.Iterator

    init(_ model: ScriptedModel, finder: VoiceFinder = NetFinder.make()) {
        self.model = model
        core = EarsCore(transcriber: model, finder: finder, events: events,
                        timing: EarsTiming(endSilence: LocalEars.defaultEndSilence, unfinishedSilence: LocalEars.defaultUnfinishedSilence,
                                           standsAlone: { $0 == "Stop." }))
        reader = events.stream().makeAsyncIterator()
    }

    func hear(_ sound: [Float], muted: Bool = false) async {
        for from in stride(from: 0, through: sound.count - EarsAudio.chunk, by: EarsAudio.chunk) {
            now += 0.02
            await core.ingest(Array(sound[from..<from + EarsAudio.chunk]), at: now, muted: muted)
            while await core.busy { await core.work?.value }
            events.send(.level(-1))
            while let e = await reader.next(), e != .level(-1) {
                if case .level = e { continue }
                log.append((e, now))
            }
        }
    }

    /// Time without any sound, as when the microphone is away.
    func pass(_ seconds: Double) { now += seconds }

    var starts: [Double] { log.compactMap { if case .speechStarted(_, let t) = $0.event { t } else { nil } } }
    var finals: [(heard: Heard, at: Double)] { log.compactMap { if case .final(let h) = $0.event { (h, $0.at) } else { nil } } }
    var nothings: Int { log.filter { if case .nothing = $0.event { true } else { false } }.count }
    var notices: [String] { log.compactMap { if case .notice(let s) = $0.event { s } else { nil } } }
    var last: [ScriptedModel.Call] { model.calls.filter(\.isLast) }
}

/// Where `piece` was taken from `sound`, in seconds.
func place(of piece: [Float], in sound: [Float]) -> ClosedRange<Double>? {
    guard let first = piece.first, let from = (0...max(0, sound.count - piece.count)).first(where: { sound[$0] == first && sound[$0..<$0 + piece.count].elementsEqual(piece) }) else { return nil }
    return Double(from) / 16_000...Double(from + piece.count) / 16_000
}

/// The few tests that measure speed allow more under the thread sanitizer, which makes everything many times slower.
#if os(Windows)
let slower = 1.0
#else
let slower = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__tsan_init") == nil ? 1.0 : 20
#endif

/// Waits for a state, however long a busy Mac needs for it.
func until(_ seconds: Double = 20, _ done: () async -> Bool) async -> Bool {
    let end = Mono.now + seconds
    while Mono.now < end {
        if await done() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await done()
}

/// The quickest of three, so that a busy Mac does not fail the test. `under`: tried up to twelve more times while all of them took longer than this.
func quickest(under limit: Double = .infinity, _ body: () async throws -> Double) async rethrows -> Double {
    var best = Double.infinity, tries = 0
    while tries < 3 || (best >= limit && tries < 15) { best = min(best, try await body()); tries += 1 }
    return best
}

final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func withLock<T>(_ body: (inout Value) -> T) -> T { lock.withLock { body(&value) } }
}
