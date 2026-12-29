import Foundation
import HandsCore
import Testing
@testable import HandsEars

func tone(_ seconds: Double, _ amplitude: Float = 0.2) -> [[Float]] {
    (0..<Int(seconds * 50)).map { n in (0..<EarsAudio.chunk).map { amplitude * sin(Float(n * 320 + $0) * 0.2) } }
}
func silence(_ seconds: Double) -> [[Float]] { tone(seconds, 0) }

private func run(_ detector: inout SpeechDetector, _ chunks: [[Float]]) -> (started: [Int], ended: [Int], preRoll: [Float]) {
    var started: [Int] = [], ended: [Int] = [], preRoll: [Float] = []
    for (i, chunk) in chunks.enumerated() {
        switch detector.feed(chunk) {
        case .started(let audio): started.append(i); preRoll = audio
        case .ended: ended.append(i)
        default: break
        }
    }
    return (started, ended, preRoll)
}

@Suite struct DetectorTests {
    @Test func startsKeepsPreRollAndEnds() {
        var d = SpeechDetector(hangover: 7200)
        let r = run(&d, silence(1) + tone(0.5) + silence(1))
        #expect(r.started == [52])   // third loud chunk
        #expect(r.preRoll.count == 4800 + 3 * 320)
        #expect(r.ended == [75 + 22])   // 450 ms after the last loud chunk
    }

    @Test func ignoresAClick() {
        var d = SpeechDetector(hangover: 7200)
        #expect(run(&d, silence(1) + tone(0.04) + silence(1)).started.isEmpty)
    }

    @Test func learnsSteadyNoise() {
        var d = SpeechDetector(hangover: 7200)
        let r = run(&d, silence(0.2) + tone(8, 0.02) + tone(0.5, 0.3) + tone(2, 0.02))
        #expect(!d.speaking)
        #expect(r.ended.count == r.started.count)
        #expect(r.started.last! >= 410)   // the real speech, after the noise was learnt
        #expect(r.ended.first! < 260)
    }

    @Test func unfinishedText() {
        #expect(SpeechText.ending(of: "open Safari and") != .complete)
        #expect(SpeechText.ending(of: "first this, ") != .complete)
        #expect(SpeechText.ending(of: "அதைத் திற அப்புறம்.") != .complete)
        #expect(SpeechText.ending(of: "open Safari.") == .complete)
        #expect(SpeechText.ending(of: "") == .complete)
    }

    @Test func cutsAtThePause() {
        let audio = (tone(10) + silence(0.4) + tone(10)).flatMap { $0 }
        let cut = SpeechText.pauseCut(audio, in: 8 * 16000..<18 * 16000)
        #expect(cut >= 160_000 && cut <= 166_400)
    }

    #if canImport(AVFoundation)
    @Test func resamples() throws {
        let chunks = try Chunker(rate: 48_000).add([Float](repeating: 0.1, count: 48_000))
        #expect(chunks.allSatisfy { $0.count == 320 })
        #expect((45...50).contains(chunks.count))
    }
    #endif
}

/// A fan: never silent, and its loudness goes up and down by more than the detector's margin.
private func fan(_ seconds: Double) -> [[Float]] {
    (0..<Int(seconds * 50)).map { n in tone(0.02, 0.02 * (1 + 0.8 * sin(Float(n) * 0.4)))[0] }
}

final class FakeFeed: AudioFeed, @unchecked Sendable {
    private let state = Locked<(onChunk: (@Sendable ([Float]) -> Void)?, stopped: Bool)>((nil, false))
    var onChunk: (@Sendable ([Float]) -> Void)? { state.withLock { $0.onChunk } }
    var stopped: Bool { state.withLock { $0.stopped } }
    var microphone: UInt32? = 1
    func check() throws {}
    func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws { state.withLock { $0.onChunk = onChunk } }
    func stop() { state.withLock { $0 = (nil, true) } }
    private var onChange: (@Sendable (FeedChange) -> Void)?
    func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void) { onChange = handler }
    func change(_ change: FeedChange) { onChange?(change) }
    func push(_ chunks: [[Float]], every ms: Int = 2) async {
        for chunk in chunks {
            onChunk?(chunk)
            try? await Task.sleep(for: .milliseconds(ms))
        }
    }
}

