#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsEyes

let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
let big = CGRect(x: -1000, y: 100, width: 600, height: 400)
let caret = CGRect(x: -900, y: 300, width: 2, height: 18)
let clock = CGRect(x: -150, y: 2, width: 140, height: 22)

#if canImport(CoreGraphics)
func picture(_ width: Int = 16, _ height: Int = 10) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    var i = 0
    for y in stride(from: 0, to: height, by: 40) {
        for x in stride(from: 0, to: width, by: 60) {
            i += 1
            c.setFillColor(CGColor(red: Double(i % 7) / 7, green: Double(i % 5) / 5, blue: Double(i % 3) / 3, alpha: 1))
            c.fill(CGRect(x: x, y: y, width: 55, height: 30))
        }
    }
    return c.makeImage()!
}
#else
func picture(_ width: Int = 16, _ height: Int = 10) -> Picture { Picture(width: width, height: height, pixels: [UInt8](repeating: 200, count: width * height * 4)) }
#endif

final class FakeFeed: FrameFeed, @unchecked Sendable {
    let lock = NSLock()
    private var sinks: [@Sendable (FeedEvent) -> Void] = []
    private var errors: [EyesError] = []
    private var stops = 0

    var starts: Int { lock.withLock { sinks.count } }
    var stopCount: Int { lock.withLock { stops } }
    func failNextStarts(_ e: [EyesError]) { lock.withLock { errors = e } }

    func start(_ sink: @escaping @Sendable (FeedEvent) -> Void) async throws {
        let error: EyesError? = lock.withLock {
            if errors.isEmpty { sinks.append(sink); return nil }
            return errors.removeFirst()
        }
        if let error { throw error }
    }
    func stop() async { lock.withLock { stops += 1 } }
    /// The sharp picture, and the parts of the screen it was asked for.
    var close: Picture?
    private(set) var parts: [CGRect] = []
    func closeUp(_ area: CGRect) async -> Picture? { lock.withLock { parts.append(area); return close } }

    func send(_ e: FeedEvent, stream: Int? = nil) {
        let sink = lock.withLock { stream.map { sinks[$0] } ?? sinks.last }
        sink?(e)
    }
    func draw(_ dirty: [CGRect]?, at t: Double = Mono.now, bounds: CGRect = screen) {
        send(.picture(image: picture(), time: t, bounds: bounds, dirty: dirty))
    }
    func idle(at t: Double = Mono.now) { send(.idle(time: t)) }

    /// Sends an event every 10 ms until cancelled.
    func repeating(_ event: @escaping @Sendable (FakeFeed) -> Void) -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                event(self)
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }
}

func running(retry: [Double] = [0.01]) async throws -> (DisplayEyes, FakeFeed) {
    let feed = FakeFeed()
    let eyes = DisplayEyes(feed: feed, retryDelays: retry)
    try await eyes.start()
    return (eyes, feed)
}

/// How much longer a step may take than on a computer of one's own. ROOM=3 is for a slow, shared one.
let room = Double(ProcessInfo.processInfo.environment["ROOM"] ?? "") ?? 1
func ms(_ usual: Int) -> Int { Int(Double(usual) * room) }
func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }

func wait(_ done: () -> Bool) async throws {
    for _ in 0..<200 where !done() { try await pause(5) }
}
