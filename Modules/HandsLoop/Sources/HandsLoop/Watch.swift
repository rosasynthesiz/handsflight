#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Waits for something to show and clicks it, without a model.
extension Runner {
    func watch(_ rule: WatchRule, _ map: ScreenMap?, _ m: Marks) async -> Flow {
        guard let front = await parts.map.front() else { return stale(.watch(rule), map, m) }
        var ctx = GateContext(goal: work.asked, appName: front.appName, bundleID: front.bundleID, windowTitle: front.windowTitle, focused: front.focused)
        ctx.pageHost = front.pageHost
        switch review(.watch(rule), ctx) {
        case .allow: break
        case .block(let why): m.blocked += 1; work.add(.note, "Not allowed: \(why)"); return .look
        case .confirm(let q):
            guard await confirm(q, nil) else {
                if Task.isCancelled { return .end(.cancelled) }
                work.add(.note, "The person said no to: \(q)"); return .end(.done("Okay, not done."))
            }
        }
        board.update(run: id) { $0.phase = .acting; $0.caption = "Watching" }
        let fires = await withTaskGroup(of: Int?.self) { g in
            let count = Counter()
            g.addTask { await fire(rule, front, count); return nil }
            g.addTask { try? await Task.sleep(for: .milliseconds(rule.timeoutMs)); return nil }
            _ = await g.next(); g.cancelAll(); await g.waitForAll()
            return count.value
        }
        if Task.isCancelled { return .end(.cancelled) }
        m.lastEffect = Mono.now; m.hits = fires
        work.add(.hands, "watch ended after \(fires) of \(rule.maxFires) hits")
        return .look
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
        func up() { lock.lock(); n += 1; lock.unlock() }
    }

    private func fire(_ rule: WatchRule, _ start: Front, _ count: Counter) async {
        let frames = parts.eyes.frames()
        var armed = true
        func hit(_ a: Action, _ map: ScreenMap?) async -> Bool {
            if rule.response == .tell { count.up(); return true }
            // Wait first and look after: while the person talks, something else can come to that place.
            guard await permit.pass(safe: false), await hands.free(), let ctx = await context(a, map, Marks(Tries())), ctx.bundleID == start.bundleID,
                  review(a, ctx) == .allow, (try? parts.motor.check()) != nil, !Task.isCancelled else { return false }
            let r = await hands.act { await parts.motor.perform(a, map: map, window: Self.goesTo(a, ctx)) }
            // Something else is there now. The model looks at it.
            if r.outcome == .moved { return false }
            console.did(a, ctx, copies: cfg.copies())
            guard r.isOK else { return false }
            count.up(); work.countEffect(acted: true); board.update(run: id) { $0.point = r.point }
            return true
        }
        func label(_ text: String) async -> Bool {
            guard let map = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs),
                  let e = map.elements.first(where: { $0.enabled && Words.contains($0.label, text) }) else { armed = true; return true }
            guard armed else { return true }
            armed = false
            return await hit(.click(.element(e.id)), map)
        }
        if case .label(let t) = rule.trigger, !(await label(t)) { return }
        for await f in frames {
            if Task.isCancelled || count.value >= rule.maxFires { return }
            switch rule.trigger {
            case .label(let t): if !(await label(t)) { return }
            case .change(let r):
                guard let c = f.changedRect, c.intersects(r) else { continue }
                let p = CGPoint(x: r.midX, y: r.midY)
                if !(await hit(.click(.point(p)), nil)) { return }
            case .color(let r, let g, let b, let tol, let n, let rect):
                guard let p = Pixels.find(r: r, g: g, b: b, tolerance: tol, minPixels: n, in: rect, of: f) else { armed = true; continue }
                guard armed || f.changedRect?.contains(p) == true else { continue }
                armed = false
                if !(await hit(.click(.point(p)), nil)) { return }
            }
            if count.value >= rule.maxFires { return }
        }
    }
}
