import Foundation
import HandsCore
import Testing
@testable import HandsEars

/// Opening and closing: the microphone, the speech model, and what the person is told.
@Suite struct VoiceLifeTests {
    @Test func failedMeansClosed() async throws {
        let rig = try await Rig()
        rig.model.failures = 100
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { failures($0) > 0 }
        #expect(failures(events) == 1)
        #expect(rig.feed.stopped && rig.feed.onChunk == nil, "the microphone is closed")
        #expect(rig.model.stops > 0, "the model has ended")
        let calls = rig.model.calls.count
        rig.model.failures = 0
        try await rig.ears.start()
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        #expect(await rig.events { !finals($0).isEmpty }.contains { if case .final = $0 { true } else { false } }, "and it can start again")
        #expect(rig.model.calls.count > calls)
        await rig.ears.stop()
    }

    @Test func aFaultThatOnlyThePersonCanMendIsToldAtOnce() async throws {
        let rig = try await Rig()
        rig.model.failures = 100
        rig.model.error = EarsError("Add your key in Setup.")
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        let events = await rig.events { failures($0) > 0 }
        #expect(events.last == .failed("Add your key in Setup.") && rig.model.starts == 1 && rig.model.calls.count == 1)
    }

    @Test func closingWhileLoadingKeepsTheLoadButNoWords() async throws {
        let rig = try await Rig(isLoading: true)
        let first = Task { try await rig.ears.start() }
        #expect(await until { rig.model.starts == 1 })
        await rig.feed.push(silence(0.2) + tone(0.3), every: 1)
        await rig.ears.stop()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(rig.feed.onChunk == nil && rig.model.isLoading.withLock { $0 }, "closed before the model was there")
        #expect(rig.model.stops == 0, "the model goes on loading")
        rig.model.isLoading.withLock { $0 = false }
        try await rig.ears.start()
        #expect(rig.model.starts == 1, "the second start waited for the same load")
        await rig.feed.push(silence(1))
        #expect(rig.model.calls.isEmpty, "what was said before the closing is gone")
        await rig.ears.stop()
        #expect(rig.model.stops == 1)
    }

    @Test func startRightAfterStopWorks() async throws {
        let rig = try await Rig()
        for _ in 0..<5 {
            await rig.ears.stop()
            try await rig.ears.start()
        }
        await rig.feed.push(silence(0.5) + tone(1) + silence(0.8))
        #expect(finals(await rig.events { !finals($0).isEmpty }).count == 1)
        await rig.ears.stop()
    }

