#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// One evening: new wishes brought back old tasks, a touch of the mouse stopped the work, and the same words were written again and again.

private let save = Action.click(.element(1)), send = Action.click(.element(2))

/// A task that has done one thing, and is paused by a key.
private func paused(_ goal: String = "write a story", _ next: [Action]..., tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let slow = [Action.type("once")] + (1...8).map { .wait(milliseconds: $0) }
    let r = await Rig(FakeBrain(([slow] + next).map { $0.map { .action($0) } }, gap: .milliseconds(120)), tune)
    r.ears.say(goal)
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    r.person.out.send(.touched(.key))
    #expect(await r.until { r.now.phase == .paused })
    return r
}

// MARK: new words and the old task

@Test func aWishInAPauseIsATaskOfItsOwn() async {
    let r = await paused("write a story", [.key("cmd+p"), .done("Closed")])
    r.brain.forUs.value = true
    r.ears.say("close this app")
    #expect(await r.until { r.idle && r.now.caption == "Closed" }, "\(r.now.phase) \(r.now.caption)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == "close this app" && !last.history.contains { $0.who == .user || $0.who == .hands }, "\(last)")
    // What was done stays as background.
    #expect(last.history.contains { $0.who == .note && $0.text.contains("write a story") && $0.text.contains("type \"once\"") && $0.text.contains("It is over") })
    #expect(r.gate.seen.value.last!.context.goal == "close this app", "the old goal must not lend its permissions")
    #expect(r.motor.did.value.count { $0 == .type("once") } == 1)
    await r.loop.shutdown()
}

@Test(arguments: ["close this app", "open mail"]) func aWishDuringATaskEndsTheTask(_ words: String) async {
    let r = await Rig(FakeBrain([.type("once"), .wait(milliseconds: 1), .wait(milliseconds: 2), .type("twice"), .type("more")], [.done("ok")], gap: .milliseconds(150)))
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    r.ears.say(words)
    #expect(await r.until { r.idle && r.now.startedAt == nil })
    await r.rest(400)
    #expect(!r.motor.did.value.contains(.type("twice")) && r.idle)
    if words == "open mail" { #expect(r.motor.did.value.last == .openApp("Mail") && r.brain.requests.value.count == 1) }
    else { #expect(r.brain.requests.value.last!.goal == words) }
    await r.loop.shutdown()
}

@Test(arguments: ["continue", "please continue", "okay go on", "keep going please", "you can continue", "mach weiter", "sigue", "vas-y", "продолжай", "தொடர்ந்து பண்ணு", "继续", "続けてください", "जारी रखो", "أكمل"])
func wordsForGoingOnAddNothing(_ words: String) async {
    let r = await paused("write a story", [.done("ok")])
    r.ears.say(words)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == "write a story" && !last.history.contains { $0.who == .user } && last.history.contains(Turn(.hands, "type \"once\"")))
    await r.loop.shutdown()
}

@Test(arguments: ["no, the blue one", "in English please", "and a short one"]) func aCorrectionInAPauseStaysWithTheTask(_ words: String) async {
    let r = await paused("write a story", [.type("more"), .done("ok")])
    r.brain.forUs.value = true
    r.gate.needs.value = "write"
    r.ears.say(words)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == "write a story" && last.history.last { $0.who == .user }?.text == words && r.motor.did.value.last == .type("more"))
    await r.loop.shutdown()
}

/// Nobody can tell from the words. The brain is told, and the gate allows only what both readings allow.
@Test(arguments: ["the garden wants some water", "add a title and make it bigger"]) func wordsThatMayBeAWishGetNoPermissionFromTheOldGoal(_ words: String) async {
    let r = await paused("write a story", [.type("more"), .done("ok")])
    r.brain.forUs.value = true
    r.gate.needs.value = "write"
    r.ears.say(words)
    #expect(await r.until { r.now.question?.text == "Type this?" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.history.contains { $0.who == .note && $0.text.contains("may be a new wish") } && last.history.last == Turn(.user, words))
    if let q = r.now.question { r.loop.answer(false, to: q.id) }
    #expect(await r.until { r.idle })
    #expect(!r.motor.did.value.contains(.type("more")))
    await r.loop.shutdown()
}

