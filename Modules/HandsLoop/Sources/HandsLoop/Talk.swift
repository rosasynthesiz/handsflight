import Foundation
import HandsCore

/// What words mean: a command, an answer, a correction, a new task, or talk that is not for us.
extension HandsLoop {
    /// Final words, spoken or typed.
    /// - Parameters:
    ///   - from: when the voice began. For typed words both times are now.
    ///   - to: when it ended.
    func said(_ text: String, _ heardEpoch: Int, from: Double, to: Double, utterance u: Int?, isFaint: Bool = false) {
        var epoch = heardEpoch
        if let b = bridge, b.utterance == u, b.from == epoch { epoch = b.to }
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines), isWish = false
        guard !clean.isEmpty else { return }
        typed = u == nil
        if u == utterance { talking = false }
        if u != nil { roomTalks(from: from, to: to) }
        defer { early = nil; prepared = []; lastPartial = "" }
        // "No stop, make it blue": the hands stop, and what is behind it is a wish.
        // Not when they paused or took over while these words were still on their way.
        let isOver = (paused && brake?.utterance != u && from < pausedAt) || (!paused && from < pressedPauseAt)
        if u != nil, !isFaint, !isOver, isUnderWay || brake?.utterance == u || justStopped, let wish = parts.reflex.wish(behindStop: clean) {
            if isUnderWay { gateSwitch.cut(); cut(.voice); epoch = gateSwitch.now }
            if brake?.utterance == u { brake = nil }
            clean = wish; isWish = true
        }
        // "Wait, make it blue" that comes in one piece: the hands wait for the answer too.
        if let u, !isFaint, !isWish, live, !isHeadStart, !paused, question == nil, !waiting, parts.reflex.holding(clean)?.word == .pause {
            gateSwitch.cut(); cut(.pause)
            if paused {
                brake = (u, Words.list(clean).first ?? "", true); epoch = gateSwitch.now
                // "Just a second, I am coming" goes on by itself, as it does word by word.
                if (2...4).contains(where: { Words.isShortWhile(Words.list(clean).prefix($0).joined(separator: " ")) }) { pausedIn = u }
            }
        }
        // What follows "pause" in the same breath was said after it.
        let at = u != nil && brake?.utterance == u ? max(from, pausedAt) : from
        var r = parts.reflex.match(clean, isFinal: true, map: nil)
        if r == .none, !isFaint, Words.goesOn(with: clean), paused || (live && !isHeadStart) || u == nil { r = .control(.resume) }
        // Softly it may be a television that ends a pause or answers a question. That is judged like other talk.
        var isDoubted = isFaint && ((r == .control(.resume) && (paused || waiting)) || (r == .control(.yes) && waiting))
        if case .control(let c) = r, [.remember, .forget].contains(c) { if !isAboutTheLast(c) { r = .none } else if isFaint { isDoubted = true } }
        if let left, u != nil, !paused, !live || isHeadStart {
            // After a stop "go ahead" may be for somebody else in the room. Only words that can mean nothing but the work count at
            // once. The others, and what is faint or comes late, are judged like other talk.
            if r == .none, Words.meansTheWork(clean) { r = .control(.resume) }
            if r == .control(.resume), isFaint || Mono.now - left.at > cfg.rememberSeconds { isDoubted = true }
        }
        // Softly said, "paste", "close the tab" and "undo" change something, and nobody has said yet who it was. After a pause or a
        // stop they may be for somebody on the phone. "Stop, undo that" is one thought.
        let isOurs = Words.list(clean).first == OurName.word
        if isFaint || (u != nil && !isOurs && isAway(at) && (paused || r != .control(.undo) || Mono.now - (last?.at ?? 0) > cfg.halfSentenceSeconds)) {
            if case .act(let acts) = r, !acts.allSatisfy({ isFaint ? $0.isSafeEarly : Self.changesNothing($0) }) { isDoubted = true }
            if r == .control(.undo) { isDoubted = true }
        }
        // "Stop! Open the door!" may be for somebody else. The hands have stopped already.
        if isWish, r != .control(.undo) { if case .act(let acts) = r, acts.allSatisfy(Self.changesNothing) {} else { isDoubted = true } }
        // The same behind "wait" and "no". "Wait! Close the window!" only waits, and "no! Close the window!" only stops.
        if u != nil, !isWish, let h = parts.reflex.holding(clean) {
            let isOn = isUnderWay || brake?.utterance == u
            if h.closesAtHome {
                // To a question it is a plain no.
                if let q = question, h.word == .no { permit?.set(.all); return settleQuestion(false, id: q.id) }
                if isOn { r = .control(h.word == .no ? .stop : .pause); isDoubted = false } else { isDoubted = true }
            } else if isOn, question == nil, h.word == .pause, r != .control(.pause) { if case .act(let acts) = r, acts.allSatisfy(Self.changesNothing) {} else { isDoubted = true } }
        }
        if isDoubted { r = .none }

