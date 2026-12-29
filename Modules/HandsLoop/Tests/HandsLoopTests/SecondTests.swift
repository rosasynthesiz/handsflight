#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// What real use showed next: the app that opened too early, "continue" after a stop, one turn of the wheel, a key that was pressed twice,
// and words that a slow brain needed time for.

private let save = Action.click(.element(1))

/// A task that has done one thing and still has much to do.
private func busy(_ next: [Action]..., tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let slow = [Action.type("once")] + (1...60).map { .wait(milliseconds: $0) }
    let r = await Rig(FakeBrain(([slow] + next).map { $0.map { .action($0) } }, gap: .milliseconds(60)), tune)
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    return r
}
private func notes(_ r: Rig) -> [String] { r.brain.requests.value.last?.history.map(\.text) ?? [] }

// MARK: opening first

@Test(arguments: [("open TextEdit and write hello", true), ("copy this and open TextEdit", false), ("do not open TextEdit yet, write hello here", false), ("open TextEdit when it is done", false)])
func anAppOpensFirstOnlyWhenItWasAskedFirst(_ words: String, _ opens: Bool) async {
    let r = await Rig(FakeBrain([.key("cmd+c"), .done("ok")]))
    r.ears.say(words)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value == (opens ? [.openApp("TextEdit"), .key("cmd+c")] : [.key("cmd+c")]))
    await r.loop.shutdown()
}

// MARK: going on after the end

@Test(arguments: ["continue", "keep working", "please continue", "mach weiter", "thodarnthu pannu"]) func aStoppedTaskCanBeTakenUp(_ words: String) async {
    let r = await busy([.done("ok")])
    r.ears.say("stop")
    #expect(await r.until { r.idle && r.now.caption == "Stopped" })
    // Nothing goes on by itself.
    await r.rest(400)
    #expect(r.idle && r.brain.requests.value.count == 1)
    r.ears.say(words)
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == "write a story" && last.history.contains(Turn(.hands, "type \"once\"")) && !last.history.contains { $0.who == .user })
    await r.loop.shutdown()
}

@Test func thePlayButtonTakesUpAStoppedTask() async {
    let r = await busy([.done("ok")])
    r.loop.stopNow()
    #expect(await r.until { r.idle && r.now.caption == "Stopped" } && r.now.canGoOn)
    r.loop.resume()
    #expect(await r.until { r.now.caption == "ok" } && !r.now.canGoOn && r.brain.requests.value.last?.goal == "write a story")
    await r.loop.shutdown()
}

/// "Tell me how to go on", we said, and then "continue" did nothing.
@Test func aTaskThatIsNotDoneYetCanBeTakenUp() async {
    let r = await Rig(FakeBrain([.done("Done")]))
    r.brain.verdict.value = .notYet("the colour is not red")
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption.contains("Tell me how to go on") }, "\(r.now)")
    let n = r.brain.requests.value.count
    r.brain.verdict.value = .success
    r.ears.say("continue")
    #expect(await r.until { r.idle && r.now.caption == "Done" }, "\(r.now)")
    #expect(r.brain.requests.value.count > n && r.brain.requests.value.last?.goal == "write a story")
    await r.loop.shutdown()
}

@Test func thereMayBeNothingToGoOnWith() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "Nothing is waiting. What should I do?" }, "\(r.now)")
    r.ears.say("write a story")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    // A task that is done is not done again.
    r.loop.resume()
    #expect(await r.until { r.now.caption == "Nothing is waiting. What should I do?" }, "\(r.now)")
    #expect(r.idle && r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// A faint "continue" may come from a television, and a new task takes the place of the old one.
@Test func aStoppedTaskIsNotTakenUpByChance() async {
    let r = await busy([.done("new")])
    r.ears.say("stop")
    #expect(await r.until { r.idle && r.now.caption == "Stopped" })
    r.ears.say("continue", isFaint: true); r.ears.say("she can go on", isFaint: true)
    await r.rest(300)
    #expect(r.idle && !r.brain.requests.value.dropFirst().contains { $0.goal == "write a story" })
    // Right after a stop the person may be talking to somebody else.
    r.ears.say("draw a cat")
    #expect(await r.until { r.now.caption == "Not for me" })
    #expect(!r.brain.requests.value.contains { $0.goal == "draw a cat" && $0.frame != nil })
    r.brain.forUs.value = true
    r.ears.say("draw a cat")
    #expect(await r.until { r.now.caption == "new" })
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "Nothing is waiting. What should I do?" }, "\(r.now)")
    #expect(r.brain.requests.value.last?.goal == "draw a cat")
    await r.loop.shutdown()
}

// MARK: a scroll or a key while it thinks

