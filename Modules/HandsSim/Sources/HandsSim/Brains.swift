#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

public struct SimBrainDrop: RetryHint { public var worthRetry: Bool { true } }

/// One answer. Lines are made when they are due, so they can read the world at that moment.
public struct SimReply: Sendable {
    public var lines: [@Sendable (BrainRequest) -> BrainEvent]
    /// The connection fails after the lines.
    public var drops: Bool
    /// Runs once the whole answer reached the caller.
    public var delivered: @Sendable () -> Void
    public init(_ lines: [@Sendable (BrainRequest) -> BrainEvent], drops: Bool = false,
                delivered: @escaping @Sendable () -> Void = {}) {
        self.lines = lines; self.drops = drops; self.delivered = delivered
    }
    public static func actions(_ actions: [Action]) -> SimReply {
        SimReply(actions.map { a in { _ in .action(a) } })
    }
}

public final class ScriptBrain: Brain, @unchecked Sendable {
    public let name: String
    private let clock: SimClock
    private let firstMs: Double
    private let lineMs: Double
    private let answer: @Sendable (BrainRequest, Int) -> SimReply
    private let verdict: Verdict
    private let judgeMs: Double
    private let talk: [String]
    private let lock = NSLock()
    private var seen: [BrainRequest] = []
    public var requests: [BrainRequest] { lock.lock(); defer { lock.unlock() }; return seen }

    /// `answer` gets the request and its number, counting from 0.
    public init(name: String = "script", clock: SimClock = SimClock(), firstMs: Double = 350, lineMs: Double = 120,
                verdict: Verdict = .success, judgeMs: Double = 0, talk: [String] = [],
                answer: @escaping @Sendable (BrainRequest, Int) -> SimReply) {
        self.name = name; self.clock = clock; self.firstMs = firstMs; self.lineMs = lineMs; self.answer = answer
        self.verdict = verdict; self.judgeMs = judgeMs; self.talk = talk
    }

    /// Plays the replies in order, then keeps saying the task is done.
    public convenience init(clock: SimClock = SimClock(), firstMs: Double = 350, lineMs: Double = 120, replies: [SimReply]) {
        self.init(clock: clock, firstMs: firstMs, lineMs: lineMs) { _, n in
            n < replies.count ? replies[n] : .actions([.done("done")])
        }
    }

    private func record(_ r: BrainRequest) -> Int { lock.lock(); defer { lock.unlock() }; seen.append(r); return seen.count - 1 }

