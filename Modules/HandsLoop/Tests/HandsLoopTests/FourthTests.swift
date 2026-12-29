#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// The fourth round: what others say near a request, words from before a takeover, a hand on the wheel while words are judged, and pages
// that change while the brain thinks.

private let save = Action.click(.element(1)), send = Action.click(.element(2)), up = Action.scroll(.up, amount: 3, at: nil)
private let story = "write a story", shorter = "she wants it shorter"

/// A task that has done one thing and still has much to do.
private func busy(_ next: [Action]..., tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let slow = [Action.type("once")] + (1...80).map { .wait(milliseconds: $0) }
    let r = await Rig(FakeBrain(([slow] + next).map { $0.map { .action($0) } }, gap: .milliseconds(60)), tune)
    r.loop.submit(story)
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    // The clicks right after typing a request are no takeover, and events come in their order.
    await r.rest(60)
    return r
}
/// What the person said, as the brain read it last.
private func said(_ r: Rig) -> [String] { r.brain.requests.value.last.map { q in [q.goal] + q.history.filter { $0.who == .user }.map(\.text) } ?? [] }
private func notes(_ r: Rig) -> String { r.brain.requests.value.last.map { $0.history.filter { $0.who == .note }.map(\.text).joined(separator: "\n") } ?? "" }
/// Every goal that the gate has seen for typing.
private func allowed(_ r: Rig) -> [String] { r.gate.seen.value.filter { if case .type = $0.action { true } else { false } }.map(\.context.goal) }

// MARK: 1. words from before a pause

/// The pill said "You took over", and half a second later the app typed.
@Test(arguments: ["click", "button", "mouse"]) func wordsFromBeforeAPauseWaitWithTheTask(_ how: String) async {
    let r = await busy([.type("blue"), .done("ok")])
    let u = r.ears.begin(); await r.rest(30)
    switch how {
    case "click": r.person.out.send(.touched(.click))
    case "button": r.loop.pause()
    default: r.person.out.send(.tookOver)
    }
    #expect(await r.until { r.now.phase == .paused })
    r.ears.final(u, "make it blue"); await r.rest(400)
    #expect(r.now.phase == .paused && r.now.caption.hasPrefix(how == "button" ? "Paused." : "You took over.") && r.brain.requests.value.count == 1, "\(r.now)")
    // The same for words that are judged first.
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(said(r) == [story, "make it blue"])
    await r.loop.shutdown()
}

@Test func aSlowYesDoesNotEndAPauseThatCameLater() async {
    let r = await busy([.done("ok")]) { $0.doubtSeconds = 0.1 }
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(400)
    r.ears.say(shorter); await r.rest(100)
    r.person.out.send(.touched(.click))
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(700)
    #expect(r.now.phase == .paused && r.brain.requests.value.count == 1)
    r.loop.resume()
    #expect(await r.until { r.now.caption == "ok" })
    #expect(said(r) == [story, shorter])
    await r.loop.shutdown()
}

/// "Pause" in the same breath, and a word that ends the task, count as before.
@Test func aPauseLeavesOtherWordsAsTheyAre() async {
    let r = await busy([.done("ok")])
    var u = r.ears.begin(); r.ears.partial(u, "pause")
    #expect(await r.until { r.now.phase == .paused })
    r.ears.final(u, "pause and then make it blue")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(said(r).last == "pause and then make it blue")
    r.loop.submit(story); await r.rest(60)
    u = r.ears.begin(); await r.rest(30)
    r.loop.pause(); await r.rest(30)
    r.ears.final(u, "stop")
    #expect(await r.until { r.idle })
    await r.loop.shutdown()
}

// MARK: 3. two sentences, and the yes for the second comes first

@Test(arguments: [true, false], [("and ask for a quiet corner", true), ("she says for three people", true), ("no, make it nine", false)])
func bothSentencesCountInTheirOrder(_ works: Bool, _ next: (words: String, isDoubted: Bool)) async {
    let first = "she wants a table for two"
    let r = works ? await busy([.type("a"), .wait(milliseconds: 900), .wait(milliseconds: 901), .done("ok")], [.done("ok")]) { $0.doubtSeconds = 0.15 }
        : await Rig(FakeBrain([.done("ok")])) { $0.doubtSeconds = 0.15 }
    r.brain.forUs.value = true; r.brain.judgeTimes.value = [first: .milliseconds(900), next.words: .milliseconds(100)]
    r.ears.say(first); await r.rest(400); r.ears.say(next.words)
    #expect(await r.until { said(r).contains(next.words) && !said(r).contains(first) }, "\(said(r))")
    #expect(await r.until { said(r) == (works ? [story] : []) + [first, next.words] }, "\(said(r))")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    await r.loop.shutdown()
}

/// Nothing runs and the first words still wait: a wish of its own does not end them.
@Test func anotherWishDoesNotDropWordsThatWait() async {
    let first = "she wants a table for two"
    let r = await Rig(FakeBrain([.done("ok")])) { $0.doubtSeconds = 0.1 }
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(600)
    r.ears.say(first); await r.rest(250); r.ears.say("open mail")
    #expect(await r.until { r.motor.did.value == [.openApp("Mail")] })
    #expect(await r.until { r.brain.requests.value.last?.goal == first && r.idle })
    await r.loop.shutdown()
}

// MARK: 4, 14, 15. faint words

