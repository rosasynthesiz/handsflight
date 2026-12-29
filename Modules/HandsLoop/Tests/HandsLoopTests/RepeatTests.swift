#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// The same step again and again while each one changes the screen: sixty new notes instead of one.

private let new = Action.click(.element(20)), bigger = Action.click(.element(21)), next = Action.click(.element(23)), hello = Action.type("hello")

/// Every "New Note" is one more row in the list, as in the real Notes.
private func journal(_ brain: FakeBrain, _ tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let r = await Rig(brain, tune), n = Box(0), size = Box(12)
    @Sendable func screen() -> [UIElement] {
        [UIElement(id: 20, role: "button", label: "New Note", frame: CGRect(x: 0, y: 0, width: 10, height: 10)),
         UIElement(id: 21, role: "button", label: "Bigger", frame: CGRect(x: 20, y: 0, width: 10, height: 10)),
         UIElement(id: 23, role: "button", label: "Next Page", frame: CGRect(x: 30, y: 0, width: 5, height: 10)),
         UIElement(id: 22, role: "text", label: "Size", value: "\(size.value)", frame: CGRect(x: 40, y: 0, width: 10, height: 10))]
        + (0..<n.value).map { UIElement(id: 100 + $0, role: "row", label: "Note \($0)", frame: CGRect(x: 0, y: 20 + 10 * $0, width: 10, height: 10)) }
        + [UIElement(id: 30, role: "field", label: "Body", frame: CGRect(x: 60, y: 0, width: 10, height: 10))]
    }
    r.map.elements.value = screen()
    r.motor.after.value = { [map = r.map] a in
        if a == new || a == .key("cmd+n") { n.with { $0 += 1 } }
        if a == bigger || a == .key("cmd+=") { size.with { $0 += 2 } }
        if a == .key("right") || a == .key("return") || a == next { size.with { $0 += 1 } }
        map.elements.value = screen()
    }
    return r
}
private func rounds(_ round: [[Action]], _ n: Int) -> FakeBrain { FakeBrain((0..<n).flatMap { _ in round.map { $0.map { BrainEvent.action($0) } } }) }

/// "Make a new note that says hello": both steps in one answer, or one in each, by click or by key.
@Test(arguments: [[[new, hello]], [[new], [hello]], [[.key("cmd+n"), hello]], [[.scroll(.up, amount: 5, at: nil), new, hello]]], [true, false])
func aGroupOfStepsThatRepeatsIsChecked(_ round: [[Action]], _ checkerIsRight: Bool) async {
    let r = await journal(rounds(round, 30))
    if !checkerIsRight { r.brain.verdict.value = .notYet("I do not see it") }
    r.loop.submit("make a new note that says hello")
    let made = { r.motor.did.value.count { $0 == new || $0 == .key("cmd+n") } }
    if checkerIsRight {
        #expect(await r.until { r.idle && !r.motor.did.value.isEmpty })
        #expect(made() == 2 && r.brain.checks.value == 1 && r.now.problem == nil, "\(made()) \(r.brain.checks.value)")
    } else {
        #expect(await r.until { r.now.phase == .confirming }, "\(made())")
        #expect(r.now.question?.text == "I did this \(made()) times. Go on?" && made() <= 4 && r.brain.checks.value == 3, "\(r.now.question?.text ?? "-") \(made())")
        let before = r.motor.did.value.count
        r.ears.say("no")
        #expect(await r.until { r.idle })
        #expect(r.motor.did.value.count == before && r.now.problem == nil, "\(r.now.caption)")
        // They changed their mind.
        r.ears.say("continue")
        #expect(await r.until { r.motor.did.value.count > before }, "\(r.now.caption)")
        #expect(r.brain.requests.value.last?.goal == "make a new note that says hello")
    }
    await r.loop.shutdown()
}

