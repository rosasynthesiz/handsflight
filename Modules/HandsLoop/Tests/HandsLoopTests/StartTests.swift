import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// The start, what goes wrong with it, and ears that end.

private let save = Action.click(.element(1))

extension Rig { fileprivate var open: Bool { ears.on.value || eyes.on.value || person.on.value } }

/// Which part fails, and which of the others is slow. Whatever the order, nothing stays open.
@Test(arguments: ["eyes", "person", "ears"], [(0, 0), (0, 80), (80, 0), (60, 120)]) func aFailedStartLeavesNothingOpen(_ part: String, _ slow: (eyes: Int, ears: Int)) async {
    for stubborn in [false, true] {
        let r = await Rig(FakeBrain([save, .done("")]), started: false)
        r.eyes.startDelay.value = .milliseconds(slow.eyes); r.ears.loading.value = slow.ears; r.ears.stubborn.value = stubborn; r.ears.device.value = 30
        switch part { case "eyes": r.eyes.problem.value = "No screen."; case "person": r.person.problem.value = "No keys."; default: r.ears.said.value = "No sound." }
        await r.loop.start()
        #expect(!r.open, "\(r.ears.on.value) \(r.eyes.on.value) \(r.person.on.value)")
        #expect(r.now.phase == .failed && !r.now.opening && r.now.problem == (part == "eyes" ? "No screen." : part == "person" ? "No keys." : "No sound."), "\(r.now)")
        r.loop.stopNow(); await r.rest(20)
        #expect(r.now.phase == .failed, "Stop does not make it look on")
        r.loop.submit("save it"); await r.loop.start(); await r.rest(30)
        #expect(!r.open && r.motor.did.value.isEmpty)
        await r.loop.shutdown()
        #expect(!r.open && r.now.phase == .off)
    }
}

@Test(arguments: [0, 20, 60, 100]) func shutdownAtAnyMomentOfTheStartClosesAll(_ ms: Int) async {
    for stubborn in [false, true] {
        let r = await Rig(FakeBrain([save, .done("")]), started: false)
        r.eyes.startDelay.value = .milliseconds(50); r.ears.loading.value = 80; r.ears.stubborn.value = stubborn; r.ears.device.value = 30
        let begin = Task { await r.loop.start() }
        await r.rest(ms)
        await r.loop.shutdown(); await begin.value
        #expect(!r.open && r.now.phase == .off && !r.now.opening)
    }
}

@Test func aSessionThatWasClosedDoesNotOpenAgain() async {
    for used in [false, true] {
        let r = await Rig(FakeBrain([save, .done("")]), started: used)
        await r.loop.shutdown(); await r.loop.start()
        #expect(!r.open && r.now.phase == .off)
    }
}

/// The start for a typed request is still going on when the person also clicks on listen. Then the screen fails.
@Test func aClickOnListenDuringAStartThatFailsOpensNothing() async {
    for stubborn in [false, true] {
        let r = await Rig(FakeBrain([save, .done("")]), started: false)
        r.eyes.startDelay.value = .milliseconds(50); r.eyes.problem.value = "No screen."
        r.ears.loading.value = 100; r.ears.stubborn.value = stubborn; r.ears.device.value = 30
        async let typed: Void = r.loop.start(deaf: true)
        await r.rest(20)
        await r.loop.start(deaf: false); await typed
        #expect(!r.open && r.now.phase == .failed && r.now.problem == "No screen." && !r.now.opening, "\(r.now)")
        await r.loop.shutdown()
    }
}

/// An action that hangs must not keep the microphone open.
@Test func closingShutsTheMicrophoneFirst() async {
    let r = await Rig(FakeBrain([save]))
    r.motor.after.value = { _ in Thread.sleep(forTimeInterval: 0.5) }
    r.loop.submit("save it")
    #expect(await r.until { !r.motor.did.value.isEmpty })
    let end = Task { await r.loop.shutdown() }
    #expect(await r.until(200) { !r.ears.on.value })
    await end.value
}

// MARK: stop while getting ready