        if r == .control(.sleep) {
            gateSwitch.cut(); cut(.button)
            board.update { $0.wantsSilence = true }
            return
        }
        if !isWish, isEcho(clean, of: u) {
            if isHeadStart { gateSwitch.cut(); cut(.voice) }
            return quiet()
        }
        // "Just a second, let me check that": they want to look first, so it stays paused.
        let isHeld = paused && brake?.isPause == true && brake?.utterance == u
        // After the Pause button "wait until I say so" changes nothing. What may be about the work is judged there.
        if u != nil, isHeld || (!isFaint && (paused || (live && !isHeadStart))),
           let why = parts.reflex.pausing(clean) ?? (isHeld && Words.looksFirst(clean) ? Words.list(clean).count > 5 ? .remark : .busy : nil), isHeld || !paused || why == .busy {
            if !paused { gateSwitch.cut(); cut(.pause) }
            pausedIn = nil
            // "Wait, I need to add my name" counts when the work goes on. It may be for somebody else, so it allows nothing.
            if why == .remark, let w = work {
                w.add(.note, "The person said the next words in the same breath as \"wait\". They may be about this task, or for somebody else in the room.")
                hear([Sentence(clean, at: at, end: to, isSure: false, in: parts.map)], w, mayStandAlone: false)
            }
            return quiet()
        }
        if !isWish, r == .control(.stop) || (u != nil && isUrgentStop(clean, isFinal: true, isFaint: isFaint)) { gateSwitch.cut(); cut(.voice); return }
        if let q = question {
            let answer = parts.reflex.answer(clean, to: q.text)
            // They have finished talking, so nothing after the answer needs to wait for more words.
            if answer != .other { permit?.set(.all) }
            switch answer {
            // A yes that began before the question was on screen answers something else. A faint one may be a television's.
            case .yes where at >= q.shown && !isFaint: return settleQuestion(true, id: q.id)
            case .no: return settleQuestion(false, id: q.id)
            case .unclear where Words.takesBack(clean): break
            case .yes, .unclear: return askAgain(clean, isFaint: isFaint)
            case .other: break
            }
        }
        if isUnderWay, !isFaint, Words.takesBack(clean) { gateSwitch.cut(); return cut(.voice) }
        // "Open Slack and write to us" only begins with a simple command.
        let isBegun = if case .prepare = r { isFaint || isAway(at) } else { r == .none }
        var address = isDoubted ? .unsure : u == nil || !isBegun ? .request : address(clean, at: at, isFinal: true, isFaint: isFaint)
        // A television says "no, …" too, and in a pause the person may be on the phone.
        if address != .request, !isDoubted, !isFaint, !isAway(at), Words.corrects(clean), isNearTask(at) { address = .request }
        // The person has had these very words remembered. Then nobody has to be asked, and it works without the internet too.
        if address != .request, !isDoubted, !isFaint, !isAway(at), parts.jobs?.job(for: clean) != nil { address = .request }
        // Too short for a word, unless it is one we know. "Two" can be the answer to our question.
        if address == .unsure, u != nil, (0..<cfg.noiseSeconds).contains(to - from), !waiting { Trace.shared.mark("noise"); address = .noise }
        if address == .noise {
            if isHeadStart { dropGuess() } else { release() }
            return quiet()
        }
        if case .control(let c) = r {
            switch c {
            case .stop, .sleep: return
            case .pause: gateSwitch.cut(); cut(.pause); return
            case .undo:
                let s = Sentence(clean, at: at, end: to, in: parts.map)
                if live, !isHeadStart { return correct([s], epoch) }
                return fresh([Sentence("undo", at: at, end: to, in: parts.map)], epoch, script: [.key("cmd+z")])
            case .yes, .no, .resume:
                if waiting { break }
                if c == .resume, paused {
                    // Said before they took over, it is no word to go on after that.
                    if max(at, to) < pausedAt { return showPause() }
                    Trace.shared.mark("words", tag: "goes on"); return carryOn(epoch, "word")
                }
                if isHeadStart { dropGuess() }
                else if c == .no, live || paused { gateSwitch.cut(); return cut(.voice) }
                else { release() }
                if c == .resume, !live, !isFaint { return takeUp(epoch, "word") }
                return quiet()
            case .remember, .forget:
                dropGuess(); quiet()
                return c == .remember ? keepLast() : forgetLast()
            }
        }
        // The head start guessed right: let everything through.
        if let e = early, e.utterance == u, Words.same(e.text, clean), live, epoch == gateSwitch.now {
            Trace.shared.mark("head-start", tag: "hit"); return letThrough()
        }
        if early != nil { Trace.shared.mark("head-start", tag: "miss") }
        let new = Sentence(clean, at: at, end: to, isFaint: isFaint, isSure: address == .request, in: parts.map)
        if address == .unsure { return wonder(new, epoch, isAside: paused && u != nil && pausedIn == u && Words.isForSomebody(clean)) }
        // Older words that are still judged wait for their own yes: it puts them in front of these. Only what these speak against is over.
        for d in doubts where Words.speaks(clean, against: d.text) { forget(d); overheard = (d.text, Mono.now) }
        obey([new], epoch, r)
    }

    /// Something goes on that a word can end.
    var isUnderWay: Bool { (live && !isHeadStart) || paused || waiting || !doubts.isEmpty }

    /// These words are for us.
    /// - Parameter beside: the task that was open when they were said.
    private func obey(_ said: [Sentence], _ epoch: Int, _ r: ReflexResult = .none, beside: Work? = nil) {
        let acts: [Action]? = if case .act(let a) = r { a } else { nil }
        let new = said.last!, text = Words.joined(said)
        said.forEach { $0.isGiven = true }
        roomSince = Mono.now
        if isUnderWay, Words.takesBack(text) || (parts.reflex.urgentStop(text, isFinal: true) && parts.reflex.wish(behindStop: text) == nil) { gateSwitch.cut(); return cut(.voice) }
        // Said softly, and it was for us.
        if case .control(let c) = parts.reflex.match(text, isFinal: true, map: nil), isAboutTheLast(c) { return c == .remember ? keepLast() : forgetLast() }
        if goesOn(text) {
            if paused { return new.end < pausedAt ? showPause() : carryOn(epoch, "word") }
            if left != nil, work == nil || isHeadStart { return takeUp(epoch, "word", heard: new.heard) }
        }
        // Said before they took over: the words wait with the task.
        if paused, new.at < pausedAt, let w = work { hear(said, w, mayStandAlone: sense(of: text, acts) != .correction); return showPause() }
        if work != nil, question != nil || waiting || paused || (live && !isHeadStart) {
            var sense = sense(of: text, acts)
            // Words whose yes came late do not end what was asked for after them.
            if sense == .wish, new.heard < work!.newest { sense = .open }
            // "Blue would be nicer", and at once "open Notes": nothing was done for the first yet, and it still counts.
            if sense == .wish, acts?.contains(where: Self.goesElsewhere) == true, live, !paused, doneSoFar.isEmpty, new.at - work!.newest < cfg.breathSeconds { sense = .open }
            if let q = question { settleQuestion(false, id: q.id) }
            // "Open Notes" can be the answer to "Where should I write it?".
            if waiting { sense = sense == .wish || new.heard < work!.newest ? .open : .answer }
            Trace.shared.mark("words", ["words": Double(text.split(whereSeparator: \.isWhitespace).count)], tag: sense.rawValue)
            if sense != .wish { return correct(said, epoch, mayStandAlone: sense == .open) }
        } else if work == nil, let l = last, !l.wasStopped, !l.work.isSimple, new.heard < l.work.newest {
            return reopen(l.work, said, epoch)
        } else if work == nil, let old = beside, last?.wasStopped != true, last?.work.isSimple == true, sense(of: text, acts) != .wish {
            // "It should be shorter", and then "open Safari", which is done already. The first words are still about the letter.
            return reopen(old, said, epoch)
        } else if let acts, !acts.isEmpty, acts.allSatisfy(prepared.contains), early == nil {
            forgetDoubts(before: new.heard, isWish: true)
            if live { letThrough(acts) } else { if !(work?.isSmall ?? false) { left = nil }; if let work { learn(work) }; board.update { $0.fromMemory = false }; rest("") }
            return
        }
        fresh(said, epoch, script: acts, isWish: sense(of: text, acts) == .wish, done: acts == nil && isHeadStart ? doneSoFar : [])
    }

    /// What new words are to the task that is open. `wish`: a task of its own, and the old one is over. `open`: the words alone cannot tell.
    private enum Sense: String { case correction, wish, answer, open }

    private func sense(of text: String, _ acts: [Action]?) -> Sense {
        // A step such as "scroll down" may be meant to help the running task.
        if let acts { return paused || acts.contains(where: { Closing.by($0, on: nil) != nil || Self.goesElsewhere($0) }) ? .wish : .open }
        // In a pause a question wants an answer. A running task can be asked about.
        let isWhole = (paused && Words.asks(text)) || parts.reflex.isForComputer(text, isFinal: true)
        let isPart = Words.corrects(text) || Words.adds(text)
        if isWhole { return isPart || Words.pointsBack(text) ? .open : .wish }
        return isPart ? .correction : .open
    }
    static func goesElsewhere(_ a: Action) -> Bool {
        switch a { case .openApp, .openURL, .focusWindow: true; default: false }
    }

    /// Asks the brain whether the words were meant for us. A running task goes on, but does nothing risky until we know.
    /// - Parameter isAside: they have paused the hands with it.
    private func wonder(_ new: Sentence, _ epoch: Int, isAside: Bool = false) {
        if isHeadStart { dropGuess() }
        let half = half(new), said = (half?.said ?? []) + [new], more = !doubts.isEmpty, near = half?.isNearTask ?? isNearTask(new.at)
        // Clear words do not wait for softer ones behind them.
        let isSofter = half.map { $0.isFaint != new.isFaint } ?? false
        var asking: [Task<Void, Never>] = []
        if let half, !isSofter {
            if !half.isFaint { asking = half.asking }
            forget(half, asksOn: !half.isFaint)
        }
        let after = context, isAside = isAside || (half != nil && half?.id == goesOnAfter && !Words.objects(new.text))
        if live { if !isRoomLoud || roomSince >= new.at - 0.3 || holds(new) { permit?.set(.safe) } } else { board.update { $0.phase = .thinking; $0.unsure = true } }
        // The brain starts on them already when they are most likely for us. At other times it gets the words alone until
        // it has said yes: a picture of the screen must not leave the Mac because people talk to each other. The picture is
        // only taken, so that the request can leave with the yes.
        var guess: (work: Work, run: Int)?
        let talked = overheard.map { Mono.now - $0.at < cfg.halfSentenceSeconds } ?? false
        if cfg.headStart, !brainDown, !live, !isGuessing, !paused, !waiting, !runsAlone(new.text) {
            let w: Work
            if let left, goesOn(Words.joined(said)) { w = Work(copyOf: left.work); isTakenUp(w) } else { newTask(); w = Work(said, history: before(), spent: spentBefore) }
            begin(w, epoch, isExpected && !new.isFaint && !more && !talked ? .nothing : .look)
            guess = (w, runID)
        }
        judge(said, epoch, after: after, asking: asking, guess: guess, behind: isSofter ? half?.id : half?.after, near: near)
        if isAside { goesOnAfter = doubts.last?.id } else if Words.objects(new.text) { goesOnAfter = nil }
        // A television never ends, and each sentence of it takes its time. The person's clear words must not stand in line behind them.
        // The first of them is what the brain works on now, so it stays: whoever speaks softly gets an answer too. What sounds like a
        // wish stays longer than what does not.
        let faint = doubts.filter(\.isFaint)
        if faint.count > (cfg.brainIsHere ? 2 : 4) {
            forget(faint.dropFirst().first { parts.reflex.address($0.text) != .request && !parts.reflex.isForComputer($0.text, isFinal: true) } ?? faint[1])
        }
    }

    /// "Don't send it yet", clearly said: the hands wait for the answer, however loud the room is.
    private func holds(_ s: Sentence) -> Bool { !s.isFaint && Words.forbids(s.text) }

    private func judge(_ said: [Sentence], _ epoch: Int, after: String, asking: [Task<Void, Never>] = [], guess: (work: Work, run: Int)? = nil, behind: UUID? = nil, near: Bool) {
        let id = UUID(), post = self.post
        doubts.append(Doubt(id: id, said: said, epoch: epoch, guess: guess, asking: asking + [ask(id, said, after: after)], after: behind, isNearTask: near, task: live || paused ? work : nil))
        if live || rest != nil, isRoomLoud, roomSince < said[0].at - 0.3, !holds(said.last!) { doubts[doubts.count - 1].isLate = true; release() }
        // The hands must not stand still for long because of somebody else's words, and what is said next is judged by itself.
        Task { [cfg] in try? await Task.sleep(for: .seconds(cfg.doubtSeconds)); post.yield(.meant(id, nil, nil)) }
    }

    /// A yes to one sentence makes it surely the person's. In words that were judged together some may be somebody else's.
    @discardableResult private func ask(_ id: UUID, _ said: [Sentence], after: String) -> Task<Void, Never> {
        let post = self.post, brain = parts.brain, words = Words.joined(said), one = said.count == 1 ? said[0] : nil
        one?.isAsked = true
        return Task {
            do {
                let yes = try await brain.meant(words, after: after)
                if yes { one?.isSure = true }
                post.yield(.meant(id, yes, nil))
            } catch { if !Task.isCancelled { post.yield(.meant(id, false, Runner.plain(error))) } }
        }
    }

    func settleDoubt(_ id: UUID, _ answer: Bool?, _ problem: String?) {
        settle(id, answer, problem)
        // Softer words behind these have waited for them.
        if answer != nil, let d = doubts.first(where: { $0.after == id && $0.isAgreed }) { settle(d.id, true, nil) }
    }

    private func settle(_ id: UUID, _ answer: Bool?, _ problem: String?) {
        guard let i = doubts.firstIndex(where: { $0.id == id }) else { return }
        // It takes long, so the hands go on. The words still count when the yes comes.
        guard let yes = answer else {
            doubts[i].isLate = true
            Trace.shared.mark("meant", tag: "late")
            if !isListening { release() }
            return
        }
        if yes, let first = doubts[i].after, doubts.contains(where: { $0.id == first }) { return doubts[i].isAgreed = true }
        let d = doubts.remove(at: i)
        brainDown = problem != nil
        Trace.shared.mark("meant", tag: problem != nil ? "unknown" : yes ? "yes" : "no")
        let guess = d.guess.flatMap { $0.run == runID && live ? $0.work : nil }
        if yes {
            let new = d.said.filter { !$0.isSure && !$0.isGiven }
            if new.isEmpty, d.after != nil { return isListening ? () : release() }
            // The clear words before have their own yes and are at work, so it may have been for them alone.
            if d.after != nil, new.count < d.said.count { return judge(new, d.epoch, after: context, near: d.isNearTask) }
            if d.said.count > 1 { for s in new where !s.isAsked { asides = asides.suffix(4) + [ask(UUID(), [s], after: context)] } }
            // Said before the question was on screen: no answer to it. The card stays, and the work goes on with them after the answer.
            if let q = question, d.spokenAt < q.shown, let w = work, sense(of: d.text, nil) == .open {
                Trace.shared.mark("words", tag: "beside the question")
                hear(d.said, w, mayStandAlone: true); d.said.forEach { $0.isGiven = true }
                if !isListening { release() }
                return
            }
            if isHeadStart { dropGuess() }
            guard let guess, d.epoch == gateSwitch.now else { return obey(d.said, d.epoch, beside: d.task) }
            // Everything it held back may go now.
            forgetDoubts(before: d.said.last!.heard)
            left = nil; dropLesson(); work = guess; d.said.forEach { $0.isGiven = true }
            if guess.origin == nil { logRequest(guess, simple: false) } else { Trace.shared.mark("continue", tag: "word after the end") }
            show(guess, full: true)
            permit?.set(isListening || isWaitingForWords ? .safe : .all)
            return
        }
        if let guess = d.guess, guess.run == runID { endRun() }
        if let w = d.guess?.work { w.origin?.pays(for: w) }
        overheard = (d.text, Mono.now)
        // "Just a second, I am coming" was for somebody in the room.
        if problem == nil, paused, goesOnAfter == id, !hasUsed(since: pausedAt) {
            carryOn(gateSwitch.now, "not for us"); sayNotForMe()
            if isListening { permit?.set(.safe) }
            return
        }
        // Newer words decide for themselves what may happen.
        guard !isListening else { return }
        release()
        // Others still wait for their answer.
        guard doubts.isEmpty else { return }
        if !live { board.update { $0.problem = problem } }
        if problem == nil { sayNotForMe() }
        quiet()
    }

    /// Without it, words that were for us would just be gone.
    func sayNotForMe() { notForMe = flash("Not for me", cfg.notForMeSeconds) }

    /// The person has said something newer. Faint words from before it are most likely a television's. Clear ones wait on: their yes puts them
    /// in front of the newer words.
    /// - Parameter isWish: a wish of its own, so the task before is over, and with it what was said about it long ago.
    func forgetDoubts(before time: Double = .infinity, isWish: Bool = false) {
        if time == .infinity { asides.forEach { $0.cancel() }; asides = [] }
        for d in doubts where time == .infinity || (d.said.last!.heard < time && (d.isFaint || (isWish && d.isLate && d.isNearTask))) { forget(d) }
    }
    /// - Parameter asksOn: what the brain was asked about these words alone still counts.
    private func forget(_ d: Doubt, asksOn: Bool = false) {
        if !asksOn { d.asking.forEach { $0.cancel() }; d.said.forEach { $0.isAsked = false } }
        doubts.removeAll { $0.id == d.id }
        if d.guess?.run == runID { endRun() }
        for x in doubts where x.after == d.id { forget(x) }
    }
    /// A pause in the middle of a sentence makes two utterances of it. The first half has just been said, and just as loud: a television
    /// is no part of what the person says. The end of a sentence can be softer, when it follows soon. Talk without an end is judged piece by piece.
    private func half(_ new: Sentence) -> Doubt? {
        guard let d = doubts.last, !d.isLate, d.said.count < 3 else { return nil }
        if d.isFaint == new.isFaint { return d }
        return new.isFaint && new.at - d.said.last!.end < cfg.softHalfSeconds ? d : nil
    }
    /// Lets the running task go on, unless words are still being judged. A task that they may be waits for the answer.
    func release() { if !isJudging, !isGuessing { permit?.set(.all) } }
    /// Words are being judged, and it has not taken long yet.
    var isJudging: Bool { doubts.contains { !$0.isLate } }
    /// They were clear, and may well change what is asked for now.
    var isWaitingForWords: Bool { doubts.contains { !$0.isLate && !$0.isFaint } }
    /// The run at work is the task that judged words may be.
    private var isGuessing: Bool { doubts.contains { $0.guess?.run == runID } }

    /// Words that ask to go on, in our lists or in those of the reflex.
    private func goesOn(_ text: String) -> Bool { Words.goesOn(with: text) || parts.reflex.match(text, isFinal: true, map: nil) == .control(.resume) }

    /// "Close the door behind you" sounds like a request too. At a time when nothing is expected, words that name neither
    /// an app nor us, and that people could say to each other, are judged first, without a picture.
    /// Faint words may be a television's: they need more than the right moment.
    func address(_ text: String, at time: Double, isFinal: Bool = false, isFaint: Bool = false) -> Address {
        // After a stop they start the old task again, and that needs more than the right moment.
        if left != nil, !paused, !live || isHeadStart, goesOn(text) { return .unsure }
        let a = parts.reflex.address(text)
        // The name of an app counts as well. Softly only "open Notes" does: a television says "open Slack and write to us". In a pause
        // the person may say that on the phone.
        let isNamed = Words.list(text).first == OurName.word || (Words.mean(parts.reflex.apps(in: text), in: text) && ((!isFaint && !isAway(time)) || isQuick(text)))
        if a == .noise || (a == .request && (isNamed || (!isFaint && !isAway(time) && (isExpected || isNearTask(time))))) { return a }
        // This knows more languages than the form of a command does.
        return !isFaint && !isAway(time) && parts.reflex.isForComputer(text, isFinal: isFinal) ? .request : .unsure
    }

    /// "Open Notes" and nothing more.
    private func isQuick(_ text: String) -> Bool {
        if case .act(let acts) = parts.reflex.match(text, isFinal: true, map: nil) { acts.allSatisfy(Self.changesNothing) } else { false }
    }
    private static func changesNothing(_ a: Action) -> Bool { a.isSafeEarly || a == .key("cmd+=") || a == .key("cmd+-") }

    /// They have paused or stopped us, and may talk to somebody else now. What was begun before, or in one breath with it, was still for us.
    private func isAway(_ time: Double) -> Bool {
        if paused { return time > pausedAt }
        guard !live || isHeadStart, let l = last, l.wasStopped, l.at > openedAt else { return false }
        return time > l.at && time - l.at < cfg.awaySeconds
    }

    /// The person has just turned to us, or nothing that we send leaves this Mac.
    private var isExpected: Bool { cfg.brainIsHere || Mono.now - max(openedAt, finished?.at ?? 0) < cfg.attentionSeconds }

    /// During a task or right after it, "wrong" and "the other one" are about what we did.
    private func isNearTask(_ spokenAt: Double) -> Bool {
        (live && !isHeadStart) || paused || waiting || finished.map { spokenAt - $0.at < cfg.correctionSeconds } ?? false
    }
    /// After a stop the person may have turned to somebody else, so nothing is expected then.
    private var finished: (work: Work, end: String, at: Double, wasStopped: Bool)? { last.flatMap { $0.wasStopped ? nil : $0 } }

    /// What the person may be answering or adding to.
    private var context: String {
        if question != nil, let q = board.current.question { return "It just asked the person: " + q.text }
        if waiting, let q = work?.history.last(where: { $0.who == .hands })?.text { return "It just asked the person: " + q }
        if let w = work, live || paused { return "It is working on: " + w.goal }
        return before().first?.text ?? ""
    }

    /// A cancelled run may still be winding down; it no longer counts. Nor does one whose words may not be for us.
    var live: Bool { runner != nil && board.activeRun == runID && !isGuessing }
    var isHeadStart: Bool { early != nil || !prepared.isEmpty }
    var doneSoFar: [Turn] { work?.history.filter { $0.who == .hands } ?? [] }
    /// The words were no request, so what was guessed from them must not go on.
    func dropGuess() {
        guard isHeadStart else { return }
        endRun(); work = nil; early = nil; prepared = []
    }
    /// Listening is over and nothing runs.
    func quiet() {
        guard !live, question == nil else { return }
        board.update { [paused] in $0.phase = paused ? .paused : .idle; $0.heard = ""; $0.unsure = false }
    }
    /// A whole sentence such as "please stop doing that" also ends what is paused or not begun yet, and it asks for nothing new when
    /// it is said once more after a stop. "The bus stop" can answer a question.
    /// Softly it may be a film: "that is enough, he should stop".
    func isUrgentStop(_ text: String, isFinal: Bool, isFaint: Bool = false) -> Bool {
        if live, !isHeadStart { return parts.reflex.urgentStop(text, isFinal: isFinal && !isFaint) }
        guard isFinal, paused || !doubts.isEmpty || justStopped || (waiting && Words.list(text).count > 3) else { return false }
        return parts.reflex.urgentStop(text, isFinal: false)
    }
    private var justStopped: Bool { left.map { Mono.now - $0.at < cfg.noticeSeconds } ?? false }
    /// The ears often rewrite a stop after we obeyed it. The rest of that sentence counts only when it clearly asks for
    /// something: the same word again and at least two more after it.
    func isEcho(_ text: String, of u: Int?) -> Bool {
        guard let b = brake, b.utterance == u else { return false }
        let words = Words.list(text), stem = String(b.word.unicodeScalars.prefix(6))
        guard let i = words.firstIndex(where: { $0.hasPrefix(stem) }) else { return true }
        // "Pause the music" is a wish of its own.
        if b.isPause { return words.count - i <= 1 || parts.reflex.match(text, isFinal: true, map: nil) == .control(.pause) }
        // "Please stop", and then "doing that right now".
        return words.count - i <= 2 || parts.reflex.urgentStop(text, isFinal: true)
    }
    private func letThrough(_ acts: [Action]? = nil) {
        if work?.isSmall != true { left = nil }
        dropLesson()
        board.update { $0.phase = .thinking; $0.note = nil; $0.fromMemory = false }
        permit?.set(acts == nil && isWaitingForWords ? .safe : .all)
    }
    func rest(_ caption: String) {
        work = nil
        // How a task ended is more important than a message that lies over it.
        if !caption.isEmpty { board.uncover() }
        board.update { $0.phase = .idle; $0.caption = caption; $0.startedAt = nil }
    }

    // MARK: questions

    func open(_ id: UUID, _ text: String, _ place: CGRect?, _ run: Int, _ reply: CheckedContinuation<Bool, Never>) {
        guard run == runID, board.activeRun == run, question == nil else { reply.resume(returning: false); return }
        let now = Mono.now, say = parts.reflex.phrase(for: text), ends = now + cfg.confirmSeconds
        question = (id, text, now, ends, 0, run, reply)
        // Nobody works while it waits, and the person may look something up.
        parts.brain.rest()
        board.uncover()
        board.update { $0.phase = .confirming; $0.question = .init(id: id, text: text, say: say, expires: ends); $0.question?.place = place }
        waitForAnswer(id)
    }

    private func waitForAnswer(_ id: UUID) {
        let post = self.post, s = cfg.confirmSeconds
        Task { try? await Task.sleep(for: .seconds(s)); post.yield(.expired(id)) }
    }

    /// The answer was not clear, or came too early. The person sees what was heard and gets the whole time again,
    /// but not for ever: people may be talking in the room.
    private func askAgain(_ heard: String, isFaint: Bool) {
        guard let q = question else { return }
        if q.more < 3 {
            let ends = Mono.now + cfg.confirmSeconds
            question?.expires = ends; question?.more += 1
            board.update { $0.question?.expires = ends }
            waitForAnswer(q.id)
        }
        board.uncover()
        board.update {
            let how = isFaint ? "Say it a little louder, or click Yes." : "Say \"\($0.question?.say ?? "yes")\" or click Yes."
            let words = mayRepeat(heard).map { " \"\($0)\"" } ?? " you", line = "Heard\(words). \(how)"
            // The same words once more must be seen as well.
            $0.caption = $0.caption == line ? "Heard\(words) again. \(how)" : line
        }
    }

    /// Words for the card. What the gate would never type, such as a password, is not shown either.
    private func mayRepeat(_ heard: String) -> String? {
        let words = heard.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if case .block = parts.gate.review(.type(heard), GateContext(goal: "")) { return nil }
        return words.isEmpty || words.count > 40 || words.contains(where: \.isNumber) ? nil : words
    }

    func settleQuestion(_ yes: Bool, id: UUID, resumePhase: Bool = true) {
        guard let q = question, q.id == id else { return }
        question = nil
        board.update { $0.question = nil; if resumePhase { $0.phase = .thinking } }
        q.reply.resume(returning: yes)
    }
}
