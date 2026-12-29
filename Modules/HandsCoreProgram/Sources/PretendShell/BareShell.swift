import Foundation
import HandsCore
import HandsWire

/// Only the pipe to a real core. Whoever uses it says and answers every message.
public final class BareShell: @unchecked Sendable {
    public let child: Child, wire: Wire
    private let lock = NSLock()
    private var got: [Packet] = []
    private let answer: @Sendable (Packet) -> [String: Any]?

    /// - Parameter answer: what to say to a question. Nil: nothing.
    public init(hello: Bool = true, _ answer: @escaping @Sendable (Packet) -> [String: Any]? = { _ in [:] }) throws {
        self.answer = answer
        child = try Child(Child.core())
        wire = child.wire
        wire.start({ [weak self] p in
            guard let self else { return }
            lock.withLock { self.got.append(p) }
            if p.id != nil, let a = self.answer(p) { wire.reply(p, a) }
        }, end: { _ in })
        if hello { wire.send("hello", ["wire": 1, "version": "0.1.0"]) }
    }

    /// Takes the first message of this kind out of those that came, or waits for it.
    public func next(_ kind: String, within seconds: Double = 5, where fits: (Fields) -> Bool = { _ in true }) async -> Packet? {
        let end = Mono.now + seconds
        while true {
            let found = lock.withLock { got.firstIndex { $0.kind == kind && fits($0.fields) }.map { got.remove(at: $0) } }
            if let found { return found }
            if Mono.now > end { return nil }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
    public var kinds: [String] { lock.withLock { got.map(\.kind) } }

    public func close(within seconds: Double = 3) async -> Int32? {
        wire.finish(within: 1)
        child.closeInput()
        let code = await child.exitCode(within: seconds)
        child.kill()
        return code
    }
}
