import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsCore

/// Watches the screen while it works, so that the model also sees what happens between two of its answers. There are two ways:
/// the usual model gets the pictures since its last answer with the next question, or one line to a live model stays open
/// and the pictures go along it as the screen changes. Whatever such a line cannot do right now, the usual model does.
public final class LiveBrain: Brain, @unchecked Sendable {
    /// Seconds.
    public struct Times: Sendable {
        /// Between two live pictures.
        public var look = 1.0
        /// For the line to open. A step does not wait longer than `patience` for that.
        public var open = 10.0, patience = 3.0
        /// The line stays open that long after the work, for the next request.
        public var linger = 30.0
        /// Without a word of the answer that is under way. The usual brain has its own limit, which also counts when it is shorter.
        public var silence = 8.0
        /// Before a line that failed, or was refused, is tried again.
        public var pause = 20.0, longPause = 300.0
        public init() {}
    }

    private let still: ChatBrain, model: LiveModel, eyes: any ScreenSource, times: Times
    private let watched = Broadcast<Bool>(keep: 1)
    private var config: ProviderConfig { still.config }
    private var trace: Trace { still.trace }

    private let lock = NSLock()
    // Guarded by `lock`.
    /// `opened`: the newest line that was ready for a question.
    private var dial: (id: Int, task: Task<LiveCall, any Error>)?, dials = 0, opened = 0
    private var pump: Task<Void, Never>?, goodbye: Task<Void, Never>?
    private var shown: Thumbnail?
    private var quietUntil = 0.0, isClosed = false
    /// Counts how often somebody said to look away. A step that began before that may not start to look again.
    private var rests = 0
    /// What the usual model has not seen yet, the oldest first.
    private var kept: [Seen] = []

    public var name: String { still.name }

    public init(_ still: ChatBrain, _ model: LiveModel, eyes: any ScreenSource, times: Times = .init()) {
        self.still = still; self.model = model; self.eyes = eyes; self.times = times
    }

    deinit { close() }

    /// True from the first live picture of a task until the model looks away.
    public func watching() -> AsyncStream<Bool> { watched.stream() }

    public func warm() async { await still.warm() }
    public func check(_ request: BrainRequest) async throws -> Verdict { try await still.check(request) }
    public func meant(_ words: String, after: String) async throws -> Bool { try await still.meant(words, after: after) }

    // MARK: the line

    /// Opens the line. Neither words nor pictures go out before the first question.
    public func prepare() { if model.way != .steps { _ = connection() } }

    /// Looks away. The line itself stays open for a moment.
    public func rest() {
        lock.withLock { rests += 1; kept = [] }
        lookAway()
        lock.withLock {
            goodbye?.cancel()
            guard let dial else { goodbye = nil; return }
            goodbye = Task { [weak self, times] in
                if let call = try? await dial.task.value, !Task.isCancelled { await call.forget() }
                guard (try? await Task.sleep(for: .seconds(times.linger))) != nil else { return }
                self?.drop(dial.id)
            }
        }
    }

    public func close() {
        lookAway()
        let id = lock.withLock { isClosed = true; goodbye?.cancel(); goodbye = nil; return dial?.id }
        if let id { drop(id) }
        watched.finish()
    }

    /// Nil while nobody should try.
    private func connection() -> (id: Int, task: Task<LiveCall, any Error>)? {
        lock.withLock {
            goodbye?.cancel(); goodbye = nil
            if let dial { return dial }
            guard !isClosed, Mono.now >= quietUntil else { return nil }
            dials += 1
            let id = dials
            dial = (id, Task { [weak self] in
                guard let self else { throw CancellationError() }
                return try await open(id)
            })
            return dial
        }
    }

    private func open(_ id: Int) async throws -> LiveCall {
        let began = Mono.now
        do {
            let call = try await Self.connect(still, model, within: times.open) { [weak self] in self?.ended(id) }
            lock.withLock { opened = id }
            trace.mark("live.open", ["ms": Mono.ms(since: began)])
            return call
        } catch {
            let isOurs = Task.isCancelled
            if !isOurs { trace.mark("live.failed", ["ms": Mono.ms(since: began)], tag: Self.kind(error)) }
            drop(id, pause: isOurs ? 0 : error is LineError || error is BrainError ? times.longPause : times.pause)
            throw error
        }
    }

