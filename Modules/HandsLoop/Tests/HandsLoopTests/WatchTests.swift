import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// A brain that watches the screen may only do so while a task is at work.

@Test func itLooksAwayAfterTheTask() async {
    let r = await Rig(FakeBrain([.key("cmd+p")], [.done("ok")]))
    #expect(r.brain.watch.value.isEmpty)
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(await r.until { r.brain.watch.value.last == "rest" })
    let all = r.brain.watch.value
    #expect(all.first { $0 != "rest" } == "prepare" && all.filter { $0 == "act" }.count == 2)
    await r.loop.shutdown()
    #expect(r.brain.watch.value.last == "close")
}

/// A command that needs no brain opens nothing.
@Test func aSimpleCommandDoesNotPrepareTheBrain() async {
    let r = await Rig(FakeBrain([.done("ok")]))
    r.loop.submit("scroll down")
    #expect(await r.until { r.motor.did.value.count == 1 && r.idle })
    #expect(!r.brain.watch.value.contains("prepare") && !r.brain.watch.value.contains("act"))
    await r.loop.shutdown()
}

@Test func itLooksAwayInAPause() async {
    let r = await Rig(FakeBrain([.key("cmd+p"), .wait(milliseconds: 3000)], [.done("ok")]))
    r.loop.submit("make it red")
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    #expect(await r.until { r.brain.watch.value.last == "rest" })
    let count = r.brain.watch.value.count
    await r.rest(60)
    #expect(!r.brain.watch.value.dropFirst(count).contains("act"))
    r.loop.resume()
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now.caption)")
    #expect(r.brain.watch.value.dropFirst(count).contains("prepare"))
    await r.loop.shutdown()
}

@Test func itLooksAwayWhileAQuestionIsOpen() async {
    let r = await Rig(FakeBrain([.key("cmd+s")], [.key("cmd+s")], [.done("ok")]))
    r.loop.submit("she hifazi hiki")
    #expect(await r.until { r.now.question != nil })
    #expect(r.brain.watch.value.last == "rest")
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    await r.loop.shutdown()
}

/// The pill shows it, on the Mac and on Windows.
@Test func thePersonSeesThatItWatches() async {
    let (watching, tell) = AsyncStream<Bool>.makeStream(), brain = FakeBrain([.done("ok")])
    var parts = Parts(eyes: FakeEyes(), map: FakeMap(), motor: FakeMotor(delay: .zero), person: FakePerson(), ears: FakeEars(), brain: brain, reflex: FakeReflex(), gate: FakeGate())
    parts.watching = watching
    let loop = HandsLoop(parts: parts, config: LoopConfig())
    await loop.start(deaf: true)
    func until(_ on: Bool) async -> Bool {
        let end = Mono.now + 4
        while Mono.now < end { if loop.state.watching == on { return true }; try? await Task.sleep(for: .milliseconds(2)) }
        return false
    }
    #expect(!loop.state.watching)
    tell.yield(true)
    #expect(await until(true))
    tell.yield(false)
    #expect(await until(false))
    await loop.shutdown()
}

// MARK: what it took

@Test func theEndOfATaskSaysWhatItTook() async {
    let r = await Rig(FakeBrain([.key("cmd+p")], [.done("ok")]))
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(await r.until { r.now.receipt.contains(" s") }, "\(r.now)")
    // It belongs to these words only.
    r.loop.pause()
    r.loop.submit("scroll down")
    #expect(await r.until { r.motor.did.value.count == 2 && r.idle })
    #expect(await r.until { r.now.caption != "ok" || r.now.receipt.isEmpty })
    await r.loop.shutdown()
}

@Test func nothingDoneHasNoReceipt() async {
    let r = await Rig(FakeBrain([.done("There is no such button.")]))
    r.loop.submit("make it red")
    #expect(await r.until { r.idle && r.now.caption == "There is no such button." })
    await r.rest(30)
    #expect(r.now.receipt.isEmpty)
    await r.loop.shutdown()
}
