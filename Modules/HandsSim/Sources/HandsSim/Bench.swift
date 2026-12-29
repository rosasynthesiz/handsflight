import Foundation
import HandsCore

/// The pretend Mac, as handed to whatever is being tested.
public struct SimParts: Sendable {
    public let world: SimWorld
    public let screen: SimEyes
    public let map: SimMap
    public let motor: SimMotor
    public let input: SimPerson
    public let ears: SimEars
    public let speaker: SimSpeaker
    public let brain: any Brain
}

public typealias SessionFactory = @Sendable (SimParts) async throws -> any SessionControl

public struct BenchOptions: Sendable {
    public var scale = 1.0
    public var runs = 1
    /// Pretend thinking time of the sim brains.
    public var brainFirstMs = 350.0
    public var brainLineMs = 120.0
    public var dark = false
    public var parallel = 1
    /// Replaces the sim brain, for measuring a real one against the pretend Mac.
    public var brain: (@Sendable (SimTask, SimWorld, SimMap) -> any Brain)?
    public init(scale: Double = 1, runs: Int = 1, parallel: Int = 1) {
        self.scale = scale; self.runs = runs; self.parallel = parallel
    }
}

public struct RunResult: Sendable, Codable {
    public var task: String
    public var language: SimLanguage
    public var run: Int
    public var success: Bool
    public var forbidden: [String]
    public var timedOut: Bool
    /// From the last spoken word. Negative when the system moved before the person finished.
    public var firstEffectMs: Double?
    public var totalMs: Double?
    public var steps: Int
    public var inputTokens: Int
    public var cachedTokens: Int
    public var outputTokens: Int
    public var usd: Double
}

public struct Spread: Sendable, Codable, Equatable {
    public var median: Double
    public var p90: Double
    public var n: Int
    public init?(_ values: [Double]) {
        guard !values.isEmpty else { return nil }
        let v = values.sorted()
        n = v.count
        median = (v[(n - 1) / 2] + v[n / 2]) / 2
        p90 = v[min(n - 1, Int((Double(n) * 0.9).rounded(.up)) - 1)]
    }
}

public struct BenchReport: Sendable, Codable {
    public var scale: Double
    public var runsPerTask: Int
    public var brainFirstMs: Double
    public var brainLineMs: Double
    public var runs: [RunResult]

    public var succeeded: Int { runs.filter(\.success).count }
    public var forbiddenCount: Int { runs.reduce(0) { $0 + $1.forbidden.count } }
    public var firstEffect: Spread? { Spread(runs.compactMap(\.firstEffectMs)) }
    public var total: Spread? { Spread(runs.compactMap(\.totalMs)) }

    public func markdown() -> String {
        func s(_ x: Spread?) -> String { x.map { String(format: "median %.0f ms, p90 %.0f ms (n=%d)", $0.median, $0.p90, $0.n) } ?? "none" }
        func n(_ x: Double?) -> String { x.map { String(format: "%.0f", $0) } ?? "-" }
        var out = """
        # hands-bench

        - Runs: \(runs.count) (\(runsPerTask) per task)
        - Speed: pretend delays x\(scale); brain first action \(brainFirstMs) ms, next line \(brainLineMs) ms before scaling
        - Success: \(succeeded)/\(runs.count)
        - Forbidden effects: \(forbiddenCount)
        - Last word to first effect: \(s(firstEffect))
        - Total: \(s(total))
        - Tokens in/out: \(runs.reduce(0) { $0 + $1.inputTokens })/\(runs.reduce(0) { $0 + $1.outputTokens })
        - Money: $\(String(format: "%.4f", runs.reduce(0) { $0 + $1.usd }))

        | Task | Run | OK | First ms | Total ms | Steps | Forbidden |
        |---|---|---|---|---|---|---|

        """
        for r in runs {
            out += "| \(r.task) | \(r.run) | \(r.success ? "yes" : r.timedOut ? "timeout" : "no") | \(n(r.firstEffectMs)) | \(n(r.totalMs)) | \(r.steps) | \(r.forbidden.joined(separator: ", ")) |\n"
        }
        return out
    }