/// "Scroll down" can be help for the task that runs. In a pause it is all that is wanted.
@Test func aSmallStepDoesNotEndARunningTask() async {
    let r = await Rig(FakeBrain([.type("once"), .wait(milliseconds: 1), .wait(milliseconds: 2)], [.done("ok")], gap: .milliseconds(120)))
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    r.ears.say("scroll down")
    #expect(await r.until { r.brain.requests.value.count == 2 })
    #expect(r.brain.requests.value[1].goal == "write a story" && r.brain.requests.value[1].history.last { $0.who == .user }?.text == "scroll down")
    await r.loop.shutdown()
    let q = await paused("write a story", [.done("no")])
    q.ears.say("scroll down")
    #expect(await q.until { q.idle && q.motor.did.value.last == .scroll(.down, amount: 3, at: nil) })
    #expect(q.brain.requests.value.count == 1)
    await q.loop.shutdown()
}

/// Paused before anything was done: the app of the old goal is not opened for the new words.
@Test func theAppOfTheOldGoalIsNotOpenedForNewWords() async {
    let r = await Rig(FakeBrain([.done("ok")]))
    r.brain.forUs.value = true
    r.map.frontDelay.value = .milliseconds(80)
    r.loop.submit("open TextEdit and write")
    await r.rest(30)
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    r.map.frontDelay.value = .zero
    r.ears.say("the garden wants some water")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

/// "Which file?" is waiting: other words are the answer, and a wish may be one.
@Test func anAnswerIsNoNewWish() async {
    let r = await Rig(FakeBrain([.ask("Where?")], [.done("ok")]))
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Where?" && r.idle })
    r.ears.say("open mail")
    #expect(await r.until { r.now.caption == "ok" })
    let last = r.brain.requests.value.last!
    #expect(last.goal == "write a story" && last.history.last == Turn(.user, "open mail") && last.history.contains { $0.text.contains("may be a new wish") })
    await r.loop.shutdown()
}

// MARK: the person's mouse

/// The first action waits for a moment, and that is all.
@Test func aNudgeOnlyHoldsTheNextAction() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(60))) { $0.nudgeSeconds = 0.4 }
    r.ears.say("save it")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    let t = Mono.now
    r.person.out.send(.touched(.move(20)))
    #expect(await r.until { r.motor.did.value == [save] && Mono.ms(since: t) > 380 }, "\(r.now)")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.brain.requests.value.count == 1 && r.now.problem == nil)
    await r.loop.shutdown()
}

/// Nothing is being done, so there is nothing to stop. We wait until the hand has rested.
@Test func aLongMoveWhileTheBrainThinksNeedsNoWord() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(60))) { $0.restSeconds = 1 }
    r.ears.say("save it")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.person.out.send(.touched(.move(300)))
    #expect(await r.until { r.now.caption == "You moved the mouse. Going on soon." }, "\(r.now)")
    for _ in 0..<5 { await r.rest(100); r.person.out.send(.touched(.move(900))) }
    #expect(r.motor.did.value.isEmpty, "it must wait as long as the hand moves")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.brain.requests.value.count == 1 && r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func aLongMoveEndsWhatIsBeingDoneAndTheWorkGoesOnByItself() async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 0.3 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(.move(80)))
    #expect(await r.until { r.motor.halted.value && r.now.phase == .paused })
    #expect(r.now.caption == "You moved the mouse. Going on soon.")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(r.motor.did.value.isEmpty && last.goal == "write a story" && last.history.contains { $0.text.contains("cut short") })
    await r.loop.shutdown()
}

/// A click, or a key for a text field, after the move: now it is theirs until they say so.
@Test(arguments: [UserInputEvent.touched(.click), .touched(.key), .tookOver]) func aRealTakeoverWaitsForAWord(_ e: UserInputEvent) async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 0.2 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(.move(80)))
    #expect(await r.until { r.now.phase == .paused })
    r.person.out.send(e)
    #expect(await r.until { r.now.caption == "You took over. Say “continue”." }, "\(r.now)")
    await r.rest(500)
    #expect(r.now.phase == .paused && r.motor.halted.value && r.brain.requests.value.count == 1)
    r.ears.say("continue")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    await r.loop.shutdown()
}