    /// Each session of the app has ears of its own. The old ones may close after the new ones have started.
    @Test func newEarsTakeOverTheModel() async throws {
        let fake = FakeModel(), model = VoiceModel(fake), timing = EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9)
        fake.isLoading.withLock { $0 = true }
        let old = LocalEars(feed: FakeFeed(), model: model, timing: timing), feed = FakeFeed(), new = LocalEars(feed: feed, model: model, timing: timing)
        let first = Task { try await old.start() }
        #expect(await until { fake.starts == 1 })
        async let second: Void = new.start()
        #expect(await until { feed.onChunk != nil })
        await old.stop()
        _ = await first.result
        fake.isLoading.withLock { $0 = false }
        try await second
        #expect(fake.starts == 1 && fake.stops == 0)
        await new.stop()
        #expect(fake.stops == 1)
    }

    @Test func aModelNobodyWantsDoesNotStay() async throws {
        let fake = FakeModel(), model = VoiceModel(fake, keep: 0.1)
        fake.isLoading.withLock { $0 = true }
        let ears = LocalEars(feed: FakeFeed(), model: model, timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
        let start = Task { try await ears.start() }
        #expect(await until { fake.starts == 1 })
        await ears.stop()
        _ = await start.result
        #expect(fake.stops == 0)
        fake.isLoading.withLock { $0 = false }
        #expect(await until { fake.stops == 1 })
    }

    /// Whoever turns the listening off and on again does not wait a second time.
    @Test func aModelThatLingersIsThereAtOnce() async throws {
        let fake = FakeModel(), model = VoiceModel(fake, keep: 0.4, lingers: true), timing = EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9)
        model.getReady()
        model.getReady()
        #expect(await until { fake.starts == 1 })
        for _ in 0..<3 {
            let ears = LocalEars(feed: FakeFeed(), model: model, timing: timing)
            try await ears.start()
            // Longer than it is kept without anybody: an older clock must not end it now.
            try await Task.sleep(for: .milliseconds(300))
            await ears.stop()
        }
        #expect(fake.starts == 1 && fake.stops == 0)
        #expect(await until { fake.stops == 1 })
    }

    #if !os(Windows)
    /// The ears can fail a moment after the start, when the load is only about to start its program.
    @Test func aLoadThatWasEndedLeavesNoProgram() async throws {
        for microseconds in [0, 20, 50, 100, 200, 400, 800] {
            let program = ProcessTranscriber(executable: URL(filePath: "/bin/sh"), arguments: ["-c", "echo '{\"type\":\"ready\"}'; exec cat"])
            let model = VoiceModel(program), old = NSObject(), new = NSObject()
            for isWantedAgain in [false, true] {
                let load = Task.immediate { try await model.use(by: old) {} }
                usleep(UInt32(microseconds))
                model.end()
                if isWantedAgain {
                    try await model.use(by: new) {}
                    _ = await load.result
                    #expect(program.pid != nil, "ended after \(microseconds) µs, then loaded again")
                    model.leave(new)
                } else {
                    // What was on its way when the load ended would be there by now.
                    _ = await load.result
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(program.pid == nil, "ended after \(microseconds) µs")
            }
        }
    }

    /// The microphone of the new ears fails, which ends the program. The old ears still listen, need it, and bring it back.
    @Test func replacedEarsLeaveNoProgram() async throws {
        let program = ProcessTranscriber(executable: URL(filePath: "/bin/sh"), arguments: ["-c", "echo '{\"type\":\"ready\"}'; exec cat"])
        let model = VoiceModel(program), old = NSObject(), new = NSObject()
        try await model.use(by: old) {}
        try await model.use(by: new) {}
        model.leave(old)
        #expect(program.pid != nil, "the new ears use it")
        model.end()
        try await program.start()
        model.leave(old)
        #expect(program.pid == nil)
    }
    #endif

    /// It can fail before the ears have even asked for the model. That takes some tries to happen.
    @Test func aMicrophoneThatFailsAtOnceLeavesNoModel() async {
        var left = 0
        for _ in 0..<300 {
            let model = UpOrDown()
            let ears = LocalEars(feed: BrokenFeed(), transcriber: model, finder: { LoudFinder(level: 0.1) }, timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
            _ = try? await ears.start()
            if await !until(1 * slower, { !model.isUp.withLock { $0 } }) { left += 1 }
            if left == 3 { break }
        }
        #expect(left == 0)
    }

    private final class BrokenFeed: AudioFeed, @unchecked Sendable {
        private let handler = Locked<(@Sendable (FeedChange) -> Void)?>(nil)
        func check() throws {}
        func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void) { self.handler.withLock { $0 = handler } }
        func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws { handler.withLock { $0 }?(.failed(EarsError("gone"))) }
        func stop() {}
    }

    private final class UpOrDown: Transcriber, @unchecked Sendable {
        let isLive = true
        let isUp = Locked(false)
        func start() async throws { isUp.withLock { $0 = true } }
        func stop() { isUp.withLock { $0 = false } }
        func onExit(_ handler: @escaping @Sendable () -> Void) {}
        func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String { "" }
    }

    #if !os(Windows)
    @Test func oneProgramIsLoadedOnce() {
        let a = VoiceModel.shared(for: .program(URL(filePath: "/none/a")))
        #expect(VoiceModel.shared(for: .program(URL(filePath: "/none/a"))) === a)
        #expect(VoiceModel.shared(for: .program(URL(filePath: "/none/b"))) !== a)
    }
    #endif

    @Test func aLostMicrophoneIsTold() async throws {
        let rig = try await Rig()
        await rig.feed.push(silence(0.5) + tone(0.6))
        rig.feed.change(.lost)
        let events = await rig.events { !finals($0).isEmpty }
        #expect(events.contains(.notice(LocalEars.lost)) && finals(events).count == 1, "what was said until then counts")
        rig.feed.change(.reopened)
        rig.feed.change(.reopened)
        #expect(await rig.events { $0.contains(.notice(LocalEars.back)) }.filter { $0 == .notice(LocalEars.back) }.count == 1)
        rig.feed.change(.failed(EarsError("Allow the microphone in Setup.")))
        #expect(await rig.events { failures($0) > 0 }.last == .failed("Allow the microphone in Setup."))
        #expect(rig.feed.stopped && rig.model.stops > 0)
    }

    enum Swap: CaseIterable { case never, whileListening, whileOff }

    /// Listening is turned off and on, and the TV speaks first. After a change of the microphone nobody knows how loud the person is.
    @Test(arguments: Swap.allCases) func howLoudThePersonIsIsKeptWhileTheAppRuns(swap: Swap) async throws {
        let rig = try await Rig(), pause = silence(0.8)
        await rig.feed.push(silence(0.5) + tone(0.8, 0.6) + pause)
        #expect(await rig.events { finals($0).count == 1 }.contains(.ready))
        if swap == .whileListening { rig.feed.microphone = 2; rig.feed.change(.reopened) }
        await rig.feed.push(silence(0.2))
        await rig.ears.stop()
        if swap == .whileOff { rig.feed.microphone = 2 }
        try await rig.ears.start()
        await rig.feed.push(silence(0.5) + tone(0.8, 0.2) + pause)
        #expect(await finals(rig.events { finals($0).count == 2 }).map(\.isFaint) == [false, swap == .never])
    }

    /// The words sound unfinished, but without a microphone nothing more can come. `isLater`: it goes away while the ears already wait.
    @Test(arguments: [false, true]) func aLostMicrophoneDoesNotKeepHalfASentenceOpen(isLater: Bool) async throws {
        let feed = FakeFeed(), log = Collected()
        let ears = LocalEars(feed: feed, transcriber: ScriptedModel(isLive: false) { _ in "Send a message to" }, finder: { LoudFinder(level: 0.1) },
                             timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
        let stream = ears.events()
        Task { for await e in stream { await log.add(e) } }
        try await ears.start()
        await feed.push(silence(0.5) + tone(0.6) + (isLater ? silence(0.82) : []), every: 20)
        feed.change(.lost)
        #expect(await until { finals(await log.events).map(\.text) == ["Send a message to"] })
        #expect(nothings(await log.events) == 0)
        await ears.stop()
    }
}

/// A microphone that is pulled out and comes back. With `pace` 0.05 time runs twenty times as fast.
@Suite struct VoiceMicTests {
    private final class FakeMic: MicDevice, @unchecked Sendable {
        #if canImport(AVFoundation)
        private let rate = 48_000.0
        #else
        /// The shell never sends another one.
        private let rate = 16_000.0
        #endif
        private let lock = NSLock()
        private var flags = (isThere: true, isAllowed: true, isSilent: false)
        var isThere: Bool { get { lock.withLock { flags.isThere } } set { lock.withLock { flags.isThere = newValue } } }
        var isAllowed: Bool { get { lock.withLock { flags.isAllowed } } set { lock.withLock { flags.isAllowed = newValue } } }
        var isSilent: Bool { get { lock.withLock { flags.isSilent } } set { lock.withLock { flags.isSilent = newValue } } }
        /// When it was opened, or was to be opened.
        let tries = Locked<[Double]>([])
        var opened: Int { tries.withLock { $0.count } }
        private var deliver: (@Sendable ([Float]) -> Void)?
        private var changed: (@Sendable () -> Void)?
        var isOpen: Bool { lock.withLock { deliver != nil } }

        func check() throws { if !isAllowed { throw EarsError("not allowed") } }
        func open(deliver: @escaping @Sendable ([Float]) -> Void, changed: @escaping @Sendable () -> Void) throws -> Double {
            tries.withLock { $0.append(Mono.now) }
            guard isThere else { throw EarsError("There is no microphone.") }
            lock.withLock { (self.deliver, self.changed) = (deliver, changed) }
            return rate
        }
        func close() { lock.withLock { (deliver, changed) = (nil, nil) } }
        func sound() { if !isSilent { lock.withLock { deliver }?([Float](repeating: 0.1, count: Int(rate / 50))) } }
        func change() { lock.withLock { changed }?() }
    }

    private struct Rig {
        let mic = FakeMic()
        let feed: MicFeed
        let changes = Locked<[FeedChange]>([])
        /// How often the microphone had been tried when the person was told that it is gone.
        let triesUntilLost = Locked(0)
        let chunks = Locked(0)
        init(pace: Double = 0.05) throws {
            feed = MicFeed(device: mic, pace: pace)
            feed.onChange { [changes, triesUntilLost, mic] change in
                if change == .lost { triesUntilLost.withLock { $0 = mic.opened } }
                changes.withLock { $0.append(change) }
            }
            try feed.start { [chunks] _ in chunks.withLock { $0 += 1 } }
            Self.play(mic)
        }
        /// Sound every 5 ms, as from a real device: also when the test itself has to wait for its turn.
        private static func play(_ mic: FakeMic) {
            sounds.asyncAfter(deadline: .now() + .milliseconds(5)) { [weak mic] in
                guard let mic else { return }
                mic.sound()
                play(mic)
            }
        }
        private static let sounds = DispatchQueue(label: "sounds", qos: .userInteractive)
        func told(_ change: FeedChange) -> Bool { changes.withLock { $0.contains(change) } }
    }

    @Test func anotherDeviceIsUsedWithoutAWord() async throws {
        let rig = try Rig(pace: 0.5)
        #expect(await until { rig.chunks.withLock { $0 } > 3 })
        rig.mic.change()
        #expect(await until { rig.told(.reopened) } && rig.mic.opened == 2)
        #expect(!rig.told(.lost))
        rig.feed.stop()
    }

    @Test func aMicrophoneThatIsGoneForLongIsWaitedFor() async throws {
        let rig = try Rig()
        rig.mic.isThere = false
        rig.mic.change()
        #expect(await until { rig.told(.lost) })
        #expect((2...9).contains(rig.triesUntilLost.withLock { $0 }), "\(rig.triesUntilLost.withLock { $0 }) tries")
        // It goes on trying, but not more often than every 3 s of the feed's time.
        #expect(await until { rig.mic.opened >= 13 })
        let last = rig.mic.tries.withLock { Array($0[11...12]) }
        #expect(last[1] - last[0] >= 0.149)
        rig.mic.isThere = true
        let before = rig.chunks.withLock { $0 }
        #expect(await until { rig.told(.reopened) && rig.chunks.withLock { $0 } > before })
        #expect(rig.changes.withLock { $0 } == [.lost, .reopened])
        rig.feed.stop()
        #expect(!rig.mic.isOpen)
    }

    @Test func aMicrophoneThatFallsSilentIsOpenedAgain() async throws {
        let rig = try Rig()
        #expect(await until { rig.chunks.withLock { $0 } > 3 })
        rig.mic.isSilent = true
        #expect(await until { rig.mic.opened > 1 })
        rig.mic.isSilent = false
        #expect(await until { rig.told(.reopened) })
        rig.feed.stop()
    }

    @Test func aPermissionThatIsTakenAwayIsAFailure() async throws {
        let rig = try Rig()
        rig.mic.isAllowed = false
        rig.mic.change()
        #expect(await until { rig.told(.failed(EarsError("not allowed"))) } && !rig.mic.isOpen)
    }

    @Test func stopEndsTheWaiting() async throws {
        let rig = try Rig()
        rig.mic.isThere = false
        rig.mic.change()
        try await Task.sleep(for: .milliseconds(30))
        rig.feed.stop()
        let tries = rig.mic.opened
        rig.mic.isThere = true
        try await Task.sleep(for: .milliseconds(200))
        #expect(rig.mic.opened == tries && !rig.told(.reopened))
    }
}

/// A real microphone takes a moment to open. A stop in that moment must close it again.
private final class SlowFeed: AudioFeed, @unchecked Sendable {
    let isOpen = Locked(false)
    func check() throws {}
    func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws {
        Thread.sleep(forTimeInterval: 0.03)
        isOpen.withLock { $0 = true }
    }
    func stop() { isOpen.withLock { $0 = false } }
    func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void) {}
}

@Test func aStopWhileTheMicrophoneOpensIsNeverLost() async throws {
    for delay in [1, 5, 10, 20, 29, 31, 40] {
        let feed = SlowFeed(), fake = FakeModel()
        fake.isLoading.withLock { $0 = true }
        let ears = LocalEars(feed: feed, transcriber: fake, timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
        let start = Task { try await ears.start() }
        try await Task.sleep(for: .milliseconds(delay))
        // What the loop does: it cancels the start and stops.
        start.cancel()
        await ears.stop()
        _ = await start.result
        #expect(!feed.isOpen.withLock { $0 }, "after \(delay) ms")
    }
}
