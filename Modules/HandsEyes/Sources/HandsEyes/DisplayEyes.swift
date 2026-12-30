#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

public enum EyesState: Equatable, Sendable {
    case stopped
    case running
    case restarting(EyesError)
    /// Not seeing. Unless the cause is permission or the person, it is still retried.
    case failed(EyesError)
}

public final class DisplayEyes: ScreenSource, @unchecked Sendable {
    private let feed: FrameFeed
    private let retryDelays: [Double]
    private let lock = NSLock()
    private let frameReaders = Broadcast<ScreenFrame>(keep: 1)
    private let stateReaders = Broadcast<EyesState>()

    // Guarded by lock.
    private var current: EyesState = .stopped
    private var generation = 0
    private var restart: Task<Void, Never>?
    private var picture: ScreenFrame?
    private var seq: UInt64 = 0
    /// Capture time up to which `picture` is known to be what the display showed.
    private var proof = 0.0
    /// Capture time of the last change that breaks quiet.
    private var lastChange = 0.0
    private var waiters: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(feed: FrameFeed, retryDelays: [Double] = [0.1, 0.5, 1, 2, 5]) {
        self.feed = feed
        self.retryDelays = retryDelays
    }

    public var state: EyesState { lock.withLock { current } }
    public func states() -> AsyncStream<EyesState> { stateReaders.stream() }
    public func frames() -> AsyncStream<ScreenFrame> { frameReaders.stream() }
    public func latest() -> ScreenFrame? { lock.withLock { freshest() } }

    public func start() async throws {
        let mine: Int? = lock.withLock {
            guard current == .stopped else { return nil }
            generation += 1
            current = .running
            return generation
        }
        guard let mine else { return }
        stateReaders.send(.running)
        do {
            try await feed.start(sink(mine))
        } catch {
            let e = error as? EyesError ?? .streamStopped(code: (error as NSError).code)
            lock.withLock { generation += 1; current = .stopped }
            stateReaders.send(.failed(e))
            throw e
        }
    }

    public func stop() async {
        let (task, wake) = lock.withLock {
            generation += 1
            current = .stopped
            picture = nil
            proof = 0
            defer { restart = nil }
            return (restart, Array(waiters.values))
        }
        task?.cancel()
        for w in wake { w.finish() }
        await task?.value
        await feed.stop()
        frameReaders.finish()
        stateReaders.send(.stopped)
    }

    /// How many pixels the longer side of a picture gets before its lines are looked for.
    var detail = 800

    public func lines(in area: CGRect, pen: CGFloat?) async -> [[CGPoint]] {
        guard let f = latest(), f.bounds.intersects(area) else { return [] }
        let part = area.intersection(f.bounds), close = await feed.closeUp(part)
        #if canImport(Vision)
        guard let picture = close ?? f.image.cropping(to: f.pixels(part).integral) else { return [] }
        return Portrait.lines(picture, longer: detail, pen: pen ?? LineArt.pen)
        #else
        guard let g = close.flatMap({ Grey($0, longer: detail) }) ?? Grey(f.image, part: f.pixels(part), longer: detail) else { return [] }
        return LineArt(grey: g.values, width: g.width, height: g.height, pen: pen ?? LineArt.pen).lines
        #endif
    }

    public func grey(of area: CGRect, longer: Int) async -> Grey? {
        guard let f = latest(), f.bounds.contains(area) else { return nil }
        return await feed.closeUp(area).flatMap { Grey($0, longer: longer) } ?? Grey(f.image, part: f.pixels(area), longer: longer)
    }