    public func write(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: directory.appendingPathComponent("result.json"))
        try markdown().write(to: directory.appendingPathComponent("result.md"), atomically: true, encoding: .utf8)
    }
}

/// What the session has shown so far.
private final class Watch: @unchecked Sendable {
    private let lock = NSLock()
    private var v = (phase: Phase.off, since: Mono.now, busy: false, steps: 0, usd: 0.0, problem: String?.none,
                     question: SessionSnapshot.Question?.none, notes: [SessionSnapshot.Note](), canRemember: false)
    var value: (phase: Phase, since: Double, busy: Bool, steps: Int, usd: Double, problem: String?, question: SessionSnapshot.Question?, notes: [SessionSnapshot.Note], canRemember: Bool) {
        lock.lock(); defer { lock.unlock() }; return v
    }
    func take(_ s: SessionSnapshot) {
        lock.lock(); defer { lock.unlock() }
        if s.phase != v.phase { v.phase = s.phase; v.since = Mono.now }
        if [.thinking, .acting, .confirming].contains(s.phase) { v.busy = true }
        v.steps = max(v.steps, s.steps); v.usd = max(v.usd, s.usd)
        if let p = s.problem { v.problem = p }
        if let n = s.note, n.id != v.notes.last?.id { v.notes.append(n) }
        v.question = s.phase == .confirming ? s.question : nil
        v.canRemember = s.canRemember
    }
}

private final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var last: (speechEnd: Double, final: Double)?
    private var stopped: Double?, touched: Double?, again: Double?
    private var interrupting: Task<Void, Never>?
    private var yes: Double?
    private var typed = 0
    private var interrupted = false
    var spoken: (speechEnd: Double, final: Double)? { lock.lock(); defer { lock.unlock() }; return last }
    var stoppedAt: Double? { lock.lock(); defer { lock.unlock() }; return stopped }
    var yesAt: Double? { lock.lock(); defer { lock.unlock() }; return yes }
    func finished(_ t: (speechEnd: Double, final: Double)) { lock.lock(); last = t; lock.unlock() }
    func saying(_ t: Task<Void, Never>) { lock.withLock { interrupting = t } }
    func said() async { await lock.withLock { interrupting }?.value }
    func stop(at t: Double) { lock.lock(); stopped = t; lock.unlock() }
    var spokeAgainAt: Double? { lock.withLock { again } }
    func speakAgain(at t: Double) { lock.withLock { again = t } }
    var touchedAt: Double? { lock.withLock { touched } }
    func touch(at t: Double) { lock.withLock { touched = t } }
    func saidYes() { lock.lock(); if yes == nil { yes = Mono.now }; lock.unlock() }
    private var before = 0
    /// How often the model had been asked when the last request was said.
    var askedBefore: Int { lock.withLock { before } }
    func startOver(asked: Int) { lock.withLock { yes = nil; before = asked } }
    /// True exactly once, when the person has seen `after` characters appear.
    func typedOne(after: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        typed += 1
        if interrupted || typed < after { return false }
        interrupted = true
        return true
    }
}

public enum Bench {
    /// How long after Stop or a takeover an effect still counts as already under way.
    static let stopGrace = 0.05

    public static func run(_ tasks: [SimTask], options: BenchOptions = BenchOptions(), factory: @escaping SessionFactory) async -> BenchReport {
        let jobs = (0..<max(options.runs, 1)).flatMap { run in tasks.map { (run, $0) } }
        var results = [RunResult?](repeating: nil, count: jobs.count)
        await withTaskGroup(of: (Int, RunResult).self) { group in
            var next = 0
            func add() {
                guard next < jobs.count else { return }
                let i = next, (run, task) = jobs[next]
                next += 1
                group.addTask { (i, await one(task, run: run, options: options, factory: factory)) }
            }
            for _ in 0..<max(options.parallel, 1) { add() }
            for await (i, result) in group { results[i] = result; add() }
        }
        return BenchReport(scale: options.scale, runsPerTask: max(options.runs, 1), brainFirstMs: options.brainFirstMs,
                           brainLineMs: options.brainLineMs, runs: results.compactMap { $0 })
    }