/// "Make it bigger" was clicked sixty times, because the look at the result was wrong three times.
@Test(arguments: [bigger, .key("cmd+=")]) func afterThreeWrongChecksThePersonDecides(_ a: Action) async {
    let r = await journal(rounds([[a]], 60)) { $0.confirmSeconds = 0.1 }
    r.brain.verdict.value = .notYet("it is still small")
    r.loop.submit("make it bigger")
    #expect(await r.until { r.now.phase == .confirming })
    #expect(r.brain.checks.value == 3 && r.motor.did.value.count <= 4)
    let done = r.motor.did.value.count
    // Nobody answers.
    #expect(await r.until { r.idle })
    #expect(r.motor.did.value.count == done && r.now.problem == nil)
    await r.loop.shutdown()
}

@Test func afterAYesItGoesOnForAGoodWhile() async {
    let b = FakeBrain(Array(repeating: [BrainEvent.action(bigger)], count: 18) + [[.action(.done("ok"))]])
    b.verdict.value = .notYet("it is still small")
    let r = await journal(b)
    r.loop.submit("make it bigger")
    #expect(await r.until { r.now.phase == .confirming })
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.motor.did.value.count) \(r.now.question?.text ?? "-")")
    #expect(r.motor.did.value.count == 18)
    await r.loop.shutdown()
}

// MARK: what is repeated on purpose

private func words(_ s: [String]) -> [[Action]] { s.map { [new, .type($0)] } }

@Test(arguments: [
    ("press down 10 times", Array(repeating: [Action.key("right")], count: 10)),
    ("make 5 new notes that say hello", Array(repeating: [new, hello], count: 5)),
    ("delete these 5 lines", Array(repeating: [Action.key("cmd+=")], count: 5)),
    ("put milk, eggs, bread, rice, tea, salt and oil into notes", words(["milk", "eggs", "bread", "rice", "tea", "salt", "oil"])),
    ("fill the table with these numbers", (1...8).map { [Action.type("\($0)"), .key("return")] }),
    ("fill in the form", (1...8).map { [Action.fill(.element(30), "\($0)"), .key("return")] }),
]) func realWorkIsNeverQuestioned(_ goal: String, _ steps: [[Action]]) async {
    let r = await journal(FakeBrain(steps.map { $0.map { BrainEvent.action($0) } } + [[.action(.done("ok"))]]))
    r.loop.submit(goal)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.motor.did.value.count) \(r.now.question?.text ?? r.now.problem ?? "-")")
    #expect(r.motor.did.value.count == steps.joined().count && r.brain.checks.value == 0, "\(r.motor.did.value.count) \(r.brain.checks.value)")
    await r.loop.shutdown()
}

/// Paging, a game, "until", "all": here a wrong check is no reason for a question.
@Test(arguments: [("read it to me page by page", Action.key("right")), ("play the game", .key("return")), ("look for the word tiger", next), ("go through it until the end", new),
                  ("öffne alle Seiten", new), ("எல்லா பக்கத்தையும் காட்டு", new), ("把所有的都打开", new)])
func longWorkGoesOnWithFewChecks(_ goal: String, _ a: Action) async {
    let r = await journal(FakeBrain(Array(repeating: [BrainEvent.action(a)], count: 30) + [[.action(.done("ok"))]]))
    r.brain.verdict.value = .notYet("there is more")
    r.loop.submit(goal)
    #expect(await r.until(4000) { r.idle && r.now.caption == "ok" }, "\(r.motor.did.value.count) \(r.now.question?.text ?? r.now.problem ?? "-")")
    #expect(r.motor.did.value.count == 30 && r.brain.checks.value <= 2, "\(r.brain.checks.value)")
    await r.loop.shutdown()
}

/// A number in the words of the note is no number of notes.
@Test func aNumberInTheTextIsNoCount() async {
    let r = await journal(rounds([[new, .type("buy 12 eggs")]], 30))
    r.loop.submit("make a note that says buy 12 eggs please")
    #expect(await r.until { r.idle && !r.motor.did.value.isEmpty })
    #expect(r.motor.did.value.count { $0 == new } == 2)
    await r.loop.shutdown()
}