/// What is said while the model loads is kept and arrives later, with the time at which the voice began.
@Test func stopWhileLoadingForgetsWhatWasSaidBefore() async {
    let r = await Rig(FakeBrain([save, .done("ok")]), started: false)
    r.ears.loading.value = 80
    let begin = Task { await r.loop.start() }
    #expect(await r.until { r.now.phase == .idle })
    r.loop.submit("save it")
    let before = Mono.now
    r.loop.stopNow()
    await r.rest(20)
    let after = Mono.now
    await begin.value
    let old = r.ears.begin(at: before)
    await r.rest(20)
    #expect(r.idle, "a sentence that does not count is not shown")
    r.ears.partial(old, "press save for me"); r.ears.final(old, "press save for me")
    await r.rest(80)
    #expect(r.motor.did.value.isEmpty && r.brain.requests.value.isEmpty)
    let new = r.ears.begin(at: after); r.ears.final(new, "press save again")
    #expect(await r.until { r.motor.did.value == [save] })
    await r.loop.shutdown()
}

@Test func stopBeforeTheSessionIsReadyDoesNotMakeItLookOn() async {
    let r = await Rig(FakeBrain([save, .done("")]), started: false)
    r.eyes.startDelay.value = .milliseconds(80)
    let begin = Task { await r.loop.start() }
    await r.rest(20)
    r.loop.stopNow(); await r.rest(20)
    #expect(r.now.phase == .off && r.now.opening)
    await begin.value
    #expect(r.idle)
    await r.loop.shutdown()
}

// MARK: ears that end

/// They end just before the start is through.
@Test func earsThatEndDuringTheStartDoNotLookOn() async {
    let r = await Rig(FakeBrain([save, .done("")]), started: false)
    r.ears.loading.value = 60
    let begin = Task { await r.loop.start() }
    await r.rest(20)
    r.ears.out.send(.failed("The microphone is gone."))
    await begin.value
    #expect(r.now.deaf && !r.now.opening && r.now.problem == "The microphone is gone.")
    await r.loop.shutdown()
}

@Test func earsThatEndKeepATypedTaskAndSayWhy() async {
    let r = await Rig(FakeBrain([.type("a"), .type("b"), .done("ok")], gap: .milliseconds(60)))
    r.loop.submit("type it")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.on.value = false; r.ears.out.send(.failed("The words stopped coming."))
    #expect(await r.until { r.now.deaf && r.now.problem == "The words stopped coming." && !r.now.opening })
    #expect(await r.until { r.idle && r.motor.did.value.count == 2 })
    #expect(r.now.deaf && r.now.problem == "The words stopped coming.")
    // The same session can listen again, and hears each word once.
    await r.loop.start(deaf: false)
    #expect(r.ears.on.value && !r.now.deaf && r.now.problem == nil)
    r.ears.say("yes and more")
    #expect(await r.until { r.brain.requests.value.count == 2 })
    await r.rest(60)
    #expect(r.brain.requests.value.count == 2)
    await r.loop.shutdown()
}

@Test func aLoadThatFailsKeepsTheTypedTask() async {
    for first in [false, true] {
        let r = await Rig(FakeBrain([.type("a"), .type("b"), .done("ok")], gap: .milliseconds(60)), deaf: true, started: !first)
        r.ears.loading.value = 60; r.ears.said.value = "Not enough memory."
        let begin = Task { await r.loop.start(deaf: false) }
        #expect(await r.until { r.idle })
        r.loop.submit("type it")
        await begin.value
        #expect(r.now.deaf && !r.now.opening && r.now.problem == "Not enough memory." && !r.ears.on.value, "\(r.now)")
        #expect([.thinking, .acting].contains(r.now.phase))
        #expect(await r.until { r.idle && r.motor.did.value.count == 2 })
        #expect(r.now.problem == "Not enough memory.")
        await r.loop.shutdown()
    }
}

@Test func aNoticeGoesAwayAndEndsNothing() async {
    let r = await Rig(FakeBrain([.type("a"), .type("b"), .done("Typed")], gap: .milliseconds(80))) { $0.noticeSeconds = 0.25 }
    r.loop.submit("type it")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.out.send(.notice("Speak a little louder."))
    let sound = Task { [ears = r.ears] in while !Task.isCancelled { ears.out.send(.level(0.1)); try? await Task.sleep(for: .milliseconds(40)) } }
    #expect(await r.until { r.now.caption == "Speak a little louder." })
    #expect(await r.until { r.motor.did.value.count == 2 })
    #expect(r.now.caption == "Speak a little louder.", "the task goes on below it")
    #expect(await r.until { r.now.caption == "Typed" && r.idle })
    sound.cancel()
    await r.loop.shutdown()
}

