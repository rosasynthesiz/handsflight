import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Answers to a question, corrections, talk that is not for us, problems, and the log.

private let save = Action.click(.element(1)), send = Action.click(.element(2))
private func closeButton() -> UIElement {
    var e = UIElement(id: 9, role: "button", label: "x", frame: CGRect(x: 60, y: 0, width: 10, height: 10)); e.closesWindow = true; return e
}

@Test(arguments: [("close it", true), ("yes", true), ("leave it", false)]) func theReflexDecidesWhatAnAnswerMeans(_ words: String, _ yes: Bool) async {
    let close = Action.click(.element(9)), r = await Rig(FakeBrain([close], [close], [.done("ok")]))
    r.map.elements.with { $0.append(closeButton()) }
    r.loop.submit("draw a star")
    #expect(await r.until { r.now.phase == .confirming })
    #expect(r.now.question?.say == "yes, close")
    r.ears.say(words)
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.motor.did.value == (yes ? [close] : []))
    #expect(!r.brain.requests.value.last!.history.contains { $0.who == .user }, "an answer is no new request")
    await r.loop.shutdown()
}

@Test func anUnclearAnswerKeepsTheQuestionAndSaysWhatToSay() async {
    let r = await Rig(FakeBrain([send, .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("ok")
    #expect(await r.until { r.now.caption == "Heard \"ok\". Say \"yes, send\" or click Yes." })
    #expect(r.now.phase == .confirming && r.motor.did.value.isEmpty)
    r.ears.say("yes, send")
    #expect(await r.until { r.now.caption == "Sent" })
    #expect(r.motor.did.value == [send])
    await r.loop.shutdown()
}

/// The person sees that they were heard and has time to say it again. Talk in the room cannot keep the card open for ever.
@Test func anUnclearAnswerShowsWhatWasHeardAndGivesMoreTime() async {
    let r = await Rig(FakeBrain([send, .done("Sent")])) { $0.confirmSeconds = 0.4 }
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    var ends = r.now.question!.expires, seen = r.now.caption
    for (i, words) in ["ok", "ok", "ok 4111 1111", "ok"].enumerated() {
        await r.rest(200)
        let from = Mono.now
        r.ears.say(words)
        #expect(await r.until { r.now.caption != seen }, "\(i): the card must change")
        seen = r.now.caption
        #expect(seen.hasSuffix("Say \"yes, send\" or click Yes.") && seen.contains("\"ok") == !words.contains("4111") && !seen.contains("4111"), "\(seen)")
        let q = r.now.question
        if i < 3 { #expect((q?.expires ?? 0) >= from + 0.4, "\(i)"); ends = q?.expires ?? 0 } else { #expect(q == nil || q!.expires == ends, "\(i): three times is enough") }
    }
    #expect(await r.until(600) { r.idle && r.now.caption == "Okay, not done." })
    #expect(abs(Mono.now - ends) < 0.15 && r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func otherWordsDropTheQuestionAndGoOn() async {
    let r = await Rig(FakeBrain([send], [save, .done("ok")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("save it first")
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.motor.did.value == [save] && r.brain.requests.value.last!.history.contains(Turn(.user, "save it first")))
    await r.loop.shutdown()
}

/// A new sound begins before the words of the first are read. The yes belongs to its own utterance.
@Test func aYesCountsFromWhenItsVoiceBegan() async {
    let r = await Rig(FakeBrain([send, .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    await r.rest(20)
    let u = r.ears.begin(); _ = r.ears.begin()
    r.ears.final(u, "yes")
    #expect(await r.until { r.now.caption == "Sent" })
    #expect(r.motor.did.value == [send])
    await r.loop.shutdown()
}

@Test func aClickOnYesAlwaysCounts() async {
    let r = await Rig(FakeBrain([send, .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("ok")
    #expect(await r.until { r.now.caption.contains("click Yes") })
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.now.caption == "Sent" })
    await r.loop.shutdown()
}

// MARK: was that for me?

/// The brain's first words come while it is still being judged whether the person meant us.
@Test func theBrainStartsWhileTheWordsAreJudged() async {
    let r = await Rig(FakeBrain([.say("On it"), .openApp("Notes"), save, .done("ok")], first: .milliseconds(500)))
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(600)
    let t = Mono.now
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    #expect(r.now.unsure && r.now.startedAt == nil)
    await r.rest(460)
    #expect(r.motor.did.value.isEmpty && r.now.caption != "On it" && r.now.unsure, "nothing is done or shown before the answer")
    #expect(await r.until { r.motor.did.value.count >= 1 })
    #expect(Mono.ms(since: t) < 900, "one after the other would take 1100")
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.brain.requests.value.count == 1 && r.motor.did.value == [.openApp("Notes"), save])
    await r.loop.shutdown()
}

@Test func wordsThatWereNotForUsLeaveNothingBehind() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), save, .done("ok")], first: .milliseconds(20))) { $0.notForMeSeconds = 0.15 }
    r.brain.judging.value = .milliseconds(80)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.caption == "Not for me" && r.idle && !r.now.unsure })
    #expect(await r.until { r.now.caption.hasPrefix("Listening") })
    #expect(r.motor.did.value.isEmpty && r.now.problem == nil && r.now.startedAt == nil)
    r.ears.say("save it now")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [.openApp("Notes"), save])
    await r.loop.shutdown()
}

/// Every try costs a request with a picture, so people who go on talking are only judged.
@Test func whilePeopleTalkOnlyTheFirstWordsAreTried() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    for i in 1...4 {
        r.ears.say("she said number \(i)")
        #expect(await r.until { r.brain.judged.value.count == i && r.idle })
    }
    #expect(r.brain.requests.value.count == 1 && r.motor.did.value.isEmpty)
    let costly = await Rig(FakeBrain([save, .done("ok")])) { $0.headStart = false }
    costly.brain.forUs.value = true; costly.brain.judging.value = .milliseconds(80)
    costly.ears.say("she needs this file saved"); await costly.rest(50)
    #expect(costly.brain.requests.value.isEmpty)
    #expect(await costly.until { costly.now.caption == "ok" })
    await r.loop.shutdown(); await costly.loop.shutdown()
}

