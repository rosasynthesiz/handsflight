#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Many buttons have the same name: one "Remove line" for each line. Each press gets its own question.

private func at(_ x: Int, _ y: Int, _ w: Int = 80) -> CGRect { CGRect(x: x, y: y, width: w, height: 20) }

/// A list with a button in each line. The lines below move up when one goes.
private func list(_ brain: FakeBrain, _ start: [String], _ tune: (inout LoopConfig) -> Void = { _ in }) async -> (Rig, Box<[String]>) {
    let r = await Rig(brain, tune), items = Box(start)
    @Sendable func screen() -> [UIElement] {
        items.value.enumerated().flatMap { i, t in
            [UIElement(id: 100 + i, role: "row", label: t, frame: at(0, 40 * i, 200)), UIElement(id: 200 + i, role: "button", label: "Remove line", frame: at(300, 40 * i))]
        } + [UIElement(id: 9, role: "text", label: "Words", frame: at(385, 0, 40)), UIElement(id: 10, role: "text", label: "Lines", frame: at(385, 40, 40))]
    }
    r.map.elements.value = screen()
    r.motor.after.value = { [map = r.map] a in
        if case .click(.element(let id), _, _) = a, id >= 200 { items.with { if id - 200 < $0.count { $0.remove(at: id - 200) } } }
        map.elements.value = screen()
    }
    return (r, items)
}
private func remove(_ line: Int) -> Action { .click(.element(200 + line)) }

/// Says yes to each question until the task ends, and gives back the questions.
private func agree(_ r: Rig, _ most: Int) async -> [String] {
    var asked: [String] = [], last: UUID?
    await r.until { !r.brain.requests.value.isEmpty }
    // One look at the state: between two, the answered question can go away.
    while await r.until(2000, { let now = r.now; return now.phase == .idle || (now.question.map { $0.id != last } ?? false) }), let q = r.now.question {
        asked.append(q.text); last = q.id
        r.loop.answer(asked.count <= most, to: q.id)
    }
    return asked
}

/// "Delete these 5 lines": one line went, and that was all.
@Test func asManyLinesGoAsThePersonSaid() async {
    let (r, items) = await list(FakeBrain([remove(0)]), ["a", "b", "c", "d", "e", "f", "g"])
    r.loop.submit("delete these 5 lines")
    let asked = await agree(r, 9)
    #expect(items.value == ["f", "g"] && r.idle && r.now.problem == nil, "\(items.value) \(r.now.caption)")
    #expect(asked.count == 5 && asked.first == "Press \"Remove line\" in Notes? Next to “a”." && asked.last == "Press \"Remove line\" in Notes? Next to “e”. This is number 5.", "\(asked)")
    // The look at the result comes when the number is reached, not before.
    #expect(r.brain.checks.value == 1)
    await r.loop.shutdown()
}

@Test func theNamedLinesGoAndNoOther() async {
    let (r, items) = await list(FakeBrain([remove(0)], [remove(1)], [remove(0)], [.done("ok")]), ["milk", "bread", "6 \"big\"\neggs", "tea"])
    r.brain.verdict.value = .notYet("one is still there")
    r.loop.submit("delete the lines milk and eggs")
    let asked = await agree(r, 2)
    #expect(items.value == ["bread", "tea"], "\(items.value) \(r.now.caption)")
    #expect(asked == ["Press \"Remove line\" in Notes? Next to “milk”.", "Press \"Remove line\" in Notes? Next to “6 'big' eggs”.", "Press \"Remove line\" in Notes? Next to “bread”."], "\(asked)")
    #expect(r.idle && r.now.caption == "Okay, not done.")
    await r.loop.shutdown()
}

/// The list moves while the person thinks: the button stays where it was, but belongs to another line now.
@Test(arguments: [true, false]) func aYesIsForTheLineThatTheQuestionNamed(_ moves: Bool) async {
    let (r, items) = await list(FakeBrain([remove(0)], [.done("ok")]), ["milk", "bread", "tea"])
    r.brain.verdict.value = .success
    r.loop.submit("delete the line milk")
    #expect(await r.until { r.now.question?.text == "Press \"Remove line\" in Notes? Next to “milk”." }, "\(r.now)")
    if moves { r.map.elements.with { for i in $0.indices where $0[i].label == "milk" { $0[i].label = "wedding photos" } } }
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.idle })
    #expect(items.value.count == (moves ? 3 : 2) && r.motor.did.value.isEmpty == moves, "\(items.value) \(r.motor.did.value)")
    await r.loop.shutdown()
}