final class FakeModel: Transcriber, @unchecked Sendable {
    private let lock = NSLock()
    var answer: @Sendable (Int) -> String = { _ in "open notes" }
    /// Answers nothing when the sentence is over, or from the second answer on.
    var endsWithNothing = false, forgets = false
    let isLive = true
    /// While this is true, `start` does not return.
    let isLoading = Locked(false)
    var delay = 5
    var failures = 0
    var error = EarsError("died", mayPass: true)
    private struct Seen { var calls: [(segment: Int, count: Int)] = [], starts = 0, stops = 0, inFlight = 0, most = 0 }
    private var seen = Seen()
    var calls: [(segment: Int, count: Int)] { lock.withLock { seen.calls } }
    var starts: Int { lock.withLock { seen.starts } }
    var stops: Int { lock.withLock { seen.stops } }
    var inFlight: Int { lock.withLock { seen.inFlight } }
    var most: Int { lock.withLock { seen.most } }
    func start() async throws {
        lock.withLock { seen.starts += 1 }
        while isLoading.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
    }
    func stop() { lock.withLock { seen.stops += 1 } }
    func onExit(_ handler: @escaping @Sendable () -> Void) {}
    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        let fail = lock.withLock {
            seen.calls.append((segment, audio.count))
            seen.inFlight += 1
            seen.most = max(seen.most, seen.inFlight)
            if failures > 0 { failures -= 1; return true }
            return false
        }
        try await Task.sleep(for: .milliseconds(delay))
        lock.withLock { seen.inFlight -= 1 }
        if fail { throw error }
        return (isLast && endsWithNothing) || (forgets && calls.count > 1) ? "" : answer(segment)
    }
}

actor Collected {
    var events: [EarEvent] = []
    var levels: [Float] = []
    func add(_ e: EarEvent) { if case .level(let l) = e { levels.append(l) } else { events.append(e) } }
}

struct Rig {
    let feed = FakeFeed()
    /// Louder than this is a voice.
    let finder = LoudFinder(level: 0.1)
    let model = FakeModel()
    let ears: LocalEars
    let log = Collected()

    /// When it `isLoading` the test starts the ears itself and says when the model is ready.
    init(isLoading: Bool = false) async throws {
        model.isLoading.withLock { $0 = isLoading }
        ears = LocalEars(feed: feed, transcriber: model, finder: { [finder] in finder }, timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
        let stream = ears.events()
        let log = log
        Task { for await e in stream { await log.add(e) } }
        if !isLoading { try await ears.start() }
    }

    func events(until done: ([EarEvent]) -> Bool) async -> [EarEvent] {
        _ = await until { done(await log.events) }
        try? await Task.sleep(for: .milliseconds(30))
        return await log.events
    }
}

func finals(_ events: [EarEvent]) -> [Heard] {
    events.compactMap { if case .final(let h) = $0 { h } else { nil } }
}
func nothings(_ events: [EarEvent]) -> Int {
    events.filter { if case .nothing = $0 { true } else { false } }.count
}
func failures(_ events: [EarEvent]) -> Int {
    events.filter { if case .failed = $0 { true } else { false } }.count
}

@Suite struct EarsTests {
    @Test func partialsThenExactlyOneFinal() async throws {
        let rig = try await Rig()
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { !finals($0).isEmpty }
        #expect(events.first == .ready)
        #expect(events.contains { if case .partial = $0 { true } else { false } })
        #expect(finals(events).map(\.text) == ["open notes"])
        #expect(finals(events)[0].speechEnd < finals(events)[0].time)
        #expect(rig.model.most == 1)
        // The last request has the voice and only a little of the silence after it.
        #expect(rig.model.calls.last!.count < Int(1.9 * 16000))
        await rig.ears.stop()
        #expect(rig.feed.stopped)
    }

    @Test func slowModelStillEndsWithOneFinalOfAllTheAudio() async throws {
        let rig = try await Rig()
        rig.model.delay = 150
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { !finals($0).isEmpty }
        #expect(finals(events).count == 1)
        #expect(rig.model.most == 1)
        #expect(rig.model.calls.last!.count >= Int(1.4 * 16000))
        await rig.ears.stop()
    }

    @Test func noWordsIsNothing() async throws {
        let rig = try await Rig()
        rig.model.answer = { _ in "" }
        await rig.feed.push(silence(0.5) + tone(0.5) + silence(0.8))
        let events = await rig.events { nothings($0) > 0 }
        #expect(nothings(events) == 1 && finals(events).isEmpty)
        await rig.ears.stop()
    }

    /// The person had already read them in the pill.
    @Test(arguments: [false, true]) func shownWordsAreNotLostWhenTheModelEndsWithNothing(isEarlier: Bool) async throws {
        let rig = try await Rig()
        rig.model.endsWithNothing = true
        rig.model.forgets = isEarlier
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { !finals($0).isEmpty || nothings($0) > 0 }
        #expect(finals(events).map(\.text) == ["open notes"])
        await rig.ears.stop()
    }

