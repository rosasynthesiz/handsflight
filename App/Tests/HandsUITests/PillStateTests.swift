import Foundation
import HandsCore
import Testing
@testable import HandsUI

@Test func everyPhaseHasItsOwnMode() {
    let q = SessionSnapshot.Question(text: "Send?", expires: 9)
    let modes = [Phase.off, .idle, .hearing, .thinking, .acting, .confirming, .paused, .failed].map {
        PillState(SessionSnapshot(phase: $0, question: $0 == .confirming ? q : nil)).mode
    }
    #expect(modes == [.hidden, .rest, .hearing, .thinking, .acting, .asking, .paused, .problem])
    #expect(PillState(.init(), ready: true).mode == .off, "after Setup the small pill stays")
}

@Test func wordsAndCaptions() {
    #expect(PillState(.init(phase: .hearing, heard: " சஃபாரி திற ")).line == "சஃபாரி திற")
    #expect(PillState(.init(phase: .hearing)).line == "Listening")
    #expect(PillState(.init(phase: .hearing)).lineIsQuiet)
    #expect(PillState(.init(phase: .thinking, heard: "open it")).line == "open it")
    #expect(PillState(.init(phase: .acting, heard: "open it", caption: "Opening Safari")).line == "Opening Safari")
    #expect(PillState(.init(phase: .failed, problem: "No internet")).line == "No internet")
}

@Test func restIsSmallUntilThereIsSomethingToSay() {
    #expect(PillState(.init(phase: .idle)).isCompact)
    #expect(!PillState(.init(phase: .idle, caption: "Done")).isCompact)
}

@Test func theButtonIsAlwaysThereAndSaysWhatItEnds() {
    let q = SessionSnapshot.Question(text: "Send?", expires: 9)
    for p in [Phase.thinking, .acting, .confirming, .paused] {
        let s = PillState(.init(phase: p, question: q, startedAt: 1))
        #expect(s.controls.contains(.stop) && s.stopEndsTask, "\(p)")
    }
    for p in [Phase.idle, .hearing] {
        let s = PillState(.init(phase: p))
        #expect(s.controls.contains(.stop) && !s.stopEndsTask, "\(p)")
    }
    #expect(!PillState(.init(phase: .thinking, unsure: true)).stopEndsTask, "overheard talk is not a task")
    #expect(PillState(.init(), ready: true).controls == [.grip, .start])
    #expect(PillState(.init(phase: .failed, problem: "No microphone")).controls.contains(.start), "listening again is the way out")
    #expect(PillState(.init(phase: .off, startedAt: 1)).controls.isEmpty)
}

@Test func overheardTalkKeepsThePillSmall() {
    for p in [Phase.hearing, .thinking] {
        #expect(PillState(.init(phase: p, heard: "she told me", unsure: true)).isCompact)
        #expect(!PillState(.init(phase: p, heard: "open mail")).isCompact)
        let paused = PillState(.init(phase: p, heard: "she told me", startedAt: 1, unsure: true))
        #expect(paused.mode == .paused && paused.stopEndsTask, "a paused task stays visible")
    }
    #expect(PillState(.init(phase: .acting, caption: "Opening", startedAt: 1), held: true).isCompact, "the button stays under the pointer")
    let q = SessionSnapshot.Question(text: "Send?", expires: 9)
    #expect(!PillState(.init(phase: .confirming, question: q), held: true).isCompact)
}

@Test func aNoteIsACardWithItsOwnX() {
    let ask = PillState(.init(phase: .idle, caption: "Which file?", note: .init(.question, "Which file?", heard: "save the file")), read: true, held: true)
    #expect(ask.mode == .asking && !ask.isCompact && ask.line == "You asked: save the file")
    #expect(ask.controls == [.grip, .stop, .close] && !ask.stopEndsTask)
    let told = PillState(.init(phase: .idle, caption: "Three.", note: .init(.answer, "Three.")))
    #expect(told.mode == .rest && told.line.isEmpty && !told.isCompact)
    #expect(PillState(.init(phase: .hearing, heard: "she told me", note: .init(.answer, "Three.", heard: "how many"), unsure: true)).line == "You asked: how many")
    #expect(PillState(.init(phase: .hearing, heard: "the second", note: .init(.question, "Which?", heard: "save it"))).line == "the second")
    #expect(PillState(.init(phase: .off, note: .init(.answer, "Three."))).note == nil)
}

