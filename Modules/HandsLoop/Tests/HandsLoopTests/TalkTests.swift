#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Talk between people, questions, and words that stay on the screen.

private let save = Action.click(.element(1))

@Test func talkBetweenPeopleDoesNothing() async {
    let r = await Rig(FakeBrain([save, .done("ok")])) { $0.notForMeSeconds = 0.15 }
    let u = r.ears.begin(); r.ears.partial(u, "she told me")
    #expect(await r.until { r.now.phase == .hearing && r.now.unsure })
    await r.rest(60)
    r.ears.final(u, "she told me the train was late")
    #expect(await r.until { r.brain.judged.value.count == 1 && r.idle })
    #expect(r.motor.did.value.isEmpty && r.now.problem == nil && r.now.note == nil && r.now.caption == "Not for me" && !r.now.unsure)
    #expect(await r.until { r.now.caption.hasPrefix("Listening") })
    await r.loop.shutdown()
}

@Test func unsureWordsThatAreForUsBecomeATask() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    r.brain.forUs.value = true
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.brain.requests.value.map(\.goal) == ["she needs this file saved"] && r.motor.did.value == [save])
    await r.loop.shutdown()
}

// Long after the last task, words that may be talk are judged first. Meanwhile the window is read on this Mac.

@Test func nothingLeavesTheMacBeforeTheYesAndThenAllAtOnce() async {
    let r = await Rig(FakeBrain([save, .done("ok")])) { $0.attentionSeconds = 0 }
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(250); r.map.reading.value = .milliseconds(80)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.map.reads.value == 1 })
    await r.rest(130)
    #expect(r.brain.requests.value.isEmpty && r.brain.checks.value == 0 && r.motor.did.value.isEmpty && r.now.unsure && r.now.steps == 0)
    #expect(await r.until { r.brain.requests.value.count == 1 })
    // The window was read once, before the yes.
    #expect(r.map.reads.value == 1)
    #expect(await r.until { r.idle && r.now.caption == "ok" } && r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func afterANoNothingHasLeftTheMac() async {
    let r = await Rig(FakeBrain([save, .done("ok")])) { $0.attentionSeconds = 0; $0.notForMeSeconds = 0.05 }
    r.brain.judging.value = .milliseconds(80)
    r.ears.say("she told me the train was late")
    #expect(await r.until { r.now.caption == "Not for me" })
    await r.rest(80)
    #expect(r.brain.requests.value.isEmpty && r.brain.checks.value == 0 && r.motor.did.value.isEmpty && r.idle && r.now.problem == nil && r.map.reads.value == 1)
    await r.loop.shutdown()
}

/// A television goes on talking after a request. Loud words at that time are for us, faint ones are judged first.
@Test(arguments: [false, true]) func faintWordsAreJudgedAlsoRightAfterATask(isFaint: Bool) async {
    let r = await Rig(FakeBrain([save, .done("ok")])) { $0.notForMeSeconds = 0.05 }
    r.brain.judging.value = .milliseconds(80)
    r.ears.say("close the door behind you", isFaint: isFaint)
    #expect(await r.until { isFaint ? r.now.caption == "Not for me" : r.motor.did.value == [save] })
    await r.rest(80)
    #expect(r.brain.requests.value.isEmpty == isFaint && r.motor.did.value.isEmpty == isFaint)
    // "Open Slack and write to us" can be a television's: with the name of an app it is judged too. Only "open Notes" is not.
    let before = r.brain.requests.value.count, judged = r.brain.judged.value.count
    r.ears.say("write milk in Notes", isFaint: true)
    #expect(await r.until { r.now.caption == "Not for me" && r.brain.judged.value.count > judged })
    #expect(r.brain.requests.value.count == before)
    if isFaint {
        let done = r.motor.did.value.count, judged = r.brain.judged.value.count
        r.ears.say("open mail and write to us", isFaint: true)
        #expect(await r.until { r.now.caption == "Not for me" && r.brain.judged.value.count > judged })
        #expect(r.motor.did.value.count == done)
    }
    await r.loop.shutdown()
}

