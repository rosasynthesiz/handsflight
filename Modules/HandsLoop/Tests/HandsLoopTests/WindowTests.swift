import Foundation
import HandsCore
@testable import HandsLoop
import Testing

// On Windows a press goes only to the window that the rules have looked at. The shell looks once more right before it, and answers "moved" when another one is there.

private func onWindows(_ script: [Action]..., test: (Rig) async -> Void) async {
    await OS.$here.withValue(.windows) {
        let r = await Rig(FakeBrain(script.map { $0.map { .action($0) } }))
        r.map.window.value = 1
        await test(r)
        await r.loop.shutdown()
    }
}
private extension Rig {
    var notes: [String] { brain.requests.value.last?.history.filter { $0.who == .note }.map(\.text) ?? [] }
    func reviewed(_ a: Action) -> [GateContext] { gate.seen.value.filter { $0.action == a }.map(\.context) }
}

@Test func aPressIsToldItsWindow() async {
    let at = CGPoint(x: 5, y: 5)
    await onWindows([.click(.element(1)), .click(.point(at)), .type("hello"), .key("tab"), .drag(from: .element(1), to: .point(at))], [.done("ok")]) { r in
        r.map.under.value = 7
        r.ears.say("do it")
        #expect(await r.until { r.motor.did.value.count == 5 })
        #expect(r.motor.windows.value == [1, 7, 1, 1, 1], "from the list, from the point, from what is in front, and where a drag begins")
        #expect(r.gate.seen.value.last { if case .drag = $0.action { true } else { false } }?.context.window == 7, "the rules look at where it ends")
    }
}

@Test func whatMovedIsJudgedAnewAndSentOnce() async {
    await onWindows([.type("hello")], [.done("ok")]) { r in
        let tries = Box(0)
        // Only the number is another one, as when a program makes its window anew.
        r.motor.slips.value = { [map = r.map] _ in
            if tries.with({ $0 += 1; return $0 == 1 }) { map.window.value = 2 }
            return map.window.value
        }
        r.ears.say("write hello")
        #expect(await r.until { r.motor.did.value == [.type("hello")] })
        #expect(await r.until { r.idle })
        #expect(r.motor.windows.value == [1, 2] && r.motor.did.value.count == 1)
        #expect(r.reviewed(.type("hello")).map(\.window) == [1, 2], "the rules looked at the new window too")
        #expect(r.brain.requests.value.count == 2, "\(r.brain.requests.value.count)")
        #expect(r.brain.requests.value.last?.history.filter { $0.who == .hands }.count == 1, "the model was not asked again, and it counts once")
    }
}

@Test func afterTheSecondTimeTheModelHearsIt() async {
    await onWindows([.click(.element(1)), .key("tab")], [.done("ok")]) { r in
        r.motor.slips.value = { _ in 99 }
        r.ears.say("press it")
        #expect(await r.until { r.brain.requests.value.count == 2 })
        #expect(r.motor.windows.value == [1, 1] && r.motor.did.value.isEmpty, "twice, and then nothing more of this answer")
        #expect(r.notes.contains { $0.contains("The window changed") }, "\(r.notes)")
        #expect(r.brain.requests.value.last?.history.contains { $0.who == .hands && $0.text.contains("click") } == false, "it was not done")
    }
}

/// The words were for another window, and the model has never seen this one.
@Test func wordsDoNotGoIntoAnotherWindow() async {
    await onWindows([.type("hello")], [.done("ok")]) { r in
        r.motor.slips.value = { [map = r.map] _ in map.window.value = 2; map.title.value = "Chat with Sam"; return 2 }
        r.ears.say("write hello")
        #expect(await r.until { r.brain.requests.value.count == 2 })
        #expect(r.motor.did.value.isEmpty && r.motor.windows.value == [1])
        #expect(r.notes.contains { $0.contains("The window changed") }, "\(r.notes)")
    }
}

@Test func aYesCountsOnlyForItsWindow() async {
    // Another window with the same name and the same button comes while the question is open.
    await onWindows([.click(.element(2))], [.done("ok")]) { r in
        r.motor.slips.value = { [map = r.map] _ in map.window.value }
        r.ears.say("press it")
        #expect(await r.until { r.now.question != nil })
        r.map.window.value = 2
        r.ears.say("yes, send")
        #expect(await r.until { r.brain.requests.value.count == 2 })
        #expect(r.motor.did.value.isEmpty && !r.motor.windows.value.contains(2), "\(r.motor.windows.value)")
    }
    // It comes after the yes, right before the press.
    await onWindows([.click(.point(CGPoint(x: 25, y: 5)))], [.done("ok")]) { r in
        let tries = Box(0)
        r.motor.slips.value = { [map = r.map] _ in
            if tries.with({ $0 += 1; return $0 == 1 }) { map.window.value = 2 }
            return map.window.value
        }
        r.ears.say("press it")
        #expect(await r.until { r.now.question != nil })
        let first = r.now.question?.id
        r.ears.say("yes, send")
        #expect(await r.until { r.now.question != nil && r.now.question?.id != first }, "asked again for the new window")
        #expect(r.motor.did.value.isEmpty)
        r.ears.say("yes, send")
        #expect(await r.until { r.motor.did.value.count == 1 })
        #expect(r.motor.windows.value == [1, 2])
    }
}