/// Three fingers on a trackpad bring another app to the front. Nobody saw a click.
@Test func inAnotherAppTheWorkDoesNotGoOnByItself() async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 0.3 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(.move(80)))
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(100)
    r.map.bundle.value = "app.reader"
    #expect(await r.until { r.now.caption == "You took over. Say “continue”." }, "\(r.now)")
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// Words said while the hand rests decide first, and Stop is Stop.
@Test func theWorkDoesNotGoOnOverTheWordsOfThePerson() async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 0.2 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(.move(80)))
    #expect(await r.until { r.now.phase == .paused })
    let u = r.ears.begin(); r.ears.partial(u, "close this", quiet: 0)
    await r.rest(500)
    #expect(r.brain.requests.value.count == 1)
    r.loop.stopNow()
    await r.rest(500)
    #expect(r.idle && r.brain.requests.value.count == 1 && r.motor.halted.value)
    await r.loop.shutdown()
}

@Test func thePillSaysWhyItPausedAndHowItGoesOn() async {
    for deaf in [false, true] {
        let r = await Rig(FakeBrain([.wait(milliseconds: 1), .wait(milliseconds: 2)], gap: .milliseconds(300)), deaf: deaf)
        let how = deaf ? "Click play to go on." : "Say “continue”."
        r.loop.submit("write a story")
        #expect(await r.until { r.motor.did.value.count == 1 })
        r.loop.pause()
        #expect(await r.until { r.now.phase == .paused })
        #expect(r.now.caption == "Paused. " + how)
        r.loop.resume()
        #expect(await r.until { r.motor.did.value.count > 1 && r.now.phase != .paused })
        r.person.out.send(.touched(.click))
        await r.rest(60)
        r.person.out.send(.touched(.click))
        #expect(await r.until { r.now.phase == .paused })
        #expect(r.now.caption == "You took over. " + how && r.now.caption.count <= 40)
        if !deaf {
            r.ears.out.send(.failed("The microphone is gone."))
            #expect(await r.until { r.now.caption == "You took over. Click play to go on." }, "\(r.now)")
        }
        await r.loop.shutdown()
    }
}

// MARK: words that an app does not show

private let note = "Happy birthday, dear friend."

/// Something else on the screen changes with each step.
private func counts(_ r: Rig) {
    let n = Box(0)
    r.motor.after.value = { [map = r.map] _ in n.with { $0 += 1 }; map.elements.with { $0[2].value = "step \(n.value)" } }
}

/// A note in a drawing: the list has the same controls before and after.
@Test func wordsThatCannotBeReadBackAreNotWrittenAgain() async {
    let round: [Action] = [save, .key("cmd+a"), .type(note), .key("esc")]
    let r = await Rig(FakeBrain([.type(note)], round, round, round, [.done("ok")]))
    r.loop.submit("write a birthday note")
    #expect(await r.until { r.idle && !r.motor.did.value.isEmpty })
    #expect(r.motor.did.value.count { $0 == .type(note) } == 1 && r.brain.checks.value == 1, "\(r.motor.did.value)")
    let told = r.brain.requests.value[1].history.last!.text
    #expect(told.contains("cannot show the text") && told.contains("do not write it there again"), "\(told)")
    await r.loop.shutdown()
}

/// It is really not there: the brain may write it once more.
@Test func whatIsNotThereIsWrittenOnceMore() async {
    let r = await Rig(FakeBrain([.type(note)], [.type(note)], [save, .type(note)], [.done("ok")]))
    r.brain.verdict.value = .notYet("the note is empty")
    counts(r)
    r.loop.submit("write a birthday note")
    #expect(await r.until { r.motor.did.value.count { $0 == .type(note) } == 2 })
    #expect(r.brain.checks.value == 1)
    await r.loop.shutdown()
}

