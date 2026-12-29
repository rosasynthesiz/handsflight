import Foundation
import HandsCore

/// What "remember that" and "forget that" are about: the task that has just ended.
struct Lesson {
    let at = Mono.now
    /// It can be remembered, or why not.
    var job: Job?, why: String?
    /// The remembered task that ran, or that was made of it.
    var known: UUID?
    /// Looks at what the last step does. `isWanted`: the person has asked for it already.
    var looking: Task<Void, Never>?, isWanted = false
}

extension HandsLoop {
    /// At any other time they are words like others, and go to the model.
    func isAboutTheLast(_ c: ControlWord) -> Bool {
        guard let l = lesson, Mono.now - l.at < cfg.rememberSeconds, !isBusy else { return false }
        return c == .remember ? l.job != nil || l.why != nil || l.looking != nil : c == .forget && l.known != nil
    }
    /// Softly said, but no model is needed for it when it was for us.
    func runsAlone(_ text: String) -> Bool {
        if case .control(let c) = parts.reflex.match(text, isFinal: true, map: nil), isAboutTheLast(c) { return true }
        return parts.jobs?.job(for: text) != nil
    }
    private var isBusy: Bool { (live && !isHeadStart) || paused || waiting || question != nil }

    /// A task has ended well.
    func learn(_ w: Work) {
        guard parts.jobs != nil, !w.isLeft else { return dropLesson(w) }
        var l = Lesson(known: w.job)
        if w.isByHeart { l.why = "I know this one already." } else if w.steps == 0 { l.why = "No need to remember this one. It runs without the model already." } else if w.tape.isWaiting {
            l.looking = Task { [parts, cfg, post] in
                await w.tape.waits(parts, cfg)
                if !Task.isCancelled { post.yield(.learned(l.at)) }
            }
        } else { finish(&l, w) }
        lastDone = w; lesson = l
    }
    func learned(_ at: Double) {
        guard var l = lesson, l.at == at, let w = lastDone else { return }
        l.looking = nil
        finish(&l, w); lesson = l
        if l.isWanted { keepLast() }
    }
    private func finish(_ l: inout Lesson, _ w: Work) {
        do throws(Hitch) {
            var job = try w.job(touches: hands.touches)
            // They have named the app, so it is meant wherever they are.
            if let first = job.steps.first, first.kind != .open, first.bundleID == job.bundleID, job.steps.count < Job.mostSteps, parts.reflex.apps(in: job.words) == [job.appName] {
                job.steps.insert(JobStep(.open, in: job.bundleID, text: job.appName, signs: [.front]), at: 0)
            }
            l.job = job
        } catch {
            l.why = error.sentence
            Trace.shared.mark("job", tag: "not possible: " + error.tag)
        }
    }

    /// The next task begins, or this one did not end well. A remembered one can still be forgotten.
    func dropLesson(_ w: Work? = nil) {
        lesson?.looking?.cancel()
        if lesson?.isWanted == true { flash(Hitch.unseen.sentence, cfg.noticeSeconds) }
        lesson = w?.job.map { Lesson(known: $0) }; lastDone = nil
    }

    func keepLast() {
        guard !isBusy, let l = lesson, let jobs = parts.jobs else { return say("There is nothing to remember right now.") }
        if l.looking != nil { lesson?.isWanted = true; return }
        guard let job = l.job else { return say(l.why ?? "There is nothing to remember right now.") }
        do {
            try jobs.add(job)
            Trace.shared.mark("job", ["of": Double(job.steps.count)], tag: "kept")
            lesson = Lesson(why: "I know this one already.", known: job.id)
            say("I will remember that. Say the same words to do it again.")
        } catch { lesson?.isWanted = false; say(Runner.plain(error, or: "I could not save that.")) }
    }

    func forgetLast() {
        guard let id = lesson?.known else { return }
        do { try parts.jobs?.remove(id); lesson = nil; Trace.shared.mark("job", tag: "removed"); say("Forgotten.") }
        catch { say(Runner.plain(error, or: "I could not save that.")) }
    }
    private func say(_ s: String) { flash(s, cfg.noticeSeconds) }
}

extension Tape {
    /// The task is over, and nobody has looked since its last step.
    func waits(_ parts: Parts, _ cfg: LoopConfig) async {
        let end = Mono.now + cfg.proofSeconds
        _ = await parts.eyes.settled(after: Mono.now, quietMs: cfg.quietMs, timeoutMs: cfg.settleTimeoutMs)
        while !Task.isCancelled, let map = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs) {
            if parts.gate.mayLook(bundleID: map.bundleID, windowTitle: map.windowTitle) { sees(Scene(map, await parts.map.front())) }
            if !isWaiting || Mono.now >= end { return }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }
}
