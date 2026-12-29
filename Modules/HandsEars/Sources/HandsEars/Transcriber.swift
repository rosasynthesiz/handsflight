import Foundation
import HandsCore

/// The speech model, as the ears see it: one request at a time.
protocol Transcriber: AnyObject, Sendable {
    /// Returns once the model is loaded and warm. Cancelling the task ends it at once.
    func start() async throws
    /// False when each call costs money or much time: then it is asked only once per sentence, when that is over.
    var isLive: Bool { get }
    /// True when a question that nobody waits for any more holds up nothing. Then it is also asked in the first moment of
    /// silence, before it is known that the sentence is over.
    var asksEarly: Bool { get }
    /// `segment` names a growing piece of audio, so work on it can be reused. `isLast`: nothing will be added to it.
    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String
    /// Ends everything at once. A waiting call throws.
    func stop()
    /// Called when the model goes away without being stopped.
    func onExit(_ handler: @escaping @Sendable () -> Void)
}

extension Transcriber {
    var asksEarly: Bool { false }
}

/// One question at a time. Whoever waits is let go at once by cancelling or by `stop`, even when the work itself needs a moment to end.
final class OneCall<Answer: Sendable>: @unchecked Sendable {
    /// For work that has no end of its own when something in it hangs.
    struct Limit: Sendable {
        var seconds: Double
        var error: EarsError
    }

    private struct Running {
        let id: Int
        let work: Task<Void, Never>
        let waiting: CheckedContinuation<Answer, Error>
        /// How far it has come, from 0 to 1, and since when.
        var part = 0.0
        var since = Mono.now
    }

    private let lock = NSLock()
    private var running: Running?
    private var lastID = 0
    private var known: (segment: Int, audio: [Float], answer: Answer)?

    /// The ears ask once more when a sentence ends. If the sound is still the same, the words are known.
    func run(_ audio: [Float], segment: Int, _ limit: Limit? = nil, _ work: @escaping @Sendable () async throws -> Answer) async throws -> Answer {
        if let known = lock.withLock({ known }), known.segment == segment, known.audio == audio { return known.answer }
        let answer = try await run(limit, work)
        lock.withLock { known = (segment, audio, answer) }
        return answer
    }

    func run(_ limit: Limit? = nil, _ work: @escaping @Sendable () async throws -> Answer) async throws -> Answer {
        end(nil, .failure(CancellationError()))
        let id = lock.withLock {
            lastID += 1
            return lastID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting in
                lock.withLock {
                    guard !Task.isCancelled else { return waiting.resume(throwing: CancellationError()) }
                    running = Running(id: id, work: Task {
                        do { self.end(id, .success(try await work())) } catch { self.end(id, .failure(error)) }
                    }, waiting: waiting)
                }
                if let limit { watch(id, limit, in: limit.seconds) }
            }
        } onCancel: {
            end(id, .failure(CancellationError()))
        }
    }

    /// The work is this far, from 0 to 1. Each step forward gives it its full time again.
    func reached(_ part: Double) {
        lock.withLock {
            guard let now = running, part > now.part else { return }
            running?.part = part
            running?.since = Mono.now
        }
    }

    /// Also forgets what was said.
    func stop() {
        end(nil, .failure(CancellationError()))
        lock.withLock { known = nil }
    }

    private func watch(_ id: Int, _ limit: Limit, in seconds: Double) {
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, let now = lock.withLock({ self.running }), now.id == id else { return }
            let left = now.since + limit.seconds - Mono.now
            if left > 0 { watch(id, limit, in: left) } else { end(id, .failure(limit.error)) }
        }
    }

    private func end(_ id: Int?, _ result: Result<Answer, Error>) {
        let ended = lock.withLock { () -> Running? in
            guard let now = running, id == nil || id == now.id else { return nil }
            running = nil
            return now
        }
        ended?.work.cancel()
        ended?.waiting.resume(with: result)
    }
}

extension EarsAudio {
    static func int16(_ audio: [Float]) -> [Int16] { audio.map { Int16(max(-1, min(1, $0)) * 32767) } }
    static func bytes(_ audio: [Float]) -> Data { int16(audio).withUnsafeBytes { Data($0) } }
}

#if !os(Windows)
/// A speech program of the person's own, spoken to over its pipes. No port and no files. The format is in docs/EARS.md.
final class ProcessTranscriber: Transcriber, @unchecked Sendable {
    private struct Reply: Decodable {
        var type: String
        var id: Int?
        var text: String?
        var message: String?
    }

    private final class Child: @unchecked Sendable {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let guardian = Process()
        /// Closing it lets the guardian do its work.
        let guarded = Pipe()
        // Guarded by the lock of the transcriber.
        var pid: Int32?
        var isOver = false
        var waiting: (id: Int, continuation: CheckedContinuation<String, Error>)?
    }

    /// The ready line carries no id.
    private static let readyID = 0

