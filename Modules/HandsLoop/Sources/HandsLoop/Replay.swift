import Foundation
import HandsCore

// A remembered task, step by step, without the model. Each step is checked before it, goes the same way as a step of the model, with the same
// rules and questions, and has to show that it worked. Where the screen is another one, the model goes on.

extension JobStep {
    /// It would change nothing.
    func isDone(on s: Scene) -> Bool {
        guard s.bundleID == bundleID else { return false }
        guard let control else { return kind == .open }
        switch kind {
        case .fill: return s.text(of: self) == text
        case .click:
            // The one with exactly this name, and no other.
            guard let e = s.own(self) else { return false }
            let own = ScreenMark(e)
            return signs.contains {
                switch $0 {
                case .turned(own, let v): Scene.state(e) == v
                // A button can keep the focus after a press. It has to be pressed again.
                case .focus(own): JobSign.canBeChosen(e.role) && s.focused?.role == e.role && s.focused?.label == e.label
                default: false
                }
            }
        default: return false
        }
    }
}

extension Runner {
    /// `unproven`: it was done after a yes, and nothing shows it.
    private enum Step { case done, unproven, no(String), end(Outcome) }
    private enum Place { case ready(Scene, UIElement?), done(Scene), no(String), end(Outcome) }

    /// - Returns: nil when the model has to go on. The history tells it what is done already.
    func replay(_ job: Job, _ m: Marks) async -> Outcome? {
        let began = Mono.now
        var done = 0, end: Outcome?, why: String?
        func mark(_ tag: String) { Trace.shared.mark("job", ["steps": Double(done), "of": Double(job.steps.count), "ms": Mono.ms(since: began).rounded()], tag: tag) }
        m.isReplay = true; m.touches = hands.touches
        defer { m.isReplay = false }
        for step in job.steps {
            switch await redo(step, m) {
            case .done: done += 1; continue
            case .no(let s): why = s
            case .end(let o): end = o
            // It may have been sent, paid or deleted, and one yes is for one press. Only the person can say how to go on.
            case .unproven:
                mark("no sign after a yes"); parts.jobs?.ran(job.id, well: false)
                return .told("I did that once, after your yes, but I can't see that it worked. Please have a look.", nil)
            }
            break
        }
        // A no, a stop or a private window does not count against it.
        if let end { mark("ended"); return end }
        // Whatever is missing now, they have used the keys on the way.
        if why != nil, hands.touches != m.touches { why = "person" }
        guard let why else {
            mark("done"); parts.jobs?.ran(job.id, well: true)
            return .done(work.effects == 0 ? "It is like that already." : "")
        }
        mark("handed over: \(why)")
        // Where the person was, or what they did or said, is no fault of the job.
        if !["elsewhere", "person"].contains(why) { parts.jobs?.ran(job.id, well: false) }
        work.handsOver(); m.trouble = 0
        board.update(run: id) { $0.fromMemory = false; $0.phase = .thinking; $0.caption = "" }
        if work.effects > 0 {
            work.add(.note, "The steps above are done. Never repeat them. Look at the screen, and do only what is still missing."
                + (why == "no sign" ? " Nobody could see yet what the last one did." : ""))
        }
        parts.brain.prepare()
        return nil
    }

    private func redo(_ step: JobStep, _ m: Marks) async -> Step {
        // More than once only while nothing was done: the person scrolled, or the control moved in the last moment.
        for _ in 0..<3 {
            let scene: Scene, target: UIElement?
            switch await place(for: step, m) {
            case .ready(let s, let e): (scene, target) = (s, e)
            case .done(let s): work.tape.keep(step, s); return .done
            case .no(let why): return .no(why)
            case .end(let o): return .end(o)
            }
            // Their own keys may have gone to another line or another text.
            guard hands.touches == m.touches else { return .no("person") }
            guard step.signs.contains(where: { $0.canShow(step, on: scene) }) else { return .no("shown before") }
            guard let action = Self.action(step, target) else { return .no("damaged") }
            let effects = work.effects, blocked = m.blocked
            // Some guards only look at answers of the model. Each step is one.
            m.answer += 1
            let flow = await perform(action, scene.map, m)
            if case .end(let o) = flow { return .end(o) }
            if work.sentences > 1 { return .no("person") }
            if work.effects > effects { return m.cut == nil ? await proof(step, scene, m) : .no("cut short") }
            if m.blocked > blocked { return .no("not allowed") }
            if case .next = flow { return .no("no effect") }
        }
        return .no(hands.wasStirred ? "person" : "it moved")
    }

    private static func action(_ s: JobStep, _ target: UIElement?) -> Action? {
        switch s.kind {
        case .open: s.text.map { .openApp($0) }
        case .click: target.map { .click(.element($0.id)) }
        case .fill: if let target, let text = s.text { .fill(.element(target.id), text) } else { nil }
        case .type: s.text.map { .type($0) }
        case .key: s.text.map { .key($0) }
        }
    }