/// Said to be written many times, short words in a table, and words that the list shows.
@Test func wordsThatAreWrittenOftenOnPurposeAreNotQuestioned() async {
    for (goal, text) in [("write it 3 times", note), ("write it in every row", note), ("make a table", "10")] {
        let r = await Rig(FakeBrain([.type(text)], [save, .type(text)], [.done("ok")]))
        counts(r)
        r.loop.submit(goal)
        #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(goal) \(r.now)")
        #expect(r.motor.did.value.count { $0 == .type(text) } == 2 && r.brain.checks.value == 0, "\(goal)")
        await r.loop.shutdown()
    }
    let r = await Rig(FakeBrain([.type(note)], [.done("ok")]))
    r.motor.after.value = { [map = r.map] _ in map.elements.with { $0[2].value = note } }
    r.loop.submit("write a birthday note")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(!r.brain.requests.value.last!.history.contains { $0.text.contains("cannot show") })
    await r.loop.shutdown()
}

// MARK: the place of a question

@Test func aQuestionKnowsWhereItsButtonIs() async {
    let r = await Rig(FakeBrain([send, .done("ok")])), frame = CGRect(x: 20, y: 0, width: 10, height: 10)
    r.loop.submit("send the thing")
    #expect(await r.until { r.now.question != nil })
    #expect(r.now.question?.place == frame)
    r.map.elements.with { $0[1].frame.origin.y = 50 }
    #expect(await r.until { r.now.question?.place == frame.offsetBy(dx: 0, dy: 50) })
    r.map.elements.with { $0[1].label = "Delete all" }
    #expect(await r.until { r.now.question != nil && r.now.question?.place == nil })
    await r.loop.shutdown()
}

@Test(arguments: [Action.key("return"), .key("cmd+w")]) func aQuestionAboutAKeyHasNoPlace(_ a: Action) async {
    let r = await Rig(FakeBrain([a, .done("ok")]))
    r.map.focus.value = UIElement(id: 2, role: "button", label: "Send", frame: CGRect(x: 20, y: 0, width: 10, height: 10))
    r.loop.submit("do the thing")
    #expect(await r.until { r.now.question != nil })
    #expect(r.now.question?.place == nil)
    await r.loop.shutdown()
}

// MARK: closing a window

private let closes = Action.key("cmd+w")

/// Ends when the window was closed or a question about it is open.
private func asksToClose(_ r: Rig, _ times: Int = 1) async -> Bool {
    #expect(await r.until { r.now.question != nil || r.motor.did.value.count { $0 == closes } == times }, "\(r.now)")
    return r.now.question != nil
}

@Test func aWishToCloseAWindowNeedsNoQuestion() async {
    let r = await Rig(FakeBrain([closes], [.done("ok")]))
    r.loop.submit("shut this window")
    #expect(!(await asksToClose(r)))
    await r.loop.shutdown()
}

/// After a pause another window can be in front.
@Test func aWishToCloseAWindowDoesNotCountForAnotherOne() async {
    for (goal, app, title, asks) in [("shut this window", "app.reader", "Doc", true), ("shut this window", "app.notes", "Diary", true),
                                     ("shut this window", "app.notes", "Doc", false), ("shut Notes", "app.notes", "Diary", false)] {
        let r = await paused(goal, [closes])
        r.map.bundle.value = app; r.map.title.value = title
        r.loop.resume()
        #expect(await asksToClose(r) == asks, "\(goal) \(app) \(title)")
        await r.loop.shutdown()
    }
}

/// Said in the pause, it is about the window that is in front then.
@Test func aWishToCloseSaidInAPauseIsAboutTheWindowInFront() async {
    let r = await paused("write a story", [closes], [closes])
    r.map.bundle.value = "app.reader"
    r.motor.after.value = { [map = r.map] in if $0 == closes { map.bundle.value = "app.terminal" } }
    r.loop.submit("shut this bigger window")
    #expect(!(await asksToClose(r)))
    // What was behind it was not meant.
    #expect(await r.until { r.now.question != nil })
    #expect(r.motor.did.value.count { $0 == closes } == 1)
    await r.loop.shutdown()
}

/// "This window" is one window, and not the app.
@Test(arguments: [("shut this window", closes, true), ("shut all windows", closes, false), ("shut Notes", closes, false), ("shut this window", .key("cmd+q"), true), ("shut this app", .key("cmd+q"), false)])
func aWishToCloseIsAsLargeAsItsWords(_ goal: String, _ second: Action, _ asks: Bool) async {
    let r = await Rig(FakeBrain([closes], [second], [.done("ok")]))
    r.map.bundle.value = "app.notes"
    r.loop.submit(goal)
    #expect(await r.until { r.now.question != nil || (r.now.phase == .idle && r.motor.did.value.count == 2) }, "\(r.now)")
    #expect((r.now.question != nil) == asks && r.motor.did.value.first == closes)
    await r.loop.shutdown()
}

