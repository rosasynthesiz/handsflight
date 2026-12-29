import Foundation
import HandsCore

/// The life of a task: begin, correct, pause, stop, end.
extension HandsLoop {
    /// - Parameter isWish: a wish of its own, without any doubt.
    func fresh(_ said: [Sentence], _ epoch: Int, script: [Action]?, isWish: Bool = false, done: [Turn] = []) {
        // To scroll or zoom ends nothing: the person can still say "continue".
        let isSmall = Work.isSmall(script), wasPaused = paused
        if !isSmall { left = nil }
        if let w = work, paused || (live && !isHeadStart) {
            log("replaced")
            last = (w, w.leftAt("new words from the person"), Mono.now, isSmall)
            // "Wait", then "save it": what waited can still go on after that.
            if isSmall || wasPaused { leave(w) }
        }
        if !isHeadStart { newTask() }
        // What was opened before the last words is the first step.
        let tape = isHeadStart ? work?.tape : nil
        endRun(); forgetDoubts(before: said.last!.heard, isWish: isWish)
        paused = false; waiting = false
        let w = Work(said, history: before() + done, script: script, typed: typed, spent: spentBefore, tape: tape ?? Tape(touches: hands.touches))
        logRequest(w, simple: script != nil)
        work = w
        begin(w, epoch, script: script, job: script == nil && said.count == 1 ? parts.jobs?.job(for: said[0].text) : nil)
    }

    func newTask() { parts.newTask(); spentBefore = parts.spent() }
    func logRequest(_ w: Work, simple: Bool) {
        Trace.shared.mark("request", ["words": Double(w.goal.split(whereSeparator: \.isWhitespace).count)], tag: (w.typed ? "typed" : "spoken") + (simple ? " simple" : ""))
    }
    private func log(_ tag: String) { work?.log(tag, spent: parts.spent()) }

    /// New words during a task or in a pause: keep what was done, look again with them.
    /// - Parameter mayStandAlone: they may be a wish of their own. The brain that acts next sees which it is.
    func correct(_ said: [Sentence], _ epoch: Int, mayStandAlone: Bool = false) {
        guard let w = work else { return }
        endRun()
        if paused { afterPause(w); w.waited(mayStandAlone) }
        hear(said, w, mayStandAlone: mayStandAlone)
        paused = false; waiting = false
        begin(w, epoch)
    }
    func hear(_ said: [Sentence], _ w: Work, mayStandAlone: Bool) {
        for s in said { s.mayStandAlone = mayStandAlone && s === said[0]; w.hears(s) }
    }
    /// The yes for these words came when a newer wish was done already. Both count, in the order in which they were said.
    func reopen(_ w: Work, _ said: [Sentence], _ epoch: Int) {
        endRun(); waiting = false; left = nil; work = w
        Trace.shared.mark("continue", tag: "older words")
        hear(said, w, mayStandAlone: true)
        w.isTakenUp()
        w.add(.note, "The first words were understood only now, and what was said after them is done already. Do only what is still missing. Never undo what the newer words asked for.")
        begin(w, epoch)
    }

    /// - Parameter by: a word, a button, or itself. For the log.
    func carryOn(_ epoch: Int, _ by: String) {
        guard paused, let w = work else { return takeUp(epoch, by) }
        paused = false; pausedIn = nil; goesOnAfter = nil
        Trace.shared.mark("continue", tag: by)
        afterPause(w)
        begin(w, epoch)
    }
    /// Goes on with the task that was stopped, or that ended before it was done.
    func takeUp(_ epoch: Int, _ by: String, heard: Double = Mono.now) {
        guard !live || isHeadStart else { return }
        dropGuess(); forgetDoubts(before: heard)
        guard let w = left?.work else {
            quiet()
            flash("Nothing is waiting. What should I do?", cfg.noticeSeconds)
            return
        }
        left = nil; waiting = false; work = w
        Trace.shared.mark("continue", tag: by + " after the end")
        isTakenUp(w)
        begin(w, epoch)
    }
    func isTakenUp(_ w: Work) {
        w.isTakenUp(); afterPause(w)
        w.add(.note, "This task had ended before it was done. The person now says to go on with it.")
    }
    private func afterPause(_ w: Work) {
        w.wasPaused()
        w.add(.note, "The person used the \(OS.here.computerName) in between. The screen may look different.")
    }

