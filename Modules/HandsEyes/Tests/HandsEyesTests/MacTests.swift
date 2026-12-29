#if canImport(AppKit)
import CoreGraphics
import Foundation
import HandsCore
import Testing
@testable import HandsEyes

@Suite struct Math {
    @Test func displayWithTheLargestShare() {
        let d: [(id: CGDirectDisplayID, bounds: CGRect)] = [(1, CGRect(x: 0, y: 0, width: 1470, height: 956)), (2, screen)]
        #expect(displayHolding(CGRect(x: -500, y: 10, width: 600, height: 300), among: d) == 2)
        #expect(displayHolding(CGRect(x: -100, y: 10, width: 600, height: 300), among: d) == 1)
        #expect(displayHolding(CGRect(x: 5000, y: 10, width: 10, height: 10), among: d) == nil)
    }
    @Test func sizes() {
        #expect(outputSize(points: CGSize(width: 1440, height: 900), scale: 2, maxSide: 1280) == (1280, 800))
        #expect(outputSize(points: CGSize(width: 1080, height: 1920), scale: 1, maxSide: 1280) == (720, 1280))
        #expect(outputSize(points: CGSize(width: 800, height: 600), scale: 1, maxSide: 1280) == (800, 600))
    }
    @Test func pixelsToGlobal() {
        let r = globalRect(pixels: CGRect(x: 640, y: 400, width: 64, height: 40), buffer: CGSize(width: 1280, height: 800), bounds: screen)
        #expect(r == CGRect(x: -720, y: 450, width: 72, height: 45))
    }
    @Test func captureTimeKeepsItsAge() {
        #expect(abs(monoTime(presented: 99.95, hostNow: 100, monoNow: 500) - 499.95) < 1e-9)
    }
}

@Suite struct Privacy {
    @Test func ruleSeesBundleAndTitle() {
        let rule = WindowRule(excluded: ["us"]) { bundle, title in !(bundle == "browser" && title == "secret") }
        #expect(rule.blocks(bundleID: "us", title: "anything"))
        #expect(rule.blocks(bundleID: "browser", title: "secret"))
        #expect(!rule.blocks(bundleID: "browser", title: "news"))
    }

    /// A menu or a list of suggestions is a window of its own, and nothing tells whose it is.
    @Test func whatBelongsToAPrivateWindowIsLeftOutToo() {
        let rule = WindowRule(excluded: []) { bundle, title in !(bundle == "browser" && title == "secret") }
        func out(_ windows: [(String, String)]) -> [String] { rule.blocked(windows) { ($0.0, $0.1) }.map { "\($0.0):\($0.1)" } }
        #expect(out([("browser", "secret"), ("browser", ""), ("browser", "news"), ("notes", ""), ("", "")]) == ["browser:secret", "browser:"])
        #expect(out([("browser", "news"), ("browser", ""), ("notes", "")]).isEmpty)
    }

    private func guarded() async throws -> (DisplayEyes, FilterGuard) {
        let (eyes, feed) = try await running()
        return (eyes, FilterGuard(leftOut: [1]) { feed.send($0) })
    }
    private func shot(_ t: Double = Mono.now) -> FeedEvent {
        .picture(image: picture(), time: t, bounds: screen, dirty: nil)
    }

    @Test func windowsAlreadyLeftOutDoNotHold() async throws {
        let (eyes, gate) = try await guarded()
        #expect(!gate.deliver(shot(), blocked: [1]))
        #expect(eyes.latest()?.seq == 1)
    }

    @Test func nothingPassesUntilTheNewFilterIsActive() async throws {
        let (eyes, gate) = try await guarded()
        gate.deliver(shot())
        let before = Mono.now
        #expect(gate.deliver(shot(), blocked: [1, 2]), "asks for a new filter")
        #expect(gate.isHeld && eyes.latest() == nil)
        gate.deliver(shot())
        gate.deliver(.idle(time: Mono.now))
        #expect(eyes.latest() == nil)
        #expect(await eyes.settled(after: before, quietMs: 20, timeoutMs: 60) == nil)

        let applied = Mono.now
        gate.applied(leftOut: [1, 2], at: applied)
        gate.deliver(shot(applied - 0.01), blocked: [2])
        #expect(eyes.latest() == nil, "captured with the older filter")
        gate.deliver(.idle(time: Mono.now))
        #expect(eyes.latest() == nil, "idle cannot vouch for a picture never delivered")
        gate.deliver(shot(), blocked: [2])
        #expect(eyes.latest()?.seq == 2)
        gate.deliver(.idle(time: Mono.now))
        #expect(await eyes.settled(after: applied, quietMs: 20, timeoutMs: 500) != nil)
    }

    @Test func holdFromAWindowListRefresh() async throws {
        let (eyes, gate) = try await guarded()
        gate.deliver(shot())
        gate.hold()
        #expect(eyes.latest() == nil)
        gate.deliver(shot())
        #expect(eyes.latest() == nil)
        gate.applied(leftOut: [1, 3], at: Mono.now)
        gate.deliver(shot())
        #expect(eyes.latest() != nil && gate.leftOut == [1, 3])
    }

    @Test func failuresStillGetThroughWhileHeld() async throws {
        let (eyes, gate) = try await guarded()
        gate.hold()
        gate.deliver(.failed(.stoppedByUser), blocked: [9])
        #expect(eyes.state == .failed(.stoppedByUser))
    }
}

@Suite struct Encoding {
    @Test func jpegOfAFullPicture() {
        let image = picture(1280, 800)
        _ = encodeJPEG(image, quality: 0.7)
        let times = (0..<10).map { _ -> Double in
            let t = Mono.now
            let data = encodeJPEG(image, quality: 0.7)
            let ms = Mono.ms(since: t)
            #expect(data.starts(with: [0xFF, 0xD8]))
            return ms
        }.sorted()
        print("jpeg 1280x800 q0.7: median \(times[5]) ms, worst \(times[9]) ms, \(encodeJPEG(image, quality: 0.7).count) bytes")
        #expect(times[5] < 60 * room)
    }
}
#endif
