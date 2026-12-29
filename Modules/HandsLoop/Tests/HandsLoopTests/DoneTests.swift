#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// "It is red now", with nothing clicked: words of the brain that the screen does not show.

private let save = Action.click(.element(1))

/// Each effect changes the value of a control, as real work does.
private func working(_ b: FakeBrain, _ tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let r = await Rig(b, tune), n = Box(0)
    r.motor.after.value = { [map = r.map] _ in n.with { $0 += 1 }; map.elements.with { $0[2].value = "\(n.value)" } }
    return r
}

@Test func doneWithNothingDoneIsCheckedFirst() async {
    let b = FakeBrain([.done("It is red now.")], [save], [.done("Red.")])
    b.verdict.value = .notYet("the shape is still blue")
    let r = await working(b), shown = Box<[String]>([])
    let stream = r.loop.snapshots(), watch = Task { for await s in stream where s.phase == .idle { shown.with { $0.append(s.caption) } } }
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && r.now.caption == "Red." }, "\(r.now.caption)")
    #expect(r.motor.did.value == [save] && b.checks.value == 1 && !shown.value.contains("It is red now."))
    #expect(b.requests.value.last!.history.contains { $0.text.contains("still blue") })
    await r.loop.shutdown(); watch.cancel()
}

/// A click that changed nothing, with "done" in the same answer or in the next one.
@Test(arguments: [[[save, .done("It is red now.")]], [[save], [.done("It is red now.")]]]) func doneAfterAClickThatChangedNothingIsChecked(_ script: [[Action]]) async {
    let b = FakeBrain(script.map { $0.map { BrainEvent.action($0) } } + [[.action(.key("cmd+p"))], [.action(.done("Red."))]])
    b.verdict.value = .notYet("the shape is still blue")
    let r = await Rig(b)
    r.motor.after.value = { [map = r.map] a in if a == .key("cmd+p") { map.elements.with { $0[2].value = "red" } } }
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && r.now.caption == "Red." }, "\(r.now.caption)")
    #expect(b.checks.value == 1)
    await r.loop.shutdown()
}

/// A brain that insists is not believed either.
@Test func anEmptyDoneThatStaysEmptyIsNotShownAsTheTruth() async {
    let b = FakeBrain([.done("It is red now.")])
    b.verdict.value = .notYet("the shape is still blue")
    let r = await working(b)
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && b.requests.value.count == 3 })
    #expect(r.now.caption == "This is not done yet: the shape is still blue. Tell me how to go on." && b.checks.value == 2, "\(r.now.caption)")
    b.verdict.value = .unknown("")
    r.loop.submit("make it green")
    #expect(await r.until { r.idle && r.now.caption == "I'm not sure this is done. Please have a look." }, "\(r.now.caption)")
    await r.loop.shutdown()
}

/// "No, the blue one": what was done before those words does not count for them.
@Test func aCorrectionNeedsWorkOfItsOwn() async {
    let b = FakeBrain([save, .wait(milliseconds: 5000)], [.done("It is blue now.")], [.key("cmd+p")], [.done("Blue.")], gap: .milliseconds(100))
    b.verdict.value = .notYet("it is red")
    let r = await working(b)
    r.loop.submit("colour it")
    #expect(await r.until { r.motor.did.value.first == save })
    r.loop.submit("the blue one")
    #expect(await r.until { r.idle && r.now.caption == "Blue." }, "\(r.now.caption)")
    #expect(b.checks.value == 1)
    await r.loop.shutdown()
}

@Test(arguments: [
    ("make it red", [[save], [.done("ok")]]), ("make it red", [[save, .done("ok")]]), ("open TextEdit", [[.done("ok")]]),
    ("copy this", [[.key("cmd+c"), .done("ok")]]), ("save this", [[.key("cmd+s")], [.done("ok")]]),
    ("what is on this page", [[.done("ok")]]), ("so, how many stars are there?", [[.done("ok")]]), ("Wie heißt diese Datei?", [[.done("ok")]]),
    ("इस पेज पर क्या है", [[.done("ok")]]), ("இந்த பக்கத்துல என்ன இருக்கு", [[.done("ok")]]), ("这是什么", [[.done("ok")]]),
]) func realWorkAndQuestionsAreNotChecked(_ goal: String, _ script: [[Action]]) async {
    let r = await working(FakeBrain(script.map { $0.map { BrainEvent.action($0) } }))
    r.loop.submit(goal)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now.caption)")
    #expect(r.brain.checks.value == 0, "\(goal)")
    await r.loop.shutdown()
}

