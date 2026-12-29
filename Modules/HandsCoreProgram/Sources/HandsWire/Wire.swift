import Foundation
import HandsCore

/// Messages to and from the other program, over two pipes. See docs/WIRE.md. Both sides can use it.
/// One thread reads and one writes, so nobody who sends or asks ever waits for a pipe.
public final class Wire: @unchecked Sendable {
    public typealias Read = @Sendable (UnsafeMutableRawBufferPointer) -> Int
    public typealias Write = @Sendable (UnsafeRawBufferPointer) -> Bool

    private struct Waiting {
        var kind: String
        var until: Double
        var answer: Result<Packet, any Error>?
        var reader: CheckedContinuation<Packet, any Error>?
    }

    private let read: Read, write: Write
    /// Guards what goes out.
    private let out = NSCondition()
    private var queue: [(front: [UInt8], bytes: [UInt8])] = []
    private var isWriting = false, isClosed = false
    /// Guards the questions that are open.
    private let open = NSCondition()
    private var questions: [Int: Waiting] = [:]
    private var count = 0, wakes = Double.infinity, isOver = false

    public init(read: @escaping Read, write: @escaping Write) { self.read = read; self.write = write }

    /// - Parameter take: gets every message that is no answer, on the reading thread and in the order they came. It must be quick.
    /// - Parameter end: called once, when the pipe is closed or what comes makes no sense.
    public func start(_ take: @escaping @Sendable (Packet) -> Void, end: @escaping @Sendable (WireError?) -> Void) {
        func thread(_ name: String, _ work: @escaping @Sendable () -> Void) {
            let t = Thread(block: work)
            t.name = name; t.qualityOfService = .userInteractive
            t.start()
        }
        thread("wire.write") { [self] in writeAll() }
        thread("wire.limits") { [self] in watchLimits() }
        thread("wire.read") { [self] in
            var trouble: WireError?
            do {
                while let p = try Packet.next(read) {
                    if let id = p.fields.int("re") { settle(id, p.fields.string("error").map { .failure($0 == "moved" ? WireError.moved(letters: max(0, p.fields.int("letters") ?? 0)) : WireError.refused($0)) } ?? .success(p)) } else { take(p) }
                }
            } catch { trouble = error as? WireError ?? .badMessage }
            giveUp()
            end(trouble)
        }
    }

    // MARK: sending

    public func send(_ kind: String, _ fields: [String: Any] = [:], bytes: [UInt8] = []) { put(fields.merging(["k": kind]) { $1 }, bytes) }

    /// Answers a question of the other side.
    public func reply(_ to: Packet, _ fields: [String: Any] = [:], bytes: [UInt8] = []) {
        if let id = to.id { put(fields.merging(["re": id]) { $1 }, bytes) }
    }
    public func refuse(_ to: Packet, _ why: String) { reply(to, ["error": why]) }

    @discardableResult private func put(_ fields: [String: Any], _ bytes: [UInt8]) -> Bool {
        guard let front = try? Packet.front(fields, bytes: bytes.count) else {
            Trace.shared.mark("wire.unsendable", tag: fields["k"] as? String ?? "answer")
            return false
        }
        out.lock(); defer { out.unlock() }
        guard !isClosed else { return false }
        queue.append((front, bytes))
        out.broadcast()
        return true
    }

    private func writeAll() {
        out.lock(); defer { out.unlock() }
        while true {
            while queue.isEmpty { if isClosed { return }; out.wait() }
            let some = queue
            queue = []; isWriting = true
            out.unlock()
            let ok = some.allSatisfy { m in m.front.withUnsafeBytes(write) && (m.bytes.isEmpty || m.bytes.withUnsafeBytes(write)) }
            out.lock()
            isWriting = false
            if !ok { isClosed = true; queue = [] }
            out.broadcast()
        }
    }

    /// Waits until everything is written, but not for ever: the other side may not read any more.
    public func finish(within seconds: Double) {
        let until = Date(timeIntervalSinceNow: seconds)
        out.lock(); defer { out.unlock() }
        while !queue.isEmpty || isWriting, out.wait(until: until) {}
        isClosed = true
        out.broadcast()
    }

    // MARK: asking

    /// - Parameter within: seconds. An answer that comes later is thrown away.
    public func ask(_ kind: String, _ fields: [String: Any] = [:], bytes: [UInt8] = [], within seconds: Double) async throws -> Packet {
        try await answer(to: begin(kind, fields, bytes: bytes, within: seconds))
    }

    /// The same for a queue of our own that may stand still. Never on the reading thread, which brings the answer.
    func wait(for kind: String, _ fields: [String: Any] = [:], within seconds: Double) throws -> Packet {
        let id = begin(kind, fields, within: seconds)
        open.lock(); defer { open.unlock() }
        while true {
            if let answer = questions[id]?.answer { questions[id] = nil; return try answer.get() }
            open.wait()
        }
    }

    /// Sends the question now. Its answer has to be fetched with `answer`.
    func begin(_ kind: String, _ fields: [String: Any] = [:], bytes: [UInt8] = [], within seconds: Double) -> Int {
        assert(fields["id"] == nil, "`id` is the number of the message")
        open.lock()
        count += 1
        let id = count, until = Mono.now + seconds
        questions[id] = Waiting(kind: kind, until: until, answer: isOver ? .failure(WireError.ended) : nil)
        if until < wakes { open.broadcast() }
        open.unlock()
        if !put(fields.merging(["k": kind, "id": id]) { $1 }, bytes) { settle(id, .failure(WireError.ended)) }
        return id
    }

    func answer(to id: Int) async throws -> Packet {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                open.lock()
                let known = questions[id]?.answer
                if known == nil, questions[id] != nil { questions[id]!.reader = c } else { questions[id] = nil }
                open.unlock()
                if let known { c.resume(with: known) }
                // Cancelled before there was anybody to tell.
                else if Task.isCancelled { settle(id, .failure(CancellationError())) }
            }
        } onCancel: { settle(id, .failure(CancellationError())) }
    }

    private func settle(_ id: Int, _ answer: Result<Packet, any Error>) {
        open.lock()
        let reader = questions[id]?.reader
        if reader != nil { questions[id] = nil } else if questions[id]?.answer == nil { questions[id]?.answer = answer; open.broadcast() }
        open.unlock()
        reader?.resume(with: answer)
    }

    private func watchLimits() {
        open.lock(); defer { open.unlock() }
        while !isOver {
            let now = Mono.now, late = questions.filter { $0.value.answer == nil && $0.value.until <= now }
            if !late.isEmpty {
                open.unlock()
                for (id, q) in late {
                    Trace.shared.mark("wire.no-answer", tag: q.kind)
                    settle(id, .failure(WireError.noAnswer(q.kind)))
                }
                open.lock()
                continue
            }
            wakes = questions.values.filter { $0.answer == nil }.map(\.until).min() ?? .infinity
            if wakes == .infinity { open.wait() } else { _ = open.wait(until: Date(timeIntervalSinceNow: wakes - now)) }
        }
    }

    private func giveUp() {
        open.lock()
        isOver = true
        let ids = Array(questions.keys)
        open.broadcast()
        open.unlock()
        for id in ids { settle(id, .failure(WireError.ended)) }
    }
}