    /// Waits until the step can be done, but not when nothing is on its way.
    private func place(for step: JobStep, _ m: Marks) async -> Place {
        let end = Mono.now + cfg.proofSeconds
        while true {
            let scene = await scene(m)
            if Task.isCancelled { return .end(.cancelled) }
            var why = "no list"
            if let scene {
                if !mayLook(scene) { return .end(isPrivate()) }
                let isElsewhere = scene.bundleID == step.bundleID && ((step.window.map { $0 != scene.exactName } ?? false)
                    || (step.focus.map { $0 != scene.focused?.exact } ?? false))
                if !isElsewhere, step.isDone(on: scene) { return hands.touches == m.touches ? .done(scene) : .no("person") }
                if step.kind == .open { return .ready(scene, nil) }
                if scene.map?.isWeb == true || Browsers.has(scene.bundleID) { return .no("web") }
                if scene.bundleID != step.bundleID { why = work.acted == 0 ? "elsewhere" : "other app" } else if isElsewhere { why = work.acted == 0 ? "elsewhere" : "other place" } else {
                    switch Self.target(of: step, on: scene) {
                    // What shows that it worked can only be known from the whole list before it.
                    case .success where scene.map?.complete == false && !step.signs.contains(where: { $0.canShow(step, on: scene) }): why = "no whole list"
                    case .success(let e): return .ready(scene, e)
                    case .failure(let w): why = w.why
                    }
                }
                if work.acted == 0, scene.map?.complete == true { return .no(why) }
            }
            if Mono.now >= end { return .no(why) }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }

    private struct Missing: Error { let why: String }
    /// The control that is pressed or filled. Nil for keys, when the focus is where it was.
    private static func target(of step: JobStep, on s: Scene) -> Result<UIElement?, Missing> {
        guard let c = step.control else { return step.kind == .key ? .success(nil) : .failure(Missing(why: "damaged")) }
        guard [.click, .fill].contains(step.kind) else {
            guard let f = s.focused, f.role == c.role, f.label == c.label, !f.secure else { return .failure(Missing(why: "other focus")) }
            return step.isIntoEmpty && !s.isEmptyText ? .failure(Missing(why: "text is there")) : .success(nil)
        }
        guard let map = s.map, let e = find(c, in: map) else { return .failure(Missing(why: s.map?.complete == true ? "no control" : "no whole list")) }
        return e.enabled && !e.secure ? .success(e) : .failure(Missing(why: "disabled"))
    }

    /// The one with this name. Of several, or when it had a yes, only the one that has the same names beside it, at about the same place.
    static func find(_ c: JobControl, in map: ScreenMap) -> UIElement? {
        let all = map.elements.filter { $0.role == c.role && $0.label == c.label }
        if c.isAlone, map.complete, let one = all.onlyOne { return one }
        guard !c.around.isEmpty else { return nil }
        let same = all.filter {
            let near = Agreed("", $0, map, times: 0), now = near.control($0, map, agreed: false)
            return now.around == c.around && (c.above == nil || c.above == near.above.map(ScreenMark.number)) && abs(now.x - c.x) < 0.2 && abs(now.y - c.y) < 0.2
        }
        return same.onlyOne
    }

    /// Waits until the screen shows that the step has worked.
    private func proof(_ step: JobStep, _ old: Scene, _ m: Marks) async -> Step {
        let end = Mono.now + cfg.proofSeconds
        while true {
            let now = await scene(m)
            if Task.isCancelled { return .end(.cancelled) }
            if let now {
                if !mayLook(now) { return .end(isPrivate()) }
                if step.signs.contains(where: { $0.shows(step, from: old, to: now) }) { work.tape.proved(step, now); return .done }
            }
            if Mono.now >= end { break }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return m.agreed == nil ? .no("no sign") : .unproven
    }

    private func scene(_ m: Marks) async -> Scene? {
        hands.looksAgain()
        var map = try? await parts.map.snapshot(budgetMs: max(cfg.mapBudgetMs, m.budget))
        // Half a list says nothing for sure, and no model is there that looks at the picture. So a slow window gets more time.
        if map?.complete == false { m.budget = min(max(cfg.mapBudgetMs, m.budget) * 2, 960) }
        // Our own menu goes away in a moment.
        if let own = cfg.ownApp, map?.bundleID == own { map = await look(m)?.1 }
        guard let map else { return nil }
        return Scene(map, await parts.map.front())
    }
    private func mayLook(_ s: Scene) -> Bool { parts.gate.mayLook(bundleID: s.bundleID, windowTitle: s.title) }
    /// It may be just what was wanted: "open a private window".
    func isPrivate() -> Outcome {
        work.effects > 0 ? .told("This window is private, so I stopped looking here.", nil) : .failed("Private window. Not looking.")
    }
}