@Test func onlyAnOpenQuestionInConfirmingShowsTheCard() {
    let q = SessionSnapshot.Question(text: "Send?", expires: 9)
    #expect(PillState(.init(phase: .confirming, question: q)).controls.contains(.yes))
    #expect(PillState(.init(phase: .acting, question: q)).question == nil)
    let closed = PillState(.init(phase: .confirming, question: q), closed: q.id)
    #expect(closed.question == nil)
    #expect(!closed.controls.contains(.yes))
    #expect(PillState(.init(phase: .confirming)).question == nil)
}

@Test func menuFollowsTheSession() {
    #expect(MenuState(.init(phase: .off)).items == [.listen, .type, .jobs, .ears, .model, .setup, .quit])
    #expect(MenuState(.init(phase: .failed)).items == [.listen, .type, .jobs, .ears, .model, .setup, .quit], "listening again is the way out")
    #expect(MenuState(.init(phase: .idle)).items == [.pause, .silence, .type, .jobs, .ears, .model, .setup, .quit])
    #expect(MenuState(.init(phase: .paused, startedAt: 1)).items == [.stop, .resume, .silence, .type, .jobs, .ears, .model, .setup, .quit])
    let busy = MenuState(.init(phase: .acting, heard: "secret words", caption: "secret caption", steps: 4, startedAt: 1, usd: 0.0123))
    #expect(busy.title == "Working, 4 steps, $0.012")
    #expect(MenuState(.init(phase: .thinking, heard: "she told me", unsure: true)).title == "Listening")
    #expect(MenuState(.init(phase: .idle, note: .init(.question, "Which file?"))).title == "Waiting for your answer")
}

// MARK: layout

@Test func stopNeverMoves() {
    let states = [PillMode.hearing, .thinking, .acting, .asking, .paused].map {
        PillState(mode: $0, question: $0 == .asking ? .init(text: "?", expires: 1) : nil, taskRuns: true)
    }
    #expect(Set(states.map { "\(PillLayout.rect(.stop, in: $0))" }).count == 1)
}

@Test func theSmallButtonStaysWhereItIs() {
    let small = [PillState(mode: .off), PillState(mode: .rest), PillState(.init(phase: .hearing, unsure: true)),
                 PillState(.init(phase: .acting, caption: "Opening", startedAt: 1), held: true)]
    #expect(Set(small.map { "\(PillLayout.rect($0.controls[1], in: $0))" }).count == 1)
}

@Test func theCardHasRoomForEveryNote() {
    for n in [1, 3, 12, 40, 200] {
        let text = String(repeating: "மின்கட்டணத்தை செலுத்து ", count: n)
        let h = NoteText.height(text)
        #expect(h <= PillLayout.tallest - PillLayout.row && h >= 28 + 12, "the X fits")
    }
    // A second line in the row lifts the card, and the X with it.
    let one = PillState(mode: .rest, line: "You asked: how many", note: .init(.answer, "Three."))
    let two = PillState(mode: .rest, line: "You asked: how many people are there in this list and in the other one", note: .init(.answer, "Three."))
    #expect(PillLayout.rect(.close, in: two).minY == PillLayout.rect(.close, in: one).minY + Type.body.line)
    #expect(NoteText.height("Three.") < NoteText.height(String(repeating: "word ", count: 60)))
}

