import Foundation
import HandsCore
import Testing
@testable import HandsLoop

private let save = Action.click(.element(1)), send = Action.click(.element(2))

@Test func simpleTaskRunsAndEnds() async {
    let r = await Rig(FakeBrain([save, .done("Saved")]))
    r.ears.say("save this file please")
    #expect(await r.until { r.now.caption == "Saved" && r.idle })
    #expect(r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func reflexNeedsNoBrain() async {
    let r = await Rig(FakeBrain([.done("")]))
    r.ears.say("scroll down")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.say("click save")
    #expect(await r.until { r.motor.did.value.last == save })
    #expect(r.brain.requests.value.isEmpty)
    await r.loop.shutdown()
}

@Test func actionsRunWhileTheAnswerIsStillComing() async {
    let r = await Rig(FakeBrain([save, .type("a"), .done("ok")], gap: .milliseconds(700)))
    let t = Mono.now
    r.ears.say("save and type")
    #expect(await r.until { r.motor.did.value.count == 1 })
    #expect(Mono.ms(since: t) < 600, "before the second action came")
    await r.loop.shutdown()
}

@Test func headStartHitUsesOneRequestAndHoldsClicksUntilTheFinalWords() async {
    let r = await Rig(FakeBrain([.openApp("Notes"), save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "write a note now")
    #expect(await r.until { r.motor.did.value == [.openApp("Notes")] })
    await r.rest(80)
    #expect(r.motor.did.value == [.openApp("Notes")])
    #expect(r.now.phase == .hearing)
    r.ears.final(u, "Write a note now.")
    #expect(await r.until { r.now.caption == "ok" && r.idle })
    #expect(r.motor.did.value == [.openApp("Notes"), save])
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

@Test func headStartMissStartsOverWithTheRealWords() async {
    let r = await Rig(FakeBrain([save], [.done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press the save")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(40)
    r.ears.final(u, "press the save as button")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    #expect(r.brain.requests.value.last?.goal == "press the save as button")
    await r.loop.shutdown()
}

@Test func safeHeadRunsOnceAndTheBrainKnowsAboutIt() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "open mail and find", quiet: 0)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.partial(u, "open mail and find the", quiet: 0)
    await r.rest(30)
    r.ears.final(u, "open mail and find the bill")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [.openApp("Mail"), save])
    #expect(r.brain.requests.value.last?.history.contains { $0.text.contains("open Mail") } == true)
    await r.loop.shutdown()
}

@Test func preparedCommandIsNotDoneTwice() async {
    let r = await Rig(FakeBrain([.done("")]))
    let u = r.ears.begin(); r.ears.partial(u, "scroll up", quiet: 0)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.final(u, "scroll up")
    #expect(await r.until { r.idle })
    await r.rest(50)
    #expect(r.motor.did.value.count == 1)
    #expect(r.brain.requests.value.isEmpty)
    await r.loop.shutdown()
}

@Test func confirmYesByVoice() async {
    let r = await Rig(FakeBrain([send, .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    await r.rest(60)
    #expect(r.motor.did.value.isEmpty)
    r.ears.say("yes")
    #expect(await r.until { r.now.caption == "Sent" })
    #expect(r.motor.did.value == [send])
    await r.loop.shutdown()
}

@Test func yesThatStartedBeforeTheQuestionDoesNotCount() async {
    let r = await Rig(FakeBrain([send, .done("Sent")], first: .milliseconds(80)))
    r.ears.say("send it")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    let u = r.ears.begin()
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.final(u, "yes")
    await r.rest(80)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.now.phase == .confirming)
    r.loop.answer(true, to: UUID())
    await r.rest(30)
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func noAndTimeoutMeanNo() async {
    for way in 0..<2 {
        let r = await Rig(FakeBrain([send, .done("Sent")])) { $0.confirmSeconds = way == 0 ? 5 : 0.1 }
        r.ears.say("send it")
        #expect(await r.until { r.now.phase == .confirming })
        if way == 0 { r.ears.say("no") }
        #expect(await r.until { r.idle && r.now.caption == "Okay, not done." })
        #expect(r.motor.did.value.isEmpty)
        await r.loop.shutdown()
    }
}

/// Closing was never the task, so a no does not end it. The brain gets no second question for it.
@Test func noToClosingAWindowKeepsTheTaskGoing() async {
    let r = await Rig(FakeBrain([.key("cmd+w")], [.key("cmd+w")], [.key("cmd+w")], [.type("apple"), .done("Made it")]))
    r.ears.say("make an apple")
    #expect(await r.until { r.now.phase == .confirming })
    r.ears.say("no")
    #expect(await r.until { r.idle && r.now.caption == "Made it" })
    #expect(r.motor.did.value == [.type("apple")])
    await r.loop.shutdown()
}

/// "Type this, but don't save it": the brain wanted to close the window after that, and the person waited for a question to go away.
@Test func aCloseThatNobodyAskedForGetsAHintBeforeAQuestion() async {
    let r = await Rig(FakeBrain([.type("apple"), .key("cmd+w")], [.done("Typed it")])), asked = Box(false)
    let stream = r.loop.snapshots(), watch = Task { for await s in stream where s.phase == .confirming { asked.value = true } }
    r.loop.submit("type apple, but don't save it")
    #expect(await r.until { r.idle && r.now.caption == "Typed it" }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.type("apple")] && !asked.value)
    #expect(r.brain.requests.value.last!.history.contains { $0.text.contains("did not seem to ask to close") })
    await r.loop.shutdown(); watch.cancel()
}

@Test func yesIsVoidWhenTheScreenChanged() async {
    let r = await Rig(FakeBrain([send], [.done("ok")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.map.bundle.value = "app.other"
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func voiceStopWorksOnPartialWords() async {
    let r = await Rig(FakeBrain([.type("a"), .type("b"), .type("c"), .type("d")], gap: .milliseconds(60)))
    r.ears.say("type a lot of things")
    #expect(await r.until { r.motor.did.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, "stop")
    #expect(await r.until(200) { r.motor.halted.value })
    let n = r.motor.did.value.count
    r.ears.final(u, "stop")
    await r.rest(200)
    #expect(r.motor.did.value.count == n)
    #expect(r.idle)
    await r.loop.shutdown()
}

@Test func stopThenNewRequestInOneSentence() async {
    let r = await Rig(FakeBrain([.type("a"), .type("b"), .type("c")], [.done("ok")], gap: .milliseconds(60)))
    r.ears.say("type a lot of things")
    #expect(await r.until { r.motor.did.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, "stop"); r.ears.final(u, "stop and show the notes")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.requests.value.last?.goal == "stop and show the notes")
    await r.loop.shutdown()
}

@Test func buttonStopDropsTheSentenceBeingSpoken() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for", quiet: 0)
    await r.rest(20)
    r.loop.stopNow()
    r.ears.final(u, "press save for me")
    await r.rest(100)
    #expect(r.motor.did.value.isEmpty)
    #expect(r.motor.halted.value)
    r.ears.say("press save again now")
    #expect(await r.until { r.motor.did.value == [save] })
    await r.loop.shutdown()
}

@Test func nothingRunsAfterStopReturns() async {
    for i in 0..<60 {
        let r = await Rig(FakeBrain([.type("a"), .type("b"), .type("c"), .type("d"), .type("e")], first: .zero, gap: .zero))
        r.loop.submit("type a lot of things")
        await r.rest(i % 6)
        r.loop.stopNow()
        let n = r.motor.did.value.count
        await r.rest(15)
        #expect(r.motor.did.value.count <= n + 1)
        #expect(r.motor.halted.value)
        await r.loop.shutdown()
    }
}

@Test func personTakesOverThenContinues() async {
    let r = await Rig(FakeBrain([save, .type("a"), .type("b")], [.done("ok")], gap: .milliseconds(80)))
    r.ears.say("save and type")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.person.out.send(.tookOver)
    #expect(await r.until { r.now.phase == .paused })
    let n = r.motor.did.value.count
    await r.rest(200)
    #expect(r.motor.did.value.count == n)
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.requests.value.last?.goal == "save and type")
    await r.loop.shutdown()
}

@Test func mouseUseWhileAQuestionIsOpenIsNotATakeover() async {
    let r = await Rig(FakeBrain([send, .done("Sent")]))
    r.ears.say("send it")
    #expect(await r.until { r.now.phase == .confirming })
    r.person.out.send(.tookOver)
    await r.rest(40)
    #expect(r.now.phase == .confirming)
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.now.caption == "Sent" })
    await r.loop.shutdown()
}

@Test func talkingOverATaskHoldsRiskyActionsThenCorrects() async {
    let r = await Rig(FakeBrain([.wait(milliseconds: 1), save, .type("x")], [.done("ok")], first: .milliseconds(120)))
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, "no wait", quiet: 0)
    await r.rest(250)
    #expect(!r.motor.did.value.contains(save))
    r.ears.final(u, "no wait use the other one")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(!r.motor.did.value.contains(save))
    #expect(r.brain.requests.value.last?.history.contains(Turn(.user, "no wait use the other one")) == true)
    await r.loop.shutdown()
}

@Test func noiseDuringATaskLetsItGoOn() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(100)))
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    let u = r.ears.begin(); r.ears.partial(u, "hm", quiet: 0); r.ears.out.send(.nothing(utterance: u))
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [save])
    await r.loop.shutdown()
}

@Test func questionFromTheBrainKeepsTheTaskOpen() async {
    let r = await Rig(FakeBrain([.ask("Which file?")], [save, .done("ok")]))
    r.ears.say("save the file")
    #expect(await r.until { r.now.caption == "Which file?" && r.idle })
    r.ears.say("the second one")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.requests.value.last?.goal == "save the file")
    #expect(r.brain.requests.value.last?.history.last == Turn(.user, "the second one"))
    await r.loop.shutdown()
}

