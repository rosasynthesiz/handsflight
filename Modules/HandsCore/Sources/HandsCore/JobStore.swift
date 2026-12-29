import Foundation

/// The remembered tasks of this person.
public protocol JobStore: Sendable {
    /// The newest first, with those that are switched off.
    func all() -> [Job]
    /// Takes the place of the one with the same words.
    func add(_ job: Job) throws
    func remove(_ id: UUID) throws
    func removeAll() throws
    /// Counts a run. After two bad ones in a row the job is off.
    func ran(_ id: UUID, well: Bool)
}

public extension JobStore {
    /// The one to run for these words.
    func job(for words: String) -> Job? {
        let key = Job.key(words)
        return key.isEmpty ? nil : all().first { !$0.isOff && Job.key($0.words) == key }
    }
    /// These words can become those of one, or are.
    func begins(with words: String) -> Bool {
        let key = Job.key(words)
        return !key.isEmpty && all().contains { !$0.isOff && (Job.key($0.words) + " ").hasPrefix(key + " ") }
    }
}

public enum JobTrouble: LocalizedError {
    case full, unwritable
    public var errorDescription: String? {
        switch self {
        case .full: "I know \(JobFile.most) tasks already. Remove one first."
        case .unwritable: "I could not save that."
        }
    }
}

/// `jobs.json`. Only this person can read it.
public final class JobFile: JobStore, @unchecked Sendable {
    public static let most = 100
    private let file: URL, now: @Sendable () -> Date, shared: Shared

    /// The session and the window with the list may each have a store for the same file.
    private final class Shared: @unchecked Sendable {
        let lock = NSLock()
        /// What the file held when it looked like this. Nearly every spoken word asks for it.
        var jobs: [Job] = [], stamp: Stamp?

        private static let lock = NSLock()
        private static var all: [String: Shared] = [:]
        static func of(_ file: URL) -> Shared {
            lock.withLock {
                let path = file.standardizedFileURL.path, one = all[path] ?? Shared()
                all[path] = one
                return one
            }
        }
    }
    private struct Stamp: Equatable { let changed: Date?, size: Int? }

    public init(file: URL, now: @escaping @Sendable () -> Date = { Date() }) { self.file = file; self.now = now; shared = .of(file) }

    public func all() -> [Job] { shared.lock.withLock { (try? load()) ?? [] } }

    public func add(_ job: Job) throws {
        try change { jobs in
            let key = Job.key(job.words)
            jobs.removeAll { $0.id == job.id || Job.key($0.words) == key }
            guard jobs.count < Self.most else { throw JobTrouble.full }
            jobs.insert(job, at: 0)
        }
    }

    public func remove(_ id: UUID) throws { try change { $0.removeAll { $0.id == id } } }

    public func removeAll() throws {
        try shared.lock.withLock {
            // What could not be read may still hold their words.
            for old in [file, aside] where FileManager.default.fileExists(atPath: old.path) {
                do { try FileManager.default.removeItem(at: old) } catch { throw JobTrouble.unwritable }
            }
            shared.jobs = []; shared.stamp = nil
        }
    }

    public func ran(_ id: UUID, well: Bool) {
        try? change { jobs in
            guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
            jobs[i].ran(well: well, at: now())
        }
    }

    // MARK: the file

    private var aside: URL { file.appendingPathExtension("unreadable") }

    private func stamp() -> Stamp? {
        (try? FileManager.default.attributesOfItem(atPath: file.path)).map { Stamp(changed: $0[.modificationDate] as? Date, size: ($0[.size] as? NSNumber)?.intValue) }
    }

    private func load() throws -> [Job] {
        guard let stamp = stamp() else { return [] }
        if stamp == shared.stamp { return shared.jobs }
        // It is there and cannot be read right now, so it must not be replaced.
        guard let data = try? Data(contentsOf: file) else { throw JobTrouble.unwritable }
        guard let jobs = try? JSONDecoder().decode([Job].self, from: data) else {
            guard Files.replace(aside, with: file) else { throw JobTrouble.unwritable }
            return []
        }
        shared.jobs = jobs; shared.stamp = stamp
        return jobs
    }

    private func change(_ f: (inout [Job]) throws -> Void) throws {
        try shared.lock.withLock {
            let old = try load()
            var jobs = old
            try f(&jobs)
            if jobs != old { try save(jobs) }
        }
    }

    private func save(_ jobs: [Job]) throws {
        let files = FileManager.default, folder = file.deletingLastPathComponent(), fresh = folder.appendingPathComponent(".jobs-\(UUID().uuidString)")
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(jobs), files.createFile(atPath: fresh.path, contents: data, attributes: [.posixPermissions: 0o600]),
              Files.replace(file, with: fresh) else {
            try? files.removeItem(at: fresh)
            throw JobTrouble.unwritable
        }
        shared.jobs = jobs; shared.stamp = stamp()
    }
}