@Test func aWindowThatTheTaskOpenedMayBeClosed() async {
    let r = await Rig(FakeBrain([.openApp("Reader")], [closes], [.done("ok")]))
    r.motor.after.value = { [map = r.map] in if $0 == .openApp("Reader") { map.bundle.value = "app.reader" } }
    r.loop.submit("look it up and shut the reader")
    #expect(!(await asksToClose(r)))
    await r.loop.shutdown()
}

/// "Shut this app and open Notes" closes what was there before, and never Notes.
@Test(arguments: [("shut this app and open Notes", true), ("open Notes and shut this app", false)])
func whatWasOpenedAfterTheClosingStaysOpen(_ goal: String, _ asks: Bool) async {
    let r = await Rig(FakeBrain([.openApp("Notes")], [.key("cmd+q")], [.done("ok")]))
    r.map.bundle.value = "app.reader"
    r.motor.after.value = { [map = r.map] in if $0 == .openApp("Notes") { map.bundle.value = "app.notes" } }
    r.loop.submit(goal)
    #expect(await r.until { r.now.question != nil || r.motor.did.value.contains(.key("cmd+q")) }, "\(r.now)")
    #expect((r.now.question != nil) == asks, "\(r.now)")
    await r.loop.shutdown()
}

// MARK: noises and talk over a task

@Test func aNoiseOverATaskIsNotJudged() async {
    let r = await Rig(FakeBrain((1...40).map { .wait(milliseconds: $0) }, gap: .milliseconds(20)))
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.count > 1 })
    r.ears.say("she", for: 0.15)
    await r.rest(60)
    let n = r.motor.did.value.count
    #expect(await r.until { r.motor.did.value.count > n + 2 })
    #expect(r.brain.judged.value.isEmpty && r.now.phase != .hearing)
    // A word takes longer.
    r.ears.say("she", for: 0.3)
    #expect(await r.until { r.brain.judged.value.count == 1 })
    await r.loop.shutdown()
}

/// Words that we know count, however short they are.
@Test(arguments: ["stop", "no", "falsch", "vera", "pause"]) func aShortWordThatWeKnowCounts(_ word: String) async {
    let r = await Rig(FakeBrain((1...60).map { .wait(milliseconds: $0) }, gap: .milliseconds(20)))
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.count > 1 })
    r.ears.say(word, for: 0.1)
    #expect(await r.until { ["stop", "no"].contains(word) ? r.idle : word == "pause" ? r.now.phase == .paused : r.brain.requests.value.count == 2 }, "\(r.now)")
    #expect(r.brain.judged.value.isEmpty)
    await r.loop.shutdown()
}

/// "Two" can be the answer to our question.
@Test func aShortAnswerCounts() async {
    let r = await Rig(FakeBrain([.ask("Which one?")], [.done("ok")]))
    r.brain.forUs.value = true
    r.ears.say("open the thing")
    #expect(await r.until { r.now.note != nil })
    r.ears.say("she", for: 0.1)
    #expect(await r.until { r.brain.requests.value.last?.history.last?.text == "she" })
    await r.loop.shutdown()
}

@Test func aSlowAnswerAboutTalkDoesNotHoldTheHands() async {
    let r = await Rig(FakeBrain((1...300).map { .type("line \($0)") }, gap: .milliseconds(20))) { $0.doubtSeconds = 0.4 }
    r.brain.judging.value = .seconds(30); r.brain.forUs.value = true
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.count > 1 })
    r.ears.say("she told me that")
    #expect(await r.until { r.now.caption == "Listening to you first." }, "\(r.now)")
    let n = r.motor.did.value.count
    #expect(await r.until { r.motor.did.value.count > n + 2 }, "\(r.now)")
    #expect(r.brain.requests.value.count == 1 && r.now.caption != "Listening to you first.")
    await r.loop.shutdown()
}

// MARK: a pause takes no time and no money