@Test func controlsDoNotTouchAndStayInsideThePanel() {
    let long = String(repeating: "மின்கட்டணத்தை செலுத்து ", count: 60)
    let states = [PillState(mode: .rest), PillState(mode: .paused, taskRuns: true), PillState(mode: .paused),
                  PillState(mode: .asking, question: .init(text: "?", expires: 1), taskRuns: true),
                  PillState(mode: .off), PillState(mode: .rest, note: .init(.answer, "Three.")), PillState(mode: .asking, note: .init(.question, long))]
    for s in states {
        let rects = s.controls.map { PillLayout.rect($0, in: s) }
        for (i, a) in rects.enumerated() {
            #expect(CGRect(origin: .zero, size: PillLayout.panel).contains(a))
            for b in rects[(i + 1)...] { #expect(!a.intersects(b)) }
        }
    }
    let ask = states[3], stop = PillLayout.rect(.stop, in: ask)
    #expect(PillLayout.rect(.no, in: ask).minX < stop.minX, "No is above Stop")
    #expect(PillLayout.rect(.yes, in: ask).maxX < stop.minX, "Yes is not")
}

@Test func longQuestionsUseTheSmallerSize() {
    #expect(Type.large.lines("Send it to Priya?", width: QuestionText.width, .medium) == 1)
    let long = String(repeating: "மின்கட்டணத்தை இப்போது செலுத்தவா? ", count: 7)
    #expect(Type.large.lines(long, width: QuestionText.width, .medium) > 4)
    #expect(Type.body.lines(long, width: QuestionText.width, .medium) <= 8)
}

// MARK: marks and level

@Test func theFiveMarksDifferInEveryState() {
    let modes = PillMode.allCases.filter { $0 != .hidden }
    for a in modes {
        #expect(Marks.pose(a).count == 5)
        for b in modes where a != b {
            let same = zip(Marks.pose(a, level: 0.6, still: true), Marks.pose(b, level: 0.6, still: true)).allSatisfy { $0 == $1 }
            #expect(!same, "\(a) \(b)")
        }
    }
}

@Test func onlyWorkingStatesMove() {
    for m in PillMode.allCases {
        let moves = Marks.pose(m, time: 1, level: 0.6) != Marks.pose(m, time: 1.3, level: 0.6)
        #expect(moves == (m == .hearing || m == .thinking), "\(m)")
    }
    #expect(Marks.pose(.thinking, time: 1, still: true) == Marks.pose(.thinking, time: 1.3, still: true))
    #expect(Marks.ring(age: 0.1).radius < Marks.ring(age: 0.6).radius)
}

@Test func marksArriveAndThenMatchThePose() {
    var m = MarkMotion(.hearing)
    m.go(.asking, at: 10)
    #expect(m.marks(at: 10, level: 0.5, still: false) != Marks.pose(.asking))
    #expect(m.marks(at: 10 + MarkMotion.time, level: 0.5, still: false) == Marks.pose(.asking))
    #expect(m.marks(at: 10, level: 0.5, still: true) == Marks.pose(.asking))
}

@Test func levelRisesAtOnceAndFallsSoftly() {
    var l = LevelMeter()
    l.push(0.1, at: 5)
    let voice = LevelMeter.loudness(0.1)
    #expect(l.value(at: 5) == voice)
    l.push(0, at: 5.05)
    #expect(l.value(at: 5.08) > voice / 2)
    #expect(l.value(at: 5.6) < 0.01)
    l.push(.nan, at: 6); l.push(-1, at: 6); l.push(7, at: 6)
    #expect(l.value(at: 6) == 1)
}

@Test func aSteadyVoiceDoesNotPulseBetweenUpdates() {
    var l = LevelMeter()
    l.push(0.05, at: 1)
    #expect(l.value(at: 1.1) == l.value(at: 1))
}

@Test func ordinarySpeechFillsTheBars() {
    #expect(LevelMeter.loudness(0.001) == 0, "a quiet room is still")
    #expect((0.25...0.6).contains(LevelMeter.loudness(0.02)), "a soft voice")
    #expect((0.65...0.95).contains(LevelMeter.loudness(0.1)), "a normal voice")
}

@Test func textIsReadableOverWhiteAndBlack() {
    func light(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    func contrast(ink: Double, over page: Double) -> Double {
        let slab = 0.067 * Surface.nightShare + page * (1 - Surface.nightShare)
        let text = 0.945 * ink + slab * (1 - ink)
        return (light(text) + 0.05) / (light(slab) + 0.05)
    }
    for page in [0.0, 1.0] {
        #expect(contrast(ink: 0.97, over: page) > 7)
        #expect(contrast(ink: 0.66, over: page) > 4.5)
    }
}

/// The speech model loads for up to eight seconds, and the pill turned a wheel as if nobody heard yet.
@Test func theFirstSecondsShowThatItHearsAlready() {
    for phase in [Phase.off, .idle] {
        var s = SessionSnapshot(phase: phase)
        s.opening = true
        let p = PillState(s, ready: true)
        #expect(p.mode == .hearing, "the bars move with the voice")
        #expect(p.line == "Speak now. Still getting ready." && PillLayout.lines(p) == 1 && !p.isCompact)
        #expect(p.controls == [.grip, .stop] && !p.stopEndsTask, "one click gives up")
        #expect(MenuState(s).title == "Getting ready" && MenuState(s).items.first == .silence)
    }
}

/// The ears send real loudness from the first moment: a quiet room is about 0.004, a voice about 0.06.
@MainActor @Test func theBarsFollowTheVoiceWhileTheModelLoads() async {
    let s = FakeSession(), m = PillModel(session: s)
    var told = 0
    m.changed = { told += 1 }
    func hears(_ level: Float) -> SessionSnapshot { var s = SessionSnapshot(phase: .idle, level: level); s.opening = true; return s }
    func tallest() -> Double { m.motion.marks(at: Mono.now, level: m.meter.value(at: Mono.now), still: false).map(\.h).max()! }
    s.out.send(hears(0.004))
    #expect(await soon { m.state.mode == .hearing })
    try? await Task.sleep(for: .seconds(MarkMotion.time + 0.1))
    let quiet = tallest(), before = told
    s.out.send(hears(0.06))
    #expect(await soon { tallest() > quiet + 6 }, "of a mark that is 28 high")
    s.out.send(hears(0.004))
    #expect(await soon { tallest() < quiet + 2 })
    #expect(told == before && m.state.line == "Speak now. Still getting ready.", "only the bars move")
}

@Test func aTypedRequestDoesNotLookLikeListening() {
    func deaf(_ p: Phase, caption: String = "", started: Double? = nil) -> SessionSnapshot {
        var s = SessionSnapshot(phase: p, caption: caption, startedAt: started)
        s.deaf = true
        return s
    }
    #expect(PillState(deaf(.idle), ready: true).mode == .off && PillState(deaf(.idle), ready: true).controls == [.grip, .start])
    #expect(PillState(deaf(.idle, caption: "Done"), ready: true).line == "Done")
    #expect(PillState(deaf(.idle, caption: "Done"), read: true, ready: true).mode == .off)
    #expect(PillState(deaf(.acting, started: 1)).controls == [.grip, .stop], "a running task can always be stopped")
    #expect(MenuState(deaf(.idle)).title == "Not listening" && MenuState(deaf(.idle)).items == [.listen, .type, .jobs, .ears, .model, .setup, .quit])
    #expect(MenuState(deaf(.acting, started: 1)).items == [.stop, .pause, .listen, .type, .jobs, .ears, .model, .setup, .quit])
}

private func paused(_ caption: String = "", deaf: Bool = false, typesOnly: Bool = false) -> PillState {
    var s = SessionSnapshot(phase: .paused, caption: caption, startedAt: 1)
    s.deaf = deaf
    return PillState(s, typesOnly: typesOnly)
}

/// The pill said only "Paused", and nobody knew why or what to do.
@Test func aPauseSaysWhyAndHowToGoOn() {
    #expect(paused().line == "Paused. Click play to go on.")
    // The loop's own words. Without ears it says "Click play" by itself.
    for words in ["You took over. Say “continue”.", "Paused. Say “continue”.", "You moved the mouse. Going on soon.", "You took over. Click play to go on."] {
        for s in [paused(words), paused(words, deaf: true)] {
            #expect(s.line == words && s.controls.contains(.resume) && PillLayout.lines(s) == 1)
        }
    }
    var talk = SessionSnapshot(phase: .hearing, heard: "she told me", caption: "Paused. Say continue.", startedAt: 1, unsure: true)
    #expect(PillState(talk).line == "Paused. Say continue.", "talk in the room changes nothing")
    talk.unsure = false
    #expect(PillState(talk).line == "she told me")
}

/// It said "Press play" although the work was about to go on by itself.
@Test func aSilentMicrophoneDoesNotAskForAClickThatNobodyNeeds() {
    func silent(_ caption: String) -> PillState {
        var s = SessionSnapshot(phase: .paused, caption: caption, startedAt: 1)
        s.silent = true
        return PillState(s)
    }
    #expect(silent("You moved the mouse. Going on soon.").line == "You moved the mouse. Going on soon.")
    for s in [silent("You took over. Click play to go on."), silent("Paused. Click play to go on."), silent("")] {
        #expect(s.line == "No sound from the microphone. Click play to go on.")
    }
}

@Test func voiceOverHearsWhatNeedsThePerson() {
    var a = Announcer()
    let q = SessionSnapshot.Question(text: "Send?", expires: 9), other = SessionSnapshot.Question(text: "Pay?", expires: 9)
    let working = PillState(.init(phase: .acting, caption: "Opening", startedAt: 1))
    #expect(a.next(working) == nil)
    #expect(a.next(paused("You took the mouse. Say continue.")) == "You took the mouse. Say continue.")
    #expect(a.next(paused("You took the mouse. Say continue.")) == nil, "once")
    #expect(a.next(paused("Going on in a moment.")) == "Going on in a moment.")
    #expect(a.next(working) == nil)
    #expect(a.next(paused("Going on in a moment.")) == "Going on in a moment.", "a new pause")
    #expect(a.next(PillState(.init(phase: .confirming, question: q)))?.hasPrefix("Send?") == true)
    #expect(a.next(PillState(.init(phase: .confirming, question: other)), keys: "⌥H")?.hasSuffix("⌥H gives you the keyboard for it.") == true, "the next question at once")
    #expect(a.next(PillState(.init(phase: .idle, note: .init(.answer, "Three.")))) == "Three.")
    let broken = SessionSnapshot(phase: .failed, problem: "No internet.")
    #expect(a.next(PillState(broken)) == "No internet.")
    #expect(a.next(PillState(broken, read: true)) == nil)
    #expect(a.next(PillState(broken)) == nil, "the words came back under the pointer")
}

/// "13 s left" read as if it would send in 13 seconds.
@Test func theCountdownSaysWhatSilenceMeans() {
    #expect(TimeLeft.words(12.2) == "No in 13 s")
    #expect(TimeLeft.words(-1) == "No in 0 s")
    let q = PillState(.init(phase: .confirming, question: .init(text: "Send?", expires: 9)))
    #expect(q.spoken?.hasSuffix("No answer means no.") == true)
}

/// The microphone gave no sound, and the pill said only "Paused" or repeated the question.
@Test func aSilentMicrophoneIsSaidInEveryState() {
    func silent(_ p: Phase, _ note: SessionSnapshot.Note? = nil, caption: String = "") -> PillState {
        var s = SessionSnapshot(phase: p, caption: caption, question: p == .confirming ? .init(text: "Send?", expires: 9) : nil, startedAt: note == nil ? 1 : nil, note: note)
        s.silent = true
        return PillState(s)
    }
    let pause = silent(.paused, caption: "Paused. Click play to go on."), which = silent(.idle, .init(.question, "Which one?", heard: "save it")), send = silent(.confirming)
    #expect(pause.mode == .paused && pause.line == "No sound from the microphone. Click play to go on.")
    #expect(which.mode == .asking && which.line == "No sound from the microphone. Type your answer.")
    #expect(send.mode == .asking && send.line == "No sound from the microphone. Click Yes or No")
    for s in [pause, which, send] { #expect(PillLayout.lines(s) <= 2 && !s.line.contains("Say")) }
}

/// "Open Setup from the menu bar" sent the person looking for something that one button can do.
@Test func aMissingPermissionHasAButton() {
    for p in Permission.allCases {
        let s = PillState(.init(phase: .failed, problem: p.missing))
        #expect(s.controls.contains(.fix) && !s.line.contains("Setup") && s.line.hasSuffix("is not allowed yet."))
        #expect(s.spoken == p.missing, "VoiceOver hears where Setup is")
        let fix = PillLayout.rect(.fix, in: s), words = PillLayout.margin + PillLayout.height(s)
        #expect(fix.height == PillLayout.round && fix.maxY < words - Type.body.line, "under the words")
    }
}

/// The first of two lines lay under Yes and No.
@Test func aLongHintLiftsYesAndNo() {
    let q = SessionSnapshot.Question(text: "Send?", expires: 9), s = SessionSnapshot(phase: .confirming, question: q)
    let short = PillState(s, hint: "Please say yes again."), long = PillState(s, hint: "I heard only half of it. Please say “yes, send” once more.")
    #expect(PillLayout.lines(short) == 1 && PillLayout.lines(long) == 2)
    for c in [PillControl.yes, .no] {
        #expect(PillLayout.rect(c, in: long).minY == PillLayout.rect(c, in: short).minY + Type.body.line)
        #expect(PillLayout.rect(c, in: long).maxY < PillLayout.margin + PillLayout.height(long))
    }
    #expect(PillLayout.rect(.stop, in: long) == PillLayout.rect(.stop, in: short))
}

/// After Stop only the word "continue" took the task up again, and nobody knew it.
@Test func aStoppedTaskHasAPlayButton() {
    var s = SessionSnapshot(phase: .idle, caption: "Stopped")
    #expect(PillState(s, ready: true).controls == [.grip, .stop] && !MenuState(s).items.contains(.resume), "nothing is left to do")
    s.canGoOn = true
    #expect(PillState(s, ready: true).controls == [.grip, .stop, .resume])
    #expect(PillState(s, read: true, ready: true).controls == [.grip, .stop], "it goes with the words")
    #expect(MenuState(s).items == [.resume, .silence, .type, .jobs, .ears, .model, .setup, .quit])
    s.deaf = true
    #expect(PillState(s, ready: true).controls == [.grip, .start, .resume] && MenuState(s).items.first == .resume)
    s.phase = .hearing; s.deaf = false
    #expect(!PillState(s, ready: true).controls.contains(.resume), "the person is saying something else")
    s = SessionSnapshot(phase: .idle, problem: "The key was not accepted. Check it in Setup."); s.canGoOn = true
    #expect(PillState(s, ready: true).controls.contains(.fix) && !PillState(s, ready: true).controls.contains(.resume), "that comes first")
}
