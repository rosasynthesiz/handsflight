import Foundation
import HandsCore
import Testing
@testable import HandsEyes

@Suite struct Judge {
    @Test func tinyChangesAreQuiet() {
        #expect(!QuietJudge.isSignificant([]))
        #expect(!QuietJudge.isSignificant([caret]))
        #expect(!QuietJudge.isSignificant([clock]))
        #expect(!QuietJudge.isSignificant([caret, clock]))
        #expect(!QuietJudge.isSignificant([CGRect(x: 0, y: 0, width: 3, height: 48)]))
    }
    @Test func realChangesAreNot() {
        #expect(QuietJudge.isSignificant([big]))
        #expect(QuietJudge.isSignificant([caret, big]))
        #expect(QuietJudge.isSignificant([CGRect(x: 0, y: 0, width: 400, height: 20)]))
        #expect(QuietJudge.isSignificant(Array(repeating: caret, count: QuietJudge.maxTinyRects + 1)))
        #expect(QuietJudge.isSignificant(Array(repeating: CGRect(x: 0, y: 0, width: 190, height: 30), count: 2)))
    }
    @Test func sequence() {
        let frames: [[CGRect]] = [[big], [caret], [], [clock], [big], [caret]]
        #expect(frames.map(QuietJudge.isSignificant) == [true, false, false, false, true, false])
    }
}

@Suite struct Pixels {
    /// macOS calls a glass window redrawn all the time. Only a pixel that differs counts.
    @Test func onlyPixelsThatDifferAreAChange() {
        let row = 100 * 4 + 32, size = (width: 100, height: 50), old = Data(count: row * 50)
        let all = CGRect(x: 0, y: 0, width: 100, height: 50), part = CGRect(x: 10, y: 10, width: 60, height: 30)
        func diff(_ areas: [CGRect]?, _ new: Data) -> [CGRect] { PixelDiff.real(areas, old: old, new: new, row: row, size: size) }
        #expect(diff([all, part], old).isEmpty && diff(nil, old).isEmpty)
        var new = old
        new[12 * row + 20 * 4 + 1] = 9; new[15 * row + 31 * 4] = 9
        let box = CGRect(x: 20, y: 12, width: 12, height: 4)
        #expect(diff([part], new) == [box] && diff(nil, new) == [box])
        #expect(diff([CGRect(x: 80, y: 0, width: 40, height: 90)], new).isEmpty, "a change outside the area, and an area over the edge")
        new[0] = 1; new[49 * row + 99 * 4 + 3] = 1
        #expect(diff([all], new) == [all])
        #expect(diff([part], Data(count: 8)) == [part], "another size: nothing to compare with")
    }
}

