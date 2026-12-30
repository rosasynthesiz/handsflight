#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Orderings that once let a guess run, left the session stuck, or let a stopped sentence start again.

private let save = Action.click(.element(1)), send = Action.click(.element(2))
private let long = "type a lot of things"
private func typing(_ then: [Action] = [.done("ok")]) -> FakeBrain {
    FakeBrain([.type("a"), .type("b"), .type("c"), .type("d"), .type("e")], then, gap: .milliseconds(60))
}

// MARK: before the final words

@Test(arguments: ["no", "yes", "continue"]) func aControlWordDoesNotReleaseTheGuess(_ word: String) async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for me")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(40)
    r.ears.final(u, word)
    await r.rest(120)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.idle)
    await r.loop.shutdown()
}

@Test func silenceInTheNextUtteranceDoesNotReleaseTheGuess() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for me")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    let v = r.ears.begin()
    // What the ears send when they give up with two utterances open.
    r.ears.out.send(.nothing(utterance: u)); r.ears.out.send(.nothing(utterance: v))
    await r.rest(120)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.idle)
    await r.loop.shutdown()
}

@Test func finalWordsAfterTheNextUtteranceBeganStillCount() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for me")
    #expect(await r.until { r.motor.did.value.count == 1 })
    let v = r.ears.begin()
    r.ears.final(u, "press save for me"); r.ears.out.send(.nothing(utterance: v))
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.motor.did.value == [.openApp("Notes"), save])
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

@Test func noGuessStartsAfterTheUtteranceEnded() async {
    for way in 0..<2 {
        let r = await Rig(FakeBrain([.openApp("Notes"), .done("ok")]))
        let u = r.ears.begin(); r.ears.partial(u, "press save for me", quiet: 0)
        r.ears.out.send(way == 0 ? .nothing(utterance: u) : .failed("gone"))
        await r.rest(300)
        #expect(r.brain.requests.value.isEmpty)
        #expect(r.idle)
        await r.loop.shutdown()
    }
}

@Test func emptyTypedTextDoesNotReleaseTheGuess() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for me")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.loop.submit("  "); await r.rest(20)
    r.ears.out.send(.nothing(utterance: u))
    await r.rest(80)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.idle)
    await r.loop.shutdown()
}

@Test func aControlWordWithNothingToDoEndsTheListening() async {
    let r = await Rig(FakeBrain([save, .type("a"), .type("b")], [.done("ok")], gap: .milliseconds(80)))
    for word in ["yes", "no", "continue"] {
        r.ears.say(word); await r.rest(30)
        #expect(r.idle)
    }
    r.ears.say("save and type")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.person.out.send(.tookOver)
    #expect(await r.until { r.now.phase == .paused })
    r.ears.say("yes"); await r.rest(30)
    #expect(r.now.phase == .paused)
    await r.loop.shutdown()
}

// MARK: stop and no

@Test func stopAfterAGuessInTheSameSentenceEndsTheGuess() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), .wait(milliseconds: 1), .openApp("Mail")], gap: .milliseconds(80)))
    let u = r.ears.begin(); r.ears.partial(u, "stop"); await r.rest(20)
    r.ears.partial(u, "stop and show the notes")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.final(u, "stop")
    await r.rest(30)
    let n = r.motor.did.value.count
    await r.rest(250)
    #expect(r.motor.did.value.count == n)
    #expect(r.motor.halted.value && r.idle)
    await r.loop.shutdown()
}

@Test(arguments: [("stop", "Stock Pan."), ("stop", "Spot Pant"), ("stop", "stopping"), ("pause", "paws"), ("stop", "stop please")])
func aRevisedStopStartsNothing(_ first: String, _ later: String) async {
    let r = await Rig(typing())
    r.ears.say(long)
    #expect(await r.until { r.motor.did.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, first)
    #expect(await r.until(200) { r.motor.halted.value })
    let n = r.motor.did.value.count
    r.ears.partial(u, later); r.ears.partial(u, later); await r.rest(20)
    r.ears.final(u, later)
    await r.rest(250)
    #expect(r.motor.did.value.count == n)
    #expect(r.brain.requests.value.count == 1)
    #expect(r.now.phase == (first == "stop" ? .idle : .paused))
    await r.loop.shutdown()
}

