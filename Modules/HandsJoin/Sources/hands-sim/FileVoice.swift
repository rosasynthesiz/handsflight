import Foundation
import HandsCore
import HandsEars

/// One pair of real ears shared by all tasks, fed from audio files.
final class FileVoice: Ears, @unchecked Sendable {
    private let feed = FileFeed(), ears: LocalEars, folder: URL
    private let lock = NSLock()
    private var playing: Task<Void, Never>?

    private init() throws {
        guard let program = ProcessInfo.processInfo.environment["HANDS_EARS"] else { throw EarsError("Set HANDS_EARS to a speech program.") }
        ears = LocalEars(feed: feed, engine: .program(URL(filePath: program)))
        folder = FileManager.default.temporaryDirectory.appending(path: "hands-voice")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static func start() async throws -> FileVoice { let v = try FileVoice(); try await v.ears.start(); return v }
    func close() async { lock.withLock { playing }?.cancel(); await ears.stop() }

    func start() async throws {}
    func stop() async {}
    func events() -> AsyncStream<EarEvent> { ears.events() }

    /// Plays the words as audio. Returns when the last sound was made and when the final text came.
    func say(_ text: String) async -> (speechEnd: Double, final: Double)? {
        guard let file = try? render(text) else { return nil }
        // One sound at a time: the silence after the last file must not mix into this one.
        let before = lock.withLock { playing }
        before?.cancel()
        await before?.value
        let events = ears.events(), feed = feed
        let play = Task<Void, Never> { try? await feed.play(file) }
        lock.withLock { playing = play }
        // Ears that never notice the sound send nothing at all, so waiting ends a little after the file does.
        return await withTaskGroup(of: (Double, Double)?.self) { group in
            group.addTask {
                for await e in events {
                    switch e {
                    case .final(let h): return (h.speechEnd, h.time)
                    case .nothing: return (Mono.now, Mono.now)
                    default: continue
                    }
                }
                return nil
            }
            group.addTask { await play.value; try? await Task.sleep(for: .seconds(1.5)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first.map { (speechEnd: $0.0, final: $0.1) }
        }
    }

    private func render(_ text: String) throws -> URL {
        let english = text.unicodeScalars.allSatisfy(\.isASCII) && !["pannu", " ku ", " la ", "maathu"].contains { text.contains($0) }
        let file = folder.appending(path: "\(english ? "en" : "ta")-\(text.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }).wav")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/say")
        p.arguments = ["-v", english ? "Rishi" : "Vani", "-o", file.path, "--data-format=LEI16@16000", "--", text]
        try p.run(); p.waitUntilExit()
        return file
    }
}