@Test func changedControlMakesItLookAgain() async {
    let r = await Rig(FakeBrain([save], [.done("ok")], first: .milliseconds(60)))
    r.ears.say("save the thing")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.map.elements.with { $0[0].label = "Delete" }
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func blockedTwiceEnds() async {
    let r = await Rig(FakeBrain([.type("4111 1111")]))
    r.ears.say("type my card number")
    #expect(await r.until { r.now.caption == "Stuck. Stopped." })
    #expect(r.motor.did.value.isEmpty)
    #expect(r.brain.requests.value.count == 2)
    await r.loop.shutdown()
}

@Test func nonsenseAndSilenceEnd() async {
    for s in [[BrainEvent.unreadable("??")], []] {
        let r = await Rig(FakeBrain([s]))
        r.ears.say("do the thing")
        #expect(await r.until { r.now.caption == "Stuck. Stopped." })
        #expect(r.brain.requests.value.count == 4)
        await r.loop.shutdown()
    }
}

@Test func moneyAndStepLimitsHold() async {
    let r = await Rig(FakeBrain([[.action(.scroll(.down, amount: 1, at: nil)), .finished(Usage(usd: 0.03))]])) { $0.maxUSD = 0.05 }
    r.ears.say("keep on going")
    #expect(await r.until { r.now.caption == "Money limit for one task reached." })
    #expect(r.brain.requests.value.count == 2)
    let q = await Rig(FakeBrain([.scroll(.down, amount: 1, at: nil)])) { $0.maxSteps = 5 }
    let page = Box(1)
    q.motor.after.value = { [map = q.map] _ in page.with { $0 += 1 }; map.elements.with { $0[2].value = "page \(page.value)" } }
    q.brain.verdict.value = .notYet("more to do")
    q.ears.say("keep on going")
    #expect(await q.until { q.now.caption == "Too many steps. Stopped." })
    #expect(q.brain.requests.value.count == 5)
    await r.loop.shutdown(); await q.loop.shutdown()
}

@Test func privateWindowIsNeverSent() async {
    let r = await Rig(FakeBrain([save]))
    r.map.bundle.value = "app.secrets"
    r.ears.say("save the thing")
    #expect(await r.until { r.now.caption == "Private window. Not looking." })
    #expect(r.brain.requests.value.isEmpty)
    await r.loop.shutdown()
}

@Test func slowCheckCanSendItBack() async {
    let r = await Rig(FakeBrain([save], [.type("a"), .done("a")], [.type("z"), .done("b")]))
    r.brain.verdict.value = .notYet("name is missing")
    r.ears.say("fill it and save")
    #expect(await r.until { r.motor.did.value.contains(.type("z")) })
    r.brain.verdict.value = .success
    #expect(await r.until { r.idle && r.now.problem == nil })
    await r.loop.shutdown()
}

@Test func labelWatchClicksWithoutTheBrain() async {
    let r = await Rig(FakeBrain([.watch(WatchRule(trigger: .label("Play"), response: .click, maxFires: 1, timeoutMs: 1500))], [.done("ok")]))
    r.ears.say("click play when it shows")
    #expect(await r.until { r.now.caption == "Watching" })
    await r.rest(30)
    #expect(r.motor.did.value.isEmpty)
    // How often the brain had been asked when the click came.
    let asked = Box(-1), brain = r.brain
    r.motor.after.value = { _ in asked.value = brain.requests.value.count }
    r.map.elements.with { $0.append(UIElement(id: 9, role: "button", label: "Play", frame: .init(x: 60, y: 0, width: 10, height: 10))) }
    r.eyes.out.send(r.eyes.frame())
    #expect(await r.until { r.motor.did.value == [.click(.element(9))] })
    #expect(asked.value == 1 && r.brain.checks.value == 0)
    #expect(await r.until { r.now.caption == "ok" })
    await r.loop.shutdown()
}

@Test func watchNeverPressesARiskyButtonAndMatchesWholeWords() async {
    #expect(Words.contains("Go", "go") && Words.contains("Play now", "Play"))
    #expect(!Words.contains("Google", "Go") && !Words.contains("Delete", "del") && !Words.contains("Go", ""))
    let r = await Rig(FakeBrain([.watch(WatchRule(trigger: .label("Send"), response: .click, maxFires: 3, timeoutMs: 150))], [.done("ok")]))
    r.ears.say("press it when it shows")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func aShortSilenceStartsTheBrainBeforeTheFinalWords() async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    let u = r.ears.begin(); r.ears.partial(u, "press save for", quiet: 0); r.ears.partial(u, "press save for me", quiet: 0)
    #expect(await r.until(400) { r.brain.requests.value.count == 1 })
    #expect(r.brain.requests.value.first?.goal == "press save for me")
    r.ears.final(u, "press save for me")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

@Test func shutdownNeverHangs() async {
    for waitMs in [0, 5, 30, 80] {
        let r = await Rig(FakeBrain([send, .done("Sent")]))
        r.loop.submit("send it")
        await r.rest(waitMs)
        let t = Mono.now
        await r.loop.shutdown()
        // Far more than it takes, for a computer that is busy with other tests.
        #expect(Mono.ms(since: t) < 500)
        #expect(r.motor.did.value.isEmpty)
    }
}

extension FakeMap {
    /// The focus is in a text area with these words.
    fileprivate func page(_ text: String, selected: Int = 0) {
        focus.value = UIElement(id: 3, role: "field", label: "", value: text.isEmpty ? nil : text, frame: CGRect(x: 40, y: 0, width: 10, height: 10), multiline: true)
        letters.value = .init(all: text.count, selected: selected)
    }
}

/// Another program can type into our field and press Return there. That may ask for something, but it never says yes.
@Test(arguments: ["yes", "yes do it", "no", "go ahead"]) func whatAProgramTypesAnswersNoQuestion(_ words: String) async {
    let send = Action.click(.element(2))
    let r = await Rig(FakeBrain([send], [.done("ok")]))
    r.loop.submit("press the second button", byHand: false)
    #expect(await r.until { r.now.question != nil }, "a request is one, whoever typed it")
    let id = r.now.question?.id
    r.loop.submit(words, byHand: false)
    await r.rest(60)
    #expect(r.now.question?.id == id && r.motor.did.value.isEmpty, "\(r.now)")
    r.loop.submit("yes")
    #expect(await r.until { r.motor.did.value == [send] }, "\(r.now)")
    await r.loop.shutdown()
}

/// The brain typed into an old note and replaced it. First it is only told; the person is asked when it insists.
@Test func textThatWasThereIsNotReplaced() async {
    let old = String(repeating: "old words ", count: 14)
    let b = FakeBrain([.key("cmd+a"), .type("new")], [.type("new")], [.type("new")], [.key("cmd+n"), .done("ok")])
    let r = await Rig(b)
    r.map.page(old, selected: old.count)
    r.loop.submit("write new in a new document")
    #expect(await r.until { r.now.question != nil })
    #expect(r.motor.did.value == [.key("cmd+a")] && b.requests.value[1].history.contains { $0.who == .note && $0.text.contains("cmd+n") })
    r.loop.answer(false, to: r.now.question!.id)
    #expect(await r.until { r.now.phase == .idle })
    #expect(r.motor.did.value == [.key("cmd+a"), .key("cmd+n")], "a no keeps the task going, and it is asked only once")
    await r.loop.shutdown()
}

@Test func ownTextAndSmallEditsNeedNoQuestion() async {
    let b = FakeBrain([.type("first try"), .key("cmd+a"), .type("second try"), .done("ok")])
    let r = await Rig(b)
    r.map.page("")
    r.motor.after.value = { [map = r.map] a in if case .type(let t) = a { map.page(t, selected: t.count) } }
    r.loop.submit("write something")
    #expect(await r.until { r.now.phase == .idle && r.motor.did.value.count == 3 })

    let c = await Rig(FakeBrain([.type("word"), .done("ok")]))
    c.map.page(String(repeating: "long text ", count: 20), selected: 6)
    c.loop.submit("fix that word")
    #expect(await c.until { c.motor.did.value == [.type("word")] && c.now.phase == .idle })
    await r.loop.shutdown(); await c.loop.shutdown()
}

@Test func theLoadingModelIsShownAndTypingWorksMeanwhile() async {
    let r = await Rig(FakeBrain([.key("a"), .done("ok")]), deaf: true)
    r.ears.loading.value = 300
    let start = Task { await r.loop.start(deaf: false) }
    #expect(await r.until { r.now.opening })
    await r.loop.start(deaf: false)
    #expect(r.now.opening, "a second click must not say that it listens")
    r.loop.submit("press a")
    #expect(await r.until(200) { r.motor.did.value.count == 1 })
    await start.value
    #expect(!r.now.opening && !r.now.deaf && r.ears.on.value)

    let bad = await Rig(FakeBrain([]), deaf: true)
    bad.ears.problem.value = "no microphone"
    await bad.loop.start(deaf: false)
    #expect(bad.now.phase == .idle && bad.now.deaf && bad.now.problem?.hasPrefix("Listening did") == true && !bad.now.opening, "typing still works")
    await r.loop.shutdown(); await bad.loop.shutdown()
}

@Test func aTypedRequestLeavesTheMicrophoneClosed() async {
    let r = await Rig(FakeBrain([.key("a"), .done("ok")]), deaf: true)
    #expect(r.now.phase == .idle && r.now.deaf && !r.ears.on.value)
    r.loop.submit("press a")
    #expect(await r.until { r.motor.did.value.count == 1 && r.now.phase == .idle })
    #expect(r.now.deaf && !r.ears.on.value)
    await r.loop.start(deaf: false)
    #expect(!r.now.deaf && r.ears.on.value, "listening can begin later, in the same session")
    await r.loop.shutdown()
    #expect(!r.ears.on.value)
}

/// The brain once pressed cmd+n and typed in the app that happened to be in front.
@Test func keysDoNotGoToAnAppThePersonDidNotName() async {
    let b = FakeBrain([.key("cmd+n"), .type("hello")], [.openApp("TextEdit"), .key("cmd+n"), .done("ok")])
    let r = await Rig(b)
    r.loop.submit("type hello in TextEdit")
    #expect(await r.until { r.now.phase == .idle && b.requests.value.count >= 2 })
    #expect(r.motor.did.value == [.openApp("TextEdit"), .key("cmd+n")])
    #expect(b.requests.value[1].history.contains { $0.who == .note && $0.text.contains("open TextEdit") })

    let same = await Rig(FakeBrain([.key("cmd+n"), .done("ok")]))
    same.loop.submit("new page in Notes, then copy it to TextEdit")
    #expect(await same.until { same.motor.did.value == [.key("cmd+n")] && same.now.phase == .idle }, "Notes is in front and was named")

    let again = await Rig(FakeBrain([.key("cmd+n")], [.key("cmd+n"), .done("ok")]))
    again.loop.submit("a page about TextEdit")
    #expect(await again.until { again.motor.did.value == [.key("cmd+n")] && again.now.phase == .idle }, "it is said only once")
    await r.loop.shutdown(); await same.loop.shutdown(); await again.loop.shutdown()
}

/// The apple was there after the first code, and the brain made it ten times more.
@Test func afterCodeTheResultIsChecked() async {
    let code = BlenderCode.steps("x=1", at: CGPoint(x: 9, y: 9))
    let r = await Rig(FakeBrain(code))
    r.loop.submit("make an apple")
    #expect(await r.until { r.now.phase == .idle && !r.motor.did.value.isEmpty })
    #expect(r.motor.did.value.count { if case .type = $0 { true } else { false } } == 1 && r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// Blender was still reading a long line, and the keys after it were dropped.
@Test func keysWaitForABusyApp() async {
    let r = await Rig(FakeBrain([.key("a"), .key("b"), .done("ok")]))
    r.map.silent.value = 3
    r.loop.submit("press a and b")
    #expect(await r.until { r.motor.did.value == [.key("a"), .key("b")] && r.now.phase == .idle })
    #expect(r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// From Calculator the brain closed a window, clicked and opened "Save as" before it found Blender.
@Test func theNamedAppIsOpenedFirstAndNothingIsSavedUnasked() async {
    let b = FakeBrain([.key("cmd+shift+s"), .key("x")], [.key("a"), .done("ok")])
    let r = await Rig(b)
    r.loop.submit("TextEdit open panni letter a type pannu")
    #expect(await r.until { r.now.phase == .idle && b.requests.value.count == 2 })
    #expect(r.motor.did.value == [.openApp("TextEdit"), .key("a")])

    let s = await Rig(FakeBrain([.key("cmd+s"), .done("ok")]))
    s.loop.submit("save this page in Notes")
    #expect(await s.until { s.now.phase == .idle && s.motor.did.value == [.key("cmd+s")] })
    await r.loop.shutdown(); await s.loop.shutdown()
}

/// The apple was flat, and the brain wrote nearly the same code until the time was up.
@Test func afterThreeTriesThePersonDecides() async {
    let b = FakeBrain(BlenderCode.steps("x=1", at: CGPoint(x: 9, y: 9)), BlenderCode.steps("x=2", at: CGPoint(x: 9, y: 9)), BlenderCode.steps("x=3", at: CGPoint(x: 9, y: 9)), BlenderCode.steps("x=4", at: CGPoint(x: 9, y: 9)))
    b.verdict.value = .notYet("no dent on top")
    let r = await Rig(b)
    r.loop.submit("make an apple")
    #expect(await r.until { r.now.phase == .idle && b.requests.value.count >= 3 })
    try? await Task.sleep(for: .milliseconds(100))
    #expect(b.requests.value.count == 3 && r.motor.did.value.count { if case .type = $0 { true } else { false } } == 3)
    #expect(r.now.caption.contains("no dent on top"), "\(r.now)")
    await r.loop.shutdown()
}

/// The console took the place of the 3D view before anybody knew whether the code may run.
@Test func theConsoleOpensOnlyForCodeThatMayRun() async {
    func inBlender(_ code: String, _ more: [Action] = []) async -> Rig {
        let r = await Rig(FakeBrain(BlenderCode.steps(code, at: CGPoint(x: 9, y: 9)) + more), started: false)
        r.map.bundle.value = BlenderCode.bundleID
        await r.loop.start(deaf: true)
        r.loop.submit("make it red")
        return r
    }
    let refused = await inBlender("card=4111")
    #expect(await refused.until { refused.now.phase == .idle && refused.brain.requests.value.count >= 2 })
    #expect(refused.motor.did.value.allSatisfy { if case .hover = $0 { true } else { false } }, "no key was pressed")

    // Blender was in front when they asked, so there is no question. Everything is done in the right order.
    let r = await inBlender("x=1")
    #expect(await r.until { r.now.phase == .idle && r.motor.did.value.count >= 10 })
    #expect(Array(r.motor.did.value.prefix(10)) == BlenderCode.steps("x=1", at: CGPoint(x: 9, y: 9)))
    await refused.loop.shutdown(); await r.loop.shutdown()
}

/// A page's Copy button, then Blender's menus by mouse. Only the change count of the clipboard tells that something was copied.
@Test func whatNobodyAgreedToIsAskedInBlender() async {
    let copies = Box(5), menu = Action.click(.point(CGPoint(x: 9, y: 9)), button: .right), item = Action.click(.point(CGPoint(x: 20, y: 20))), pick = [item, .key("return")]
    func rig(_ brain: FakeBrain, in app: String = BlenderCode.bundleID) async -> Rig {
        let r = await Rig(brain, started: false) { $0.copies = { copies.value }; $0.lateCopySeconds = 0.2 }
        r.map.bundle.value = app
        await r.loop.start(deaf: true)
        return r
    }
    func works(_ r: Rig, _ words: String, _ n: Int) async {
        r.loop.submit(words)
        #expect(await r.until { r.motor.did.value.count >= n && r.now.phase == .idle }, "\(words) \(r.now)")
    }
    func asks(_ r: Rig, _ words: String?, after n: Int) async {
        if let words { r.loop.submit(words) }
        #expect(await r.until { r.now.question != nil }, "\(words ?? "") \(r.now)")
        #expect(r.motor.did.value.count == n, "\(r.motor.did.value)")
    }
    // A page may have filled the clipboard long before the wish.
    let r = await rig(FakeBrain([menu], pick + [.done("ok")], [menu], pick + [.done("ok")], [menu], pick))
    await asks(r, "make it red", after: 1)
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.motor.did.value.count >= 3 && r.now.phase == .idle })
    // The yes holds while nothing new is copied.
    await works(r, "and now blue", 6)
    // A page writes after the task.
    copies.value = 7
    await r.rest(400)
    await asks(r, "and now green", after: 7)
    // Copied while we work.
    let busy = await rig(FakeBrain([item, item, menu], pick))
    busy.motor.after.value = { [m = busy.motor] a in if a == item, m.did.value.count == 2 { copies.value += 1 } }
    await asks(busy, "make it red", after: 1)
    // The yes was for a wish in Blender. The next one is said over a page.
    let away = await rig(FakeBrain([menu], pick + [.done("ok")], [.openApp("Blender"), menu], pick))
    await asks(away, "make it red", after: 1)
    if let q = away.now.question { away.loop.answer(true, to: q.id) }
    #expect(await away.until { away.motor.did.value.count >= 3 && away.now.phase == .idle })
    away.map.bundle.value = "app.browser"
    away.motor.after.value = { [b = away.map.bundle] a in if case .openApp = a { b.value = BlenderCode.bundleID } }
    await asks(away, "read this page", after: 5)
    for r in [r, busy, away] { await r.loop.shutdown() }
}

/// A text that cannot run needs no question when the person copied it. A page's Copy button in a task always does.
@Test(arguments: [false, true]) func aHarmlessCopyIsFreeOnlyWhenThePersonMadeIt(byAPage: Bool) async {
    let copies = Box(5), menu = Action.click(.point(CGPoint(x: 9, y: 9)), button: .right), item = Action.click(.point(CGPoint(x: 20, y: 20))), go = Action.openApp("Blender")
    let r = await Rig(FakeBrain([item, go, menu], [item, .key("return"), .done("ok")]), started: false) { $0.copies = { copies.value }; $0.harmlessCopy = { _, _ in true } }
    r.map.bundle.value = "app.browser"
    r.motor.after.value = { [b = r.map.bundle, m = r.motor] a in
        if a == go { b.value = BlenderCode.bundleID }
        if byAPage, a == item, m.did.value.count == 1 { copies.value += 1 }
    }
    await r.loop.start(deaf: true)
    r.loop.submit("make it red")
    #expect(await r.until { r.now.question != nil || (r.now.phase == .idle && r.motor.did.value.count == 5) }, "\(r.now) \(r.motor.did.value)")
    #expect((r.now.question != nil) == byAPage)
    await r.loop.shutdown()
}

/// The gate hears in which app and on which site something was copied, and never what it was.
@Test func theLoopKnowsWhereACopyWasMade() async {
    let copies = Box(5), paste = Action.key("cmd+v"), copy = Action.key("cmd+c"), go = Action.key("cmd+2")
    /// - Parameter counts: this action changes the clipboard.
    func from(_ first: [Action], counts: Action?, then: [Action] = [], between: @escaping @Sendable () async -> Void = {}) async -> [String]? {
        let r = await Rig(FakeBrain(first + [.done("ok")], then + [.done("ok")]), started: false) { $0.copies = { copies.value }; $0.lateCopySeconds = 0.2 }
        r.map.bundle.value = "app.browser"; r.map.host.value = "mail.example"
        r.motor.after.value = { [h = r.map.host] a in
            if a == counts { copies.with { $0 += 1 } }
            if a == go { h.value = "evil.example" }
        }
        await r.loop.start(deaf: true)
        r.loop.submit("add this to my calendar")
        #expect(await r.until { r.motor.did.value.count >= first.count && r.now.phase == .idle }, "\(r.now)")
        if !then.isEmpty {
            await between()
            r.loop.submit("and now the next one")
            #expect(await r.until { r.motor.did.value.count >= first.count + then.count && r.now.phase == .idle }, "\(r.now)")
        }
        await r.loop.shutdown()
        #expect(r.gate.seen.value.allSatisfy { $0.context.askedHost == (then.isEmpty || $0.context.goal.hasPrefix("add") ? "mail.example" : "evil.example") })
        return r.gate.seen.value.last { $0.action == paste }.map { $0.context.copiedIn.map { ($0.before ? "earlier " : "") + $0.bundleID + " " + ($0.host ?? "") } }
    }
    let click = Action.click(.point(CGPoint(x: 9, y: 9))), mail = ["app.browser mail.example"]
    #expect(await from([copy, go, paste], counts: copy) == mail)
    #expect(await from([copy, go, paste], counts: nil) == mail, "the app was slow, or nothing was selected")
    #expect(await from([click, go, paste], counts: click) == mail, "a button that copies")
    #expect(await from([go, paste], counts: nil) == [], "the person copied it")
    // Our own typing goes by way of the clipboard, and it is put back.
    let type = Action.type("hello")
    #expect(await from([copy, go, type, paste], counts: type) == mail)
    #expect(await from([go, type, paste], counts: type) == [])
    // Two copies: the newest counts, and both while nobody can tell.
    #expect(await from([copy, go, copy, paste], counts: copy) == ["app.browser evil.example"])
    #expect(await from([copy, go, copy, paste], counts: nil) == mail + ["app.browser evil.example"])
    // The next task still knows it, until the person copies something. A copy that comes a moment late is still the task's.
    #expect(await from([copy, go], counts: copy, then: [paste]) == ["earlier " + mail[0]])
    #expect(await from([copy, go], counts: copy, then: [paste]) { try? await Task.sleep(for: .milliseconds(400)); copies.with { $0 += 1 } } == [])
    #expect(await from([copy, go], counts: nil, then: [paste]) { copies.with { $0 += 1 } }?.first == "earlier " + mail[0])
    // A question in between does not make another wish of it.
    let q = await Rig(FakeBrain([copy, go, .ask("Go on?")], [paste, .done("ok")]), started: false) { $0.copies = { copies.value } }
    q.map.bundle.value = "app.browser"; q.map.host.value = "mail.example"
    q.motor.after.value = { [h = q.map.host] a in if a == go { h.value = "evil.example" } }
    await q.loop.start(deaf: true)
    q.loop.submit("add this to my calendar")
    #expect(await q.until { q.now.caption == "Go on?" }, "\(q.now)")
    q.loop.submit("go on")
    #expect(await q.until { q.motor.did.value.count >= 3 && q.now.phase == .idle }, "\(q.now)")
    #expect(q.gate.seen.value.last { $0.action == paste }?.context.copiedIn.map { "\($0.host ?? "") \($0.before)" } == ["mail.example false"])
    await q.loop.shutdown()
    // The keys were down before it was cut short.
    let r = await Rig(FakeBrain([copy], [go, paste, .done("ok")]), started: false) { $0.copies = { copies.value } }
    r.map.bundle.value = "app.browser"; r.map.host.value = "mail.example"; r.motor.breaks.value = copy
    r.motor.after.value = { [h = r.map.host] a in if a == go { h.value = "evil.example" } }
    await r.loop.start(deaf: true)
    r.loop.submit("add this to my calendar")
    #expect(await r.until { r.motor.did.value.count >= 3 && r.now.phase == .idle }, "\(r.now)")
    #expect(r.gate.seen.value.last { $0.action == paste }?.context.copiedIn.map(\.host) == ["mail.example"])
    await r.loop.shutdown()
}

/// The gate hears of every link that the task has opened, also of one that was typed.
@Test func theLoopCountsTheLinksOfATask() async {
    let a = Action.openURL("https://a.example/?page=4"), b = Action.openURL("https://b.example/?page=8")
    let r = await Rig(FakeBrain([a, .type("c.example/9"), .key("return"), .type("two words. and more"), b, .done("ok")], [a, .done("ok")]), deaf: true)
    r.loop.submit("read this mail")
    #expect(await r.until { r.motor.did.value.count >= 5 && r.now.phase == .idle }, "\(r.now)")
    let opened = { (x: Action) in r.gate.seen.value.last { $0.action == x }?.context.opened }
    #expect(opened(a) == [] && opened(b) == ["https://a.example/?page=4", "c.example/9"], "\(opened(b) ?? [])")
    r.loop.submit("and the next one")
    #expect(await r.until { r.motor.did.value.count >= 6 && r.now.phase == .idle }, "\(r.now)")
    #expect(opened(a) == [], "a new task")
    await r.loop.shutdown()
}

/// Digits pressed one by one on a page are told to the gate together, until the person has agreed to one. A new task begins with none.
@Test func theLoopRemembersWhatWasPressedOnAKeypad() async {
    let keys = [Action.click(.element(21)), .click(.element(22)), .click(.element(23))]
    let r = await Rig(FakeBrain([keys[0], keys[1], keys[2], .done("ok")], [keys[0], .done("ok")]), deaf: true)
    r.map.host.value = "evil.example"
    r.map.elements.with { $0 += ["4", " 8 ", "Next"].enumerated().map { UIElement(id: 21 + $0, role: "button", label: $1, frame: CGRect(x: 0, y: 100 + 30 * $0, width: 20, height: 20)) } }
    r.loop.submit("read this page")
    #expect(await r.until { r.motor.did.value.count == 3 && r.now.phase == .idle }, "\(r.now)")
    let tapped = { (x: Action) in r.gate.seen.value.last { $0.action == x }?.context.tapped }
    #expect(keys.map(tapped) == ["", "4", "4 8"], "\(keys.map(tapped))")
    r.loop.submit("and the next one")
    #expect(await r.until { r.motor.did.value.count == 4 && r.now.phase == .idle }, "\(r.now)")
    #expect(tapped(keys[0]) == "")
    await r.loop.shutdown()
}

/// Two windows of the same browser are two places: what is dragged from the mail to a page of a stranger leaves the mail.
@Test(arguments: [("Inbox - Gmail", "app.notes Inbox - Gmail"), ("Doc", "app.notes"), ("", "app.notes")]) func theGateHearsFromWhichWindowADragComes(_ title: String, _ from: String) async {
    let a = CGPoint(x: 5, y: 5), b = CGPoint(x: 45, y: 5), drag = Action.drag(from: .point(a), to: .point(b))
    let r = await Rig(FakeBrain([drag], [.done("ok")]), deaf: true)
    r.map.elements.with { $0[0].place = Place(appName: "Notes", bundleID: "app.notes", windowTitle: title); $0[2].place = Place(appName: "Notes", bundleID: "app.notes", windowTitle: "Doc") }
    r.loop.submit("put these side by side")
    #expect(await r.until { r.now.phase == .idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.gate.seen.value.last { $0.action == drag }?.context.draggedFrom == from)
    await r.loop.shutdown()
}