    private static func connect(_ still: ChatBrain, _ model: LiveModel, within seconds: Double, onEnd: @escaping @Sendable () -> Void) async throws -> LiveCall {
        let key = try await still.readKey()
        var request = URLRequest(url: try still.config.liveAddress(model))
        if let key {
            if model.dialect == .google { request.setValue(key, forHTTPHeaderField: "x-goog-api-key") }
            else { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        }
        let line = try await Line.open(request, within: seconds)
        let call = LiveCall(line, model, instructions: Prompt.system(model.coordinates, live: model.way), spend: still.spend, onEnd: onEnd)
        let clock = Task { try await Task.sleep(for: .seconds(seconds)); line.close() }
        defer { clock.cancel() }
        try await withTaskCancellationHandler { try await call.begin() } onCancel: { line.close() }
        return call
    }

    /// Why a live model cannot be used, for the person who has just chosen it.
    public struct Trouble: LocalizedError, Equatable {
        public var errorDescription: String?
        init(_ e: any Error, _ config: ProviderConfig) {
            let name = config.name
            errorDescription = switch e {
            case LineError.refused(401): "\(name) did not accept the key for this live model."
            // Google opens every line and says afterwards what is wrong.
            case LineError.ended(_, let why) where why.localizedCaseInsensitiveContains("api key") || why.localizedCaseInsensitiveContains("permission denied"):
                "\(name) did not accept the key for this live model."
            case LineError.ended(_, let why) where why.localizedCaseInsensitiveContains("quota"): "The limit of your key at \(name) is used up for now. Try again later."
            case LineError.ended(_, let why) where why.localizedCaseInsensitiveContains("not found"): "This live model was not found at \(name)."
            case LineError.refused(402),
                 LineError.refused(403) where config.baseURL.contains("openrouter.ai"):
                "\(name) did not open this live model. The limit of the key may be too low: leave at least $1 on it."
            case LineError.refused(404): "This live model was not found at \(name)."
            case LineError.refused(429): "\(name) wants fewer tries right now. Wait a minute, then try again."
            case LineError.refused(let status): "\(name) did not open this live model (\(status))."
            case let e as BrainError where e.kind != "provider": e.description
            case let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(e.code):
                "\(name) could not be reached. Check the internet connection, then try again."
            default: "This live model did not answer. Try again, or choose another one."
            }
        }
    }

    /// Opens a line to the live model of this brain and closes it again. Nothing is asked and nothing is shown, so it costs nothing.
    public static func tryOut(_ still: ChatBrain) async throws {
        guard let model = still.config.live, model.way != .steps else { return }
        do { try await connect(still, model, within: Times().open) {}.hangUp() } catch { throw Trouble(error, still.config) }
    }

    /// Only what kind of trouble it is. A server can repeat our words in its message.
    private static func kind(_ e: any Error) -> String {
        switch e {
        case LineError.refused(let status): "refused \(status)"
        case LineError.ended(let code, _): "ended \(code)"
        case let e as URLError: "network \(e.code.rawValue)"
        case let e as BrainError: e.kind
        default: "ended"
        }
    }

    /// The other side hung up. While the line was still opening, `open` hears of it too, and knows why.
    private func ended(_ id: Int) { if lock.withLock({ opened == id }) { drop(id) } }

    private func drop(_ id: Int, pause: Double = 0) {
        let old: Task<LiveCall, any Error>? = lock.withLock {
            if pause > 0 { quietUntil = max(quietUntil, Mono.now + pause) }
            guard let dial, dial.id == id else { return nil }
            self.dial = nil
            return dial.task
        }
        guard let old else { return }
        lookAway()
        old.cancel()
        Task { await (try? old.value)?.hangUp() }
    }

    /// The open line, or nil when it takes too long or is not there.
    private func call() async -> (id: Int, call: LiveCall)? {
        guard var d = connection() else { return nil }
        // Everything that such a line has seen is paid for again with each answer. So a new one takes over now and then.
        if let c = await soon(d.task), await c.isTired {
            drop(d.id)
            guard let next = connection() else { return nil }
            d = next
        }
        return await soon(d.task).map { (d.id, $0) }
    }

    private func soon(_ task: Task<LiveCall, any Error>) async -> LiveCall? {
        await withTaskGroup(of: LiveCall?.self) { group in
            let (answers, tell) = AsyncStream.makeStream(of: LiveCall?.self)
            // Outside of the group: waiting for the line must not hold up a step whose patience is over.
            Task { tell.yield(try? await task.value); tell.finish() }
            group.addTask { for await c in answers { return c }; return nil }
            group.addTask { [times] in try? await Task.sleep(for: .seconds(times.patience)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    // MARK: looking

    /// One live picture for the usual model.
    struct Seen: Sendable { var jpeg: Data, time: Double, tokens: Int, look: Thumbnail }

    /// Shows the model each change of the screen, until somebody says to look away. Nil: the pictures wait for the next question.
    /// - Parameter since: what `rests` was when the step began.
    private func watch(_ call: LiveCall?, since: Int) {
        lock.withLock {
            guard pump == nil, !isClosed, rests == since else { return }
            pump = Task(priority: .utility) { [weak self, eyes, watched, times] in
                watched.send(true)
                // Only the sign that something changed. A picture that was taken back in between, for a private window, is never looked at.
                for await _ in eyes.frames() {
                    guard !Task.isCancelled, let self else { break }
                    // A spinner or a video is looked at now and then, not thirty times a second.
                    guard await show(call) else { try? await Task.sleep(for: .milliseconds(100)); continue }
                    try? await Task.sleep(for: .seconds(times.look))
                }
            }
        }
    }

    /// False when there was nothing new to see.
    private func show(_ call: LiveCall?) async -> Bool {
        guard let frame = eyes.latest(), let small = Thumbnail(frame.image), !isShown(small) else { return false }
        // The picture is paid for with the next answer, together with everything that the line has seen before.
        let read = await (call?.load ?? 0) + 600
        let room = call == nil ? 0 : LiveUsed(input: read, pictures: read).usd(model.prices ?? .assumed)
        let picture = Prompt.scaled(frame, maxSide: Self.liveSide).image
        guard still.spend.hasRoom(room, daily: config.dailyLimitUSD, perTask: config.taskLimitUSD), let jpeg = await Prompt.encodeJPEG(picture, quality: 0.5),
              // Taken back while it was packed.
              eyes.latest() != nil, !Task.isCancelled else { return false }
        if let call { await call.look(jpeg, at: frame.time) }
        lock.withLock {
            guard !Task.isCancelled else { return }
            shown = small
            guard call == nil else { return }
            kept.append(Seen(jpeg: jpeg, time: frame.time, tokens: picture.width * picture.height / 750, look: small))
            // One more than go along: the newest is often the screen as it still is, which comes as the sharp picture.
            if kept.count > LiveCall.most + 1 { kept.removeFirst() }
        }
        return true
    }
    private func isShown(_ t: Thumbnail) -> Bool { lock.withLock { shown?.same(t) ?? false } }

    private func lookAway() {
        let old = lock.withLock { defer { pump = nil }; return pump }
        guard let old else { return }
        old.cancel()
        watched.send(false)
    }

    /// Longest sides. The live pictures show what goes on; places are only given in the sharp one that comes with the question.
    static let liveSide = 768
    public static let side = 1280

    // MARK: act

    public func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let since = lock.withLock { rests }
        return AsyncThrowingStream { out in
            let task = Task.detached(priority: .userInitiated) { [self, os = OS.here] in
                do {
                    try await OS.$here.withValue(os) {
                        var seen: [Seen] = [], lost = 0.0
                        if model.way == .steps { seen = step(request, since) } else {
                            guard let usd = try await live(request, since, out) else { return }
                            lost = usd
                        }
                        try Task.checkCancellation()
                        for try await e in still.act(request, seen: seen) {
                            if case .finished(var u) = e { u.usd += lost; out.yield(.finished(u)) } else { out.yield(e) }
                        }
                        try Task.checkCancellation()
                    }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    /// The pictures since the last answer of the usual model. It looks on from here.
    private func step(_ r: BrainRequest, _ since: Int) -> [Seen] {
        let now = r.frame.flatMap { Thumbnail($0.image) }
        let seen = lock.withLock { () -> [Seen] in
            defer { kept = [] }
            if let now { shown = now }
            guard rests == since else { return [] }
            while let now, let last = kept.last, last.look.same(now) { kept.removeLast() }
            return Array(kept.suffix(LiveCall.most))
        }
        if r.isCertain { watch(nil, since: since) }
        return seen
    }

    /// Small enough for the line.
    private func packed(_ frame: ScreenFrame) async -> Data? {
        let most = model.wire.mostPicture * 3 / 4
        for (side, quality) in [(Self.side, config.jpegQuality), (Self.side, 0.4), (Self.liveSide, 0.4)] {
            guard let jpeg = await Prompt.encodeJPEG(Prompt.scaled(frame, maxSide: side).image, quality: quality) else { return nil }
            if jpeg.count <= most { return jpeg }
        }
        return nil
    }

    /// Nil when the step is done. A number when the usual model has to do it: what was already paid for it.
    private func live(_ r: BrainRequest, _ since: Int, _ out: AsyncThrowingStream<BrainEvent, Error>.Continuation) async throws -> Double? {
        // Such a model names a button well and aims badly. Where nothing has a name, the usual one does it.
        if model.coordinates == .controlsOnly, r.map?.elements.isEmpty ?? true { return 0 }
        guard let (id, call) = await call() else { return 0 }
        try Task.checkCancellation()
        let frame = r.frame.map { Prompt.scaled($0, maxSide: Self.side) }, places = model.coordinates
        let jpeg: Data? = if let frame { await packed(frame) } else { nil }
        let before = await call.waiting, now = await call.clock(Mono.now), load = await call.load
        let words = [Prompt.history(r, frame: frame, coordinates: places), AppTips.text(for: r.map?.bundleID, r),
                     model.way == .pictures && before > 0 ? "Time now: \(now). The live pictures show how the screen changed since your last answer. The last picture is the screen now." : nil,
                     Prompt.screen(map: r.map, frame: frame, coordinates: places)].compactMap { $0 }.joined(separator: "\n\n")
        let most = AppTips.outputTokens(config.maxOutputTokens, for: r.map?.bundleID, r)
        let text = (words.utf8.count + Prompt.system(places, live: model.way).utf8.count) / 4
        let pictures = (jpeg == nil ? 0 : 1400) + load
        let estimate = LiveUsed(input: text + pictures, output: most, pictures: pictures).usd(model.prices ?? .assumed)
        try still.spend.reserve(estimate, daily: config.dailyLimitUSD, perTask: config.taskLimitUSD)

        let sent = Mono.now, silence = Silence(min(times.silence, Double(config.firstTokenTimeoutMs) / 1000)) { await call.hangUp() }
        var emitted = false, lost = 0.0, lines = LineParser(frame: frame, map: r.map, coordinates: places, goal: r.goal)
        func give(_ events: [BrainEvent]) {
            for e in events {
                if case .action = e, !emitted { trace.mark("brain.firstAction", ["ms": Mono.ms(since: sent)], tag: "live") }
                if case .unreadable(let line) = e { trace.mark("brain.unreadable", ["words": Double(line.split(whereSeparator: \.isWhitespace).count)], tag: LineParser.shape(line)) }
                emitted = true
                out.yield(lines.explained(e))
            }
        }
        defer { silence.over() }
        do {
            silence.wait()
            if let frame { let t = Thumbnail(frame.image); lock.withLock { shown = t } }
            let (name, parts) = try await call.ask(words, jpeg, maxTokens: most, tokens: text + pictures, estimate: estimate)
            trace.mark("brain.sent", ["estimate": Double(text + pictures), "live": Double(before)], tag: "live", at: sent)
            if r.isCertain { watch(call, since: since) }
            try await withTaskCancellationHandler {
                for try await part in parts {
                    try Task.checkCancellation()
                    switch part {
                    case .text(let s):
                        silence.wait()
                        give(lines.feed(s))
                    case .done(let usage, let isWhole):
                        silence.over()
                        give(isWhole ? lines.finish() : lines.abandon())
                        trace.mark("brain.finished", ["ms": Mono.ms(since: sent), "in": Double(usage.inputTokens), "cached": Double(usage.cachedTokens),
                                                      "out": Double(usage.outputTokens)], tag: "live")
                        if emitted { out.yield(.finished(usage)) } else { lost = usage.usd }
                    }
                }
            } onCancel: { Task { await call.breakOff(name) } }
            try Task.checkCancellation()
            // It may have only spoken. Nobody hears that, so the usual model does the step.
            return emitted ? nil : lost
        } catch {
            try Task.checkCancellation()
            trace.mark("live.lost", ["ms": Mono.ms(since: sent)], tag: Self.kind(error))
            drop(id, pause: times.pause)
            // Something was done already: the loop looks again before it goes on.
            if emitted { throw BrainError.connection("The live line ended early.") }
            return lost
        }
    }
}

/// Acts when nothing was heard for some seconds.
private final class Silence: @unchecked Sendable {
    private let seconds: Double, act: @Sendable () async -> Void
    private let lock = NSLock()
    private var clock: Task<Void, any Error>?, isOver = false

    init(_ seconds: Double, _ act: @escaping @Sendable () async -> Void) { self.seconds = seconds; self.act = act }

    /// Begins to count from here.
    func wait() {
        lock.withLock {
            clock?.cancel()
            guard !isOver else { return }
            clock = Task { [seconds, act] in try await Task.sleep(for: .seconds(seconds)); await act() }
        }
    }
    func over() { lock.withLock { isOver = true; clock?.cancel() } }
}
