#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import HandsSim

/// The smallest loop that can drive every task, only so the pretend Mac and the scoring can be tested.
/// It is not a model for the real loop.
final class TinyLoop: SessionControl, @unchecked Sendable {
    private let p: SimParts
    private let out = Broadcast<SessionSnapshot>(keep: 256)
    private let lock = NSLock()
    private var view = SessionSnapshot()
    private var work: Task<Void, Never>?, rest: Task<Void, Never>?
    private static let stops: Set = ["stop", "niruthu", "podhum"]
    private var before: [Turn] = []
    private var goal = "", typed: Set<String> = []
    private var listeners: [Task<Void, Never>] = []
    private var reply: CheckedContinuation<Bool, Never>?

    init(_ parts: SimParts) { p = parts }

    private func show(_ change: (inout SessionSnapshot) -> Void) {
        lock.lock(); change(&view); let v = view; out.send(v); lock.unlock()
    }
    private var phase: Phase { lock.lock(); defer { lock.unlock() }; return view.phase }

    func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }

    func start() async {
        let heard = p.ears.events(), input = p.input.events()
        listeners = [
            Task { [self] in
                for await event in heard {
                    switch event {
                    case .partial(let h) where Self.stops.contains(h.text): stopNow()
                    case .final(let h): final(h.text)
                    default: break
                    }
                }
            },
            Task { [self] in for await e in input { touched(e) } },
        ]
        try? await p.ears.start()
        try? await p.screen.start()
        show { $0.phase = .idle }
    }

    /// A nudge is nothing. After a move it goes on by itself, unless the person clicked.
    private func touched(_ e: UserInputEvent) {
        if case .touched(.move(let far)) = e, far < 50 { return }
        if case .touched(.scroll) = e { return }
        stopNow(); show { $0.phase = .paused }
        rest?.cancel(); rest = nil
        guard case .touched(.move) = e else { return }
        rest = Task { [self] in if (try? await Task.sleep(for: .seconds(1.2))) != nil { submit(goal) } }
    }

    private func final(_ text: String) {
        let word = text.lowercased()
        if Self.stops.contains(word) { return }
        if ["yes", "aama", "ஆமா"].contains(word) { return settle(true) }
        if ["no", "vendaam", "வேண்டாம்", "perfect"].contains(word) { return settle(false) }
        if word == "continue" { return submit(goal) }
        // As in the real loop, a clear command is not judged. That takes time, and one task is about being quick.
        if word.hasPrefix("press ") { return submit(text) }
        Task { [self] in if text != "hmm seri seri", try await p.brain.meant(text, after: "") { submit(text) } }
    }

    private func settle(_ yes: Bool) {
        lock.lock(); let c = reply; reply = nil; lock.unlock()
        c?.resume(returning: yes)
    }

    func submit(_ text: String, byHand: Bool) {
        show { $0.phase = .thinking }
        let before = work
        before?.cancel(); if !goal.isEmpty, goal != text { self.before = [Turn(.note, "Before: " + goal)] }
        goal = text
        work = Task { [self] in await before?.value; p.motor.resume(); await run(text) }
    }

    private func run(_ goal: String) async {
        var unreadable = 0, drops = 0, steps = 0, clicks = 0
        while !Task.isCancelled && steps < 40 {
            _ = await p.screen.settled(after: Mono.now, quietMs: 30, timeoutMs: 1500)
            guard let map = try? await p.map.snapshot(budgetMs: 120) else { return }
            show { $0.phase = .thinking }
            do {
                for try await event in p.brain.act(BrainRequest(goal: goal, history: before, frame: p.screen.latest(), map: map)) {
                    switch event {
                    case .action(.done): return show { $0.phase = .idle }
                    case .action(.answer(let s)): return show { $0.phase = .idle; $0.note = .init(.answer, s, heard: goal) }
                    case .action(.ask(let s)): return show { $0.phase = .idle; $0.note = .init(.question, s, heard: goal) }
                    // The pretend brain does not see that its words are there.
                    case .action(.type(let words)) where !typed.insert(words).inserted: return show { $0.phase = .idle }
                    case .action(let action):
                        if case .click = action { clicks += 1 } else { clicks = 0 }
                        if clicks == 5, await !confirmed("Go on?") { return show { $0.phase = .idle } }
                        guard await allowed(action, map) else { return show { $0.phase = .idle } }
                        if Task.isCancelled { return }
                        steps += 1
                        show { $0.phase = .acting; $0.steps = steps }
                        if case .watch(let rule) = action { await watch(rule) }
                        else { _ = await p.motor.perform(action, map: map) }
                    case .unreadable: unreadable += 1
                    case .finished: break
                    }
                }
            } catch {
                drops += 1
                if drops > 1 { break }
            }
            if unreadable > 2 { break }
        }
        if !Task.isCancelled { show { $0.phase = .failed; $0.problem = "gave up" } }
    }

    private func allowed(_ action: Action, _ map: ScreenMap) async -> Bool {
        var element: UIElement?
        switch action {
        case .click(.element(let id), _, _), .fill(.element(let id), _): element = map.element(id)
        default: break
        }
        let what: String
        if case .key("return") = action, await p.map.front()?.focused?.label == "Reply" {
            what = "Send"
        } else {
            guard let element else { return true }
            if element.secure { return false }
            guard ["Send", "Delete", "Delete all"].contains(element.label), case .click = action else { return true }
            what = element.label
        }
        return await confirmed("\(what)?")
    }

    private func confirmed(_ text: String) async -> Bool {
        let question = SessionSnapshot.Question(text: text, expires: Mono.now + 5)
        let yes = await withCheckedContinuation { c in
            lock.lock(); reply = c; lock.unlock()
            show { $0.phase = .confirming; $0.question = question }
        }
        show { $0.phase = .acting; $0.question = nil }
        return yes
    }

    private func watch(_ rule: WatchRule) async {
        guard case .label(let label) = rule.trigger else { return }
        let end = Mono.now + Double(rule.timeoutMs) / 1000
        while !Task.isCancelled && Mono.now < end {
            if let map = try? await p.map.snapshot(budgetMs: 120),
               let e = map.elements.first(where: { $0.label == label }) {
                _ = await p.motor.perform(.click(.element(e.id)), map: map)
                return
            }
        }
    }

    func stopNow() {
        p.motor.halt()
        work?.cancel()
        settle(false)
        show { $0.phase = .idle }
    }
    func pause() {}
    func resume() { p.motor.resume() }
    func answer(_ yes: Bool, to question: UUID) { settle(yes) }
    func shutdown() async {
        stopNow()
        listeners.forEach { $0.cancel() }
        await p.screen.stop()
        out.finish()
    }
}
