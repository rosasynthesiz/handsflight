#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Doing the same thing again and again, clicks that would land in another app, and looks at the result.

private let save = Action.click(.element(1))
private let shapes = UIElement(id: 11, role: "popup", label: "Shapes", frame: CGRect(x: 60, y: 0, width: 10, height: 10))
private let star = UIElement(id: 12, role: "button", label: "Star", frame: CGRect(x: 60, y: 40, width: 10, height: 10))

/// White, with one black square for each thing drawn.
private func drawing(_ n: Int) -> Picture {
    var parts: [(CGRect, white: Bool)] = [(CGRect(x: 0, y: 0, width: 100, height: 100), true)]
    for i in 0..<n { parts.append((CGRect(x: (i % 5) * 20 + 2, y: (i / 5) * 20 + 2, width: 12, height: 12), false)) }
    return picture(parts)
}

/// In a real task the pop-up was opened eight times: open, choose, and a drag from something that was gone by then.
@Test(arguments: [true, false]) func goingRoundInCirclesEndsSoon(_ finished: Bool) async {
    let open = Action.click(.element(11)), choose = Action.click(.element(12)), drag = Action.drag(from: .element(12), to: .element(12))
    let round: [[Action]] = [[open, .wait(milliseconds: 1)], [choose, .wait(milliseconds: 1), drag]]
    let brain = FakeBrain((0..<15).flatMap { _ in round.map { $0.map { BrainEvent.action($0) } } })
    brain.verdict.value = finished ? .success : .notYet("there is no star")
    let r = await Rig(brain)
    r.map.elements.value = [shapes]
    r.motor.after.value = { [map = r.map] a in
        if a == open { map.elements.value = [shapes, star] }
        if a == choose { map.elements.value = [shapes] }
    }
    r.loop.submit("draw a star")
    #expect(await r.until { r.idle && !r.motor.did.value.isEmpty })
    let opened = r.motor.did.value.count { $0 == open }
    #expect(opened == 2 && brain.checks.value >= 1, "\(opened) \(brain.checks.value)")
    if finished {
        #expect(r.now.problem == nil)
    } else {
        #expect(r.now.problem?.contains("Shapes") == true && r.now.problem?.contains("another way") == true, "\(r.now.problem ?? "-")")
        #expect(brain.requests.value.count == 7)
        let told = brain.requests.value.last!.history.map(\.text)
        #expect(told.contains { $0.contains("Already tried") && $0.contains("Shapes") && $0.contains("Star") } && told.contains { $0.contains("there is no star") })
    }
    await r.loop.shutdown()
}

/// A clock runs next to the button. That is no result of the click.
@Test func aRunningClockHidesNoCircle() async {
    let r = await Rig(FakeBrain([save])), n = Box(10)
    r.map.elements.with { $0[2].value = "12:45:10" }
    r.brain.verdict.value = .notYet("no")
    r.motor.after.value = { [map = r.map] _ in n.with { $0 += 1 }; map.elements.with { $0[2].value = "12:45:\(n.value)" } }
    r.loop.submit("draw a star")
    #expect(await r.until { r.idle && r.now.problem != nil })
    #expect(r.motor.did.value.count == 2 && r.now.problem?.contains("another way") == true)
    await r.loop.shutdown()
}

/// Another way out counts: after the hint the brain does something else and gets there.
@Test func afterTheHintAnotherWayMayWork() async {
    let b = FakeBrain([save], [save], [save], [.key("cmd+p"), .done("Printed")])
    b.verdict.value = .notYet("no")
    let r = await Rig(b)
    r.motor.after.value = { a in if a == .key("cmd+p") { b.verdict.value = .success } }
    r.loop.submit("print this")
    #expect(await r.until { r.idle && r.motor.did.value.count == 3 })
    #expect(r.now.problem == nil && r.motor.did.value == [save, save, .key("cmd+p")])
    await r.loop.shutdown()
}

