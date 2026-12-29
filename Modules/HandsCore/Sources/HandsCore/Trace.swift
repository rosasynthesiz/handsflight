import Foundation

/// Timing log. Holds names, numbers and kinds only: never spoken words, typed text, labels or pictures.
public final class Trace: @unchecked Sendable {
    public struct Mark: Codable, Equatable, Sendable {
        public var t: Double
        public var name: String
        public var numbers: [String: Double]
        public var tag: String
    }
    public static let shared = Trace()
    private let lock = NSLock()
    private var marks: [Mark] = []
    private var file: FileHandle?
    private var url: URL?, size = 0, maxBytes = 0
    private let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
    private let limit: Int
    public init(limit: Int = 20_000) { self.limit = limit }

    /// Writes every mark to a file as well, one line each. When the file is full it becomes "….old.log", so there are never more than two.
    public func open(_ url: URL, maxBytes: Int = 2_000_000) throws {
        lock.lock(); defer { lock.unlock() }
        self.url = url; self.maxBytes = maxBytes
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try reopen()
    }
    private func reopen() throws {
        guard let url else { return }
        // Only this person may read it.
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        let h = try FileHandle(forWritingTo: url)
        size = Int(try h.seekToEnd()); file = h
    }
    private func write(_ m: Mark) {
        guard file != nil, let url else { return }
        let when = clock.string(from: Date(timeIntervalSinceNow: m.t - Mono.now))
        let numbers = m.numbers.sorted { $0.key < $1.key }.map { "\($0.key)=" + ($0.value.rounded() == $0.value ? "\(Int64($0.value))" : String(format: "%.4g", $0.value)) }
        let line = ([when, m.name, m.tag.split(whereSeparator: \.isNewline).joined(separator: " ")] + numbers).filter { !$0.isEmpty }.joined(separator: " ") + "\n"
        if size + line.utf8.count > maxBytes {
            let old = url.deletingPathExtension().appendingPathExtension("old." + url.pathExtension)
            // Windows renames no file that is open.
            try? file?.close(); file = nil
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
            try? reopen()
        }
        try? file?.write(contentsOf: Data(line.utf8)); size += line.utf8.count
    }
    public func mark(_ name: String, _ numbers: [String: Double] = [:], tag: String = "", at t: Double = Mono.now) {
        let m = Mark(t: t, name: name, numbers: numbers, tag: tag)
        lock.lock(); defer { lock.unlock() }
        marks.append(m); if marks.count > limit { marks.removeFirst(marks.count - limit) }
        write(m)
    }
    public func all() -> [Mark] { lock.lock(); defer { lock.unlock() }; return marks }
    public func clear() { lock.lock(); marks.removeAll(); lock.unlock() }
}

/// Several readers for one stream of events. Each reader keeps only the newest `keep` items.
public final class Broadcast<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var readers: [UUID: AsyncStream<Element>.Continuation] = [:]
    private let keep: Int
    public init(keep: Int = 64) { self.keep = keep }
    public func stream() -> AsyncStream<Element> {
        AsyncStream(bufferingPolicy: .bufferingNewest(keep)) { c in
            let id = UUID()
            lock.lock(); readers[id] = c; lock.unlock()
            c.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.lock(); self.readers[id] = nil; self.lock.unlock()
            }
        }
    }
    public func send(_ e: Element) {
        lock.lock(); let r = Array(readers.values); lock.unlock()
        for c in r { c.yield(e) }
    }
    public func finish() {
        lock.lock(); let r = Array(readers.values); readers.removeAll(); lock.unlock()
        for c in r { c.finish() }
    }
}