@Suite(.serialized) struct Eyes {
    @Test func idleProvesQuietAndTheOldImageComesBack() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        try await pause(20)
        let after = Mono.now
        let idle = feed.repeating { $0.idle() }
        let f = try #require(await eyes.settled(after: after, quietMs: 100, timeoutMs: 1000))
        let took = Mono.ms(since: after)
        idle.cancel()
        #expect(took >= 100 && took < 180 * room, "took \(took) ms")
        #expect(f.seq == 1 && f.time > after && f.changed == 0)
    }

    @Test func oneProofIsEnoughAndNoNewFrameIsNeeded() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        let after = Mono.now
        try await pause(5)
        feed.idle()
        let f = await eyes.settled(after: after, quietMs: 80, timeoutMs: 1000)
        #expect(f != nil && Mono.ms(since: after) < 160 * room)
    }

    @Test func noProofNoOldImage() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        try await pause(5)
        let after = Mono.now
        let f = await eyes.settled(after: after, quietMs: 30, timeoutMs: 120)
        #expect(f == nil)
        #expect(Mono.ms(since: after) >= 120)
    }

    @Test func changesHoldItBack() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        let after = Mono.now
        let busy = feed.repeating { $0.draw([big]) }
        let stopper = Task {
            try? await pause(ms(150))
            busy.cancel()
            _ = await busy.value
            return feed.repeating { $0.idle() }
        }
        let f = try #require(await eyes.settled(after: after, quietMs: ms(80), timeoutMs: ms(2000)))
        let took = Mono.ms(since: after)
        await stopper.value.cancel()
        #expect(took >= 215 * room && took < 400 * room, "took \(took) ms")
        #expect(f.time > after)
    }

    @Test func timeoutGivesTheNewestFrame() async throws {
        let (eyes, feed) = try await running()
        let after = Mono.now
        let busy = feed.repeating { $0.draw([big]) }
        let f = try #require(await eyes.settled(after: after, quietMs: ms(100), timeoutMs: ms(150)))
        let took = Mono.ms(since: after)
        busy.cancel()
        #expect(took >= 150 * room && took < 250 * room, "took \(took) ms")
        // The newest one, from the second half of the wait: how many came before it depends on the computer.
        #expect(f.seq > 1 && Mono.ms(since: after) - Mono.ms(since: f.time) > 75)
    }

    @Test func blinkingCaretDoesNotHoldItBack() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        try await pause(10)
        let after = Mono.now
        let blink = feed.repeating { $0.draw([caret]) }
        let f = try #require(await eyes.settled(after: after, quietMs: 80, timeoutMs: 1000))
        let took = Mono.ms(since: after)
        blink.cancel()
        #expect(took < 160 * room, "took \(took) ms")
        #expect(f.seq > 1, "the newest picture, tiny changes included")
    }

    @Test func alreadyQuietReturnsAtOnce() async throws {
        let (eyes, feed) = try await running()
        let after = Mono.now
        feed.draw(nil, at: after + 0.001)
        try await pause(100)
        let t = Mono.now
        #expect(await eyes.settled(after: after, quietMs: 50, timeoutMs: 1000) != nil)
        #expect(Mono.ms(since: t) < 20 * room)
    }

    @Test func cancelEndsQuickly() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        let task = Task { await eyes.settled(after: Mono.now, quietMs: 5000, timeoutMs: 9000) }
        try await pause(30)
        let t = Mono.now
        task.cancel()
        #expect(await task.value == nil)
        #expect(Mono.ms(since: t) < 20 * room, "took \(Mono.ms(since: t)) ms")
    }

    @Test func stopEndsWaiters() async throws {
        let (eyes, _) = try await running()
        let task = Task { await eyes.settled(after: Mono.now, quietMs: 5000, timeoutMs: 9000) }
        try await pause(30)
        let t = Mono.now
        await eyes.stop()
        #expect(await task.value == nil)
        #expect(Mono.ms(since: t) < 50 * room && eyes.state == .stopped)
        #expect(await eyes.settled(after: 0, quietMs: 10, timeoutMs: 9000) == nil)
    }

    @Test func severalReaders() async throws {
        let (eyes, feed) = try await running()
        var fast = eyes.frames().makeAsyncIterator()
        var slow = eyes.frames().makeAsyncIterator()
        feed.draw(nil)
        #expect(await fast.next()?.seq == 1)
        feed.draw([big])
        #expect(await fast.next()?.seq == 2)
        feed.idle()
        feed.draw([big])
        #expect(await fast.next()?.seq == 3)
        #expect(await slow.next()?.seq == 3)
        let after = Mono.now
        feed.draw([big])
        async let a = eyes.settled(after: after, quietMs: 40, timeoutMs: 1000)
        async let b = eyes.settled(after: after, quietMs: 90, timeoutMs: 1000)
        let (x, y) = await (a, b)
        #expect(x?.seq == 4 && y?.seq == 4)
        await eyes.stop()
        #expect(await fast.next()?.seq == 4)
        #expect(await fast.next() == nil)
    }

    @Test func changeShareAndRect() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        #expect(eyes.latest()?.changed == 1)
        feed.draw([big])
        var f = try #require(eyes.latest())
        #expect(f.changedRect == big && abs(f.changed - 600.0 * 400 / (1440 * 900)) < 1e-9)
        #expect(f.bounds == screen)
        feed.draw([])
        f = try #require(eyes.latest())
        #expect(f.changed == 0 && f.changedRect == nil)
        feed.draw([], bounds: CGRect(x: 0, y: 0, width: 1470, height: 956))
        #expect(eyes.latest()?.changed == 1, "another display is all new")
    }

    @Test func restartsAndIgnoresTheOldStream() async throws {
        let (eyes, feed) = try await running()
        feed.draw(nil)
        feed.send(.failed(.streamStopped(code: 7)))
        #expect(eyes.latest() == nil)
        try await wait { feed.starts == 2 && eyes.state == .running }
        #expect(eyes.state == .running && feed.stopCount == 1)
        feed.send(.picture(image: picture(), time: Mono.now, bounds: screen, dirty: nil), stream: 0)
        #expect(eyes.latest() == nil)
        feed.draw(nil)
        #expect(eyes.latest()?.seq == 2)
        await eyes.stop()
    }

    @Test func failureShowsAndRecoveryFollows() async throws {
        let (eyes, feed) = try await running(retry: [0.01, 0.01])
        let states = eyes.states()
        feed.failNextStarts([.noDisplay, .noDisplay, .noDisplay])
        feed.send(.failed(.noDisplay))
        var seen: [EyesState] = []
        for await s in states {
            seen.append(s)
            if s == .running { break }
        }
        #expect(seen == [.restarting(.noDisplay), .failed(.noDisplay), .running])
        await eyes.stop()
    }

    @Test func stoppedByThePersonStaysStopped() async throws {
        let (eyes, feed) = try await running()
        feed.send(.failed(.stoppedByUser))
        try await pause(60)
        #expect(eyes.state == .failed(.stoppedByUser) && feed.starts == 1)
    }

    @Test func missingPermissionThrows() async {
        let feed = FakeFeed()
        feed.failNextStarts([.noPermission])
        let eyes = DisplayEyes(feed: feed)
        await #expect(throws: EyesError.noPermission) { try await eyes.start() }
        #expect(eyes.state == .stopped && feed.starts == 0)
    }
}

