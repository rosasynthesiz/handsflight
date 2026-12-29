import Foundation
import HandsCore

/// Live words from the microphone (or any AudioFeed), cut into sentences on this computer.
public final class LocalEars: Ears, @unchecked Sendable {
    /// Silence after speech that ends an utterance.
    public static let defaultEndSilence = 0.45
    /// Used instead while the words so far look unfinished.
    public static let defaultUnfinishedSilence = 1.6
    /// 30 s of 20 ms chunks, for what is said while the model loads.
    private static let heldChunks = 1500

    static let lost = "The microphone went away. Waiting for it to come back."
    static let back = "The microphone is back. I am listening."

    public struct Config: Sendable {
        public var endSilence = LocalEars.defaultEndSilence
        public var unfinishedSilence = LocalEars.defaultUnfinishedSilence
        /// True for words such as "stop" and "no": said after an unfinished sentence, they are not its end.
        public var standsAlone: @Sendable (String) -> Bool = { _ in false }
        /// Names that the recognition of macOS may expect.
        public var expected: ExpectedWords?
        public init() {}
    }

    private final class Session: @unchecked Sendable {
        let chunks: AsyncStream<([Float], Double)>.Continuation
        var core: EarsCore?
        var isLost = false
        /// Chunks so far. Touched only by the feed.
        var count = 0
        init(chunks: AsyncStream<([Float], Double)>.Continuation) { self.chunks = chunks }
    }

    private let feed: AudioFeed
    private let model: VoiceModel
    private let finder: @Sendable () -> VoiceFinder
    private let timing: EarsTiming
    private let broadcast = Broadcast<EarEvent>(keep: 256)
    /// Opening and closing the microphone take turns, so that a stop during the opening is never lost.
    private let turns = NSLock()
    private let lock = NSLock()
    // Guarded by `lock`.
    private var session: Session?
    private var ignoreUntil = 0.0
    /// How loud the person was when the microphone was open the last time. Only in memory.
    private var loudest: (level: Float, microphone: UInt32?)?

    #if canImport(AVFoundation)
    public convenience init(engine: EarsEngine, config: Config = Config()) { self.init(feed: MicFeed(), engine: engine, config: config) }
    #endif

    public convenience init(feed: AudioFeed, engine: EarsEngine, config: Config = Config()) {
        self.init(feed: feed, model: .shared(for: engine, expecting: config.expected),
                  timing: EarsTiming(endSilence: config.endSilence, unfinishedSilence: config.unfinishedSilence, standsAlone: config.standsAlone))
    }

    convenience init(feed: AudioFeed, transcriber: Transcriber, finder: @escaping @Sendable () -> VoiceFinder = { NetFinder.make() }, timing: EarsTiming) {
        self.init(feed: feed, model: VoiceModel(transcriber), finder: finder, timing: timing)
    }

    init(feed: AudioFeed, model: VoiceModel, finder: @escaping @Sendable () -> VoiceFinder = { NetFinder.make() }, timing: EarsTiming) {
        self.feed = feed
        self.model = model
        self.finder = finder
        self.timing = timing
        feed.onChange { [weak self] in self?.feedChanged($0) }
    }

    public func events() -> AsyncStream<EarEvent> { broadcast.stream() }

    /// Audio that arrives before `until` (a Mono time) is our own voice and is not heard.
    public func ignore(until: Double) {
        lock.withLock { ignoreUntil = until }
    }

    /// The microphone opens at once. What is said while the model still loads is kept and decoded as soon as it can be.
    public func start() async throws {
        await stop()
        try feed.check()
        let began = Mono.now
        let (stream, chunks) = AsyncStream.makeStream(of: ([Float], Double).self, bufferingPolicy: .bufferingNewest(Self.heldChunks))
        let mine = Session(chunks: chunks), microphone = feed.microphone
        let known = lock.withLock { loudest?.microphone == microphone ? loudest?.level : nil }
        let core = EarsCore(transcriber: model.transcriber, finder: finder(), events: broadcast, timing: timing, loudest: known) { [weak self, weak mine] in
            guard let self, let mine, self.shut(mine) else { return }
            self.model.end()
        }
        mine.core = core
        do {
            try turns.withLock {
                try Task.checkCancellation()
                lock.withLock { session = mine }
                try feed.start { [weak self] in self?.came($0, for: mine) }
            }
            Trace.shared.mark("mic.open", ["ms": Mono.ms(since: began)])
            try await model.use(by: mine) { Task { await core.modelExited() } }
            guard isOpen(mine) else { throw CancellationError() }
        } catch {
            await close(mine)
            // The microphone can have failed before the model was asked for. Then `close` had no model to leave yet.
            model.leave(mine)
            throw error
        }
        Task { [weak self] in
            for await (chunk, time) in stream {
                guard let self, self.isOpen(mine) else { break }
                await core.ingest(chunk, at: time, muted: time < self.lock.withLock { self.ignoreUntil })
            }
        }
        Trace.shared.mark("ears.ready", ["ms": Mono.ms(since: began)])
        broadcast.send(.ready)
    }

    /// The microphone closes at once and nothing said so far is used. A model that is still loading goes on for the next start.
    public func stop() async {
        if let session = turns.withLock({ lock.withLock { session } }) { await close(session) }
    }

    private func close(_ old: Session) async {
        guard shut(old) else { return }
        await old.core?.shutdown()
        let last = await old.core?.loudest
        let microphone = feed.microphone
        lock.withLock { loudest = last.map { ($0, microphone) } }
        model.leave(old)
    }

    /// Closes the microphone, if it is still open for this session.
    private func shut(_ old: Session) -> Bool {
        guard turns.withLock({
            guard lock.withLock({
                guard session === old else { return false }
                session = nil
                return true
            }) else { return false }
            feed.stop()
            return true
        }) else { return false }
        old.chunks.finish()
        Trace.shared.mark("mic.closed")
        return true
    }

    /// The level goes straight to the screen, so that the person sees that they are heard while the model still loads.
    private func came(_ chunk: [Float], for session: Session) {
        let now = Mono.now
        session.chunks.yield((chunk, now))
        session.count += 1
        if session.count % 2 == 0, now >= lock.withLock({ ignoreUntil }) { broadcast.send(.level(pow(10, SpeechDetector.level(chunk) / 20))) }
    }

    private func isOpen(_ one: Session) -> Bool { lock.withLock { session === one } }

    private func feedChanged(_ change: FeedChange) {
        guard let (core, wasLost) = lock.withLock({ () -> (EarsCore, Bool)? in
            guard let session, let core = session.core else { return nil }
            defer { session.isLost = change == .lost }
            return (core, session.isLost)
        }) else { return }
        switch change {
        case .lost:
            broadcast.send(.notice(Self.lost))
            Task { await core.microphoneChanged() }
        case .reopened:
            if wasLost { broadcast.send(.notice(Self.back)) }
            Task { await core.microphoneChanged() }
        case .failed(let error):
            Task { await core.fail(error.description) }
        }
    }

    deinit {
        guard let session else { return }
        _ = shut(session)
        model.leave(session)
    }
}
