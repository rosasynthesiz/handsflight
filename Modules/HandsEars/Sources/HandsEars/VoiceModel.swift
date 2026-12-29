import Foundation

/// Loads the speech model and holds it while it is needed. Loading can take half a minute, so it is not thrown away
/// when the ears close in the middle of it: it goes on without a microphone, and the next start finds it.
final class VoiceModel: @unchecked Sendable {
    private enum State {
        case none
        case loading(Task<Void, Error>)
        case ready
    }

    let transcriber: Transcriber
    /// Seconds a loaded model is kept while nobody uses it.
    private let keep: Double
    /// Whether it is also kept after it was used. Loading it takes seconds, and the person often comes back soon.
    private let lingers: Bool
    private let lock = NSLock()
    // Guarded by `lock`. The transcriber is also stopped under it, so that a stop never meets the load that comes after it.
    private var state = State.none
    private var user: ObjectIdentifier?
    /// Counts who came and went, so that an old clock does not end a model that was used since.
    private var visits = 0
    private var waiting: AsyncStream<Result<Void, Error>>.Continuation?
    private var exited: (@Sendable () -> Void)?

    init(_ transcriber: Transcriber, keep: Double = 120, lingers: Bool = false) {
        self.transcriber = transcriber
        self.keep = keep
        self.lingers = lingers
        transcriber.onExit { [weak self] in self?.modelExited() }
    }

    deinit {
        forget()
        transcriber.stop()
    }

    /// Returns once the model is loaded, or throws when `user` leaves or the task is cancelled. Neither ends the loading.
    func use(by user: AnyObject, exited: @escaping @Sendable () -> Void) async throws {
        let (results, done) = AsyncStream.makeStream(of: Result<Void, Error>.self)
        let load = lock.withLock { () -> Task<Void, Error>? in
            waiting?.finish()
            waiting = done
            self.user = ObjectIdentifier(user)
            self.exited = exited
            visits += 1
            return loading()
        }
        guard let load else { return }
        Task { done.yield(await load.result) }
        for await result in results { return try result.get() }
        throw CancellationError()
    }

    /// Loads it for the person who will soon want to talk. Nobody has to be there yet.
    func getReady() { lock.withLock { _ = loading() } }

    /// Guarded by `lock`. Nil when it is there already.
    private func loading() -> Task<Void, Error>? {
        switch state {
        case .ready: return nil
        case .loading(let task): return task
        case .none:
            let task = begin()
            state = .loading(task)
            return task
        }
    }

    /// A loaded model gives its memory back at once, or after a while when it lingers.
    func leave(_ user: AnyObject) {
        let lingers = lock.withLock {
            // Ears that newer ones have replaced may have brought the model back for themselves. When nobody else is there it ends too.
            guard self.user == nil || self.user == ObjectIdentifier(user) else { return false }
            self.user = nil
            exited = nil
            visits += 1
            waiting?.finish()
            if case .loading = state { return false }
            if self.lingers, case .ready = state { return true }
            state = .none
            transcriber.stop()
            return false
        }
        if lingers { endLater() }
    }

    /// It does not work: end it, whatever it is doing.
    func end() {
        lock.withLock {
            forget()
            user = nil
            exited = nil
            transcriber.stop()
        }
    }

    /// Guarded by `lock`. A load that has not started its program yet is not stopped by `transcriber.stop`, so it is cancelled.
    private func forget() {
        if case .loading(let load) = state { load.cancel() }
        state = .none
    }

    private func begin() -> Task<Void, Error> {
        Task { [weak self, transcriber] in
            do { try await transcriber.start() } catch {
                self?.loaded(.none)
                throw error
            }
            self?.loaded(.ready)
        }
    }

    private func loaded(_ next: State) {
        let forNobody = lock.withLock {
            // Another load may have begun since this one was ended.
            guard !Task.isCancelled, case .loading = state else { return false }
            state = next
            guard user == nil else { return false }
            if case .none = next { transcriber.stop() }
            return true
        }
        if forNobody { endLater() }
    }

    private func endLater() {
        let visits = lock.withLock { self.visits }
        Task { [weak self, keep] in
            try? await Task.sleep(for: .seconds(keep))
            self?.endUnused(since: visits)
        }
    }

    private func endUnused(since visits: Int) {
        lock.withLock {
            guard user == nil, self.visits == visits, case .ready = state else { return }
            state = .none
            transcriber.stop()
        }
    }

    private func modelExited() {
        // While it loads, `start` itself says so.
        let tell = lock.withLock { () -> (@Sendable () -> Void)? in
            guard case .ready = state else { return nil }
            if user == nil { state = .none }
            return exited
        }
        tell?()
    }

    // MARK: programs

    #if os(Windows)
    static func shared(for engine: EarsEngine, expecting expected: ExpectedWords? = nil) -> VoiceModel { VoiceModel(engine.transcriber(expecting: expected)) }
    #else
    /// Each session has new ears, but they share the program they start, so that one session can load it for the next.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var program: (file: URL, model: VoiceModel)?

    static func shared(for engine: EarsEngine, expecting expected: ExpectedWords? = nil) -> VoiceModel {
        guard case .program(let file) = engine else { return VoiceModel(engine.transcriber(expecting: expected)) }
        return lock.withLock {
            if let program, program.file == file { return program.model }
            // Another program was chosen. Two at a time could take too much memory; one that is in use ends with its session.
            program?.model.endWithoutUser()
            let model = VoiceModel(engine.transcriber(), keep: 300, lingers: true)
            program = (file, model)
            return model
        }
    }
    #endif

    private func endWithoutUser() {
        lock.withLock {
            guard user == nil else { return }
            forget()
            transcriber.stop()
        }
    }
}