    @Test func aFanDoesNotKeepTheSentenceOpen() async throws {
        let rig = try await Rig()
        await rig.feed.push(fan(3) + tone(1) + fan(3) + tone(1) + fan(3))
        let events = await rig.events { finals($0).count > 1 }
        #expect(finals(events).map(\.text) == ["open notes", "open notes"])
        let starts = events.filter { if case .speechStarted = $0 { true } else { false } }.count
        #expect(starts == 2 && nothings(events) == 0, "the fan alone is never announced")
        await rig.ears.stop()
    }

    @Test func soundWithoutAVoiceIsForgotten() async throws {
        let rig = try await Rig()
        rig.finder.level = 1
        await rig.feed.push(silence(0.5) + tone(12) + silence(0.8), every: 1)
        #expect(await rig.log.events == [.ready])
        #expect(rig.model.calls.isEmpty, "a sound without a voice is never sent to a model")
        await rig.ears.stop()
    }

    @Test func wordsSaidWhileTheModelLoadsAreHeard() async throws {
        let rig = try await Rig(isLoading: true)
        async let started: Void = rig.ears.start()
        #expect(await until { rig.model.starts == 1 })
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8), every: 1)
        #expect(await rig.log.events.isEmpty, "still loading")
        rig.model.isLoading.withLock { $0 = false }
        try await started
        let events = await rig.events { !finals($0).isEmpty }
        #expect(events.first == .ready && finals(events).map(\.text) == ["open notes"])
        await rig.ears.stop()
    }

    /// Bars that stand still look as if nobody hears.
    @Test func theLevelIsShownWhileTheModelLoads() async throws {
        let rig = try await Rig(isLoading: true)
        async let started: Void = rig.ears.start()
        #expect(await until { rig.model.starts == 1 })
        await rig.feed.push(silence(0.2) + tone(0.4), every: 1)
        #expect(await until { await rig.log.levels.count == 15 }, "one for 40 ms, as later")
        let levels = await rig.log.levels
        #expect(levels.prefix(5).allSatisfy { $0 < 0.001 } && levels.suffix(10).allSatisfy { (0.12...0.16).contains($0) })
        #expect(await rig.log.events.isEmpty, "and nothing else")
        rig.ears.ignore(until: Mono.now + 60)
        await rig.feed.push(tone(0.2), every: 1)
        rig.ears.ignore(until: 0)
        rig.model.isLoading.withLock { $0 = false }
        try await started
        await rig.feed.push(silence(1), every: 1)
        _ = await rig.events { !finals($0).isEmpty }
        #expect(await rig.log.levels.count == 15 + 25, "our own voice is not shown, and what was shown is not shown again")
        await rig.ears.stop()
    }

    @Test func stopWhileLoadingClosesTheMicrophone() async throws {
        let rig = try await Rig(isLoading: true)
        let start = Task { try await rig.ears.start() }
        #expect(await until { rig.model.starts == 1 })
        await rig.ears.stop()
        #expect(rig.feed.stopped)
        _ = await start.result
        #expect(rig.feed.onChunk == nil)
    }

    @Test func longUtteranceIsCommittedInPieces() async throws {
        let rig = try await Rig()
        rig.model.delay = 1
        rig.model.answer = { "part\($0)" }
        // After a long talk the ears wait twice as long as after a short request.
        await rig.feed.push(silence(0.5) + tone(12) + silence(0.3) + tone(12) + silence(1.2), every: 1)
        let events = await rig.events { !finals($0).isEmpty }
        #expect(finals(events).map(\.text) == ["part1 part2"])
        #expect(rig.model.calls.allSatisfy { $0.count <= 21 * 16000 })
        await rig.ears.stop()
    }

    @Test func ourOwnVoiceIsNotHeard() async throws {
        let rig = try await Rig()
        rig.ears.ignore(until: Mono.now + 60)
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        #expect(await rig.log.events == [.ready])
        await rig.ears.stop()
    }

    @Test func restartsOnceAfterADeath() async throws {
        let rig = try await Rig()
        rig.model.failures = 1
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { !finals($0).isEmpty }
        #expect(finals(events).count == 1 && failures(events) == 0)
        #expect(rig.model.starts == 2)
        await rig.ears.stop()
    }

    @Test func givesUpWhenRestartDoesNotHelp() async throws {
        let rig = try await Rig()
        rig.model.failures = 100
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { failures($0) > 0 }
        #expect(failures(events) == 1 && nothings(events) == 1, "the voice was announced, so its end is too")
        #expect(rig.model.starts == 2)
        await rig.ears.stop()
    }

    @Test func stopEndsAnOpenUtterance() async throws {
        let rig = try await Rig()
        await rig.feed.push(silence(0.5) + tone(0.5))
        await rig.ears.stop()
        let events = await rig.events { nothings($0) > 0 }
        #expect(nothings(events) + finals(events).count == 1)
    }
}