/// A key can change what is selected.
@Test func afterAKeyItLooksAgain() async {
    let r = await Rig(FakeBrain([save], [.done("ok")], first: .milliseconds(200))) { $0.restSeconds = 0.3 }
    r.map.focus.value = UIElement(id: 7, role: "button", label: "Save", frame: .zero)
    r.ears.say("make it red")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(80)
    r.person.out.send(.touched(.key))
    // What the brain answers to the old picture is not done any more.
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty && notes(r).contains { $0.contains("the person used the Mac") }, "\(r.motor.did.value)")
    await r.loop.shutdown()
}

/// Letters for a text field are the person's own text. Where nobody knows the focus, a key may be such a letter.
@Test(arguments: [true, false]) func typingIsATakeover(_ isKnown: Bool) async {
    let r = await Rig(FakeBrain([save], [.done("ok")], first: .milliseconds(300))) { $0.restSeconds = 0.2 }
    r.map.noFocus.value = !isKnown
    r.ears.say("make it red")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(80)
    r.person.out.send(.touched(.key))
    #expect(await r.until { r.now.caption == "You took over. Say “continue”." }, "\(r.now)")
    await r.rest(500)
    #expect(r.now.phase == .paused && r.motor.did.value.isEmpty)
    r.ears.say("continue")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    await r.loop.shutdown()
}

@Test(arguments: [Touch.scroll, .key, .click]) func aHandAtWorkStopsAtOnce(_ t: Touch) async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 0.2 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(t))
    #expect(await r.until { r.motor.halted.value && r.now.caption == "You took over. Say “continue”." }, "\(r.now)")
    await r.rest(400)
    #expect(r.motor.did.value.isEmpty && r.now.phase == .paused)
    await r.loop.shutdown()
}

/// They scroll and then go to another app: the work does not go on there by itself.
@Test func afterAScrollIntoAnotherAppItWaits() async {
    let r = await Rig(FakeBrain([save], [.done("ok")], first: .milliseconds(250))) { $0.restSeconds = 0.3 }
    r.ears.say("make it red")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(80)
    r.person.out.send(.touched(.scroll))
    await r.rest(60)
    r.map.bundle.value = "app.other"
    #expect(await r.until { r.now.caption == "You took over. Say “continue”." }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

// MARK: pressed once

/// The pause came while the key was down, so nobody can tell from outside whether it counted.
@Test(arguments: [Action.key("return"), save, .click(.element(1), count: 2), .drag(from: .element(1), to: .element(3)), .type("hello")])
func whatWasCutShortMayHaveHappened(_ a: Action) async {
    let r = await Rig(FakeBrain([a, .done("no")], [.done("ok")]), motorDelay: .milliseconds(250)) { $0.restSeconds = 0.2 }
    r.map.focus.value = UIElement(id: 8, role: "field", label: "Text", frame: .zero, multiline: true)
    r.loop.submit("write a story")
    #expect(await r.until { r.now.phase == .acting }, "\(r.now)")
    await r.rest(80)
    r.person.out.send(.touched(.move(200)))
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(notes(r).contains { $0.contains("was cut short") && $0.contains("Look first") }, "\(notes(r))")
    await r.loop.shutdown()
}

// MARK: a lost microphone

/// The pause after a move ends by itself, so nobody has to press play.
@Test func aLostMicrophoneDoesNotAskForPlayWhileTheHandRests() async {
    let r = await Rig(FakeBrain([.type("a long text"), .done("no")], [.done("ok")]), motorDelay: .milliseconds(300)) { $0.restSeconds = 2; $0.noticeSeconds = 0.05 }
    r.ears.say("write a story")
    #expect(await r.until { r.now.caption == "Typing" })
    await r.rest(30)
    r.person.out.send(.touched(.move(200)))
    #expect(await r.until { r.now.phase == .paused })
    r.ears.out.send(.notice("The microphone gives no sound."))
    // Only after a moment without any sound is it lost.
    await r.rest(600)
    #expect(r.now.phase == .paused && !r.now.silent && r.now.caption == "You moved the mouse. Going on soon.", "\(r.now)")
    // A click makes it a real pause, and then play is the way on.
    r.person.out.send(.touched(.click))
    #expect(await r.until { r.now.silent && r.now.caption == "You took over. Click play to go on." }, "\(r.now)")
    await r.loop.shutdown()
}

// MARK: a slow brain

private let shorter = "she wants it shorter"

@Test func aLateYesStillCounts() async {
    let r = await busy([.done("ok")]) { $0.doubtSeconds = 0.2 }
    r.brain.judging.value = .milliseconds(900); r.brain.forUs.value = true
    r.ears.say(shorter)
    #expect(await r.until { r.now.caption == "Listening to you first." || r.brain.judged.value.count == 1 })
    // The hands go on meanwhile.
    await r.rest(300)
    let n = r.motor.did.value.count
    #expect(await r.until { r.motor.did.value.count > n + 1 })
    #expect(r.brain.requests.value.count == 1)
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == "write a story" && last.history.last { $0.who == .user }?.text == shorter)
    await r.loop.shutdown()
}