/// A sign that comes and goes lay over it. For the same window the yes still counts.
@Test func theSameWindowIsNotAskedAboutTwice() async {
    await onWindows([.click(.element(2))], [.done("ok")]) { r in
        let tries = Box(0), questions = Box<Set<UUID>>([])
        r.motor.slips.value = { _ in tries.with { $0 += 1; return $0 == 1 ? 50 : 1 } }
        r.ears.say("press it")
        #expect(await r.until { r.now.question != nil })
        if let q = r.now.question { questions.with { _ = $0.insert(q.id) } }
        r.ears.say("yes, send")
        #expect(await r.until { if let q = r.now.question { questions.with { _ = $0.insert(q.id) } }; return r.motor.did.value.count == 1 })
        #expect(questions.value.count == 1 && r.motor.windows.value == [1, 1])
    }
}

/// A list of controls speaks of its own window. When another one is in front by now, the rules would judge the wrong one.
@Test func anOldListIsNoGuideToANewWindow() async {
    await onWindows([.click(.element(1))], [.done("ok")]) { r in
        r.ears.say("press it")
        #expect(await r.until { r.brain.requests.value.count == 1 })
        r.map.window.value = 2; r.map.title.value = "Another"
        #expect(await r.until { r.brain.requests.value.count == 2 })
        #expect(r.motor.windows.value.isEmpty)
    }
}

/// The window changed in the middle of the text. What is written counts as ours, and it is not written a second time.
@Test func halfATextIsNeverWrittenTwice() async {
    let page = { (value: String) in UIElement(id: 4, role: "field", label: "Page", value: value, frame: .zero, multiline: true) }
    await onWindows([.type("hello world")], [.type("hello world")], [.type(" world")], [.key("cmd+a"), .type("bye")], [.done("ok")]) { r in
        r.map.focus.value = page(""); r.motor.cut.value = "hello"
        r.motor.after.value = { [map = r.map] a in
            if case .type(let t) = a { map.focus.value = page((map.focus.value?.value ?? "") + t); map.elements.value = [map.focus.value!] }
        }
        r.ears.say("write hello world")
        #expect(await r.until(6000) { r.idle && r.brain.requests.value.count == 5 }, "\(r.brain.requests.value.count) \(String(describing: r.now.note)) \(r.now.caption)")
        #expect(r.motor.did.value.first == .type(" world"), "not the whole text once more: \(r.motor.did.value)")
        let first = r.brain.requests.value[1].history.filter { $0.who == .note }.map(\.text), second = r.brain.requests.value[2].history.filter { $0.who == .note }.map(\.text)
        #expect(first.contains { $0.contains("The window changed after 5 letters") }, "\(first)")
        #expect(second.contains { $0.contains("Type only the rest") && $0.contains("hello") }, "\(second)")
        #expect(r.reviewed(.type(" world")).map(\.written) == ["hello"], "the rules see both halves as one text")
        #expect(r.reviewed(.type("bye")).map(\.replaces) == [nil], "what this task wrote itself needs no question")
    }
}

/// Our own menu takes the front on Windows. There is nothing in it for the model, which would only wait there and then give up.
@Test func whileOurOwnMenuIsOpenNobodyIsAsked() async {
    await OS.$here.withValue(.windows) {
        let r = await Rig(FakeBrain([.click(.element(1))], [.done("ok")])) { $0.ownApp = "ours.exe" }
        r.map.window.value = 1
        let app = r.map.bundle.value
        r.map.bundle.value = "ours.exe"
        r.ears.say("press it")
        await r.rest(700)
        #expect(r.brain.requests.value.isEmpty && !r.idle, "\(r.brain.requests.value.count)")
        r.map.bundle.value = app
        #expect(await r.until { r.motor.did.value == [.click(.element(1))] })
        await r.loop.shutdown()
    }
}

/// It may stay open, but a task does not wait for ever, and a stop ends the waiting.
@Test func ourOwnMenuIsNotWaitedForForEver() async {
    await OS.$here.withValue(.windows) {
        let r = await Rig(FakeBrain([.done("ok")])) { $0.ownApp = "ours.exe"; $0.ownSeconds = 0.3 }
        r.map.bundle.value = "ours.exe"
        r.ears.say("press it")
        #expect(await r.until { !r.brain.requests.value.isEmpty })
        await r.loop.shutdown()
        let s = await Rig(FakeBrain([.done("ok")])) { $0.ownApp = "ours.exe" }
        s.map.bundle.value = "ours.exe"
        s.ears.say("press it")
        await s.rest(300)
        let start = Mono.now
        await s.loop.shutdown()
        #expect(Mono.now - start < 1 && s.brain.requests.value.isEmpty)
    }
}