    public func settled(after: Double, quietMs: Int, timeoutMs: Int) async -> ScreenFrame? {
        let (signals, wake) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        let running = lock.withLock {
            guard current != .stopped else { return false }
            waiters[id] = wake
            return true
        }
        guard running else { return nil }
        var timer: Task<Void, Never>?
        defer {
            timer?.cancel()
            lock.withLock { waiters[id] = nil }
        }
        let quiet = Double(quietMs) / 1000
        let deadline = Mono.now + Double(timeoutMs) / 1000
        wake.yield()
        // Ends by itself when the task is cancelled or stop() finishes the stream.
        for await _ in signals {
            if Task.isCancelled { break }
            let (frame, proven, quietEnd) = lock.withLock {
                (freshest(), picture != nil && proof > after, max(after, lastChange) + quiet)
            }
            let now = Mono.now
            if proven && now >= quietEnd { return frame }
            if now >= deadline { return proven ? frame : nil }
            let next = now < quietEnd ? min(quietEnd, deadline) : deadline
            timer?.cancel()
            timer = Task {
                try? await Task.sleep(for: .seconds(next - now), tolerance: .milliseconds(1))
                if !Task.isCancelled { wake.yield() }
            }
        }
        return nil
    }

    /// Call with the lock held.
    private func freshest() -> ScreenFrame? {
        guard let p = picture else { return nil }
        guard proof > p.time else { return p }
        return ScreenFrame(seq: p.seq, time: proof, image: p.image, bounds: p.bounds, changed: 0)
    }

    private func sink(_ mine: Int) -> @Sendable (FeedEvent) -> Void {
        { [weak self] event in self?.receive(event, mine) }
    }

    private func receive(_ event: FeedEvent, _ from: Int) {
        var delivered: ScreenFrame?
        var failure: EyesError?
        let wake: [AsyncStream<Void>.Continuation] = lock.withLock {
            guard from == generation else { return [] }
            switch event {
            case let .picture(image, time, bounds, dirty):
                let whole = picture?.bounds != bounds
                let rects = whole ? [bounds] : (dirty ?? [bounds]).map { $0.intersection(bounds) }.filter { !$0.isEmpty }
                let area = rects.reduce(0) { $0 + $1.width * $1.height }
                let union = rects.dropFirst().reduce(rects.first) { $0?.union($1) }
                seq += 1
                let frame = ScreenFrame(seq: seq, time: time, image: image, bounds: bounds,
                                        changed: min(1, Double(area / max(bounds.width * bounds.height, 1))),
                                        changedRect: union)
                picture = frame
                proof = max(proof, time)
                if QuietJudge.isSignificant(rects) { lastChange = max(lastChange, time) }
                delivered = frame
            case let .idle(time):
                guard picture != nil else { return [] }
                proof = max(proof, time)
            case .withheld:
                picture = nil
                proof = 0
                return []
            case let .failed(error):
                // Nothing seen before the failure says anything about the screen now.
                picture = nil
                proof = 0
                failure = error
                return []
            }
            return Array(waiters.values)
        }
        if let delivered { frameReaders.send(delivered) }
        for w in wake { w.yield() }
        if let failure { recover(from: failure, generation: from) }
    }

    private func recover(from error: EyesError, generation failed: Int) {
        let final = error == .noPermission || error == .stoppedByUser
        let next: EyesState = final ? .failed(error) : .restarting(error)
        let accepted = lock.withLock {
            guard failed == generation else { return false }
            generation += 1
            current = next
            let mine = generation
            restart = Task { [weak self] in
                await self?.feed.stop()
                if !final { await self?.retry(error, generation: mine) }
            }
            return true
        }
        if accepted { stateReaders.send(next) }
    }

    private func retry(_ first: EyesError, generation mine: Int) async {
        var error = first
        var attempt = 0
        while !Task.isCancelled {
            let delay = retryDelays[min(attempt, retryDelays.count - 1)]
            try? await Task.sleep(for: .seconds(delay))
            if Task.isCancelled { return }
            guard lock.withLock({ mine == generation }) else { return }
            do {
                try await feed.start(sink(mine))
                let back = lock.withLock {
                    guard mine == generation else { return false }
                    current = .running
                    return true
                }
                if back { stateReaders.send(.running) }
                return
            } catch let e {
                error = e as? EyesError ?? .streamStopped(code: (e as NSError).code)
            }
            attempt += 1
            let giveUp = error == .noPermission
            let next: EyesState = giveUp || attempt >= retryDelays.count ? .failed(error) : .restarting(error)
            let changed = lock.withLock {
                guard mine == generation, current != next else { return false }
                current = next
                return true
            }
            if changed { stateReaders.send(next) }
            if giveUp { return }
        }
    }
}