@Test func talkWithoutAPauseDoesNotMakeTheQuestionGrow() async {
    let r = await Rig(FakeBrain([.done("")]))
    r.brain.judging.value = .milliseconds(200)
    for i in 0..<40 { r.ears.say("she said something number \(i)"); await r.rest(4) }
    #expect(await r.until { r.brain.judged.value.count == 40 })
    #expect(r.brain.judged.value.allSatisfy { $0.words.count <= 400 } && r.brain.judged.value.last!.words.hasSuffix("number 39"))
    await r.loop.shutdown()
}

// MARK: corrections

@Test(arguments: ["she, wrong", "she: the other one"]) func aCorrectionIsNeverLost(_ words: String) async {
    // The words begin with "she", so the reflex cannot tell who they are for.
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), .wait(milliseconds: 300), save], [.done("ok")]))
    r.loop.submit("draw a red star")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say(words)
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.brain.judged.value.isEmpty && r.motor.did.value.contains(save) == false)
    #expect(r.brain.requests.value.last!.history.contains(Turn(.user, words)))
    // Right after the task it is still about the task.
    r.ears.say(words)
    #expect(await r.until { r.brain.requests.value.count == 3 })
    #expect(r.brain.judged.value.isEmpty && r.brain.requests.value.last!.history.contains { $0.text.contains("draw a red star") })
    await r.loop.shutdown()
}

@Test func aCorrectionIsShortAndNearATask() async {
    for t in ["wrong", "not that one", "oh no, the blue one", "um, not that", "the other one", "no, blue", "no the one on the left", "that is the wrong one", "nein, das andere", "non, l'autre",
              "eso no, el otro", "அது இல்ல, வேற", "illa, vera onnu", "नहीं, दूसरा वाला", "不对，另一个", "違う、右の", "아니 다른 거", "нет, другой", "لا، الآخر"] {
        #expect(Words.corrects(t), "\(t)")
    }
    for t in ["she is at the door", "there is no bread at home", "what a nice day", "we were not at home yesterday", "nobody knows", "the notes are here", "tomorrow is another day for all of us at work"] {
        #expect(!Words.corrects(t), "\(t)")
    }
    let r = await Rig(FakeBrain([.done("ok")]))
    r.ears.say("she, wrong")
    #expect(await r.until { r.brain.judged.value.count == 1 }, "without a task it could be anybody's talk")
    await r.loop.shutdown()
}

// MARK: problems

@Test func aProblemThatStaysIsNotTriedAgain() async {
    let r = await Rig(FakeBrain([[]]))
    r.brain.actFails.value = URLError(.notConnectedToInternet)
    r.loop.submit("save it")
    #expect(await r.until { r.now.problem != nil && r.idle })
    #expect(r.brain.requests.value.count == 1 && r.now.problem?.contains("internet") == true)
    // No guesses while it lasts; the final words ask once.
    let u = r.ears.begin(); r.ears.partial(u, "save it for me"); r.ears.partial(u, "save it for me now"); await r.rest(40)
    #expect(r.brain.requests.value.count == 1)
    r.ears.final(u, "save it for me now")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle && r.now.problem != nil })
    r.brain.actFails.value = nil
    r.ears.say("save it")
    #expect(await r.until { r.brain.requests.value.count >= 3 })
    await r.loop.shutdown()
}

