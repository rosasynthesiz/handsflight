import Foundation
import HandsCore

/// One open line to a model that watches the screen. Everything about it happens one after the other.
actor LiveCall {
    enum Part: Sendable {
        case text(String)
        /// `isWhole`: false when the answer was cut, so that its last line may be half a line.
        case done(Usage, isWhole: Bool)
    }
    /// The line can no longer be used. Another one, or another way, may still work.
    enum Trouble: Error { case ended, busy }

    private let line: any TextLine, model: LiveModel, wire: any LiveWire, spend: SpendGuard, instructions: String
    private let onEnd: @Sendable () -> Void
    private let began = Mono.now
    private var reader: Task<Void, Never>?
    private var opening: CheckedContinuation<Void, Error>?, isPlain = false
    private var isOver = false

    /// What still has to go out, in its order. `for`: the question that this message asks.
    private var outbox: [(for: String?, text: String)] = [], isSending = false

    /// The answer that is under way.
    private struct Answer {
        var name: String, out: AsyncThrowingStream<Part, Error>.Continuation, estimate: Double, tokens: Int
        /// What it was asked with. Taken out of the talk afterwards, so that the talk stays short.
        var seen: [String]
        /// The call of our function that the question was the result of.
        var call: String?
        var id: String?, chars = 0, isBrokenOff = false, heard: Set<String> = []
    }
    private var answer: Answer?
    private var number = 0
    /// Live pictures since the last question, the oldest first.
    private var pictures: [String] = []
    static let most = 3
    /// A call of our function whose result is the next question.
    private var openCall: String?

    /// Two ways to know what it has cost: our own count, and what the service says. The larger one counts.
    private var counted = 0.0, told = 0.0, paid = 0.0, paidBefore = 0.0
    /// What we guessed for an answer that came without numbers.
    private var guessed = 0.0
    /// How much the last answer was asked with, and the live pictures that a line has got since and cannot forget.
    private var read = 0, kept = 0, isLeaving = false

    init(_ line: any TextLine, _ model: LiveModel, instructions: String, spend: SpendGuard, onEnd: @escaping @Sendable () -> Void) {
        self.line = line; self.model = model; wire = model.wire; self.instructions = instructions; self.spend = spend; self.onEnd = onEnd
    }

    /// Comes back when the model is ready for the first question.
    func begin() async throws {
        reader = Task { [weak self, line] in
            var end: (any Error)?
            do { for try await s in line.incoming { await self?.hear(s) } } catch { end = error }
            await self?.ended(end)
        }
        if !wire.greets { start() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            if isOver { c.resume(throwing: Trouble.ended) } else { opening = c }
        }
    }

    func hangUp() { line.close(); ended(nil) }

    // MARK: how long the talk is

    /// The tokens of a live picture, on the high side.
    private var perPicture: Int { model.way == .video ? 300 : 600 }
    /// Everything that the next answer reads again, beside the question itself.
    var load: Int { wire.forgets ? pictures.count * perPicture : read + kept * perPicture }
    /// A line that cannot forget has all of it paid for again with each answer, so a new one takes over early.
    var isTired: Bool { isLeaving || (wire.forgets ? read > 60_000 : load > 16_000) }
    /// How many live pictures the next question comes with.
    var waiting: Int { wire.forgets ? pictures.count : kept }
    func clock(_ time: Double) -> String { String(format: "%.1f s", max(0, time - began)) }

    // MARK: we say

    /// Shows how the screen looks while the work goes on. Nothing is answered to it.
    /// While something is still on its way there is no hurry for another picture, and none comes between the parts of a question.
    func look(_ jpeg: Data, at time: Double) {
        guard !isOver, !Task.isCancelled, outbox.isEmpty, !isSending else { return }
        number += 1
        let id = "look_\(number)"
        for m in wire.look(jpeg, id: id, at: clock(time)) { say(m) }
        guard wire.forgets else { kept += 1; return }
        pictures.append(id)
        if pictures.count > Self.most { drop([pictures.removeFirst()]) }
    }

    /// The pictures so far belong to work that is over.
    func forget() {
        drop(pictures)
        pictures = []
    }

    /// - Parameter estimate: US dollars that were set aside for the answer. They are counted or given back here, whatever happens.
    func ask(_ words: String, _ jpeg: Data?, maxTokens: Int, tokens: Int, estimate: Double) async throws -> (name: String, parts: AsyncThrowingStream<Part, Error>) {
        // One that was broken off takes a moment to end.
        let until = Mono.now + 1.5
        while answer != nil, !isOver, !Task.isCancelled, Mono.now < until { try? await Task.sleep(for: .milliseconds(15)) }
        guard !Task.isCancelled, !isOver, answer == nil else {
            spend.settle(reserved: estimate, usd: 0, tokens: 0)
            try Task.checkCancellation()
            throw isOver ? Trouble.ended : Trouble.busy
        }
        number += 1
        let name = "ask_\(number)", (parts, out) = AsyncThrowingStream<Part, Error>.makeStream()
        answer = Answer(name: name, out: out, estimate: estimate, tokens: tokens, seen: wire.forgets ? pictures + [name] : [], call: openCall)
        pictures = []
        let all = wire.ask(words, jpeg, id: name, answering: openCall, rules: instructions, maxTokens: maxTokens)
        openCall = nil
        for (i, m) in all.enumerated() { say(m, for: i == all.count - 1 ? name : nil) }
        return (name, parts)
    }

    /// Nobody waits for this answer any more.
    func breakOff(_ name: String) {
        guard let a = answer, a.name == name, !a.isBrokenOff else { return }
        if let i = outbox.firstIndex(where: { $0.for == name }) {
            // It was not asked yet, so there is nothing to pay.
            outbox.remove(at: i)
            answer = nil
            openCall = a.call
            spend.settle(reserved: a.estimate, usd: 0, tokens: 0)
            a.out.finish(throwing: CancellationError())
            return drop(a.seen)
        }
        answer?.isBrokenOff = true
        if let stop = wire.stop { say(stop) }
    }

    private func drop(_ items: [String]) { for id in items { if let m = wire.drop(id) { say(m) } } }

    private func start() { if let m = wire.start(instructions, plain: isPlain) { say(m) } }

    private func say(_ json: [String: Any], for question: String? = nil) {
        guard !isOver, let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        outbox.append((question, String(decoding: data, as: UTF8.self)))
        guard !isSending else { return }
        isSending = true
        Task { await send() }
    }

    /// One after the other, so that nothing overtakes a question.
    private func send() async {
        while !isOver, !outbox.isEmpty {
            do { try await line.send(outbox.removeFirst().text) } catch { ended(error) }
        }
        isSending = false
    }

    // MARK: it says

    private func hear(_ message: String) { for e in wire.read(message) { take(e) } }

    private func take(_ e: LiveEvent) {
        switch e {
        case .greeted: start()
        case .ready: opening?.resume(); opening = nil
        case .begun(let id): if answer?.id == nil { answer?.id = id }
        case .text(let id, let s): if isMine(id) { give(s) }
        case .called(let id, let call, let lines): if isMine(id) { hear(call, lines) }
        case .done(let d): if isMine(d.id) { finish(d) } else if answer == nil, let call = d.calls.last { openCall = call.id }
        case .cancelled(let calls): if let openCall, calls.contains(openCall) { self.openCall = nil }
        case .used(let u): late(u)
        case .cost(let usd): told = usd; pay(tokens: 0)
        case .leaving: isLeaving = true
        case .trouble(let about, let why): trouble(about, why)
        }
    }

    private func isMine(_ id: String?) -> Bool { answer != nil && (id == nil || answer?.id == nil || answer?.id == id) }

    private func give(_ s: String) {
        answer?.chars += s.utf8.count
        if answer?.isBrokenOff == false { answer?.out.yield(.text(s)) }
    }

    private func hear(_ call: String, _ lines: String) {
        guard answer?.heard.insert(call).inserted == true else { return }
        openCall = call
        if !lines.isEmpty { give(lines.hasSuffix("\n") ? lines : lines + "\n") }
    }

    private func finish(_ d: LiveDone) {
        for c in d.calls { hear(c.id, c.lines) }
        guard let a = answer else { return }
        answer = nil
        let u = d.usage ?? LiveUsed(input: a.tokens, output: a.chars / 4)
        // A cut answer without numbers may have cost all that was set aside.
        let usd = d.usage == nil && d.status != "completed" ? a.estimate : cost(u)
        guessed = d.usage == nil ? usd : 0
        counted += usd
        pay(reserved: a.estimate, tokens: u.input + u.output)
        (read, kept) = (u.input + (wire.forgets ? 0 : u.output), 0)
        if d.status == "failed" {
            a.out.finish(throwing: BrainError.provider(String(d.why.prefix(200))))
        } else {
            a.out.yield(.done(Usage(inputTokens: u.input, cachedTokens: u.cached, outputTokens: u.output, usd: paid - paidBefore), isWhole: d.status == "completed" || d.status.isEmpty))
            paidBefore = paid
            a.out.finish()
        }
        drop(a.seen + d.items)
    }

    /// The numbers of an answer that had none, or a part of the answer that is under way.
    private func late(_ u: LiveUsed) {
        guard answer == nil else { return }
        counted += cost(u) - guessed
        guessed = 0
        read = max(read, u.input + u.output)
        pay(tokens: 0)
    }

    private func cost(_ u: LiveUsed) -> Double { u.usd(model.prices ?? .assumed) }

    private func pay(reserved: Double = 0, tokens: Int) {
        let all = max(counted, told)
        spend.settle(reserved: reserved, usd: max(0, all - paid), tokens: tokens)
        paid = max(paid, all)
    }

    private func trouble(_ about: String?, _ why: String) {
        // What we wanted to take out or to stop was over already.
        if let about, about == "stop" || about.hasPrefix("drop_") { return }
        let error = BrainError.provider(String(why.prefix(200)))
        if opening != nil {
            guard !isPlain else { return ended(error) }
            // The server does not know one of our wishes. It gets the same without them, once.
            isPlain = true
            start()
        } else if let a = answer {
            // Nobody can tell what was done for an answer that breaks in the middle, so all that was set aside counts.
            guard about == a.name else { return ended(error) }
            answer = nil
            spend.settle(reserved: a.estimate, usd: 0, tokens: 0)
            a.out.finish(throwing: error)
        }
    }

    private func ended(_ error: (any Error)?) {
        guard !isOver else { return }
        isOver = true
        outbox = []
        line.close()
        opening?.resume(throwing: error ?? Trouble.ended); opening = nil
        if let a = answer {
            answer = nil
            counted += a.estimate
            pay(reserved: a.estimate, tokens: a.tokens)
            a.out.finish(throwing: error ?? Trouble.ended)
        }
        onEnd()
    }
}