/// Each system has its own place for our icon.
@Test func theSentencesFitTheSystem() {
    func say(_ os: OS) -> String { OS.$here.withValue(os) { "\(EyesError.noPermission.localizedDescription) \(EyesError.streamStopped(code: 1).localizedDescription)" } }
    #expect(say(.mac) == "The screen is not allowed yet. Open Setup from the menu bar. macOS stopped the screen sharing. Turn listening on again.")
    #expect(say(.windows) == "The screen is not allowed yet. Open Setup from the taskbar. Windows stopped the screen sharing. Turn listening on again.")
}

/// The picture for the model is small. A drawing needs a sharp one, and of nothing else than what is drawn.
@Test func linesComeFromACloseUp() async throws {
    let (eyes, feed) = try await running()
    eyes.detail = 120
    #expect(await eyes.lines(in: big, pen: nil).isEmpty, "nothing was seen yet")
    feed.send(.picture(image: picture(1440, 900), time: Mono.now, bounds: screen, dirty: nil))
    while eyes.latest() == nil { try await Task.sleep(for: .milliseconds(2)) }
    #expect(await !eyes.lines(in: big, pen: nil).isEmpty && feed.parts == [big], "without a close-up the last picture has to do")
    #expect(await eyes.lines(in: big.offsetBy(dx: 5000, dy: 0), pen: nil).isEmpty && feed.parts.count == 1)
    feed.close = picture(600, 400)
    let lines = await eyes.lines(in: big, pen: nil)
    #expect(!lines.isEmpty && lines.joined().allSatisfy { $0.x > -0.01 && $0.x < 1.01 && $0.y > -0.01 && $0.y < 0.68 })
    _ = await eyes.lines(in: screen.offsetBy(dx: 700, dy: 0), pen: nil)
    #expect(feed.parts.last == CGRect(x: -740, y: 0, width: 740, height: 900), "only what is on this screen")
    #expect(await eyes.ink(in: big) != nil && feed.parts.last == big)
    #expect(await eyes.ink(in: big.offsetBy(dx: 5000, dy: 0)) == nil)
    await eyes.stop()
}
