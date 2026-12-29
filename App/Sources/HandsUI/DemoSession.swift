import CoreGraphics
import Foundation
import HandsCore

/// A pretend session that walks through every phase. It touches nothing on the Mac.
public final class DemoSession: SessionControl, @unchecked Sendable {
    public enum Beat: Sendable {
        case show(SessionSnapshot, seconds: Double)
        /// Waits for an answer; no answer in time means no.
        case ask(String, seconds: Double)
    }

    private let out = Broadcast<SessionSnapshot>()
    private let lock = NSLock()
    private var current = SessionSnapshot()
    private var walk: Task<Void, Never>?
    private var held = false
    private var reply: (id: UUID, yes: Bool)?

    public init() {}

    public func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }
    public func start() async { play(nil) }
    public func shutdown() async { cancel(); put(SessionSnapshot(phase: .off)); out.finish() }
    public func stopNow() { cancel(); put(SessionSnapshot(phase: .idle, caption: "Stopped")) }
    public func submit(_ text: String, byHand: Bool) { play(text) }
    public func answer(_ yes: Bool, to question: UUID) { locked { reply = (question, yes) } }
    public func pause() {
        var s = locked { held = true; return current }
        s.phase = .paused; s.question = nil
        out.send(s)
    }
    public func resume() { out.send(locked { held = false; return current }) }

    /// One task from first word to last step.
    public static func script(_ words: String) -> [Beat] {
        let list = words.split(separator: " ").map(String.init)
        var beats: [Beat] = [.show(.init(phase: .idle), seconds: 1.5), .show(.init(phase: .hearing), seconds: 0.5)]
        for n in list.indices { beats.append(.show(.init(phase: .hearing, heard: list[...n].joined(separator: " ")), seconds: 0.35)) }
        func step(_ n: Int, _ caption: String, _ p: CGPoint) -> Beat {
            .show(.init(phase: .acting, heard: words, caption: caption, steps: n, startedAt: Mono.now, usd: 0.002 * Double(n), point: p), seconds: 1.3)
        }
        beats += [
            .show(.init(phase: .thinking, heard: words, startedAt: Mono.now), seconds: 1.2),
            step(1, "Opening Messages", CGPoint(x: 420, y: 340)), step(2, "Writing to Priya", CGPoint(x: 640, y: 520)),
            .ask("Send “Running ten minutes late” to Priya?", seconds: 15),
            step(3, "Sending", CGPoint(x: 700, y: 520)),
            .show(.init(phase: .paused, heard: words, steps: 3, startedAt: Mono.now), seconds: 2),
            .show(.init(phase: .idle, caption: "Done"), seconds: 2.5),
            .show(.init(phase: .failed, problem: "No internet. Simple commands still work."), seconds: 3),
        ]
        return beats
    }

    private func play(_ text: String?) {
        cancel()
        let t = Task.detached { [weak self] in
            repeat {
                for beat in Self.script(text ?? "Tell Priya I am running ten minutes late") {
                    guard let self, !Task.isCancelled else { return }
                    guard await self.run(beat) else { break }
                }
            } while text == nil && !Task.isCancelled
            if !Task.isCancelled { self?.put(SessionSnapshot(phase: .idle)) }
        }
        locked { walk = t }
    }

    /// False when the task ends early.
    private func run(_ beat: Beat) async -> Bool {
        switch beat {
        case .show(let s, let seconds):
            put(s)
            let end = Mono.now + seconds
            while Mono.now < end || locked({ held }) {
                guard (try? await Task.sleep(for: .milliseconds(33))) != nil else { return false }
                if s.phase == .hearing, !s.heard.isEmpty, !locked({ held }) {
                    var loud = s
                    // Like a voice between -48 and -18 dB.
                    loud.level = Float(pow(10, (-33 + 15 * sin(Mono.now * 9) * sin(Mono.now * 4)) / 20))
                    put(loud)
                }
            }
            return true
        case .ask(let text, let seconds):
            let q = SessionSnapshot.Question(text: text, expires: Mono.now + seconds)
            put(SessionSnapshot(phase: .confirming, question: q, startedAt: Mono.now))
            while Mono.now < q.expires {
                if let r = locked({ reply }), r.id == q.id { return r.yes }
                guard (try? await Task.sleep(for: .milliseconds(20))) != nil else { return false }
            }
            return false
        }
    }

    private func put(_ s: SessionSnapshot) {
        if locked({ current = s; return !held }) { out.send(s) }
    }
    private func cancel() { locked { walk?.cancel(); walk = nil; held = false; reply = nil } }
    @discardableResult private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
}