    private let executable: URL
    private let arguments: [String]
    private let loadTimeout: Double
    private let decodeTimeout: Double
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "hands.ears.pipe", qos: .userInteractive)
    private var child: Child?
    private var nextID = 0
    private var exitHandler: (@Sendable () -> Void)?

    init(executable: URL, arguments: [String], loadTimeout: Double = 120, decodeTimeout: Double = 20) {
        self.executable = executable
        self.arguments = arguments
        self.loadTimeout = loadTimeout
        self.decodeTimeout = decodeTimeout
    }

    let isLive = true
    var pid: Int32? { lock.withLock { child?.pid } }

    func onExit(_ handler: @escaping @Sendable () -> Void) { lock.withLock { exitHandler = handler } }

    func start() async throws {
        // A start that was given up must not stop the program of the next one.
        try Task.checkCancellation()
        stop()
        try check()
        let child = Child()
        child.process.executableURL = executable
        child.process.arguments = arguments
        child.process.standardInput = child.input
        child.process.standardOutput = child.output
        child.process.standardError = FileHandle.nullDevice
        // Writing to a dead child must be an error, not a SIGPIPE that ends the app.
        _ = fcntl(child.input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        _ = try await call(child, id: Self.readyID, timeout: loadTimeout) {
            try child.process.run()
            child.pid = child.process.processIdentifier
            // Two starts at the same time: the later one counts, and the program of the other must not stay.
            if let other = self.child { DispatchQueue.global().async { self.end(other, CancellationError(), expected: true) } }
            self.child = child
            self.watch(child)
            Thread.detachNewThread { self.read(child) }
        }
    }

    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        guard let child = lock.withLock({ child }) else { throw stopped }
        let body = EarsAudio.bytes(audio)
        let id = lock.withLock {
            nextID += 1
            return nextID
        }
        return try await call(child, id: id, timeout: decodeTimeout) {
            guard self.child === child else { throw stopped }
            let header = Data("{\"id\":\(id),\"segment\":\(segment),\"bytes\":\(body.count),\"last\":\(isLast)}\n".utf8)
            self.writer.async {
                do { try child.input.fileHandleForWriting.write(contentsOf: header + body) }
                catch { self.end(child, self.stopped) }
            }
        }
    }

    func stop() {
        guard let child = lock.withLock({ child }) else { return }
        end(child, CancellationError(), expected: true)
    }

    /// Registers the waiting call, runs `send` under the lock, and waits for the reply, a timeout or cancellation.
    private func call(_ child: Child, id: Int, timeout: Double, _ send: () throws -> Void) async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                defer { lock.unlock() }
                guard !Task.isCancelled, child.waiting == nil else {
                    return continuation.resume(throwing: CancellationError())
                }
                child.waiting = (id, continuation)
                do { try send() } catch {
                    child.waiting = nil
                    return continuation.resume(throwing: error)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                    guard let self, self.lock.withLock({ child.waiting?.id == id }) else { return }
                    self.end(child, EarsError("\(name) took too long. Try again, or choose another way to listen in Setup.", mayPass: true))
                }
            }
        } onCancel: {
            // Nothing can interrupt a decode on the GPU, so the service goes with the call.
            end(child, CancellationError(), expected: true)
        }
    }

    private func read(_ child: Child) {
        var buffer = Data()
        while true {
            let data = child.output.fileHandleForReading.availableData
            if data.isEmpty { break }
            buffer += data
            while let newline = buffer.firstIndex(of: 10) {
                let line = buffer[buffer.startIndex..<newline]
                buffer = Data(buffer[buffer.index(after: newline)...])
                if let reply = try? JSONDecoder().decode(Reply.self, from: line) { handle(reply, child) }
            }
        }
        end(child, stopped)
    }

    private func handle(_ reply: Reply, _ child: Child) {
        lock.lock()
        guard let waiting = child.waiting, waiting.id == reply.id ?? Self.readyID else {
            lock.unlock()
            return
        }
        child.waiting = nil
        lock.unlock()
        if reply.type == "error" {
            // What it says before it is ready is about itself. Later the person's words could be in it.
            let own = waiting.id == Self.readyID ? reply.message : nil
            waiting.continuation.resume(throwing: EarsError(own ?? "\(name) could not understand that. Please say it again.", mayPass: own == nil))
        } else {
            let words = reply.text ?? ""
            waiting.continuation.resume(returning: ServiceFormat.isOnlyNotes(words) ? "" : words)
        }
    }

    private var name: String { executable.lastPathComponent }
    private var stopped: EarsError { EarsError("\(name) stopped. Try again, or choose another way to listen in Setup.", mayPass: true) }

    private func check() throws {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: executable.path, isDirectory: &isFolder), !isFolder.boolValue else {
            throw EarsError("The speech program \(name) is not there. Open Setup and choose it again.")
        }
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw EarsError("macOS may not start \(name) yet. In Terminal, type chmod +x and a space, drag the file there, and press Return.")
        }
    }

    /// If this app crashes nobody is left to end the program. This shell waits on a pipe that only we hold open, and then does it.
    /// It also comes a moment after `end`, for a helper that the program was just starting then.
    private func watch(_ child: Child) {
        child.guardian.executableURL = URL(filePath: "/bin/sh")
        child.guardian.arguments = ["-c", "read -r _; kill -9 -- -$0 $0", "\(child.process.processIdentifier)"]
        child.guardian.standardInput = child.guarded
        child.guardian.standardOutput = FileHandle.nullDevice
        child.guardian.standardError = FileHandle.nullDevice
        try? child.guardian.run()
    }

    /// Kills the child (only our own, by its process id) and what it started, and fails whoever is waiting.
    /// Nobody waits until it is gone: the kill is final, and `waitUntilExit` can hang for ever when another thread started the program.
    private func end(_ child: Child, _ error: Error, expected: Bool = false) {
        lock.lock()
        let current = self.child === child, pid = child.isOver ? nil : child.pid
        if current { self.child = nil }
        child.isOver = true
        let waiting = child.waiting
        child.waiting = nil
        let handler = current && !expected && waiting == nil ? exitHandler : nil
        lock.unlock()
        if let pid {
            // macOS starts it in a group of its own, which its children share. It can have moved to another one.
            kill(-pid, SIGKILL)
            if child.process.isRunning { kill(pid, SIGKILL) }
            try? child.guarded.fileHandleForWriting.close()
        }
        waiting?.continuation.resume(throwing: error)
        handler?()
    }
}
#endif