    /// They only moved the mouse, so nothing has changed, and the work goes on once their hand rests.
    private func waitForRest() {
        rest = Task { [post, parts, hands] in
            let app = await parts.map.front()?.bundleID
            guard await hands.free() else { return }
            // A trackpad can also bring another app to the front. Then the person is busy there.
            post.yield(.rested(await parts.map.front()?.bundleID == app))
        }
    }

    func rested(_ same: Bool) {
        guard paused, rest != nil else { return }
        // What is being said decides first.
        if isListening || isJudging { hands.moved(cfg.restSeconds, far: true); return waitForRest() }
        if same { return carryOn(gateSwitch.now, "itself") }
        rest = nil
        showPause()
    }

    /// Why it paused and how it goes on. The pill shows this line, and VoiceOver reads it.
    func showPause() {
        board.update { [rest, pausedBy] in
            $0.phase = .paused
            $0.caption = rest != nil ? "You moved the mouse. Going on soon." : (pausedBy == .pause ? "Paused. " : "You took over. ") + Board.say
        }
    }

    /// - Parameter at: when the person asked for it.
    func cut(_ why: Why, at: Double = Mono.now) {
        pausedIn = nil; goesOnAfter = nil
        // They work on their Mac, and we wait for a word.
        if paused, rest == nil, case .takeover = why { return }
        if let q = question { settleQuestion(false, id: q.id, resumePhase: false) }
        let had = work != nil && (live || interrupted) && !isHeadStart
        if why != .close { Trace.shared.mark("cut", why.log.numbers, tag: why.log.tag) }
        // A paused task may never go on, so it is counted now, and again at its end.
        if had || (paused && !why.isPause) { log(why.isPause ? "paused" : "stopped") }
        interrupted = false
        endRun()
        early = nil; prepared = []; lastPartial = ""; talking = false
        if why.isPause, had || paused {
            paused = true; pausedBy = why; pausedAt = at; rest?.cancel(); rest = nil
            if case .takeover(.move) = why { waitForRest() }
            return showPause()
        }
        forgetDoubts()
        if why == .button { ignoreThrough = utterance; stoppedAt = at }
        // Nobody looks at the screen after a stop.
        if had || paused || lesson?.looking != nil { dropLesson(work) }
        if let work, had || paused || waiting, !isBeside(work) {
            // "No, about the sea" comes after a stop too.
            last = (work, work.leftAt("a stop by the person"), Mono.now, true)
            leave(work)
        }
        work = nil; paused = false; waiting = false
        board.uncover()
        // Before the start is done, and after one that failed, there is nothing to rest.
        board.update { if ![.off, .failed].contains($0.phase) { $0.phase = .idle }; $0.caption = had ? "Stopped" : ""; $0.startedAt = nil; $0.question = nil; $0.note = nil; $0.unsure = false }
    }