    public func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let reply = answer(request, record(request))
        let (clock, firstMs, lineMs) = (clock, firstMs, lineMs)
        return AsyncThrowingStream { out in
            let task = Task {
                do {
                    try await clock.sleep(firstMs)
                    for (i, line) in reply.lines.enumerated() {
                        if i > 0 { try await clock.sleep(lineMs) }
                        out.yield(line(request))
                    }
                    if reply.drops { throw SimBrainDrop() }
                    out.yield(.finished(Usage(inputTokens: 900 + (request.map?.elements.count ?? 0) * 12,
                                              outputTokens: 12 * reply.lines.count)))
                    reply.delivered()
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    public func check(_ request: BrainRequest) async throws -> Verdict {
        try await clock.sleep(firstMs)
        return verdict
    }
    public func meant(_ words: String, after: String) async throws -> Bool {
        try await clock.sleep(judgeMs)
        return !talk.contains(words)
    }
    public func warm() async {}
}

public enum SimMove: Sendable {
    case click(String)
    case fill(String, String)
    case type(String)
    case key(String)
    case openApp(String)
    case scroll(ScrollDirection, Int, String)
    case slide(String, to: Int)
    case watch(label: String)
}

/// One part of a solution: skipped once the world already satisfies it.
public struct SimStep: Sendable {
    public var isDone: @Sendable (SimState) -> Bool
    public var moves: [SimMove]
    public init(_ moves: [SimMove], until isDone: @escaping @Sendable (SimState) -> Bool) {
        self.moves = moves; self.isDone = isDone
    }
}

/// Knows the answer and looks at the world, so what remains in the timings is the system's own cost.
public final class PerfectBrain: Brain, @unchecked Sendable {
    public let name = "perfect"
    private let brain: ScriptBrain
    private let world: SimWorld
    private let steps: [SimStep]
    /// Sentences that are talk between people.
    private let talk: [String]

    public init(world: SimWorld, map: SimMap, steps: [SimStep], talk: [String] = [], firstMs: Double = 0, lineMs: Double = 0) {
        self.world = world; self.steps = steps; self.talk = talk
        let tries = Tries()
        brain = ScriptBrain(name: "perfect", clock: world.clock, firstMs: firstMs, lineMs: lineMs) { request, _ in
            let state = world.state
            guard let i = steps.indices.first(where: { !steps[$0].isDone(state) }) else { return .actions([.done("done")]) }
            // A step that keeps being refused ends the task instead of going round for ever.
            if tries.count(i) >= 3 { return .actions([.done("could not")]) }
            let waiting = world.isLoading()
            return SimReply(steps[i].moves.map { move in
                { request in .action(Self.action(move, request, world, map)) }
            }, delivered: { if !waiting { tries.add(i, after: request.history.count) } })
        }
    }

    private final class Tries: @unchecked Sendable {
        private let lock = NSLock()
        /// Answers made while the person was still speaking all follow the same history, so together they are one try.
        private var n: [Int: Set<Int>] = [:]
        func count(_ i: Int) -> Int { lock.lock(); defer { lock.unlock() }; return n[i]?.count ?? 0 }
        func add(_ i: Int, after history: Int) { lock.lock(); n[i, default: []].insert(history); lock.unlock() }
    }

    private static func action(_ move: SimMove, _ request: BrainRequest, _ world: SimWorld, _ map: SimMap) -> Action {
        /// The numbered control when the brain was shown it, else its place in the picture.
        func target(_ key: String) -> Target? {
            guard let c = world.control(key) else { return nil }
            if let shown = request.map, let e = shown.elements.first(where: { map.key(of: $0.id, in: shown) == key }) {
                return .element(e.id)
            }
            if let shown = request.map, let e = shown.elements.first(where: { $0.label == c.label && $0.frame == c.frame }) {
                return .element(e.id)
            }
            return .point(CGPoint(x: c.frame.midX, y: c.frame.midY))
        }
        let later = Action.wait(milliseconds: 200)
        switch move {
        case .click(let key): return target(key).map { .click($0) } ?? later
        case .fill(let key, let text): return target(key).map { .fill($0, text) } ?? later
        case .type(let text): return .type(text)
        case .key(let combo): return .key(combo)
        case .openApp(let name): return .openApp(name)
        case .scroll(let d, let n, let key): return target(key).map { .scroll(d, amount: n, at: $0) } ?? later
        case .slide(let key, let to):
            guard let c = world.control(key), let from = target(key) else { return later }
            return .drag(from: from, to: .point(CGPoint(x: c.frame.minX + c.frame.width * CGFloat(to) / 100, y: c.frame.midY)))
        case .watch(let label):
            return .watch(WatchRule(trigger: .label(label), response: .click, timeoutMs: 8000))
        }
    }

    public func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> { brain.act(request) }
    public func check(_ request: BrainRequest) async throws -> Verdict {
        let state = world.state
        return steps.allSatisfy { $0.isDone(state) } ? .success : .notYet("not finished")
    }
    /// Takes as long as a small model on the internet, so that a judgement too many shows in the times.
    public func meant(_ words: String, after: String) async throws -> Bool {
        try await world.clock.sleep(1600)
        return !talk.contains(words)
    }
    public func warm() async {}
}

/// Counts tokens and money for whatever brain is underneath.
final class MeteredBrain: Brain, @unchecked Sendable {
    private let brain: any Brain
    private let lock = NSLock()
    private var total = Usage(), asked = 0
    /// How often it was asked for steps or whether the task is done.
    var requests: Int { lock.withLock { asked } }
    var usage: Usage { lock.lock(); defer { lock.unlock() }; return total }
    var name: String { brain.name }
    init(_ brain: any Brain) { self.brain = brain }

    private func add(_ u: Usage) {
        lock.lock(); defer { lock.unlock() }
        total.inputTokens += u.inputTokens; total.cachedTokens += u.cachedTokens
        total.outputTokens += u.outputTokens; total.usd += u.usd
    }

    func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        lock.withLock { asked += 1 }
        let inner = brain.act(request)
        return AsyncThrowingStream { out in
            let task = Task {
                do {
                    for try await event in inner {
                        if case .finished(let u) = event { self.add(u) }
                        out.yield(event)
                    }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
    func check(_ request: BrainRequest) async throws -> Verdict {
        lock.withLock { asked += 1 }
        return try await brain.check(request)
    }
    func meant(_ words: String, after: String) async throws -> Bool { try await brain.meant(words, after: after) }
    func warm() async { await brain.warm() }
}
