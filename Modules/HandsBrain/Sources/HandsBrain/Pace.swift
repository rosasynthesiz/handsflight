import Foundation

/// How soon answers begin, and the session that stays with one company as long as that company is quick.
final class Pace: @unchecked Sendable {
    private let lock = NSLock()
    /// Seconds from the request to the first sign of an answer, the newest last.
    private var times: [Double] = []
    private var id = UUID().uuidString, floor = 2.5

    /// It stands for nothing. It only keeps one session with one company.
    var conversation: String { lock.withLock { id } }

    func took(_ seconds: Double) { lock.withLock { times = times.suffix(8) + [seconds] } }

    /// So long an answer may take to begin before another company is asked. A model that always thinks for long is no slow company,
    /// so there is no limit before we know what is usual.
    var patience: Double? {
        lock.withLock { times.count < 3 ? nil : max(floor, 2 * times.sorted()[times.count / 2]) }
    }
    /// Below this it is not worth asking twice.
    var least: Double { get { lock.withLock { floor } } set { lock.withLock { floor = newValue } } }

    func moveOn() { lock.withLock { id = UUID().uuidString } }
}