    /// - Parameter level: `.safe` for a guess at words that are not final, `.nothing` or `.look` while we don't know if they are for us.
    func begin(_ w: Work, _ epoch: Int, _ level: Permit.Level = .all, script: [Action]? = nil, job: Job? = nil) {
        // Whatever ran is over, also a guess at words that are still being judged: the next run would wait for it.
        if runner != nil { endRun() }
        let before = runner
        runID += 1
        // What was said just before may still change what is asked for.
        let id = runID, p = Permit(level == .all && script == nil && isWaitingForWords ? .safe : level)
        // They live on when the person goes on with the work.
        for i in doubts.indices { doubts[i].epoch = max(doubts[i].epoch, epoch) }
        // What the person did before belongs to the run before.
        hands.forget(); hands.looksAgain()
        permit = p; interrupted = false; board.activate(id)
        // After a pause or new words the model goes on.
        if let job { w.runs(job) } else { w.handsOver() }
        if level == .all { dropLesson() }
        if !p.isHeld { show(w, full: level == .all) }
        if script == nil, job == nil { parts.brain.prepare() }
        let post = self.post
        let leave: @Sendable () -> Void = { [weak self] in self?.takeover(.key) }
        let run = Runner(id: id, parts: parts, cfg: cfg, work: w, permit: p, board: board, console: console, hands: hands, isGuess: level == .safe, leave: leave) { text, place in
            let q = UUID()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { c in
                    if case .terminated = post.yield(.ask(q, text, place, id, c)) { c.resume(returning: false) }
                }
            } onCancel: { post.yield(.dropAsk(q)) }
        }
        runner = Task { [gateSwitch, brain = parts.brain] in
            await before?.value
            let o: Outcome = !Task.isCancelled && gateSwitch.arm(epoch) ? await run.run(script: script, job: job) : .cancelled
            brain.rest()
            // How it ended waits too, while we don't know if the words were for us.
            _ = await p.pass(safe: true)
            post.yield(.ended(id, o))
        }
    }

    func show(_ w: Work, full: Bool) {
        if let id = notForMe { board.uncover(id); notForMe = nil }
        board.update { $0.phase = full ? .thinking : .hearing; $0.startedAt = w.startedAt; $0.steps = w.steps; $0.usd = w.usd; $0.caption = ""; $0.problem = nil; $0.unsure = false; if full { $0.note = nil; $0.fromMemory = w.isByHeart } }
    }

    /// Asks the current run to end. The next one waits for it, so two never act together.
    func endRun() {
        runner?.cancel(); permit?.set(.nothing); permit = nil
        board.activate(0)
        parts.brain.rest()
    }

    func ended(_ id: Int, _ o: Outcome) {
        guard id == runID else { return }
        runner = nil; permit = nil
        guard board.activeRun == id else { return }
        board.activate(0)
        // A guess at half a sentence is not a task yet, unless it already did something.
        if let w = work {
            // The cut that ended it is still on its way and counts it.
            if o != .cancelled, !isHeadStart || w.effects > 0 { w.log(o, spent: parts.spent()) }
            if w.brainHasFailed || w.steps > 0 { brainDown = w.brainHasFailed }
        }
        switch o {
        case .cancelled:
            interrupted = true
            board.update { $0.phase = .idle; $0.startedAt = nil }
        case .asked(let s):
            waiting = true
            board.uncover()
            let heard = work?.words ?? ""
            board.update { $0.phase = .idle; $0.caption = s; $0.startedAt = nil; $0.note = .init(.question, s, heard: heard) }
        case .ignored: rest(""); sayNotForMe()
        case .told(let s, let place):
            guard let w = work else { return rest("") }
            last = (w, s, Mono.now, false)
            if w.isLeft || w.hasWaited { leave(w) }
            board.update { $0.note = .init(.answer, s, heard: w.words, place: place) }
            dropLesson(w)
            rest(s)
        case .done(let s), .failed(let s):
            if case .failed = o, !isHeadStart { board.update { $0.problem = s }; _ = work?.isLeft(o) }
            // The person is still talking; the final words decide what happens next.
            if isHeadStart { return }
            if let w = work {
                if isBeside(w) { openedAt = Mono.now } else {
                    last = (w, s, Mono.now, false)
                    if w.isLeft || w.hasWaited { leave(w) }
                }
                if case .done = o { learn(w) } else { dropLesson(w) }
            }
            let receipt = if case .done = o, let work, work.effects > 0 { work.receipt(spent: parts.spent()) } else { "" }
            rest(s)
            if !receipt.isEmpty { board.end(receipt) }
        }
    }

    /// A scroll while a stopped task waits. That one is still what "continue" and "no, the other one" are about.
    private func isBeside(_ w: Work) -> Bool { w.isSmall && left != nil }

    /// The person can still say "continue", unless that could only end at once.
    private func leave(_ w: Work) { if w.canGoOn(cfg.maxUSD) { left = (w, Mono.now) } }

    func before() -> [Turn] {
        var turns: [Turn] = []
        if let l = last, Mono.now - l.at < cfg.rememberSeconds {
            turns.append(Turn(.note, "The task before this one was: \(l.work.goal). It ended with: \(l.end.isEmpty ? "done" : l.end)"))
        }
        // Words that still wait for their yes, or got a no. They allow nothing, but the request may go on from them.
        let heard = doubts.last { !$0.isFaint }.map { ($0.text, $0.spokenAt) } ?? overheard.map { ($0.text, $0.at) }
        if let (text, at) = heard, Mono.now - at < cfg.halfSentenceSeconds, !typed {
            turns.append(Turn(.note, "Just before, the microphone heard: \"\(text)\". Use it only if the request goes on from it."))
        }
        return turns
    }
}
