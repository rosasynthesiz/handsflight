#if os(Windows)
import Foundation

/// Swift's own `Task.sleep` on Windows (6.4) sleeps up to a second too long now and then, also when nothing else runs. A "stop" cannot
/// wait for that. This one has a thread of its own, and is taken wherever HandsCore is imported, because it fits a `Duration` better.
public extension Task where Success == Never, Failure == Never {
    static func sleep(for time: Duration) async throws { try await Sleepers.shared.sleep(time / .seconds(1)) }
}

private final class Sleepers: @unchecked Sendable {
    static let shared = Sleepers()
    private let change = NSCondition()
    // Guarded by `change`.
    private var asleep: [Int: (until: Double, wake: CheckedContinuation<Void, any Error>)] = [:], last = 0

    private init() {
        let thread = Thread { [unowned self] in run() }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func sleep(_ seconds: Double) async throws {
        let until = Mono.now + seconds, id = change.withLock { last += 1; return last }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { wake in
                // Cancelled before this: the handler has found nothing to end.
                let isLate = change.withLock {
                    if Task.isCancelled { return true }
                    asleep[id] = (until, wake)
                    change.signal()
                    return false
                }
                if isLate { wake.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            change.withLock { asleep.removeValue(forKey: id) }?.wake.resume(throwing: CancellationError())
        }
    }

    private func run() {
        change.lock()
        while true {
            let now = Mono.now, due = asleep.filter { $0.value.until <= now }
            guard due.isEmpty else {
                for id in due.keys { asleep[id] = nil }
                change.unlock()
                for one in due.values.sorted(by: { $0.until < $1.until }) { one.wake.resume() }
                change.lock()
                continue
            }
            // Less than a millisecond would be no pause at all.
            if let next = asleep.values.lazy.map(\.until).min() { change.wait(until: Date(timeIntervalSinceNow: max(next - now, 0.001))) } else { change.wait() }
        }
    }
}
#endif
