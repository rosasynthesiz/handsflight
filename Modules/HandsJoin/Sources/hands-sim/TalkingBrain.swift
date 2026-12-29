import Foundation
import HandsCore

/// Prints what the brain was told last and what it wrote, for `--events`.
final class TalkingBrain: Brain {
    private let brain: any Brain
    init(_ brain: any Brain) { self.brain = brain }
    var name: String { brain.name }
    func warm() async { await brain.warm() }
    func check(_ r: BrainRequest) async throws -> Verdict {
        let v = try await brain.check(r)
        print("        brain check: \(v)")
        return v
    }
    func act(_ r: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        for t in r.history.suffix(3) { print("        told: \(t.who) \(t.text.prefix(150))") }
        return AsyncThrowingStream { out in
            let task = Task {
                do {
                    for try await e in brain.act(r) {
                        if case .finished = e {} else { print("        wrote: \(String(describing: e).replacingOccurrences(of: "HandsCore.", with: "").prefix(170))") }
                        out.yield(e)
                    }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
}