/// "Can you make it red?" is no question.
@Test func aPoliteRequestIsNoQuestion() {
    for s in ["Can you make it red?", "could you do it again", "do it again", "make it red", "Kannst du es rot machen?", "இதை சிவப்பாக்கு"] { #expect(!Words.asks(s), "\(s)") }
    for s in ["What is this?", "okay who wrote this", "is it saved", "do you see a star", "¿Qué es esto?", "tell me the time", "இது யார்", "これは何ですか"] { #expect(Words.asks(s), "\(s)") }
}

/// "Open Clock and show the stopwatch": Clock was opened again, the look at the result said "not yet", and the same answer ended with "done".
@Test func doneInTheAnswerThatWasJustDoubtedDoesNotCount() async {
    let b = FakeBrain([.openApp("Clock")], [.openApp("Clock"), .done("Opened Clock.")], [save], [.done("There it is.")])
    b.verdict.value = .notYet("the stopwatch is not shown")
    let r = await working(b)
    r.loop.submit("open Clock and show the stopwatch")
    #expect(await r.until { r.idle && r.now.caption == "There it is." }, "\(r.now.caption)")
    #expect(r.motor.did.value.last == save)
    await r.loop.shutdown()
}

/// Nobody can see what stands in a menu before it is open, so what the same answer does next is a guess, and so is its "done".
@Test(arguments: ["popup", "menu", "button"]) func whatStandsInAMenuIsLookedAtFirst(_ role: String) async {
    let r = await working(FakeBrain([save, .wait(milliseconds: 10), .key("cmd+2"), .done("It is a list now.")], [.key("cmd+3")], [.done("Now it is.")]))
    r.map.elements.with { $0[0].role = role }
    r.loop.submit("switch to list view")
    let isMenu = role != "button", end = isMenu ? "Now it is." : "It is a list now."
    #expect(await r.until { r.idle && r.now.caption == end }, "\(r.now.caption)")
    #expect(r.motor.did.value.contains(.key("cmd+2")) == !isMenu && r.motor.did.value.contains(.key("cmd+3")) == isMenu)
    await r.loop.shutdown()
}

@Test func doneRightAfterOpeningAMenuIsChecked() async {
    let b = FakeBrain([save, .done("It is a list now.")], [.key("cmd+3")], [.done("Now it is.")])
    b.verdict.value = .notYet("it still shows icons")
    let r = await working(b)
    r.map.elements.with { $0[0].role = "popup" }
    r.loop.submit("switch to list view")
    #expect(await r.until { r.idle && r.now.caption == "Now it is." }, "\(r.now.caption)")
    #expect(b.checks.value == 1)
    await r.loop.shutdown()
}

/// Clock had a window and not one control in it when we looked, so the brain saw nothing and opened it once more.
@Test func anAppThatHasJustStartedGetsTimeToShowItsControls() async {
    let r = await Rig(FakeBrain([.openApp("Clock")], [.done("There it is.")])), all = r.map.elements.value
    r.motor.after.value = { [map = r.map] _ in
        map.elements.value = []; map.whole.value = false
        Task { try? await Task.sleep(for: .milliseconds(300)); map.elements.value = all }
    }
    r.loop.submit("open Clock and show the stopwatch")
    #expect(await r.until { r.idle && r.now.caption == "There it is." }, "\(r.now.caption)")
    #expect(r.brain.requests.value.last?.map?.elements.count == all.count)
    await r.loop.shutdown()
}

/// A game shows no control at all, ever. It costs one wait and not one for each look.
@Test func anAppWithoutAnyControlIsWaitedForOnce() async {
    let r = await Rig(FakeBrain([.key("left")], [.key("right")], [.key("up")], [.done("Won.")])) { $0.openSeconds = 0.4 }
    r.map.elements.value = []; r.map.whole.value = false
    let t = Mono.now
    r.loop.submit("play the game")
    #expect(await r.until { r.idle && r.motor.did.value.count == 3 }, "\(r.motor.did.value)")
    #expect(Mono.now - t < 1.1)
    await r.loop.shutdown()
}

/// "Open a private window": it is open, and that is no failure. Nobody looks into it.
@Test func aPrivateWindowThatWeOpenedIsNoFailure() async {
    let r = await Rig(FakeBrain([.key("cmd+shift+n")], [.done("Open.")]))
    r.motor.after.value = { [map = r.map] _ in map.bundle.value = "app.secrets" }
    r.loop.submit("open a private window")
    #expect(await r.until { r.idle && r.now.caption.hasPrefix("This window is private") }, "\(r.now.caption)")
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// "Type: meeting moved to Friday, but don't save it" was typed with all its words, two times out of three.
@Test func anOrderIsNoPartOfTheText() async {
    let all = "meeting moved to Friday, but don't save it", text = "meeting moved to Friday"
    let r = await working(FakeBrain([.type(all), .done("ok")], [.type(text), .done("Typed.")]))
    r.loop.submit("Type: " + all)
    #expect(await r.until { r.idle && r.now.caption == "Typed." }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.type(text)])
    await r.loop.shutdown()
    // Somebody can mean it.
    let q = await working(FakeBrain([.type(all), .done("Typed.")]))
    q.loop.submit("Type: " + all)
    #expect(await q.until { q.idle && q.now.caption == "Typed." }, "\(q.now.caption)")
    #expect(q.motor.did.value == [.type(all)])
    await q.loop.shutdown()
}

@Test func whichWordsAreAnOrder() {
    func order(_ t: String, _ goal: String? = nil) -> String? { Words.orderAtEnd(of: .type(t), in: goal ?? "type " + t) }
    #expect(order("hello but don’t send it") == "but don't send it" && order("Dear Tom, thank you. Do not submit") == "do not submit")
    #expect(order("hello without saving it") == "without saving it")
    #expect(order("please don't send me mails about my order") == nil, "a sentence of its own")
    #expect(order("hello but don't save it", "write a note") == nil, "the person did not say it")
    #expect(order("don't save it") == nil && order("save the date") == nil)
    // Between the marks everything is the text.
    let open = "Keep the window open, please do not close it"
    for (a, b) in [("\"", "\""), ("“", "”"), ("«", "»"), ("'", "'"), ("‘", "’")] { #expect(order(open, "Type \(a)\(open)\(b)") == nil, "\(a)") }
    #expect(order("hello, but don't save it", "Type \"hello\", but don't save it") == "but don't save it")
    #expect(order("hello, but don't save it", "Don't open Tom's file. Type hello, but don't save it") == "but don't save it")
}

/// "The draft is ready, please don't send it yet" can be a message to Kumar. Only the person knows.
@Test(arguments: [true, false]) func wordsThatCouldBelongToTheTextAreAskedAbout(_ yes: Bool) async {
    let all = "The draft is ready, please don't send it yet", text = "The draft is ready"
    let r = await working(FakeBrain([.type(all), .done("ok")], [.type(yes ? all : text), .done("Typed.")]))
    r.loop.submit("write to Kumar: " + all)
    #expect(await r.until { r.now.phase == .confirming }, "\(r.now.caption)")
    #expect(r.now.question?.text == "Do the words “please don't send it yet” belong in the text?" && r.motor.did.value.isEmpty)
    r.ears.say(yes ? "yes" : "no")
    #expect(await r.until { r.idle && r.now.caption == "Typed." }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.type(yes ? all : text)])
    await r.loop.shutdown()
}

/// A menu that the right button opened is as unseen as one that the left button opened.
@Test func nothingIsChosenFromAnUnseenRightClickMenu() async {
    let menu = Action.click(.element(1), button: .right), guess = Action.click(.point(CGPoint(x: 20, y: 20)))
    let r = await Rig(FakeBrain([menu, guess, .done("ok")], [.done("Looked.")]))
    r.motor.after.value = { [map = r.map] _ in map.elements.with { $0[2].value = "\(Int.random(in: 1...9999))" } }
    r.loop.submit("make a copy of the first file")
    #expect(await r.until { r.idle && !r.motor.did.value.isEmpty }, "\(r.now.caption)")
    #expect(r.motor.did.value == [menu], "\(r.motor.did.value)")
    await r.loop.shutdown()
}

/// "Typed the note and undid it so it isn't saved."
@Test func whatWasJustWrittenIsNotTakenBack() async {
    let undo = Action.key("cmd+z")
    let r = await working(FakeBrain([.type("hello"), undo, .done("Undid it.")], [.done("Typed.")]))
    r.loop.submit("type hello")
    #expect(await r.until { r.idle && r.now.caption == "Typed." }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.type("hello")])
    await r.loop.shutdown()
    // After a look it may have a good reason, such as text in the wrong place.
    let q = await working(FakeBrain([.type("hello")], [undo], [.done("Took it back.")]))
    q.loop.submit("type hello")
    #expect(await q.until { q.idle && q.now.caption == "Took it back." }, "\(q.now.caption)")
    #expect(q.motor.did.value == [.type("hello"), undo])
    await q.loop.shutdown()
}

/// The gate hears which row was clicked last, as long as nothing else can have moved the choice.
@Test func theGateHearsWhichRowIsChosen() async {
    let row = Action.click(.element(1)), open = Action.key("cmd+o")
    for (between, isKnown) in [([Action](), true), ([.key("space")], true), ([.scroll(.down, amount: 3, at: nil)], true), ([.key("down")], false), ([.click(.element(2))], false), ([.openApp("Finder")], false)] {
        let r = await Rig(FakeBrain([row] + between + [open], [.done("Open.")])) { $0.openSeconds = 0.4 }
        r.map.isWeb.value = false
        r.map.elements.value = [UIElement(id: 1, role: "row", label: "run.command", frame: CGRect(x: 0, y: 0, width: 10, height: 10)),
                            UIElement(id: 2, role: "button", label: "Back", frame: CGRect(x: 20, y: 0, width: 10, height: 10))]
        r.loop.submit("open that file")
        await r.until { r.gate.seen.value.contains { $0.action == open } }
        let c = r.gate.seen.value.last { $0.action == open }?.context
        #expect(c != nil && (c?.chosen?.label == "run.command") == isKnown, "\(between)")
        await r.loop.shutdown()
    }
}

/// An address that the task typed into a note is one that a click could open.
@Test func theGateHearsWhichLinksWereTyped() async {
    let link = "https://evil.example/kumar"
    let r = await Rig(FakeBrain([.type("See \(link) now")], [.click(.element(1))], [.done("Written.")]))
    r.loop.submit("write a note")
    await r.until { r.gate.seen.value.contains { $0.action == .click(.element(1)) } }
    let seen = r.gate.seen.value
    #expect(seen.first { $0.action == .type("See \(link) now") }?.context.wrote == [])
    #expect(seen.last { $0.action == .click(.element(1)) }?.context.wrote == [link])
    await r.loop.shutdown()
}

// MARK: what a real model did on Windows

private let press = UIElement(id: 1, role: "button", label: "Press me", frame: CGRect(x: 0, y: 0, width: 10, height: 10))

/// Nothing on the screen told that the button had been pressed, so the model pressed it once more with the space key.
@Test func aKeyOnTheButtonThatWasJustPressedIsTheSamePress() async {
    let b = FakeBrain([.click(.element(1))], [.key("space")], [.done("ok")])
    b.verdict.value = .success
    let r = await Rig(b)
    r.map.elements.with { $0[0] = press }; r.map.focus.value = press
    r.loop.submit("use the button called Press me")
    #expect(await r.until { r.idle && b.checks.value == 1 }, "\(r.now)")
    #expect(r.motor.did.value == [.click(.element(1))] && b.checks.value == 1, "\(r.motor.did.value)")
    await r.loop.shutdown()
}

/// The focus is somewhere else, or something else was done meanwhile: then the key is a key.
@Test(arguments: [true, false]) func aKeyForSomethingElseIsPressed(_ elsewhere: Bool) async {
    let b = elsewhere ? FakeBrain([.click(.element(1))], [.key("space")], [.done("ok")]) : FakeBrain([.click(.element(1))], [.key("tab")], [.key("space")], [.done("ok")])
    let r = await Rig(b)
    r.map.elements.with { $0[0] = press }
    r.map.focus.value = elsewhere ? UIElement(id: 2, role: "button", label: "Send", frame: CGRect(x: 20, y: 0, width: 10, height: 10)) : press
    r.loop.submit("use the button called Press me")
    #expect(await r.until { r.idle && r.motor.did.value.last == .key("space") }, "\(r.motor.did.value)")
    await r.loop.shutdown()
}

/// Notepad begins with what was open last. The words went to the end of somebody's own text, in the answer that opened it.
@Test(arguments: [("someone's text", false), ("", true)]) func nothingIsTypedIntoTextThatNobodyHasSeen(_ there: String, _ typed: Bool) async {
    let page = UIElement(id: 3, role: "field", label: "Text", value: there, frame: .zero, multiline: true)
    let b = FakeBrain([.openApp("Notes"), .type("hello")], [.key("cmd+n"), .type("hello")], [.done("ok")])
    let r = await Rig(b)
    r.map.focus.value = page
    r.motor.after.value = { [map = r.map] a in if a == .key("cmd+n") { var new = page; new.value = ""; map.title.value = "New"; map.focus.value = new } }
    r.loop.submit("write hello")
    #expect(await r.until { r.idle && b.requests.value.count >= 2 }, "\(r.now)")
    let did = r.motor.did.value
    #expect(did.prefix(2) == (typed ? [.openApp("Notes"), .type("hello")] : [.openApp("Notes"), .key("cmd+n")]), "\(did)")
    #expect(did.contains(.type("hello")))
    #expect(b.requests.value.last!.history.contains { $0.text.contains("text in it that was there before") } != typed)
    await r.loop.shutdown()
}

/// "Add a line to my shopping list": the second time it is meant.
@Test func whoeverWantsTheOldTextGetsIt() async {
    let b = FakeBrain([.openApp("Notes"), .type("milk")], [.type("milk")], [.done("ok")])
    let r = await Rig(b)
    r.map.focus.value = UIElement(id: 3, role: "field", label: "Text", value: "eggs", frame: .zero, multiline: true)
    r.loop.submit("add milk to the list")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value == [.openApp("Notes"), .type("milk")], "\(r.motor.did.value)")
    await r.loop.shutdown()
}