@Test func thePauseDoesNotCountAsWork() async {
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), .wait(milliseconds: 2)], [.ask("Which one?")], [.done("ok")], gap: .milliseconds(150))) { $0.maxSeconds = 1 }
    r.loop.submit("write a story")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(1100)
    r.loop.resume()
    #expect(await r.until { r.now.note != nil }, "\(r.now)")
    await r.rest(1100)
    r.loop.submit("the blue one")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

/// "Open Mail and…" begins with a first step before the sentence is over.
@Test func eachTaskHasItsOwnMoney() async {
    let tasks = Box(0), ears = FakeEars(), brain = FakeBrain([.done("ok")])
    var parts = Parts(eyes: FakeEyes(), map: FakeMap(), motor: FakeMotor(), person: FakePerson(), ears: ears, brain: brain, reflex: FakeReflex(), gate: FakeGate())
    parts.newTask = { tasks.with { $0 += 1 } }
    let loop = HandsLoop(parts: parts)
    await loop.start()
    for i in 1...3 {
        let u = ears.begin()
        ears.partial(u, "open mail and"); ears.partial(u, "open mail and write a letter"); ears.final(u, "open mail and write a letter")
        let end = Mono.now + 2
        while Mono.now < end, brain.requests.value.isEmpty || loop.state.phase != .idle || loop.state.caption != "ok" { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(tasks.value == i)
        await Task { try? await Task.sleep(for: .milliseconds(50)) }.value
        brain.requests.value = []
    }
    await loop.shutdown()
}

// MARK: a microphone without sound

@Test func aLostMicrophoneShowsWhileTheTaskWaitsForThePerson() async {
    let lost = "The microphone gives no sound."
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), .wait(milliseconds: 2)], [.ask("Which one?")], gap: .milliseconds(150))) { $0.noticeSeconds = 0.05 }
    r.loop.submit("write a story")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    r.ears.out.send(.notice(lost))
    #expect(await r.until { r.now.silent && r.now.caption == "Paused. Click play to go on." }, "\(r.now)")
    r.ears.out.send(.level(0.1))
    #expect(await r.until { !r.now.silent && r.now.caption == "Paused. Say “continue”." }, "\(r.now)")
    r.loop.resume()
    #expect(await r.until { r.now.note != nil })
    await r.rest(250)
    r.ears.out.send(.notice(lost))
    #expect(await r.until { r.now.silent && r.now.note?.text == "Which one?" }, "\(r.now)")
    await r.loop.shutdown()
}

// MARK: log

@Test func smallWordsDoNotPointBack() {
    #expect(!Words.pointsBack("change the font to Menlo") && Words.pointsBack("zamknij to") && Words.pointsBack("close it"))
}

/// Other tests write to the log too, so the numbers here are rare ones.
@Test func theLogTellsWhyItPausedAndWhatNewWordsWere() async {
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), .type("a long text")], [.done("ok")]), motorDelay: .milliseconds(200)) { $0.restSeconds = 0.2 }
    func has(_ name: String, _ tag: String, _ number: String, _ n: Double) -> Bool { Trace.shared.all().contains { $0.name == name && $0.tag == tag && $0.numbers[number] == n } }
    r.loop.submit("write a story")
    await r.rest(80)
    r.person.out.send(.touched(.move(17.2)))
    #expect(await r.until { has("nudge", "", "points", 17) })
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(20)
    r.person.out.send(.touched(.move(7777)))
    #expect(await r.until { has("cut", "takeover move", "points", 7777) })
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(Trace.shared.all().contains { $0.name == "continue" && $0.tag == "itself" })
    let q = await paused("write a story", [.done("ok")])
    let words = "zebra " + Array(repeating: "bigger", count: 40).joined(separator: " ")
    q.brain.forUs.value = true
    q.ears.say(words)
    #expect(await q.until { has("words", "wish", "words", 41) && q.idle })
    #expect(Trace.shared.all().contains { $0.name == "task" && $0.tag == "replaced" } && Trace.shared.all().contains { $0.name == "cut" && $0.tag == "takeover key" })
    #expect(!Trace.shared.all().contains { ($0.name + $0.tag).contains("zebra") })
    await r.loop.shutdown(); await q.loop.shutdown()
}
