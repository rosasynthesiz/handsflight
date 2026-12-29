import Foundation
import HandsCore
import HandsWire

/// A microphone that hears silence, and what a test puts into it. It goes as fast as a real one: 20 ms of sound every 20 ms.
public final class PretendMic: @unchecked Sendable {
    private static let piece = 320
    private let wire: Wire, lock = NSLock()
    // Guarded by `lock`.
    private var waiting: [Float] = [], work: Task<Void, Never>?, opened = 0
    /// How often the core has opened it.
    public var times: Int { lock.withLock { opened } }
    public var isOpen: Bool { lock.withLock { work != nil } }

    public init(_ wire: Wire) { self.wire = wire }

    public func turn(_ on: Bool) {
        lock.withLock {
            work?.cancel()
            work = on ? Task.detached(priority: .high) { [weak self] in await self?.run() } : nil
            if on { opened += 1 }
        }
    }

    /// Returns when the last of it was heard, or when nobody listens: the time then.
    public func say(_ sound: [Float]) async -> Double {
        lock.withLock { waiting += sound }
        while lock.withLock({ !waiting.isEmpty && work != nil }) { try? await Task.sleep(for: .milliseconds(1)) }
        return Mono.now
    }

    private func run() async {
        let began = Mono.now
        var sent = 0
        while !Task.isCancelled {
            while sent < Int((Mono.now - began) * 50), !Task.isCancelled {
                var piece = lock.withLock { () -> [Float] in
                    let some = Array(waiting.prefix(Self.piece))
                    waiting.removeFirst(some.count)
                    return some
                }
                piece += [Float](repeating: 0, count: Self.piece - piece.count)
                wire.send("sound", ["time": Mono.now], bytes: piece.withUnsafeBytes { Array($0) })
                sent += 1
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
    }
}
