import Foundation

/// Money limits. The daily total survives restarts in a small JSON file.
public final class SpendGuard: @unchecked Sendable {
    public struct Day: Codable, Equatable, Sendable {
        public var day: String
        public var usd: Double
        public var tokens: Int
    }

    private let file: URL
    private let now: @Sendable () -> Date
    private let shared: Shared
    private var task = 0.0

    /// What all guards of one file must see alike, or two could pass a limit or overwrite each other's total.
    private final class Shared: @unchecked Sendable {
        let lock = NSLock()
        /// Estimated cost of requests still running, so that parallel ones cannot slip past a limit together.
        var pending = 0.0
        /// The day's total when the file could not be written.
        var unsaved: Day?

        private static let lock = NSLock()
        private static var all: [String: Shared] = [:]
        static func of(_ file: URL) -> Shared {
            lock.withLock {
                let path = file.standardizedFileURL.path
                let one = all[path] ?? Shared()
                all[path] = one
                return one
            }
        }
    }

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.file = file; self.now = now; shared = .of(file)
    }

    /// Starts the per-task total again.
    public func beginTask() { shared.lock.withLock { task = 0 } }

    public func today() throws -> Day { try shared.lock.withLock { try load() } }

    /// Throws before anything is sent. `estimate` is what the coming request may cost.
    func reserve(_ estimate: Double, daily: Double?, perTask: Double?) throws {
        try shared.lock.withLock {
            if let daily {
                let spent = try load().usd + shared.pending
                if spent >= daily || spent + estimate > daily { throw BrainError.dailyLimit(spent: spent, limit: daily) }
            }
            if let perTask {
                let spent = task + shared.pending
                if spent >= perTask || spent + estimate > perTask { throw BrainError.taskLimit(spent: spent, limit: perTask) }
            }
            shared.pending += estimate
        }
    }

    /// Whether another request of this size has room beside everything that is spent or under way.
    func hasRoom(_ estimate: Double, daily: Double?, perTask: Double?) -> Bool {
        shared.lock.withLock {
            guard let day = try? load().usd else { return false }
            return daily.map { day + shared.pending + estimate <= $0 } ?? true && perTask.map { task + shared.pending + estimate <= $0 } ?? true
        }
    }

    func settle(reserved: Double, usd: Double, tokens: Int) {
        shared.lock.withLock {
            shared.pending = max(0, shared.pending - reserved)
            task = max(0, task + usd)
            guard usd != 0 || tokens > 0 else { return }
            // A damaged file is left alone so that the next reserve still refuses.
            guard var d = try? load() else { return }
            d.usd = max(0, d.usd + usd); d.tokens += tokens
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try JSONEncoder().encode(d).write(to: file, options: .atomic); shared.unsaved = nil } catch { shared.unsaved = d }
        }
    }

    /// Before sound is sent to a paid service: throws when today's limit would be passed, else counts the estimate
    /// at once, so that a request that never reports back is not free.
    public func allowSpeech(usd: Double, daily: Double?) throws {
        try reserve(usd, daily: daily, perTask: nil)
        settle(reserved: usd, usd: usd, tokens: 0)
    }

    /// Adds to the total; below zero takes back what an estimate counted too much.
    public func addSpeech(usd: Double) { settle(reserved: 0, usd: usd, tokens: 0) }

    private func load() throws -> Day {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now())
        let key = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        let fresh = Day(day: key, usd: 0, tokens: 0)
        if let unsaved = shared.unsaved, unsaved.day == key { return unsaved }
        guard FileManager.default.fileExists(atPath: file.path) else { return fresh }
        guard let data = try? Data(contentsOf: file), let d = try? JSONDecoder().decode(Day.self, from: data) else {
            throw BrainError.spendFileUnreadable(file.path)
        }
        return d.day == key ? d : fresh
    }
}