@Test(arguments: ["continue", "go on", "carry on", "weiter"]) func faintWordsEndAPauseOnlyWhenTheyAreForUs(_ words: String) async {
    for isForUs in [false, true] {
        let r = await busy([.done("ok")])
        r.loop.pause()
        #expect(await r.until { r.now.phase == .paused })
        r.brain.forUs.value = isForUs; r.brain.judging.value = .milliseconds(150)
        r.ears.say(words, isFaint: true); await r.rest(80)
        #expect(r.now.phase != .acting && r.brain.requests.value.count == 1)
        #expect(await r.until { isForUs ? r.now.caption == "ok" : r.brain.inLine.value.isEmpty })
        await r.rest(100)
        #expect(isForUs || (r.now.phase == .paused && r.brain.requests.value.count == 1), "\(r.now)")
        #expect(r.brain.judged.value.map(\.words) == [words] && said(r) == [story])
        await r.loop.shutdown()
    }
}

/// A television said "yes, send", and it was sent.
@Test func aFaintYesAsksAgainAndAFaintNoCounts() async {
    for (words, answer) in [("yes, send", nil), ("yes", nil), ("no", false), ("leave it", false)] as [(String, Bool?)] {
        let r = await Rig(FakeBrain([send, .done("ok")]))
        r.brain.forUs.value = true
        r.loop.submit("write to Priya")
        #expect(await r.until { r.now.question != nil })
        r.ears.say(words, isFaint: true); await r.rest(150)
        #expect(r.motor.did.value.isEmpty && r.brain.judged.value.isEmpty)
        if answer == nil {
            #expect(r.now.phase == .confirming && r.now.caption.hasSuffix("Say it a little louder, or click Yes."), "\(r.now)")
            r.ears.say(words)
            #expect(await r.until { r.motor.did.value == [send] })
        } else { #expect(r.now.question == nil) }
        await r.loop.shutdown()
    }
}

/// The brain asked "Which one?", and a television said "yes".
@Test func aFaintYesToAQuestionOfTheBrainIsJudged() async {
    let r = await Rig(FakeBrain([.ask("Shall I go on?")], [save, .done("ok")]))
    r.loop.submit("open the thing")
    #expect(await r.until { r.now.note != nil && r.idle })
    r.ears.say("yes", isFaint: true); await r.rest(200)
    #expect(r.brain.requests.value.count == 1 && r.motor.did.value.isEmpty && r.brain.judged.value.count == 1)
    r.ears.say("yes")
    #expect(await r.until { r.now.caption == "ok" })
    await r.loop.shutdown()
}

// MARK: 5. a softer end of the sentence

@Test(arguments: [(0, true), (700, false)]) func aSofterEndBelongsToTheSentenceWhenItFollowsSoon(_ pause: Int, _ isPart: Bool) async {
    let a = "she needs the report", b = "from my sister"
    let r = await Rig(FakeBrain([.done("ok")])) { $0.softHalfSeconds = 0.4; $0.attentionSeconds = 0 }
    // `from my sister` alone is a request for the pretend reflex, unless it is faint.
    r.brain.mine.value = [a + " " + b, a, "she says " + b]; r.brain.judging.value = .milliseconds(150)
    r.ears.say(a); await r.rest(50 + pause); r.ears.say("she says " + b, isFaint: true)
    #expect(await r.until { r.brain.judged.value.count >= 2 })
    #expect(r.brain.judged.value.contains { $0.words == a + " she says " + b } == isPart, "\(r.brain.judged.value)")
    // The clear words never wait for the softer ones.
    #expect(await r.until { said(r).first == a })
    await r.loop.shutdown()
}

/// Each half got its own answer: what is not for us changes nothing.
@Test func aSofterEndThatIsNotForUsDropsAlone() async {
    let a = "she needs the report", b = "she says good evening", both = a + " " + b
    for (mine, wanted) in [([a], [a]), ([a, both], [a]), ([a, both, b], [a, b]), ([both], [a, b]), ([both, b], [a, b]), ([], [])] as [(Set<String>, [String])] {
        let r = await Rig(FakeBrain([.wait(milliseconds: 400), .done("ok")], [.done("ok")]), motorDelay: .milliseconds(500))
        r.brain.mine.value = mine; r.brain.judging.value = .milliseconds(150)
        r.ears.say(a); await r.rest(50); r.ears.say(b, isFaint: true)
        #expect(await r.until { r.brain.judged.value.count >= 2 && r.brain.inLine.value.isEmpty })
        #expect(await r.until { r.idle })
        await r.rest(250)
        #expect(await r.until { r.idle })
        #expect(wanted.isEmpty ? r.motor.did.value.isEmpty && r.now.caption != "ok" : said(r) == wanted && r.now.caption == "ok", "\(mine) \(said(r)) \(r.now)")
        await r.loop.shutdown()
    }
}

// MARK: 6. a television that never ends

@Test func faintTalkDoesNotStandInLineForEver() async {
    let r = await Rig(FakeBrain([.done("ok")])) { $0.doubtSeconds = 0.05; $0.attentionSeconds = 0 }
    r.brain.judging.value = .seconds(20)
    r.brain.mine.value = [shorter]; r.brain.judgeTimes.value[shorter] = .milliseconds(2200)
    r.ears.say(shorter); await r.rest(150)
    for i in 1...8 {
        r.ears.say("she says number \(i)", isFaint: true); await r.rest(90)
        #expect(r.brain.inLine.value.filter { $0 != shorter }.count <= 5, "\(r.brain.inLine.value)")
    }
    #expect(await r.until { r.brain.inLine.value == [shorter] + [1, 6, 7, 8].map { "she says number \($0)" } }, "\(r.brain.inLine.value)")
    #expect(await r.until(4000) { said(r) == [shorter] })
    r.loop.stopNow()
    #expect(await r.until { r.brain.inLine.value.isEmpty })
    await r.loop.shutdown()
}

// MARK: 9. a hand on the wheel while words are judged

/// A place in the picture, as in a list whose boxes have no names.
private let bread = Action.click(.point(CGPoint(x: 5, y: 5)))

/// "Tick the bread", then a scroll: it ticked tea.
@Test(arguments: [Touch.scroll, .key, .click]) func aTouchWhileWordsAreJudgedMakesItLookAgain(_ touch: Touch) async {
    for attention in [20.0, 0] {
        let r = await Rig(FakeBrain([bread, .done("no")], [.done("ok")])) { $0.attentionSeconds = attention; $0.restSeconds = 0.1; $0.nudgeSeconds = 0.1 }
        r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(400)
        r.ears.say("she ticks the bread"); await r.rest(200)
        r.person.out.send(.touched(touch))
        r.map.elements.with { $0[0].label = "Tea" }
        // Before the yes the brain has the old picture, or none.
        #expect(r.brain.requests.value.count == (attention > 0 ? 1 : 0))
        #expect(await r.until { r.now.caption == "ok" || !r.motor.did.value.isEmpty }, "\(r.now)")
        if attention > 0 { #expect(r.motor.did.value.isEmpty && r.now.caption == "ok") }
        // The picture that decided was taken after the touch.
        #expect(r.brain.requests.value.last?.map?.elements.first?.label == "Tea")
        await r.loop.shutdown()
    }
}

/// The same while the person still speaks, and for what the reflex does without the brain.
@Test func aTouchBeforeTheLastWordMakesItLookAgain() async {
    let r = await Rig(FakeBrain([bread, .done("no")], [.done("ok")])) { $0.restSeconds = 0.1 }
    let u = r.ears.begin(); r.ears.partial(u, "tick the bread")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(60)
    r.person.out.send(.touched(.scroll)); r.map.elements.with { $0[0].label = "Tea" }; await r.rest(60)
    r.ears.final(u, "tick the bread")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

// MARK: 10. a small step beside a stopped task

@Test(arguments: [("scroll up", up), ("zoom in", .key("cmd+="))]) func aSmallStepLeavesTheStoppedTask(_ words: String, _ step: Action) async {
    for how in ["stop", "pause"] {
        let r = await busy([.done("ok")])
        r.ears.say(how)
        #expect(await r.until { r.now.canGoOn || r.now.phase == .paused })
        for _ in 1...2 {
            let n = r.motor.did.value.count, u = r.ears.begin()
            r.ears.partial(u, words); await r.rest(40)
            r.ears.final(u, words)
            #expect(await r.until { r.motor.did.value.count == n + 1 && r.idle }, "\(r.now)")
            #expect(r.motor.did.value.last == step && r.now.canGoOn)
        }
        r.ears.say("continue")
        #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
        #expect(said(r) == [story] && r.brain.requests.value.last!.history.contains(Turn(.hands, "type \"once\"")))
        await r.loop.shutdown()
    }
}

// MARK: 11. thinking while "go on" is judged

@Test func theBrainThinksWhileGoOnIsJudged() async {
    for isForUs in [true, false] {
        let r = await busy([.type("rest"), .done("ok")])
        r.ears.say("stop")
        #expect(await r.until { r.idle && r.now.canGoOn })
        r.brain.forUs.value = isForUs; r.brain.judging.value = .milliseconds(500)
        r.ears.say("go on")
        // It has the picture and the task, and nothing is done.
        #expect(await r.until { r.brain.requests.value.count == 2 })
        #expect(r.brain.inLine.value == ["go on"] && said(r) == [story] && notes(r).contains("says to go on"))
        await r.rest(150)
        #expect(!r.motor.did.value.contains(.type("rest")))
        #expect(await r.until { r.brain.inLine.value.isEmpty })
        #expect(await r.until { isForUs ? r.now.caption == "ok" : r.now.caption == "Not for me" }, "\(r.now)")
        #expect(r.brain.requests.value.count == 2 && r.motor.did.value.contains(.type("rest")) == isForUs)
        // A no leaves the stopped task as it was.
        if !isForUs {
            #expect(r.now.canGoOn)
            r.ears.say("continue")
            #expect(await r.until { r.now.caption == "ok" })
            #expect(notes(r).components(separatedBy: "says to go on").count == 2)
        }
        await r.loop.shutdown()
    }
}

// MARK: 13. what others say near a request

/// "He told me to fill in the form yesterday", said by somebody else, and then "read this page": it typed.
@Test(arguments: ["no", "slow no", "yes"], [0, 400]) func wordsThatMayBeSomebodyElsesAllowNothing(_ answer: String, _ gap: Int) async {
    let talk = "she told me to fill in the form", wish = answer == "yes" ? "and read this page" : "read this page"
    let r = await Rig(FakeBrain([.type("secret"), .done("ok")])) { $0.confirmSeconds = 0.4; $0.attentionSeconds = gap == 0 ? 20 : 0 }
    r.gate.needs.value = "fill"
    r.brain.mine.value = answer == "yes" ? [talk] : []
    r.brain.judgeTimes.value[talk] = .milliseconds(answer == "slow no" ? 900 : 300)
    r.ears.say(talk); await r.rest(gap); r.loop.submit(wish)
    if answer == "yes" {
        #expect(await r.until { r.motor.did.value == [.type("secret")] }, "\(r.now)")
        #expect(allowed(r).last!.hasPrefix(talk))
    } else {
        #expect(await r.until { r.now.question != nil }, "\(r.now)")
        await r.rest(700)
        #expect(r.motor.did.value.isEmpty && allowed(r).allSatisfy { $0 == wish }, "\(allowed(r))")
    }
    await r.loop.shutdown()
}

/// A clear request that follows it by voice, and the brain knows what was heard.
@Test func theRequestAloneIsTheGoal() async {
    let r = await Rig(FakeBrain([.type("secret"), .done("ok")])) { $0.confirmSeconds = 0.3 }
    r.gate.needs.value = "fill"; r.brain.judging.value = .milliseconds(200)
    r.ears.say("she told me to fill in the form"); await r.rest(50); r.ears.say("read this page")
    #expect(await r.until { r.now.question != nil })
    #expect(said(r) == ["read this page"] && notes(r).contains("she told me to fill in the form"))
    #expect(r.motor.did.value.isEmpty && allowed(r).allSatisfy { $0 == "read this page" })
    await r.loop.shutdown()
}

/// Two halves were judged together. Each allows something only after its own yes.
@Test(arguments: [true, false]) func joinedWordsAllowOnlyWhatIsSurelyOurs(_ isOurs: Bool) async {
    let talk = "she told me to fill in the form", more = "she wants to read this page"
    let r = await Rig(FakeBrain([.wait(milliseconds: 300), .type("secret"), .done("ok")]), motorDelay: .milliseconds(300)) { $0.confirmSeconds = 0.4 }
    r.gate.needs.value = "fill"; r.brain.judging.value = .milliseconds(150)
    r.brain.mine.value = isOurs ? [talk, more, talk + " " + more] : [more, talk + " " + more]
    r.ears.say(talk); await r.rest(40); r.ears.say(more)
    #expect(await r.until { said(r) == [talk, more] }, "\(said(r))")
    if isOurs { #expect(await r.until { r.motor.did.value.contains(.type("secret")) }) } else {
        #expect(await r.until { r.now.question != nil }, "\(r.now)")
        #expect(allowed(r).contains(more) && !r.motor.did.value.contains(.type("secret")))
    }
    await r.loop.shutdown()
}

/// The strict reading of all that was said, in the unit.
@Test func onlySureWordsGiveAPermission() {
    let talk = Sentence("upload the photo", heard: 1, isSure: false, mayStandAlone: true), w = Work([talk])
    #expect(w.readings.map(\.words) == ["upload the photo", ""] && w.sure == "")
    w.hears(Sentence("read this page", heard: 2, mayStandAlone: true))
    #expect(w.readings.map(\.words) == ["upload the photo\nread this page", "read this page", "read this page"])
    w.hears(Sentence("and close it", heard: 3, isSure: false, mayStandAlone: false))
    #expect(w.readings.map(\.words) == ["upload the photo\nread this page\nand close it", "read this page", "read this page\nand close it", "read this page"])
    #expect(!w.means("a", "b", names: { _ in false }, asks: { $0.contains("close") }))
    talk.isSure = true
    #expect(w.sure == "upload the photo\nread this page")
}

// MARK: 16. the place where it was said

/// The site changed while the brain thought for the first time, and the text went to the new one.
@Test(arguments: ["spoken", "typed", "judged", "guessed"]) func thePlaceIsWhereTheWishWasSaid(_ how: String) async {
    let r = await Rig(FakeBrain([.type("Dr Rao"), .done("ok")], first: .milliseconds(300)))
    r.map.host.value = "shop.example"; r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(100)
    switch how {
    case "typed": r.loop.submit("fill in this form")
    case "judged": r.ears.say("she wants this form filled in")
    case "guessed":
        let u = r.ears.begin(); r.ears.partial(u, "fill in this form")
        #expect(await r.until { r.brain.requests.value.count == 1 })
        r.ears.final(u, "fill in this form")
    default: r.ears.say("fill in this form")
    }
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.map.host.value = "evil.example"; r.map.bundle.value = "app.other"
    #expect(await r.until { !allowed(r).isEmpty })
    let c = r.gate.seen.value.first { if case .type = $0.action { true } else { false } }!.context
    #expect(c.askedHost == "shop.example" && c.askedIn == "app.notes" && c.pageHost == "evil.example" && c.bundleID == "app.other")
    await r.loop.shutdown()
}

/// Nobody could tell where it was said. Then it is what the brain saw first, and not what came later.
@Test func anUnreadablePlaceIsTheFirstOneSeen() async {
    let r = await Rig(FakeBrain([.type("Dr Rao"), .done("ok")], first: .milliseconds(300)))
    r.map.host.value = "shop.example"; r.map.silent.value = 1
    r.loop.submit("fill in this form")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.map.host.value = "evil.example"
    #expect(await r.until { !allowed(r).isEmpty })
    let c = r.gate.seen.value.first { if case .type = $0.action { true } else { false } }!.context
    #expect(c.askedHost == "shop.example" && c.pageHost == "evil.example")
    await r.loop.shutdown()
}

/// Newer words have a place of their own, and a word to go on brings the old wish to no new place.
@Test func newerWordsHaveTheirOwnPlace() async {
    let r = await busy([.type("a"), .done("ok")])
    r.map.host.value = "other.example"
    r.ears.say("use a blue one")
    #expect(await r.until { r.now.caption == "ok" })
    let seen = r.gate.seen.value.filter { $0.action == .type("a") }.map(\.context)
    #expect(seen.contains { $0.goal == story + "\nuse a blue one" && $0.askedHost == nil })
    #expect(seen.contains { $0.goal == "use a blue one" && $0.askedHost == "other.example" })
    await r.loop.shutdown()
}

// MARK: 17. a stop in a whole sentence

@Test(arguments: [[], ["please"], ["please", "please stop", "please stop doing"], ["please stop doing that"]]) func aWholeSentenceCanStop(_ partials: [String]) async {
    let r = await busy([.done("again")])
    let u = r.ears.begin()
    for p in partials { r.ears.partial(u, p); await r.rest(40) }
    r.ears.final(u, "please stop doing that")
    #expect(await r.until { r.idle }, "\(r.now)")
    let n = r.motor.did.value.count
    await r.rest(200)
    #expect(r.motor.did.value.count == n && r.brain.requests.value.count == 1 && r.brain.judged.value.isEmpty && r.now.canGoOn)
    // Said once more it is no new wish.
    r.ears.say("please stop doing that"); await r.rest(150)
    #expect(r.idle && r.brain.requests.value.count == 1 && r.now.canGoOn)
    await r.loop.shutdown()
}

@Test func aWholeSentenceEndsWhatIsPausedOrJudged() async {
    let r = await busy([.done("ok")])
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    r.ears.say("please stop doing that")
    #expect(await r.until { r.idle })
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()

    let s = await Rig(FakeBrain([save, .done("ok")]))
    s.brain.forUs.value = true; s.brain.judging.value = .milliseconds(300)
    s.ears.say(shorter); await s.rest(100); s.ears.say("please stop doing that"); await s.rest(500)
    #expect(s.idle && s.motor.did.value.isEmpty && !s.now.canGoOn)
    await s.loop.shutdown()
}

/// A television said "zoom in" or something like it, and the page changed. Scrolling harms nothing and goes on at once.
@Test func faintCommandsThatChangeSomethingAreJudged() async {
    for isForUs in [false, true] {
        let r = await Rig(FakeBrain([.done("ok")]))
        r.brain.forUs.value = isForUs; r.brain.judging.value = .milliseconds(100)
        r.ears.say("zoom in", isFaint: true); await r.rest(60)
        #expect(r.motor.did.value.isEmpty)
        #expect(await r.until { r.brain.judged.value.count == 1 && r.idle })
        // With the yes it is the same quick command as ever, without the brain.
        let zoom: [Action] = isForUs ? [.key("cmd+=")] : []
        #expect(r.motor.did.value == zoom && r.brain.requests.value.count <= 1, "\(r.now)")
        r.ears.say("scroll down", isFaint: true)
        #expect(await r.until { r.motor.did.value.count == zoom.count + 1 })
        #expect(r.brain.judged.value.count == 1)
        r.ears.say("zoom in")
        #expect(await r.until { r.motor.did.value.count == zoom.count + 2 })
        await r.loop.shutdown()
    }
}

/// "It should be shorter", and before that is judged "open Mail". The letter gets shorter, and Mail opens.
@Test func aQuickWishDoesNotTakeWordsAwayFromTheirTask() async {
    let r = await busy([.done("ok")])
    r.brain.mine.value = [shorter]; r.brain.judging.value = .milliseconds(400)
    r.ears.say(shorter); await r.rest(100)
    r.ears.say("open mail")
    #expect(await r.until { r.motor.did.value.contains(.openApp("Mail")) })
    #expect(await r.until { r.now.caption == "ok" })
    #expect(said(r).first == story && said(r).last == shorter, "\(said(r))")
    await r.loop.shutdown()
}

/// "Pause", and then the phone rings. Clear words count in a pause only when they are for us. What a television says softly about a task as well.
@Test(arguments: ["write it down for me", "no, the other one"]) func talkInAPauseAndSoftCorrectionsAreJudged(_ words: String) async {
    let r = await busy([.done("ok")])
    r.ears.say(words, isFaint: true); await r.rest(150)
    #expect(r.brain.judged.value.map(\.words) == [words] && r.brain.requests.value.count == 1)
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    r.ears.say(words); await r.rest(150)
    #expect(r.now.phase == .paused && r.brain.judged.value.count == 2 && r.brain.requests.value.count == 1, "\(r.now)")
    r.brain.forUs.value = true
    r.ears.say(words)
    #expect(await r.until { r.now.caption == "ok" })
    await r.loop.shutdown()
}

/// The ears show "stop" first. With nothing to stop, the rest of it is a wish like any other.
@Test func stopTheMusicIsAWishWhenNothingRuns() async {
    let r = await Rig(FakeBrain([.done("ok")]))
    r.brain.forUs.value = true
    let u = r.ears.begin(); r.ears.partial(u, "stop"); await r.rest(60)
    r.ears.final(u, "stop the music")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(said(r) == ["stop the music"])
    await r.loop.shutdown()
}

/// Two wishes in one go: the first is not begun when the second is said.
@Test func aQuickWishRightBehindAnotherKeepsBoth() async {
    let r = await Rig(FakeBrain([.done("no")], [.done("ok")], first: .milliseconds(300)))
    r.ears.say("make it blue")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say("open mail")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(said(r).contains("make it blue") && r.brain.requests.value.last!.history.contains { $0.text.contains("open mail") } || said(r).last!.contains("open mail"), "\(r.brain.requests.value.last!)")
    await r.loop.shutdown()
}

/// The brain already thinks about a remark when "continue" comes. That guess ends, or the old task would wait for it for ever.
@Test func goingOnWhileARemarkIsJudgedNeverHangs() async {
    for how in ["continue", "button"] {
        let r = await busy([.done("ok")])
        r.ears.say("stop")
        #expect(await r.until { r.idle && r.now.caption == "Stopped" })
        r.brain.judging.value = .milliseconds(900)
        r.ears.say("oh it was the wrong one"); await r.rest(150)
        if how == "button" { r.loop.resume() } else { r.brain.mine.value = ["continue"]; r.ears.say(how) }
        #expect(await r.until { r.now.caption == "ok" }, "\(how) \(r.now)")
        // And the next task works as well.
        r.brain.forUs.value = true
        r.loop.submit("draw a cat")
        #expect(await r.until { r.brain.requests.value.last?.goal == "draw a cat" && r.idle }, "\(how) \(r.now)")
        await r.loop.shutdown()
    }
}

/// A radio talks and talks. The hands wait for a while, and then they go on.
@Test func talkWithoutAnEndDoesNotHoldTheHands() async {
    let r = await Rig(FakeBrain([.type("a")] + (1...30).map { .type("b\($0)") } + [.done("ok")], gap: .milliseconds(40))) { $0.talkSeconds = 0.4 }
    r.ears.say(story)
    #expect(await r.until { r.motor.did.value.count >= 1 })
    let u = r.ears.begin(); var words = "she tells us about the weather"
    for i in 1...6 { words += " rain\(i)"; r.ears.partial(u, words); await r.rest(50) }
    let held = r.motor.did.value.count
    for i in 7...16 { words += " rain\(i)"; r.ears.partial(u, words); await r.rest(50) }
    #expect(held < 10 && r.motor.did.value.count > held + 3, "\(held) \(r.motor.did.value.count)")
    await r.loop.shutdown()
}

/// A television with short pauses: each of its sentences is judged, and the hands still go on after a while.
@Test func talkWithShortPausesDoesNotHoldTheHandsEither() async {
    let r = await Rig(FakeBrain([.type("a")] + (1...60).map { .type("b\($0)") } + [.done("ok")], gap: .milliseconds(30))) { $0.talkSeconds = 0.5; $0.roomPause = 0.3 }
    r.brain.judging.value = .milliseconds(120)
    r.ears.say(story)
    #expect(await r.until { r.motor.did.value.count >= 1 })
    var count = 0
    for i in 1...12 {
        let u = r.ears.begin(); r.ears.partial(u, "she tells"); await r.rest(80)
        r.ears.final(u, "she tells us about number \(i)"); await r.rest(20)
        if i == 4 { count = r.motor.did.value.count }
    }
    #expect(r.motor.did.value.count > count + 5, "\(count) \(r.motor.did.value.count)")
    #expect(r.brain.judged.value.count > 3)
    await r.loop.shutdown()
}

/// Ears that heard something and then have no words for it: the island must not listen for ever.
@Test func noWordsAfterAllEndTheListening() async {
    let r = await Rig(FakeBrain([.done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "she sa")
    #expect(await r.until { r.now.phase == .hearing })
    r.ears.final(u, " ")
    #expect(await r.until { r.now.phase == .idle })
    await r.loop.shutdown()
}

/// On the phone in a pause: "undo" and "send it" are judged, and the task waits. Right after a stop "undo" is for us.
@Test func whatChangesSomethingIsJudgedInAPause() async {
    let r = await Rig(FakeBrain([.type("a"), .type("b"), .type("c")], gap: .milliseconds(60)))
    r.ears.say(story)
    #expect(await r.until { !r.motor.did.value.isEmpty })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    let n = r.motor.did.value.count
    r.ears.say("undo")
    #expect(await r.until { r.brain.judged.value.contains { $0.words == "undo" } })
    await r.rest(150)
    #expect(r.motor.did.value.count == n && r.now.phase == .paused)
    r.loop.stopNow()
    #expect(await r.until { r.idle })
    await r.rest(20); r.ears.say("undo")
    #expect(await r.until { r.motor.did.value.last == .key("cmd+z") })
    await r.loop.shutdown()
}

/// An answer lies there and nothing runs: "stop the timer" closes it and is a wish. "Pause the music" is one too, also while the hands work.
@Test func stopTheTimerIsAWishAlsoBesideAnAnswer() async {
    let r = await Rig(FakeBrain([.ask("Which file?")], [.done("ok")]))
    r.ears.say("save the file")
    #expect(await r.until { r.now.note != nil && r.idle })
    r.brain.forUs.value = true
    let u = r.ears.begin(); r.ears.partial(u, "stop"); await r.rest(60)
    r.ears.final(u, "stop the timer")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    await r.loop.shutdown()
}
@Test func pauseTheMusicIsAWishWhileTheHandsWork() async {
    let r = await busy([.done("ok")])
    r.brain.forUs.value = true
    let u = r.ears.begin(); r.ears.partial(u, "pause")
    #expect(await r.until { r.now.phase == .paused })
    r.ears.final(u, "pause the music")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(r.brain.requests.value.last.map { q in q.goal.contains("pause the music") || q.history.contains { $0.text.contains("pause the music") } } == true)
    await r.loop.shutdown()
}

/// "Just a second" pauses at once. When the whole sentence was for somebody in the room, the hands go on by themselves.
@Test(arguments: [("one moment", "one moment she is coming", true), ("one moment", "one moment she says that is the old address", false), ("one moment", "one moment I need to find the right file", false), ("one moment please", "one moment please she is coming", true), ("one moment", "one moment let me check that", false), ("one moment", "one moment, I'll do that myself", false), ("pause", "pause she is coming in a minute", false)])
func aPauseForSomebodyElseEndsByItself(_ first: String, _ whole: String, _ goesOn: Bool) async {
    let r = await busy([.done("ok")])
    r.brain.judging.value = .milliseconds(80)
    // Their own thoughts are no matter for the brain.
    r.brain.forUs.value = whole.contains(" I") || whole.contains("let me")
    let u = r.ears.begin(); r.ears.partial(u, "one moment"); r.ears.partial(u, first)
    #expect(await r.until { r.now.phase == .paused })
    let n = r.motor.did.value.count
    r.ears.final(u, whole)
    if goesOn { #expect(await r.until { r.now.caption == "ok" }, "\(r.now)") }
    else if first != "pause" { await r.rest(300); #expect(r.motor.did.value.count == n && r.now.phase == .paused) }
    await r.loop.shutdown()
}

/// They do it themselves in the meantime: then only they know when it goes on.
@Test func aPauseInWhichTheyClickStaysOne() async {
    let r = await busy([.done("ok")])
    r.brain.judging.value = .milliseconds(200)
    let u = r.ears.begin(); r.ears.partial(u, "one moment")
    #expect(await r.until { r.now.phase == .paused })
    let n = r.motor.did.value.count
    r.ears.final(u, "one moment she is coming")
    r.person.out.send(.touched(.click))
    await r.rest(500)
    #expect(r.motor.did.value.count == n && r.now.phase == .paused, "\(r.now)")
    await r.loop.shutdown()
}

/// "Don't send it yet", said clearly beside a television that has talked for long.
@Test func aClearDontHoldsTheHandsInALoudRoom() async {
    let r = await busy([.done("ok")])
    for _ in 0..<30 { r.ears.say("and sunshine in the south", isFaint: true); await r.rest(20) }
    r.brain.judging.value = .milliseconds(150)
    let u = r.ears.begin(); r.ears.partial(u, "don't send"); await r.rest(30)
    let n = r.motor.did.value.count
    r.ears.final(u, "don't send it yet")
    await r.rest(100)
    #expect(r.motor.did.value.count <= n + 1)
    await r.loop.shutdown()
}

/// "Stop, make it bigger": the hands stop with the first word, and the rest is done. "Stop the music" too, right after a stop.
@Test(arguments: ["stop, make it bigger", "stop the music"]) func whatIsAskedBehindAStopIsDone(_ words: String) async {
    for partial in [true, false] {
        let r = await busy([.done("ok")])
        let u = r.ears.begin()
        if partial { r.ears.partial(u, "stop"); #expect(await r.until { r.idle && r.now.caption == "Stopped" }) }
        r.brain.forUs.value = true
        r.ears.final(u, words)
        #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
        #expect(said(r).last == (words == "stop the music" ? words : "make it bigger"), "\(said(r))")
        await r.loop.shutdown()
    }
}

/// "Wait", "save it", "continue": the poem goes on.
@Test func whatWaitedGoesOnAfterAWishInThePause() async {
    let r = await busy([.done("saved")], [.type("more"), .done("all")])
    r.brain.forUs.value = true
    r.ears.say("pause")
    #expect(await r.until { r.now.phase == .paused })
    r.ears.say("save it")
    #expect(await r.until { r.now.caption == "saved" && r.idle }, "\(r.now)")
    #expect(r.now.canGoOn)
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "all" }, "\(r.now)")
    await r.loop.shutdown()
}

/// "Pause, I need to answer the phone": it stays paused, whatever a brain would say about it.
@Test(arguments: [true, false]) func aReasonToWaitKeepsThePause(_ partial: Bool) async {
    let r = await busy([.type("more"), .done("all")])
    r.brain.forUs.value = true
    let u = r.ears.begin()
    if partial { r.ears.partial(u, "pause"); #expect(await r.until { r.now.phase == .paused }) }
    let asked = r.brain.requests.value.count
    r.ears.final(u, "pause, I need to answer the phone")
    await r.rest(400)
    #expect(r.now.phase == .paused && r.brain.requests.value.count == asked && !r.motor.did.value.contains(.type("more")), "\(r.now)")
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "all" }, "\(r.now)")
    await r.loop.shutdown()
}

/// "One moment, she is coming … not yet": the second sentence takes back that it goes on by itself.
@Test func notYetKeepsThePause() async {
    let r = await busy([.done("ok")])
    r.brain.judging.value = .milliseconds(200)
    let u = r.ears.begin(); r.ears.partial(u, "one moment")
    #expect(await r.until { r.now.phase == .paused })
    let n = r.motor.did.value.count
    r.ears.final(u, "one moment she is coming")
    r.ears.say("not yet")
    await r.rest(800)
    #expect(r.motor.did.value.count == n && r.now.phase == .paused, "\(r.now)")
    await r.loop.shutdown()
}

/// "Stop, make it bigger" was for a child: the hands stay still.
@Test func whatIsAskedBehindAStopIsJudgedFirst() async {
    let r = await busy([.type("no"), .done("ok")])
    r.brain.forUs.value = false
    r.ears.say("stop, make it bigger")
    #expect(await r.until { r.idle && r.now.canGoOn })
    await r.rest(400)
    #expect(!r.motor.did.value.contains(.type("no")) && r.now.canGoOn, "\(r.now)")
    await r.loop.shutdown()
}

/// "Pause, not in red": it stays paused, and when it goes on the brain knows the words.
@Test(arguments: [true, false]) func aRemarkBehindAPauseIsKept(_ partial: Bool) async {
    let r = await busy([.done("all")])
    let u = r.ears.begin()
    if partial { r.ears.partial(u, "pause"); #expect(await r.until { r.now.phase == .paused }) }
    r.ears.final(u, "pause, not in red")
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(300)
    #expect(r.now.phase == .paused)
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "all" }, "\(r.now)")
    #expect(said(r).contains("pause, not in red"), "\(said(r))")
    await r.loop.shutdown()
}

/// They press Pause or click while "stop, make it bigger" is still being written down: the hands stay still.
@Test(arguments: [true, false]) func aPauseBeatsAWishBehindAStop(_ button: Bool) async {
    let r = await busy([.type("no"), .done("ok")])
    r.brain.forUs.value = true
    let u = r.ears.begin()
    await r.rest(50)
    if button { r.loop.pause() } else { r.person.out.send(.touched(.click)) }
    #expect(await r.until { r.now.phase == .paused })
    r.ears.final(u, "stop, make it bigger")
    await r.rest(500)
    #expect(!r.motor.did.value.contains(.type("no")), "\(r.now)")
    await r.loop.shutdown()
}

/// The same when "stop" was heard first, and then they press Pause.
@Test func thePauseButtonCountsAfterAStopToo() async {
    let r = await busy([.type("no"), .done("ok")])
    r.brain.forUs.value = true
    let u = r.ears.begin()
    r.ears.partial(u, "stop")
    #expect(await r.until { r.idle && r.now.canGoOn })
    r.loop.pause()
    await r.rest(50)
    r.ears.final(u, "stop, make it bigger")
    await r.rest(500)
    #expect(!r.motor.did.value.contains(.type("no")), "\(r.now)")
    await r.loop.shutdown()
}

/// "Pause, I need to answer the phone", said after the Pause button, keeps the pause without asking anybody.
@Test func aReasonAfterThePauseButtonKeepsThePause() async {
    let r = await busy([.type("no"), .done("ok")])
    r.brain.forUs.value = true
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(50)
    r.ears.say("pause, I need to answer the phone")
    await r.rest(400)
    #expect(r.now.phase == .paused && r.brain.judged.value.isEmpty && !r.motor.did.value.contains(.type("no")), "\(r.now)")
    await r.loop.shutdown()
}

/// "Wait! Close the window!" was for somebody in the room. Nobody needs to judge that, and nothing closes.
@Test(arguments: [("wait! close the window!", true), ("no! close the window!", false)]) func closingBehindWaitOrNoClosesNothing(_ words: String, _ waits: Bool) async {
    let r = await busy([.key("cmd+w"), .done("ok")])
    r.brain.forUs.value = true
    r.ears.say(words)
    #expect(await r.until { waits ? r.now.phase == .paused : r.idle && r.now.canGoOn }, "\(r.now)")
    await r.rest(400)
    #expect(!r.motor.did.value.contains(.key("cmd+w")) && r.brain.judged.value.isEmpty, "\(r.now)")
    await r.loop.shutdown()
}

/// "Wait, make it bigger" is judged first, and a yes does it.
@Test func aWishBehindWaitIsJudged() async {
    let r = await busy([.type("new"), .done("ok")])
    r.brain.forUs.value = true
    r.ears.say("wait, make it bigger")
    #expect(await r.until { r.brain.judged.value.count == 1 }, "\(r.now)")
    #expect(await r.until { r.motor.did.value.contains(.type("new")) && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value.count { $0 == .type("new") } == 1)
    await r.loop.shutdown()
}

/// A formula goes on after a click into the same cell.
@Test func aFormulaGoesOnAfterAClick() {
    let w = Work([Sentence("sum up")])
    for a: Action in [.type("=5"), .click(.element(1))] { w.did(a, GateContext(goal: "", appName: "", bundleID: "", windowTitle: ""), agreed: false) }
    #expect(w.written.isEmpty && w.written(before: .type("&FETCH(A1)")) == "=5" && w.written(before: .type("+A1")) == "=5")
    #expect(w.written(before: .type("- read it")).isEmpty && w.written(before: .type("Price (USD)")).isEmpty)
}

/// "Wait, make it bigger", written down in one piece: the hands rest while it is judged, and after a no they stay paused.
@Test func theHandsRestWhileAWishBehindWaitIsJudged() async {
    let r = await busy([.done("ok")])
    r.brain.forUs.value = false
    r.ears.say("wait, make it bigger")
    #expect(await r.until { r.now.phase == .paused || r.now.unsure }, "\(r.now)")
    let n = r.motor.did.value.count
    #expect(await r.until { r.brain.judged.value.count == 1 })
    await r.rest(500)
    #expect(r.now.phase == .paused && r.motor.did.value.count == n, "\(r.now)")
    await r.loop.shutdown()
}

/// While a question is open it is a no, and after a task it is judged like other talk.
@Test func closingBehindNoIsAnAnswer() async {
    let r = await Rig(FakeBrain([send, .done("no")], [.key("cmd+w"), .done("ok")]))
    r.loop.submit("send it")
    #expect(await r.until { r.now.question != nil }, "\(r.now)")
    await r.rest(60)
    r.ears.say("no! close the window!")
    #expect(await r.until { r.now.question == nil }, "\(r.now)")
    await r.rest(300)
    #expect(r.motor.did.value.isEmpty && r.brain.judged.value.isEmpty, "\(r.now)")
    await r.loop.shutdown()
}

/// "One moment, she is coming", written down in one piece, goes on by itself when it was for somebody else.
@Test func aShortWhileInOnePieceGoesOnByItself() async {
    let r = await busy([.done("ok")])
    r.brain.forUs.value = false
    r.ears.say("one moment she is coming")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(r.brain.judged.value.count == 1)
    await r.loop.shutdown()
}

// MARK: a program that is silent

/// On a Mac the click goes on with what the last look has shown. On Windows only the shell knows what is there now, so it waits like a key.
@Test(arguments: [OS.mac, .windows]) func aClickOnWindowsWaitsForTheProgramInFront(_ os: OS) async {
    await OS.$here.withValue(os) {
        let r = await Rig(FakeBrain([save, .done("ok")])) { $0.busySeconds = 60 }
        r.map.silent.value = .max
        r.loop.submit("save it")
        if os == .mac { #expect(await r.until { r.motor.did.value == [save] }) } else {
            #expect(await r.until { Int.max - r.map.silent.value > 5 }, "it asks again")
            #expect(r.motor.did.value.isEmpty)
            r.map.silent.value = 0
            #expect(await r.until { r.motor.did.value == [save] })
        }
        await r.loop.shutdown()
    }
}

/// It never answers. Then nothing is pressed, and the brain hears that it has to look again.
@Test func aClickOnWindowsIsGivenUpInTheEnd() async {
    await OS.$here.withValue(.windows) {
        let r = await Rig(FakeBrain([save], [.done("ok")])) { $0.busySeconds = 0.3 }
        r.map.silent.value = .max
        r.loop.submit("save it")
        #expect(await r.until(4000) { r.brain.requests.value.count >= 2 })
        #expect(r.motor.did.value.isEmpty && notes(r).contains("Look again"), "\(notes(r))")
        await r.loop.shutdown()
    }
}