@Test func urgentStopWorksOnlyOverARunningTask() async {
    let r = await Rig(typing())
    r.ears.say(long)
    #expect(await r.until { r.motor.did.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, "weight stop")
    #expect(await r.until(200) { r.motor.halted.value })
    r.ears.final(u, "weight stop"); await r.rest(100)
    #expect(r.brain.requests.value.count == 1 && r.idle)

    r.loop.submit(long)
    #expect(await r.until { r.brain.requests.value.count == 2 && !r.motor.halted.value })
    r.ears.say("stock")
    #expect(await r.until(200) { r.motor.halted.value })
    await r.rest(50)
    #expect(r.idle)

    // Nothing runs, so these are ordinary words.
    r.ears.say("stock")
    #expect(await r.until { r.brain.requests.value.count == 3 })
    await r.loop.shutdown()
}

@Test func noOverARunningTaskEndsIt() async {
    let r = await Rig(typing())
    r.ears.say(long)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.say("no")
    #expect(await r.until(200) { r.motor.halted.value })
    let n = r.motor.did.value.count
    await r.rest(200)
    #expect(r.motor.did.value.count == n && r.idle)
    await r.loop.shutdown()
}

@Test func nothingStartsOnceShutdownBegan() async {
    let r = await Rig(FakeBrain([save, .type("a"), .type("b")], gap: .milliseconds(30)))
    r.eyes.stopDelay.value = .milliseconds(100)
    let end = Task { await r.loop.shutdown() }
    await r.rest(40)
    r.loop.submit("save it now")
    await end.value
    await r.rest(150)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.motor.halted.value)
}

@Test func shutdownDuringTheStartLeavesTheEarsOff() async {
    let eyes = FakeEyes(), ears = FakeEars()
    eyes.startDelay.value = .milliseconds(80)
    let loop = HandsLoop(parts: Parts(eyes: eyes, map: FakeMap(), motor: FakeMotor(), person: nil, ears: ears, brain: FakeBrain([]),
                                      reflex: FakeReflex(), gate: FakeGate()))
    let begin = Task { await loop.start() }
    try? await Task.sleep(for: .milliseconds(20))
    await loop.shutdown(); await begin.value
    #expect(!ears.on.value)
    #expect(loop.state.phase == .off)
}

// MARK: questions

@Test func aLateYesDoesNotLeaveTheTaskHanging() async {
    let r = await Rig(FakeBrain([send, save, .done("ok")]))
    r.map.frontDelay.value = .milliseconds(60)
    r.ears.say("send it")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(30)
    // The person talks while the control is being checked, so the question opens in the middle of their words.
    let u = r.ears.begin(); r.ears.partial(u, "yes")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.final(u, "yes")
    #expect(await r.until { r.now.caption == "Heard \"yes\". Say \"yes, send\" or click Yes." })
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.motor.did.value == [send, save])
    await r.loop.shutdown()
}