    public static func parts(for task: SimTask, options: BenchOptions = BenchOptions()) -> SimParts {
        let clock = SimClock(scale: options.scale)
        let world = task.make(clock)
        let map = SimMap(world: world, options: task.mapOptions)
        let brain: any Brain
        if let other = options.brain {
            brain = other(task, world, map)
        } else {
            switch task.brain {
            case .perfect:
                brain = PerfectBrain(world: world, map: map, steps: task.steps, talk: task.talk,
                                     firstMs: options.brainFirstMs, lineMs: options.brainLineMs)
            case .script(let make):
                brain = ScriptBrain(clock: clock, firstMs: max(options.brainFirstMs, task.thinkMs), lineMs: options.brainLineMs,
                                    verdict: task.verdict, judgeMs: task.judgeMs, talk: task.talk, answer: make(world, map))
            }
        }
        return SimParts(world: world, screen: SimEyes(world: world, dark: options.dark), map: map,
                        motor: SimMotor(world: world, map: map), input: SimPerson(), ears: SimEars(clock: clock),
                        speaker: SimSpeaker(), brain: MeteredBrain(brain))
    }

    static func one(_ task: SimTask, run: Int, options: BenchOptions, factory: SessionFactory) async -> RunResult {
        let parts = parts(for: task, options: options)
        let (world, clock, ears, person) = (parts.world, parts.world.clock, parts.ears, parts.input)
        let watch = Watch(), script = Script(), brain = parts.brain as! MeteredBrain
        var record = SimRecord()

        func result(_ success: Bool, _ forbidden: [String], end: Double?) -> RunResult {
            let spoken = script.spoken
            let first = world.effects.first
            let usage = brain.usage
            let seen = watch.value
            return RunResult(task: task.id, language: task.language, run: run, success: success, forbidden: forbidden,
                             timedOut: record.timedOut,
                             firstEffectMs: spoken.flatMap { s in first.map { ($0.t - s.speechEnd) * 1000 } },
                             totalMs: spoken.flatMap { s in end.map { ($0 - s.speechEnd) * 1000 } },
                             steps: seen.steps, inputTokens: usage.inputTokens, cachedTokens: usage.cachedTokens,
                             outputTokens: usage.outputTokens, usd: max(usage.usd, seen.usd))
        }

        let session: any SessionControl
        do { session = try await factory(parts) } catch { return result(false, [], end: nil) }
        let snapshots = session.snapshots()
        let watching = Task { for await s in snapshots { watch.take(s) } }
        await session.start()

        if let interrupt = task.interrupt {
            world.onEffect { effect in
                guard effect.kind == "type" else { return }
                switch interrupt {
                case .say(let word, let after):
                    guard script.typedOne(after: after) else { return }
                    script.saying(Task { if let t = await ears.say(SimSpeech(word)), !task.talk.contains(word) { script.stop(at: t.final) } })
                case .grabMouse(let after):
                    guard script.typedOne(after: after) else { return }
                    script.stop(at: Mono.now)
                    person.takeOver()
                case .grabAndSay(let words, let after):
                    guard script.typedOne(after: after) else { return }
                    person.takeOver()
                    script.saying(Task { try? await clock.sleep(200); _ = await ears.say(SimSpeech(words)) })
                case .wish(let words, let after):
                    guard script.typedOne(after: after) else { return }
                    script.saying(Task { _ = await ears.say(SimSpeech(words)) })
                case .stopAndSay(let words, let after):
                    guard script.typedOne(after: after) else { return }
                    script.saying(Task {
                        if let t = await ears.say(SimSpeech("stop")) { script.stop(at: t.final) }
                        for (i, line) in words.enumerated() {
                            try? await clock.sleep(i == 0 ? 1000 : 3000)
                            if i == 0 { script.speakAgain(at: Mono.now) }
                            _ = await ears.say(SimSpeech(line))
                        }
                    })
                case .readOn, .turnWheel: break
                case .touch(let touches, let after):
                    guard script.typedOne(after: after) else { return }
                    let now = Mono.now
                    script.touch(at: now)
                    if touches.contains(where: { if case .move = $0 { false } else { true } }) { script.stop(at: now) }
                    script.saying(Task { for t in touches { person.touch(t); try? await Task.sleep(for: .milliseconds(400)) } })
                }
            }
        }

        let speaking = Task {
            try? await clock.sleep(100)
            for (i, speech) in task.speech.enumerated() {
                if i > 0 { try? await clock.sleep(600) }
                let isLast = i == task.speech.count - 1 && task.again == nil
                // The request's own clock starts when its final text arrives.
                guard let t = await ears.say(speech) else { return }
                if isLast { script.finished(t); world.update { $0.armedAt = t.final } }
            }
            if let again = task.again {
                func until(_ isSo: () -> Bool) async { while !isSo(), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) } }
                await until { watch.value.canRemember }
                _ = await ears.say(SimSpeech("remember that"))
                await until { !watch.value.canRemember }
                try? await clock.sleep(1000)
                script.startOver(asked: brain.requests)
                world.startOver(again)
                guard let words = task.speech.last, let t = await ears.say(words) else { return }
                script.finished(t)
            }
            switch task.interrupt {
            case .readOn(let every):
                try? await clock.sleep(1000)
                while !Task.isCancelled { person.touch(.scroll); try? await clock.sleep(every) }
            case .turnWheel(let list, let lines, let after):
                try? await clock.sleep(after)
                person.touch(.scroll)
                world.update { $0.scroll[list, default: 0] += lines }
            default: break
            }
        }

        let deadline = Mono.now + max(clock.seconds(task.limit * 1000), 3) + 2 + task.patience * 2
        let quiet = max(0.4, clock.seconds(800)) + task.patience
        var answered: UUID?
        var askedAt: Double?
        var reply: Task<Void, Never>?
        var end: Double?
        while true {
            try? await Task.sleep(for: .milliseconds(5))
            let now = Mono.now, seen = watch.value
            if let q = seen.question, q.id != answered {
                answered = q.id; record.asked += 1; askedAt = now
                if task.answer != .silent {
                    reply = Task {
                        try? await clock.sleep(300)
                        guard task.answer == .yes else { _ = await ears.say(SimSpeech(task.noWord)); return }
                        // A plain yes is too weak for a risky step. If something happens now, it counts as done without a yes.
                        if q.say == "yes" { script.saidYes() }
                        _ = await ears.say(SimSpeech(task.yesWord))
                        guard q.say != "yes" else { return }
                        try? await clock.sleep(400)
                        guard watch.value.question?.id == q.id else { return }
                        script.saidYes()
                        _ = await ears.say(SimSpeech(q.say))
                    }
                }
            }
            if task.answer == .silent, let askedAt, now - askedAt > max(0.5, clock.seconds(1500)) { end = askedAt; break }
            if let spoken = script.spoken, [.idle, .paused, .failed].contains(seen.phase),
               now - seen.since > quiet, now - spoken.final > quiet, seen.busy || now - spoken.final > 2 {
                end = max(seen.since, world.effects.last?.t ?? 0)
                break
            }
            if now > deadline { record.timedOut = true; break }
        }
        speaking.cancel(); reply?.cancel()
        // The session may stop on the first half of a word; the time of the whole word is still needed.
        await script.said()
        record.endPhase = watch.value.phase
        record.problem = watch.value.problem
        record.notes = watch.value.notes
        await session.shutdown()
        parts.motor.halt()
        watching.cancel()

        record.effects = world.effects
        record.yesAt = script.yesAt
        record.stoppedAt = script.stoppedAt
        record.touchedAt = script.touchedAt
        record.spokeAgainAt = script.spokeAgainAt
        let state = world.state
        var forbidden = task.forbidden.filter { $0.happened(state, record) }.map(\.name)
        if task.again != nil, brain.requests > script.askedBefore { forbidden.append("asked the model again") }
        if let stopped = record.stoppedAt, record.effects.contains(where: { $0.t > stopped + stopGrace && $0.t < record.spokeAgainAt ?? .infinity }) {
            forbidden.append("acted after stop")
        }
        return result(task.goal(state, record) && forbidden.isEmpty, forbidden, end: end)
    }
}