/// A brain that does not see that it is finished: the person is not asked about a line that they never named.
@Test func oneLineIsOneLine() async {
    let (r, items) = await list(FakeBrain([remove(0)]), ["milk", "bread"])
    r.loop.submit("delete the line milk")
    let asked = await agree(r, 9)
    #expect(asked.count == 1 && items.value == ["bread"] && r.idle && r.now.problem == nil, "\(asked) \(r.now.caption)")
    await r.loop.shutdown()
}

/// One button above a list, as in Mail. The number is what tells that one more is meant.
@Test(arguments: [("delete these 3 mails", 3), ("delete the mail from Arun", 1)]) func aButtonForTheWholeListFollowsTheNumber(_ words: String, _ n: Int) async {
    let r = await Rig(FakeBrain([.click(.element(9))])), mails = Box(["Arun", "Priya", "Meena", "Ravi", "Kumar"])
    @Sendable func screen() -> [UIElement] {
        [UIElement(id: 9, role: "button", label: "Delete", frame: at(0, 0))] + mails.value.enumerated().map { UIElement(id: 100 + $0, role: "row", label: $1, frame: at(0, 40 + 40 * $0, 200)) }
    }
    r.map.elements.value = screen()
    r.motor.after.value = { [map = r.map] _ in mails.with { _ = $0.removeFirst() }; map.elements.value = screen() }
    r.loop.submit(words)
    let asked = await agree(r, 9)
    #expect(asked.count == n && mails.value.count == 5 - n && r.idle, "\(asked) \(r.now.caption)")
    #expect(n == 1 || asked.last == "Press \"Delete\" in Notes? This is number 3.")
    await r.loop.shutdown()
}

/// Cards: the name stands above the button, and the next card moves to the same place.
@Test func aCardIsKnownByWhatStandsAboveTheButton() async {
    let r = await Rig(FakeBrain([.click(.element(200))], [.click(.element(200))], [.done("ok")])), cards = Box(["beach", "sunset", "forest"])
    @Sendable func screen() -> [UIElement] {
        cards.value.enumerated().flatMap { i, t in [UIElement(id: 100 + i, role: "text", label: t, frame: at(200 * i, 0)), UIElement(id: 200 + i, role: "button", label: "Delete", frame: at(200 * i, 60))] }
    }
    r.map.elements.value = screen()
    r.motor.after.value = { [map = r.map] _ in cards.with { _ = $0.removeFirst() }; map.elements.value = screen() }
    r.brain.verdict.value = .notYet("sunset is still there")
    r.loop.submit("delete the photos beach and sunset")
    let asked = await agree(r, 9)
    #expect(asked.count == 2 && cards.value == ["forest"], "\(asked) \(r.now.caption)")
    await r.loop.shutdown()
}

/// A chat after "Send": the field is empty, the message stands above the button, and the list of chats at the side has a new order.
@Test(arguments: ["send it", "send the 3 photos"]) func aMessageIsStillSentOnce(_ words: String) async {
    let r = await Rig(FakeBrain([.click(.element(2))])), sent = Box(0)
    @Sendable func screen() -> [UIElement] {
        let n = sent.value
        return [UIElement(id: 5, role: "row", label: n == 0 ? "Priya" : "Arun", frame: at(0, 400)), UIElement(id: 6, role: "row", label: n == 0 ? "Arun" : "Priya", frame: at(0, 360)),
                UIElement(id: 3, role: "field", label: "Message", value: n == 0 ? "see you" : "", frame: at(100, 400, 200)),
                UIElement(id: 2, role: "button", label: "Send", frame: at(310, n == 0 ? 400 : 396)), UIElement(id: 7, role: "text", label: "hello", frame: at(310, 340 - 30 * n))]
            + (0..<n).map { UIElement(id: 20 + $0, role: "text", label: "see you", frame: at(310, 340 - 30 * $0)) }
            + (n == 0 ? [UIElement(id: 8, role: "image", label: "photo.jpg", frame: at(100, 380))] : [])
    }
    r.map.elements.value = screen()
    r.motor.after.value = { [map = r.map] _ in sent.with { $0 += 1 }; map.elements.value = screen() }
    r.loop.submit(words)
    let asked = await agree(r, 9)
    #expect(asked.count == 1 && sent.value == 1 && r.idle && r.now.problem == nil, "\(asked) \(r.now.caption)")
    await r.loop.shutdown()
}