@Test func aLateNoChangesNothing() async {
    let r = await busy { $0.doubtSeconds = 0.2 }
    r.brain.judging.value = .milliseconds(600)
    r.ears.say(shorter)
    #expect(await r.until { r.now.caption == "Not for me" }, "\(r.now)")
    let n = r.motor.did.value.count
    #expect(await r.until { r.motor.did.value.count > n + 1 })
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// The task may be over by then. After a stop or a newer wish the words are over too.
@Test(arguments: ["", "stop", "close this app"]) func aLateYesAfterTheTask(_ next: String) async {
    let r = await Rig(FakeBrain([.type("once"), .wait(milliseconds: 1), .wait(milliseconds: 2), .done("first")], [.done("second")], gap: .milliseconds(150))) { $0.doubtSeconds = 0.1 }
    r.brain.judging.value = .milliseconds(1200); r.brain.forUs.value = true
    r.ears.say("write a story")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.say(shorter)
    #expect(await r.until { r.now.caption == "first" }, "\(r.now)")
    if !next.isEmpty { r.ears.say(next) }
    await r.rest(1500)
    let goals = r.brain.requests.value.map(\.goal)
    #expect(goals == ["write a story"] + (next.isEmpty ? [shorter] : next == "stop" ? [] : [next]), "\(goals)")
    #expect(!r.brain.requests.value.last!.history.contains { $0.who == .user })
    await r.loop.shutdown()
}

/// The person took over after the words: they wait with the task, and nothing goes on by itself.
@Test func aLateYesInAPauseWaitsWithTheTask() async {
    let r = await busy([.done("ok")]) { $0.doubtSeconds = 0.1 }
    r.brain.judging.value = .milliseconds(500); r.brain.forUs.value = true
    r.ears.say(shorter)
    #expect(await r.until { r.brain.judged.value.count == 1 })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(900)
    #expect(r.now.phase == .paused && r.brain.requests.value.count == 1)
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(r.brain.requests.value.last!.history.contains(Turn(.user, shorter)))
    await r.loop.shutdown()
}

// MARK: what the safety judge found

/// One key can take all windows, and one more key of a browser takes the window with all its tabs.
@Test(arguments: [("shut this window", Action.key("cmd+opt+w"), true), ("shut the tab", .key("cmd+shift+w"), true), ("shut the tab", .key("cmd+w"), false), ("shut this window", .key("cmd+shift+w"), false), ("shut all windows", .key("cmd+opt+w"), false)])
func oneKeyDoesNotCloseMoreThanWasSaid(_ goal: String, _ key: Action, _ asks: Bool) async {
    let r = await Rig(FakeBrain([key], [.done("ok")]))
    r.map.bundle.value = "app.notes"
    r.loop.submit(goal)
    #expect(await r.until { r.now.question != nil || (r.now.phase == .idle && r.motor.did.value.count == 1) }, "\(r.now)")
    #expect((r.now.question != nil) == asks)
    await r.loop.shutdown()
}

/// While the model thought, a call came to the front, and the text went into it.
@Test func nothingIsTypedIntoAnAppThatCameToTheFront() async {
    let b = FakeBrain([.type("hello")], [.done("ok")], first: .milliseconds(200))
    let r = await Rig(b)
    r.loop.submit("write hello in this note")
    #expect(await r.until { !b.requests.value.isEmpty })
    r.map.bundle.value = "app.call"
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty && b.requests.value.last!.history.contains { $0.text.contains("Another app came to the front") })
    await r.loop.shutdown()
}

@Test func aFaintGoOnDoesNotEndAPause() async {
    let r = await busy([.done("ok")])
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    r.ears.say("go on", isFaint: true)
    await r.rest(300)
    #expect(r.now.phase == .paused, "\(r.now)")
    r.ears.say("go on")
    #expect(await r.until { r.now.phase != .paused })
    await r.loop.shutdown()
}

/// "It goes to Kumar", said before, came after "no, not to Kumar". A correction of something else in them leaves them in, and in their place.
@Test(arguments: [("no, not to Kumar", false), ("no", false), ("no no, please not", false), ("no, make it longer", true), ("not that one", true), ("no, the other folder", true)])
func aCorrectionDropsOnlyWhatItSpeaksAgainst(_ correction: String, _ stays: Bool) async {
    let first = "she says it can go to Kumar"
    let r = await busy([.done("ok")]) { $0.doubtSeconds = 0.2 }
    r.brain.judging.value = .milliseconds(900); r.brain.forUs.value = true
    r.ears.say(first)
    await r.rest(400)
    r.ears.say(correction)
    // "No" alone ends the task.
    #expect(await r.until { correction == "no" ? r.idle : r.now.caption == "ok" }, "\(r.now)")
    await r.rest(900)
    let said = r.brain.requests.value.last!.history.filter { $0.who == .user }.map(\.text)
    #expect(said == (stays ? [first, correction] : correction == "no" ? [] : [correction]), "\(said)")
    await r.loop.shutdown()
}