private struct NoMoney: LocalizedError, RetryHint {
    var kind: String { "daily money limit" }
    var worthRetry: Bool { false }
    var errorDescription: String? { "Today's money is used up. You can raise the limit in Setup." }
}
private struct Offline: LocalizedError, RetryHint {
    var kind: String { "offline" }
    var worthRetry: Bool { true }
    var errorDescription: String? { "There is no internet." }
}
private struct Slow: Error, RetryHint { var kind: String { "timeout" }; var worthRetry: Bool { true } }

@Test func onlyADroppedAnswerIsTriedAgain() async {
    for (error, tries) in [(NoMoney() as any Error, 1), (Offline(), 1), (Slow(), 2), (URLError(.networkConnectionLost), 2), (URLError(.dataNotAllowed), 1)] {
        let r = await Rig(FakeBrain([[]]))
        r.brain.actFails.value = error
        r.loop.submit("save it")
        #expect(await r.until { r.now.problem != nil && r.idle })
        #expect(r.brain.requests.value.count == tries, "\(error)")
        await r.loop.shutdown()
    }
}

@Test func aCheckThatCannotBePaidEndsTheTask() async {
    let r = await Rig(FakeBrain([save]))
    r.brain.checkFails.value = NoMoney()
    r.loop.submit("save it")
    #expect(await r.until { r.now.problem?.hasPrefix("Today's money") == true && r.idle })
    #expect(r.brain.checks.value == 1 && r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func errorsAreSaidInWords() {
    #expect(Runner.plain(NoMoney()) == "Today's money is used up. You can raise the limit in Setup.")
    #expect(Runner.plain(URLError(.notConnectedToInternet)).contains("internet") && Runner.plain(URLError(.timedOut)) == "The brain didn't answer.")
    #expect(Runner.plain(Slow()) == "The brain didn't answer.")
    for text in [Runner.plain(Oops("NSOSStatus -50")), Runner.plain(Oops("x"), or: "The screen is not ready."), Runner.plain(NSError(domain: "AVFoundation", code: -11800))] {
        #expect(!text.contains("brain didn't answer") && !text.contains("Oops") && !text.contains("NSOS") && !text.contains("11800") && text.hasSuffix("."), "\(text)")
    }
}

// MARK: log

/// Reads the shared log. Other tests write to it too, so each task here has its own number of actions.
@Test func aCutTaskIsCountedWithAllItsMoney() async {
    let steps = Array(repeating: Action.wait(milliseconds: 1), count: 23) + [.wait(milliseconds: 400), save]
    let brain = FakeBrain(steps, [.wait(milliseconds: 401), save], gap: .zero), paid = Box(1.0)
    let motor = FakeMotor()
    motor.after.value = { a in if a == .wait(milliseconds: 400) || a == .wait(milliseconds: 401) { Thread.sleep(forTimeInterval: 0.15) } }
    var parts = Parts(eyes: FakeEyes(), map: FakeMap(), motor: motor, person: nil, ears: nil, brain: brain, reflex: FakeReflex(), gate: FakeGate())
    parts.spent = { paid.value }
    let loop = HandsLoop(parts: parts)
    func until(_ f: () -> Bool) async -> Bool { let end = Mono.now + 2; while Mono.now < end { if f() { return true }; try? await Task.sleep(for: .milliseconds(2)) }; return f() }
    func lines(_ n: Int) -> [String] { Trace.shared.all().filter { $0.name == "task" && $0.numbers["actions"] == Double(n) && abs(($0.numbers["usd"] ?? 0) - 0.25) < 1e-9 }.map(\.tag) }
    await loop.start(deaf: true)
    loop.submit("okapi-secret")
    #expect(await until { motor.did.value.count == 24 })
    paid.value = 1.25
    loop.pause()
    #expect(await until { loop.state.phase == .paused })
    #expect(lines(23) + lines(24) == ["paused"])
    let from = Trace.shared.all().count
    loop.resume()
    #expect(await until { motor.did.value.count >= 25 })
    loop.stopNow()
    #expect(await until { loop.state.phase == .idle })
    #expect((lines(23) + lines(24) + lines(25)).filter { $0 == "stopped" }.count == 1)
    let tags = Trace.shared.all().dropFirst(from).map { $0.name + " " + $0.tag }
    #expect(tags.contains { $0.hasPrefix("continue") } && tags.contains("cut button"))
    #expect(!Trace.shared.all().contains { ($0.name + $0.tag).contains("okapi") })
    await loop.shutdown()
}