@Test func yesForAPointIsVoidWhenAnotherControlMovedThere() async {
    let point = Action.click(.point(CGPoint(x: 25, y: 5)))
    let r = await Rig(FakeBrain([point], [.done("ok")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    // The list moved by one row: the same words, another row.
    r.map.elements.with { $0[1].frame = CGRect(x: 20, y: -5, width: 10, height: 12) }
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func returnIsJudgedOnTheControlThatTabMovedTo() async {
    let r = await Rig(FakeBrain([.key("tab"), .key("return")], gap: .zero))
    let map = r.map
    // Apps report the new focus a little after the key.
    r.motor.after.value = { if $0 == .key("tab") { map.nextFocus.value = (Mono.now + 0.03, map.elements.value[1]) } }
    r.ears.say("go to the next one")
    #expect(await r.until { r.now.phase == .confirming })
    #expect(r.motor.did.value == [.key("tab")])
    await r.loop.shutdown()
}

@Test func anItemPickedByKeyboardInAnOpenMenuIsNeverUnasked() async {
    let popup = UIElement(id: 4, role: "popup", label: "Action", frame: CGRect(x: 60, y: 0, width: 10, height: 10))
    let bar = UIElement(id: 5, role: "menu", label: "File", frame: CGRect(x: 80, y: 0, width: 10, height: 10))
    var country = popup; country.id = 6; country.value = "India"
    for (open, asks) in [([Action.click(.element(3), button: .right)], true), ([.click(.element(4))], true), ([.click(.element(5))], true),
                         ([.click(.element(6))], false), ([.click(.element(3), button: .right), .key("escape")], false),
                         ([.click(.element(3), button: .right), .click(.element(1))], false)] {
        let keys = [Action.key("down"), .key("return")], isLeft = if case .click(_, .left, _) = open[0] { true } else { false }
        // A menu that was opened with a click is looked at before anything is chosen from it.
        let r = await Rig(FakeBrain([open[0]], open.dropFirst() + keys, [.done("ok")]))
        r.map.elements.with { $0 = (isLeft ? [UIElement(id: 7, role: "menuitem", label: "Copy", frame: CGRect(x: 0, y: 20, width: 10, height: 10))] : []) + [popup, bar, country] + $0 }
        r.ears.say("do that")
        #expect(await r.until { asks ? r.now.phase == .confirming : r.now.caption == "ok" }, "\(open)")
        #expect(r.motor.did.value.contains(.key("return")) != asks, "\(open)")
        await r.loop.shutdown()
    }
}

@Test func aWatchLooksAgainAfterWaitingForTheWords() async {
    let spot = CGRect(x: 0, y: 0, width: 10, height: 10)
    let r = await Rig(FakeBrain([.watch(WatchRule(trigger: .change(spot), response: .click, maxFires: 1, timeoutMs: 600))], [.done("ok")]))
    r.ears.say("press it when it changes")
    #expect(await r.until { r.now.caption == "Watching" })
    await r.rest(30)
    let u = r.ears.begin(); r.ears.partial(u, "hm", quiet: 0); await r.rest(20)
    r.eyes.out.send(ScreenFrame(seq: 2, time: Mono.now, image: blank, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), changedRect: spot))
    await r.rest(40)
    r.map.elements.with { $0[0].label = "Send" }
    r.ears.out.send(.nothing(utterance: u))
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

// MARK: finished work is not done twice

@Test func oneYesIsForOnePress() async {
    let r = await Rig(FakeBrain([[.action(send)], [.action(send)], [.action(send)], [.action(.done("never"))]]))
    r.brain.verdict.value = .notYet("no")
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("yes")
    #expect(await r.until { r.now.caption.hasPrefix("Did that once") })
    #expect(r.motor.did.value == [send])
    let told = r.brain.requests.value.last?.history.map(\.text).joined(separator: "|") ?? ""
    #expect(told.contains("Never repeat it"))
    await r.loop.shutdown()
}

@Test func theSameButtonMayBeAskedAgainAfterOtherWork() async {
    let r = await Rig(FakeBrain([[.action(send)], [.action(save), .action(send)], [.action(.done("Both sent"))]]))
    r.ears.say("send both")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("yes")
    #expect(await r.until { r.motor.did.value.count == 2 && r.now.phase == .confirming })
    r.ears.say("yes")
    #expect(await r.until { r.now.caption == "Both sent" })
    #expect(r.motor.did.value == [send, save, send])
    await r.loop.shutdown()
}

@Test func theBrainHearsWhatItsActionChanged() async {
    let r = await Rig(FakeBrain([[.action(save)], [.action(.done("ok"))]]))
    r.motor.after.value = { _ in r.map.elements.with { $0.append(UIElement(id: 9, role: "text", label: "Saved", frame: CGRect(x: 60, y: 0, width: 9, height: 9))) } }
    r.ears.say("press the save button")
    #expect(await r.until { r.now.caption == "ok" })
    let told = r.brain.requests.value.last?.history.map(\.text) ?? []
    #expect(told.contains { $0.hasPrefix("After that:") && $0.contains("Saved") })
    #expect(r.brain.requests.value.first?.history.contains { $0.text.hasPrefix("After that:") } == false)
    await r.loop.shutdown()
}

@Test func whatIsAlreadySoIsNotRepeatedAndEndsTheTask() async {
    let fill = Action.fill(.element(3), "Mira")
    let r = await Rig(FakeBrain([[.action(fill)]]))
    r.motor.after.value = { _ in r.map.elements.with { $0[2].value = "Mira" } }
    r.ears.say("write my name there")
    #expect(await r.until { r.motor.did.value.count == 1 && r.idle })
    #expect(r.motor.did.value == [fill])
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

@Test func oneLineThatIsAlreadySoDoesNotStopTheNext() async {
    let r = await Rig(FakeBrain([[.action(.fill(.element(3), "Mira")), .action(save)], [.action(.done("ok"))]]))
    r.map.elements.with { $0[2].value = "Mira" }
    r.ears.say("write my name and save")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func theSameThingAgainFirstAsksIfTheTaskIsFinished() async {
    let r = await Rig(FakeBrain([[.action(save)]]))
    r.ears.say("press the save button")
    #expect(await r.until { r.motor.did.value.count == 1 && r.idle })
    await r.rest(40)
    #expect(r.motor.did.value == [save])
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

@Test func theSameThingTwiceInOneAnswerIsMeant() async {
    let r = await Rig(FakeBrain([[.action(save), .action(save), .action(.done("ok"))]]))
    r.ears.say("press save two times")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [save, save])
    await r.loop.shutdown()
}

@Test func wordsJustWrittenAreNotTypedAgain() async {
    let fill = Action.fill(.element(3), "mira")
    let r = await Rig(FakeBrain([[.action(fill)], [.action(.type("mira\n"))]]))
    r.motor.after.value = { _ in r.map.elements.with { $0[2].value = "mira" } }
    r.ears.say("mira is the user name")
    #expect(await r.until { r.motor.did.value.count == 1 && r.idle })
    await r.rest(40)
    #expect(r.motor.did.value == [fill])
    await r.loop.shutdown()
}

@Test func aRepeatThatIsNotFinishedGoesOnAndStillEnds() async {
    let brain = FakeBrain([[.action(save)]]), r = await Rig(brain)
    brain.verdict.value = .notYet("not saved")
    r.ears.say("press the save button")
    #expect(await r.until { r.now.problem != nil })
    #expect(r.motor.did.value.count <= 6)
    #expect(brain.requests.value.last?.history.contains { $0.text.contains("not saved") } == true)
    await r.loop.shutdown()
}

@Test func openingTheMenuAgainAfterChoosingAsksIfTheTaskIsFinished() async {
    let open = Action.click(.element(4)), pick = Action.click(.element(5)), brain = FakeBrain([[.action(open)], [.action(pick)], [.action(open)], [.action(.done("ok"))]])
    for (verdict, clicks) in [(Verdict.success, [open, pick]), (.notYet("one more"), [open, pick, open])] {
        let r = await Rig(FakeBrain(brain.script))
        r.brain.verdict.value = verdict
        r.map.elements.with {
            $0.append(UIElement(id: 4, role: "menu", label: "Format", frame: CGRect(x: 60, y: 0, width: 9, height: 9)))
            $0.append(UIElement(id: 5, role: "menuitem", label: "Plain", frame: CGRect(x: 60, y: 20, width: 9, height: 9)))
        }
        r.ears.say("choose plain from the format menu")
        #expect(await r.until { r.motor.did.value.count == clicks.count && r.idle })
        #expect(r.motor.did.value == clicks)
        await r.loop.shutdown()
    }
}

@Test func pressingKeysThatDoNothingEndsSoon() async {
    let brain = FakeBrain([[.action(.key("esc"))]]), r = await Rig(brain)
    brain.verdict.value = .notYet("no")
    r.ears.say("close whatever that is")
    #expect(await r.until { r.now.problem != nil })
    #expect(r.motor.did.value.count <= 13)
    await r.loop.shutdown()
}

@Test func typingWithNoFieldFocusedIsNotSentAnywhere() async {
    let r = await Rig(FakeBrain([[.action(.type("hello"))], [.action(.done("ok"))]]))
    r.map.noFocus.value = true
    r.ears.say("write hello")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    #expect(r.brain.requests.value.last?.history.contains { $0.text.contains("Use fill") } == true)
    await r.loop.shutdown()
}

@Test func aWatchWithoutTheBrainEndsWell() async {
    for (label, problem) in [("Save", String?.none), ("Nowhere", "It never showed up.")] {
        let rule = WatchRule(trigger: .label(label), response: .click, timeoutMs: 150)
        let eyes = FakeEyes(), map = FakeMap(), motor = FakeMotor(), ears = FakeEars(), brain = FakeBrain([save])
        let loop = HandsLoop(parts: Parts(eyes: eyes, map: map, motor: motor, person: nil, ears: ears, brain: brain, reflex: WatchReflex(rule: rule), gate: FakeGate()))
        await loop.start()
        ears.say("press it the moment it shows")
        try? await Task.sleep(for: .milliseconds(400))
        #expect(loop.state.phase == .idle && loop.state.problem == problem, "\(label): \(loop.state)")
        #expect(motor.did.value.count == (problem == nil ? 1 : 0))
        #expect(brain.requests.value.isEmpty)
        await loop.shutdown()
    }
}

private struct WatchReflex: Reflex {
    let rule: WatchRule
    func match(_ text: String, isFinal: Bool, map: ScreenMap?) -> ReflexResult { isFinal ? .act([.watch(rule)]) : .none }
}

@Test func aClickOnAWindowBehindIsJudgedByThatApp() async {
    let click = Action.click(.point(CGPoint(x: 5, y: 5)))
    for (bundle, clicks) in [("app.secrets", 0), ("app.notes", 1)] {
        let r = await Rig(FakeBrain([[.action(click)], [.action(.done("ok"))]]))
        r.map.elements.with { $0[0].place = Place(appName: "Other", bundleID: bundle, windowTitle: "") }
        r.ears.say("press there")
        #expect(await r.until { r.now.caption == "ok" })
        #expect(r.motor.did.value.count == clicks, "\(bundle)")
        await r.loop.shutdown()
    }
}

// MARK: money and pictures of the state

@Test func headStartsShareTheMoneyOfTheirTask() async {
    let begun = Box(0), ears = FakeEars(), brain = FakeBrain([save], first: .milliseconds(20))
    var parts = Parts(eyes: FakeEyes(), map: FakeMap(), motor: FakeMotor(), person: nil, ears: ears, brain: brain, reflex: FakeReflex(), gate: FakeGate())
    parts.newTask = { begun.with { $0 += 1 } }
    let loop = HandsLoop(parts: parts)
    await loop.start()
    func wait(_ n: Int) async { let end = Mono.now + 2; while brain.requests.value.count < n, Mono.now < end { try? await Task.sleep(for: .milliseconds(2)) } }
    let u = ears.begin()
    for (i, t) in ["press the", "press the save", "press the save button"].enumerated() { ears.partial(u, t); await wait(i + 1) }
    ears.final(u, "press the save button twice"); await wait(4)
    #expect(brain.requests.value.count >= 4)
    #expect(begun.value == 1)
    ears.say("stop"); ears.say("now another task"); try? await Task.sleep(for: .milliseconds(80))
    #expect(begun.value == 2)
    await loop.shutdown()
}

@Test func theLastPictureOfTheStateIsTheNewest() async {
    for _ in 0..<200 {
        let b = Board(), s = b.stream()
        await withTaskGroup(of: Void.self) { g in for i in 1...8 { g.addTask { b.update { $0.steps = i } } } }
        b.finish()
        var last = -1
        for await x in s { last = x.steps }
        #expect(last == b.current.steps)
    }
}

/// Reads what the shared log got. Other tests write to it at the same time, so only a run's own words can be looked for.
/// "Secret" is none of them: it is also the log's name for why a task with a password cannot be remembered.
@Test func theLogTellsHowItWentButNotWhatWasSaid() async {
    let from = Trace.shared.all().count
    let r = await Rig(FakeBrain([.key("cmd+w")], [.key("cmd+w"), .type("zebra-quokka"), .done("quagga-quokka")], [.type("zebra-quokka"), .key("x"), .done("quagga-quokka")]))
    r.ears.say("okapi-quokka please")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("no")
    #expect(await r.until { r.idle && r.now.caption == "quagga-quokka" })
    let marks = Trace.shared.all().dropFirst(from), tags = marks.map { $0.name + " " + $0.tag }
    #expect(tags.contains("gate asked key cmd+w") && tags.contains("gate no") && tags.contains("task done") && tags.contains("request spoken"))
    #expect(tags.contains { $0.hasPrefix("effect type") && $0.hasSuffix("ok") } && tags.contains { $0.hasPrefix("effect key letter") })
    #expect(marks.contains { $0.name == "effect" && $0.numbers["letters"] == 12 })
    #expect(!Trace.shared.all().contains { m in ["zebra", "quagga", "okapi", "quokka"].contains { (m.name + m.tag).contains($0) } })
    await r.loop.shutdown()
}