/// Two seconds are enough for a window to change.
@Test func aWindowThatChangedMeanwhileIsReadAgain() async {
    let r = await Rig(FakeBrain([.done("ok")])) { $0.attentionSeconds = 0 }
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(150)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.map.reads.value == 1 })
    await r.rest(30)
    r.map.elements.value = [UIElement(id: 7, role: "button", label: "New", frame: CGRect(x: 0, y: 0, width: 10, height: 10))]
    r.eyes.image.value = picture([(CGRect(x: 0, y: 0, width: 100, height: 60), true)]); r.eyes.seq.value = 2
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.brain.requests.value.first?.map?.elements.map(\.label) == ["New"] && r.brain.requests.value.first?.frame?.seq == 2)
    await r.loop.shutdown()
}

@Test func smallWordsAskNobody() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    r.ears.say("hmm")
    #expect(await r.until { r.idle })
    await r.rest(50)
    #expect(r.brain.judged.value.isEmpty && r.brain.requests.value.isEmpty)
    await r.loop.shutdown()
}

@Test func typedWordsAreNeverJudged() async {
    let r = await Rig(FakeBrain([.ignore], [.done("ok")]))
    r.loop.submit("she needs this file saved")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.judged.value.isEmpty && r.brain.requests.value.count == 2)
    await r.loop.shutdown()
}

@Test func talkOverATaskHoldsRiskyActionsUntilItIsJudged() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(60)))
    r.brain.judging.value = .milliseconds(700)
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say("she is at the door")
    await r.rest(150)
    // Small words in between do not decide it.
    r.ears.say("hmm")
    await r.rest(50)
    #expect(r.motor.did.value.isEmpty)
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [save] && r.brain.requests.value.count == 1)
    #expect(r.brain.judged.value.first?.after.contains("save the thing") == true)
    await r.loop.shutdown()
}

@Test func aCorrectionDuringATaskStillCorrects() async {
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), save, .type("x")], [.done("ok")], first: .milliseconds(120)))
    r.brain.forUs.value = true
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say("she wants the other one")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(!r.motor.did.value.contains(save))
    #expect(r.brain.requests.value.last?.history.contains(Turn(.user, "she wants the other one")) == true)
    await r.loop.shutdown()
}

@Test func talkWhileAConfirmQuestionIsOpenLeavesItOpen() async {
    let r = await Rig(FakeBrain([.click(.element(2)), .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("she is at the door")
    #expect(await r.until { r.brain.judged.value.count == 1 })
    await r.rest(60)
    #expect(r.now.phase == .confirming && r.now.question != nil)
    r.ears.say("yes")
    #expect(await r.until { r.now.caption == "Sent" })
    await r.loop.shutdown()
}

@Test func stopForgetsWordsThatAreBeingJudged() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(150)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.phase == .thinking && r.now.unsure })
    r.loop.stopNow()
    await r.rest(250)
    #expect(r.idle && r.motor.did.value.isEmpty && r.now.caption.isEmpty)
    await r.loop.shutdown()
}

/// The first half may be somebody else's, so it is no part of the request until its own yes. The brain knows what was heard.
@Test func aPauseInTheMiddleOfASentenceDoesNotSplitTheRequest() async {
    let r = await Rig(FakeBrain([.done("ok")]))
    r.brain.judging.value = .milliseconds(200)
    r.ears.say("she needs a message")
    #expect(await r.until { r.brain.judged.value.count == 1 })
    r.ears.say("write it now")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.requests.value.last?.goal == "write it now")
    #expect(r.brain.requests.value.last?.history.contains { $0.who == .note && $0.text.contains("she needs a message") } == true)
    // The first half was already put aside: the request still learns about it.
    r.brain.judging.value = .milliseconds(5)
    r.ears.say("she likes the blue one")
    #expect(await r.until { r.brain.judged.value.count == 2 && r.idle })
    r.ears.say("choose that")
    #expect(await r.until { r.brain.requests.value.last?.goal == "choose that" })
    #expect(r.brain.requests.value.last?.history.contains { $0.text.contains("she likes the blue one") } == true)
    await r.loop.shutdown()
}

@Test func whenNobodyCanJudgeItDoesNothingAndSaysWhy() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    r.brain.judgeFails.value = true
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.problem != nil && r.idle })
    #expect(r.motor.did.value.isEmpty && r.now.steps == 0)
    await r.loop.shutdown()
}