/// People talk to each other near an open microphone: a picture of the screen must not go out for that.
@Test func talkLongAfterTheLastTaskIsJudgedWithoutAPicture() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), .done("ok")])) { $0.attentionSeconds = 0 }
    r.brain.judging.value = .milliseconds(60)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.caption == "Not for me" })
    #expect(r.brain.requests.value.isEmpty && r.brain.judged.value.count == 1)
    r.brain.forUs.value = true
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.brain.judged.value.count == 2 && !r.brain.requests.value.isEmpty, "after a yes the brain may look")
    await r.loop.shutdown()
}

@Test func aBrainOnThisMacMayAlwaysLook() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), .done("ok")])) { $0.attentionSeconds = 0; $0.brainIsHere = true }
    r.brain.judging.value = .milliseconds(60)
    r.ears.say("she needs this file saved")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.loop.shutdown()
}

/// "Close the door behind you", said to somebody in the room an hour after the last task.
@Test func anOrderInTheRoomIsJudgedWithoutAPicture() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), .done("ok")])) { $0.attentionSeconds = 0 }
    r.brain.judging.value = .milliseconds(60)
    let u = r.ears.begin()
    r.ears.partial(u, "close the door"); r.ears.final(u, "close the door behind you")
    #expect(await r.until { r.now.caption == "Not for me" })
    #expect(r.brain.requests.value.isEmpty && r.brain.judged.value.count == 1)
    // An app that is named, our own name, and typed words need no judge.
    for (i, words) in ["write milk in Notes", "hands flight make it red"].enumerated() {
        r.ears.say(words)
        #expect(await r.until { r.brain.requests.value.count >= i + 1 && r.idle }, "\(words)")
    }
    r.loop.submit("make it red")
    #expect(await r.until { r.brain.requests.value.count >= 3 && r.idle })
    #expect(r.brain.judged.value.count == 1)
    await r.loop.shutdown()
}

/// Many apps have the name of an everyday thing.
@Test func aMailForThePostmanIsNotTheAppMail() async {
    for s in ["open Mail", "write it in the Notes", "switch to Photos and find the cat", "Quit Music."] { #expect(Words.mean(["Mail", "Notes", "Photos", "Music"], in: s), "\(s)") }
    #expect(Words.mean(["Safari"], in: "take Safari") && Words.mean(["Mail", "Safari"], in: "the mail safari"))
    for s in ["send the mail with the postman", "make yourselves at home", "read the books", "put the notes away", "mail"] { #expect(!Words.mean(["Mail", "Home", "Books", "Notes"], in: s), "\(s)") }
    let r = await Rig(FakeBrain([.done("ok")])) { $0.attentionSeconds = 0 }
    r.ears.say("take your Notes home")
    #expect(await r.until { r.now.caption == "Not for me" })
    #expect(r.brain.requests.value.isEmpty && r.brain.judged.value.count == 1)
    await r.loop.shutdown()
}

/// Words that can only be for a computer cost no second for a judge, at any time.
@Test func wordsForAComputerGoToWorkAtOnce() async {
    let r = await Rig(FakeBrain([save, .done("ok")])) { $0.attentionSeconds = 0; $0.correctionSeconds = 0 }
    r.brain.judging.value = .milliseconds(1600)
    let u = r.ears.begin()
    r.ears.partial(u, "make it bigger")
    #expect(await r.until(300) { !r.brain.requests.value.isEmpty }, "the brain starts before the final words")
    r.ears.final(u, "make it bigger")
    #expect(await r.until(300) { r.now.caption == "ok" && r.idle })
    // "Send it" may go on with "to your mother", so it waits for the end of the sentence.
    let asked = r.brain.requests.value.count, w = r.ears.begin()
    r.ears.partial(w, "send it"); r.ears.partial(w, "send it"); await r.rest(80)
    #expect(r.brain.requests.value.count == asked)
    r.ears.final(w, "send it")
    #expect(await r.until(300) { r.brain.requests.value.count > asked })
    #expect(r.brain.judged.value.isEmpty)
    #expect(await r.until { r.idle })
    // "she" stands for a language whose commands the reflex does not know by their form.
    r.ears.say("she wants it bigger")
    #expect(await r.until(300) { r.brain.requests.value.last?.goal == "she wants it bigger" })
    #expect(r.brain.judged.value.isEmpty)
    await r.loop.shutdown()
}