/// Next slide, next page: one press in each answer, and each one changes something.
@Test(arguments: [Action.key("right"), save, .scroll(.down, amount: 3, at: nil)]) func whatChangesTheScreenMayGoOn(_ a: Action) async {
    let b = FakeBrain(Array(repeating: [BrainEvent.action(a)], count: 12) + [[.action(.done("ok"))]])
    b.verdict.value = .notYet("go on")
    let r = await Rig(b), slide = Box(1)
    r.motor.after.value = { [map = r.map] _ in slide.with { $0 += 1 }; map.elements.with { $0[2].value = "\(slide.value)" } }
    r.loop.submit("go through it until the end")
    #expect(await r.until { r.idle && r.motor.did.value.count == 12 }, "\(r.motor.did.value.count) \(r.now.problem ?? "")")
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

/// A drawing app lists the same controls all the time. The picture tells that something happened.
@Test func drawingMoreIsNoCircle() async {
    let b = FakeBrain(Array(repeating: [BrainEvent.action(save)], count: 8) + [[.action(.done("ok"))]])
    b.verdict.value = .notYet("go on")
    let r = await Rig(b), n = Box(0)
    r.motor.after.value = { [eyes = r.eyes] _ in n.with { $0 += 1 }; eyes.image.value = drawing(n.value); eyes.seq.with { $0 += 1 } }
    r.loop.submit("put squares everywhere")
    #expect(await r.until { r.idle && r.motor.did.value.count == 8 }, "\(r.motor.did.value.count) \(r.now.problem ?? "")")
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

/// Volume and Tab often show nothing. A number that the person said is obeyed.
@Test(arguments: ["press it 8 times", "press it eight times"]) func aNumberThatWasAskedForIsDone(_ words: String) async {
    for a in [Action.key("volumeup"), save] {
        let b = FakeBrain(Array(repeating: [BrainEvent.action(a)], count: 8) + [[.action(.done("ok"))]])
        b.verdict.value = .notYet("more")
        let r = await Rig(b)
        r.loop.submit(words)
        #expect(await r.until { r.idle && !r.motor.did.value.isEmpty })
        #expect(r.motor.did.value.count == 8 && r.now.problem == nil, "\(a) \(r.motor.did.value.count) \(r.now.problem ?? "")")
        await r.loop.shutdown()
    }
}

@Test func severalInOneAnswerAreMeant() async {
    let r = await Rig(FakeBrain(Array(repeating: Action.key("delete"), count: 5) + [.done("ok")]))
    r.loop.submit("take the last word away")
    #expect(await r.until { r.idle && r.motor.did.value.count == 5 })
    #expect(r.now.problem == nil)
    await r.loop.shutdown()
}

@Test func numbersInWords() {
    #expect(Words.number(in: "press tab 5 times") == 5 && Words.number(in: "five times please") == 5 && Words.number(in: "அஞ்சு ௫ முறை") == 5)
    #expect(Words.number(in: "do it twice") == 2 && Words.number(in: "next slide") == nil && Words.number(in: "open the file from 2024") == nil)
}

/// Waiting works every time, so it said that all was well again.
@Test func aWaitDoesNotClearTheTrouble() async {
    let r = await Rig(FakeBrain([[.action(.wait(milliseconds: 1)), .unreadable("??")]]))
    r.brain.verdict.value = .notYet("no")
    r.loop.submit("do the thing")
    #expect(await r.until { r.now.caption == "Stuck. Stopped." })
    #expect(r.brain.requests.value.count == 4)
    await r.loop.shutdown()
}

// MARK: another app's window

private let there = CGPoint(x: 5, y: 5), home = CGPoint(x: 45, y: 5)

private func rig(_ a: Action, at place: Place) async -> Rig {
    let r = await Rig(FakeBrain([a], [.done("ok")]))
    r.map.elements.with { $0[0].place = place; $0[2].place = Place(appName: "Notes", bundleID: "app.notes", windowTitle: "Doc") }
    return r
}

/// The picture shows windows of other apps too. A click there brought the wrong app to the front.
@Test(arguments: [Action.click(.point(there)), .click(.point(there), count: 2), .click(.point(there), button: .right), .fill(.point(there), "x"),
                  .drag(from: .point(there), to: .point(home)), .drag(from: .point(home), to: .point(there)), .scroll(.down, amount: 3, at: .point(there))])
func nothingIsDoneInAWindowOfAnotherApp(_ a: Action) async {
    let r = await rig(a, at: Place(appName: "Calculator", bundleID: "app.calculator", windowTitle: "Calculator"))
    r.loop.submit("draw a star")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    let told = r.brain.requests.value.last!.history.map(\.text)
    #expect(told.contains { $0.contains("Calculator") && $0.contains("open Calculator") }, "\(told)")
    await r.loop.shutdown()
}

@Test(arguments: [Place(appName: "Notes", bundleID: "app.notes", windowTitle: "Save as"), Place(appName: "Dock", bundleID: "com.apple.dock", windowTitle: ""),
                  Place(appName: "Control Center", bundleID: "com.apple.controlcenter", windowTitle: ""), Place(appName: "", bundleID: "", windowTitle: ""),
                  Place(appName: "Open and Save Panel Service (Notes)", bundleID: "com.apple.appkit.xpc.openAndSavePanelService", windowTitle: "Save"),
                  Place(appName: "TextEdit", bundleID: "com.apple.TextEdit", windowTitle: "Letter")])
func ownWindowsSystemPanelsAndNamedAppsAreFine(_ place: Place) async {
    let click = Action.click(.point(there)), r = await rig(click, at: place)
    // Notes is in front, and the person named TextEdit as well.
    r.loop.submit("copy this from Notes to TextEdit")
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value == [click], "\(place.bundleID)")
    await r.loop.shutdown()
}

/// The front app changed after the picture was taken: the brain aimed at a window that is no longer there.
@Test func anAppThatCameToTheFrontMeanwhileGetsNoClick() async {
    let click = Action.click(.point(there))
    let r = await Rig(FakeBrain([click], [.done("ok")], first: .milliseconds(60)))
    r.loop.submit("draw a star")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.map.elements.with { $0[0].place = Place(appName: "Chat", bundleID: "app.chat", windowTitle: "") }
    r.map.bundle.value = "app.chat"
    #expect(await r.until { r.now.caption == "ok" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

// MARK: the look at the result

@Test func doneAfterAFreshLookIsNotCheckedAgain() async {
    let r = await Rig(FakeBrain([save], [.done("Saved")]))
    r.brain.checking.value = .milliseconds(600)
    r.motor.after.value = { [map = r.map] _ in map.elements.with { $0[2].value = "saved" } }
    let t = Mono.now
    r.loop.submit("save it")
    #expect(await r.until { r.now.caption == "Saved" && r.idle })
    #expect(r.brain.checks.value == 0 && Mono.ms(since: t) < 400)
    await r.loop.shutdown()
}

/// Said in one go with the last action, nobody has seen the result yet.
@Test func doneTogetherWithAnActionIsChecked() async {
    let r = await Rig(FakeBrain([save], [.type("x"), .done("Saved")]))
    r.loop.submit("save it")
    #expect(await r.until { r.now.caption == "Saved" && r.idle })
    #expect(r.brain.checks.value == 1)
    await r.loop.shutdown()
}