/// macOS drops clicks and keys of an app without Accessibility, and says nothing. It looked as if the work was done.
@Test func withoutAccessibilityNothingIsPretended() async {
    let r = await Rig(FakeBrain([.key("a"), .done("Pressed the button")]), started: false)
    r.motor.forbidden.value = "Accessibility is not allowed yet."
    await r.loop.start()
    #expect(r.now.phase == .failed && r.now.problem == "Accessibility is not allowed yet." && !r.ears.on.value)

    // Taken away while we work.
    let s = await Rig(FakeBrain([.key("a"), .key("b"), .done("Pressed the button")]))
    s.motor.after.value = { _ in s.motor.forbidden.value = "Accessibility is not allowed yet." }
    s.loop.submit("press a and b")
    #expect(await s.until { s.now.problem == "Accessibility is not allowed yet." })
    #expect(s.motor.did.value == [.key("a")] && s.now.caption != "Pressed the button")
    await r.loop.shutdown(); await s.loop.shutdown()
}

/// Stop, then the speech engine dies, then Start: new ears count from 1 again, and the next five sentences did nothing.
@Test(arguments: [false, true]) func newEarsAreHeardFromTheFirstSentence(_ stopped: Bool) async {
    let r = await Rig(FakeBrain([save, .done("ok")]))
    for i in 1...4 {
        r.ears.say("make it bigger")
        #expect(await r.until { r.motor.did.value.count == i && r.idle })
    }
    // Something said before the Stop, which the ears still work on.
    let early = Mono.now
    if stopped { r.loop.stopNow(); await r.rest(20) }
    r.ears.out.send(.failed("The speech engine stopped."))
    #expect(await r.until { r.now.deaf })
    await r.loop.start(deaf: false)
    #expect(!r.now.deaf)
    // Words without a beginning are from the ears before.
    r.ears.final(4, "make it bigger")
    if stopped { let u = r.ears.begin(at: early); r.ears.partial(u, "make it bigger"); r.ears.final(u, "make it bigger") }
    await r.rest(60)
    #expect(r.motor.did.value.count == 4)
    r.ears.say("make it bigger")
    #expect(await r.until { r.motor.did.value.count == 5 && r.idle })
    await r.loop.shutdown()
}

/// "The microphone went away" left after four seconds, and the pill said "Listening" with no microphone.
@Test func aLostMicrophoneIsShownUntilSoundComesAgain() async {
    let r = await Rig(FakeBrain([save, .done("Saved.")])) { $0.noticeSeconds = 0.1 }, lost = "The microphone went away. Waiting for it to come back."
    r.ears.out.send(.level(0.1)); r.ears.out.send(.notice(lost))
    await r.rest(700)
    #expect(r.now.problem == lost && r.now.caption == lost && r.now.phase == .idle && !r.now.deaf)
    // Typing still works, and its result is seen too.
    r.loop.submit("save this")
    #expect(await r.until { r.idle && r.motor.did.value == [save] && r.now.problem == "Saved. " + lost }, "\(r.now.problem ?? "-")")
    r.ears.out.send(.notice("The microphone is back.")); r.ears.out.send(.level(0.1))
    #expect(await r.until { r.now.problem == nil && r.now.caption == "The microphone is back." })
    #expect(await r.until { r.now.caption == "Saved." })
    await r.loop.shutdown()
}

/// Nobody can say yes to it, and what ends the ears for good is more important.
@Test func aQuestionWithoutAMicrophoneIsForTheMouse() async {
    let r = await Rig(FakeBrain([.click(.element(2)), .done("ok")])) { $0.noticeSeconds = 0.1 }
    r.loop.submit("send it")
    #expect(await r.until { r.now.phase == .confirming })
    #expect(!r.now.deaf)
    r.ears.out.send(.notice("The microphone went away."))
    #expect(await r.until { r.now.deaf })
    #expect(r.now.problem == nil && r.now.question != nil)
    r.ears.out.send(.failed("The microphone is not allowed yet."))
    #expect(await r.until { r.now.problem == "The microphone is not allowed yet." })
    await r.loop.shutdown()
}