@Test func theBrainMayStillFindThatWordsWereNotForUs() async {
    let r = await Rig(FakeBrain([.ignore]))
    r.ears.say("open the door for her")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    #expect(await r.until { r.idle })
    #expect(r.now.caption == "Not for me" && r.now.note == nil && r.now.problem == nil)
    await r.loop.shutdown()
}

@Test func anAnswerStaysOnTheScreenUntilTheNextRequest() async {
    let r = await Rig(FakeBrain([.answer("Three people.")], [.wait(milliseconds: 300), .done("ok")]))
    r.ears.say("how many people are here")
    #expect(await r.until { r.now.note != nil && r.idle })
    #expect(r.now.note?.kind == .answer && r.now.note?.text == "Three people." && r.now.note?.place == nil)
    r.ears.say("she is at the door")
    #expect(await r.until { r.brain.judged.value.count == 1 && r.idle })
    #expect(r.now.note != nil)
    r.ears.say("save it")
    #expect(await r.until { r.now.note == nil })
    #expect(await r.until { r.now.caption == "ok" })
    await r.loop.shutdown()
}

@Test func aQuestionShowsWhatWasHeardAndClosesWithStop() async {
    let r = await Rig(FakeBrain([.ask("Which file?")]))
    r.ears.say("save the file")
    #expect(await r.until { r.now.note != nil && r.idle })
    #expect(r.now.note?.kind == .question && r.now.note?.text == "Which file?" && r.now.note?.heard == "save the file")
    r.loop.stopNow()
    #expect(await r.until { r.now.note == nil })
    r.brain.forUs.value = true
    r.ears.say("the second one")
    #expect(await r.until { r.brain.requests.value.count == 2 })
    #expect(r.brain.requests.value.last?.goal == "the second one")
    await r.loop.shutdown()
}

@Test func showPointsAtTheControlAndDoesNotTouchIt() async {
    let r = await Rig(FakeBrain([.show(.element(3), "Write the name here")]))
    r.ears.say("where do I put the name")
    #expect(await r.until { r.now.note != nil && r.idle })
    #expect(r.now.note?.place == CGRect(x: 40, y: 0, width: 10, height: 10) && r.now.note?.text == "Write the name here")
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func stopListeningIsPassedToTheApp() async {
    let r = await Rig(FakeBrain([.wait(milliseconds: 500), save, .done("ok")]))
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    // "stop" is obeyed at once, before the rest of the sentence is known.
    let u = r.ears.begin(); r.ears.partial(u, "stop"); r.ears.final(u, "stop listening")
    #expect(await r.until { r.now.wantsSilence })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
    #expect(!r.now.wantsSilence)
}

/// "Never mind" was judged like talk in the room, and sixteen more clicks followed.
@Test(arguments: ["never mind", "Never mind.", "oh, forget it", "leave it", "just leave it please", "forget about that", "cancel that", "don't bother", "Vergiss es.", "lass es", "olvídalo", "laisse tomber",
                  "deixa pra lá", "lascia stare", "laat maar", "неважно", "boşver", "रहने दो", "rehne do", "விடு", "vitudu", "算了。", "もういいです", "됐어", "انس الأمر", "lupakan saja", "thôi", "ช่างมันเถอะ"])
func wordsThatTakeTheRequestBackStopTheTask(_ words: String) async {
    let r = await Rig(FakeBrain([save, .wait(milliseconds: 400), .key("a"), .wait(milliseconds: 400), .key("b")]), motorDelay: .milliseconds(30))
    r.loop.submit("make it bigger ten times")
    #expect(await r.until { r.motor.did.value.count == 2 })
    r.ears.say(words)
    #expect(await r.until(300) { r.idle && r.now.caption == "Stopped" }, "\(words) \(r.now.phase) \(r.now.caption)")
    #expect(r.brain.judged.value.isEmpty && r.motor.halted.value)
    await r.loop.shutdown()
}

/// With one word more they mean something else.
@Test func leaveItOpenIsNoStop() async {
    for words in ["leave it open", "forget it and make it blue", "never mind the title, change the text", "she said never mind"] { #expect(!Words.takesBack(words), "\(words)") }
    let r = await Rig(FakeBrain([.wait(milliseconds: 200)], [.done("ok")]))
    r.loop.submit("close the others")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say("leave it open")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.brain.requests.value.last!.history.contains(Turn(.user, "leave it open")))
    await r.loop.shutdown()
}
