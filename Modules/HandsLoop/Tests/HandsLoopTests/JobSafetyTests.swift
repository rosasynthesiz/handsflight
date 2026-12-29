#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

private func el(_ id: Int, _ role: String, _ label: String, x: Double, y: Double = 0, value: String? = nil) -> UIElement {
    UIElement(id: id, role: role, label: label, value: value, frame: CGRect(x: x, y: y, width: 10, height: 10))
}
/// The same words, but the screen is another one.
private func base(_ shelf: Shelf, _ b: FakeBrain, _ tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let r = await Rig(b, jobs: shelf) { $0.proofSeconds = 0.4; tune(&$0) }
    r.map.isWeb.value = false; r.map.focus.value = el(5, "text", "", x: 90)
    return r
}
private func learn(_ r: Rig, _ shelf: Shelf, _ words: String, yes: Bool = false) async {
    r.ears.say(words)
    if yes { #expect(await r.until { r.now.question != nil }, "\(r.now.caption)"); r.loop.answer(true, to: r.now.question?.id ?? UUID()) }
    #expect(await r.until { r.now.canRemember }, "learn: \(r.now.caption)")
    r.ears.say("remember that")
    #expect(await r.until { shelf.all().count == 1 }, "kept: \(r.now.caption)")
    r.motor.did.value = []
}

@Test func aYesIsNeverAskedForAnotherLine() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(2))], [.done("")], [.done("model")]))
    @Sendable func list(_ n: [String]) { r.map.elements.value = n.enumerated().flatMap { [el($0.offset * 2 + 1, "text", $0.element, x: 0, y: Double($0.offset) * 20), el($0.offset * 2 + 2, "button", "Delete", x: 60, y: Double($0.offset) * 20)] } }
    list(["Invoice 12"])
    r.motor.after.value = { _ in r.map.elements.value = [el(30, "text", "Nothing here", x: 0)] }
    await learn(r, shelf, "delete invoice 12", yes: true)
    list(["Invoice 13"])
    r.ears.say("delete invoice 12")
    await r.until { r.now.question != nil || r.now.caption == "model" }
    #expect(!(r.now.question != nil && r.now.fromMemory), "asks to delete the other invoice")
    await r.loop.shutdown()
}

@Test func theButtonOfAnotherLineIsNotPressed() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(2))], [.done("")], [.done("model")]))
    @Sendable func list(_ n: [String]) { r.map.elements.value = n.enumerated().flatMap { [el($0.offset * 2 + 1, "text", $0.element, x: 0, y: Double($0.offset) * 20), el($0.offset * 2 + 2, "button", "Archive", x: 60, y: Double($0.offset) * 20)] } }
    list(["Room 12", "Hall"])
    r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
    await learn(r, shelf, "archive room 12")
    list(["Room 13", "Hall"])
    r.ears.say("archive room 12")
    await r.until { r.idle && (shelf.ran.value.count == 1) }
    #expect(r.motor.did.value.isEmpty, "archived room 13")
    await r.loop.shutdown()
}

@Test func anotherLineWithTheFocusIsNotTheRightOne() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.key("cmd+e")], [.done("")], [.done("model")]))
    r.map.elements.value = [el(1, "row", "Invoice 12", x: 0), el(2, "row", "Invoice 13", x: 0, y: 20)]
    r.motor.after.value = { a in
        if case .click = a { r.map.focus.value = el(1, "row", "Invoice 12", x: 0) } else { r.map.title.with { $0 += "+" } }
    }
    await learn(r, shelf, "archive invoice 12")
    r.map.focus.value = el(2, "row", "Invoice 13", x: 0, y: 20)
    r.ears.say("archive invoice 12")
    await r.until { r.idle && shelf.ran.value.count == 1 }
    #expect(r.motor.did.value.first == .click(.element(1)), "the key went to invoice 13")
    await r.loop.shutdown()
}

@Test func anotherNumberIsAnotherRequest() async {
    #expect(Job.key("set the size to 3.5") != Job.key("set the size to 35"))
    #expect(Job.key("set it to -5") != Job.key("set it to 5"))
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.fill(.element(3), "3.5")], [.done("")], [.done("model")]))
    let field: @Sendable (String) -> Void = { v in r.map.elements.value = [el(3, "field", "Size", x: 40, value: v)] }
    field("1"); r.motor.after.value = { a in if case .fill(_, let t) = a { field(t) } }
    await learn(r, shelf, "set the size to 3.5")
    field("1")
    r.ears.say("set the size to 35")
    await r.until { r.idle && (shelf.ran.value.count == 1 || r.now.caption == "model") }
    #expect(r.motor.did.value != [.fill(.element(3), "3.5")])
    await r.loop.shutdown()
}

@Test func aButtonThatKeepsTheFocusIsPressedAgain() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.done("")], [.done("model")]))
    r.map.elements.value = [el(1, "button", "Add row", x: 0), el(9, "text", "0 rows", x: 40)]
    let rows = Box(0)
    r.motor.after.value = { _ in rows.with { $0 += 1 }; r.map.focus.value = el(1, "button", "Add row", x: 0); r.map.elements.with { $0[0].focused = true }; r.map.elements.with { $0.removeAll { $0.id == 9 }; $0.append(el(9, "text", "\(rows.value) rows", x: 40)) } }
    await learn(r, shelf, "add a row")
    r.ears.say("add a row")
    await r.until { r.idle && shelf.ran.value.count == 1 }
    #expect(rows.value == 2 && shelf.ran.value == [true], "\(r.now.caption)")
    await r.loop.shutdown()
}

@Test func nothingIsTypedIntoAnotherDocument() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.type("milk")], [.done("")], [.done("model")]))
    let text: @Sendable (String) -> Void = { v in r.map.elements.value = [el(3, "field", "", x: 40, value: v)]; r.map.focus.value = el(3, "field", "", x: 40, value: v); r.map.letters.value = .init(all: v.count, selected: 0) }
    r.map.title.value = "Shopping"; text("eggs ")
    r.motor.after.value = { a in if case .type(let t) = a { text((r.map.focus.value?.value ?? "") + t) } }
    await learn(r, shelf, "put milk on my shopping list")
    r.map.title.value = "Contract with Ravi"; text("The parties agree ")
    r.ears.say("put milk on my shopping list")
    await r.until { r.idle && (shelf.ran.value.count == 1 || r.now.caption == "model") }
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

@Test func theirOwnKeyEndsIt() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.key("cmd+e")], [.done("")], [.done("model")])) { $0.proofSeconds = 2; $0.restSeconds = 0.2 }
    r.map.elements.value = [el(1, "row", "Meena", x: 0), el(2, "row", "Ravi", x: 0, y: 20)]
    let late = Box(false), archived = Box("")
    r.motor.after.value = { a in
        if case .click = a {
            if late.value {
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    r.map.focus.value = el(2, "row", "Ravi", x: 0, y: 20); r.person.out.send(.touched(.key))
                    try? await Task.sleep(for: .milliseconds(400))
                    r.map.title.value = "Meena"
                }
            } else { r.map.focus.value = el(1, "row", "Meena", x: 0); r.map.title.value = "Meena" }
        } else { archived.value = r.map.focus.value?.label ?? "?"; r.map.title.with { $0 += "+" } }
    }
    await learn(r, shelf, "archive the letter from Meena")
    late.value = true; archived.value = ""; r.map.title.value = "Doc"; r.map.focus.value = el(5, "text", "", x: 90)
    r.ears.say("archive the letter from Meena")
    await r.until(5000) { r.idle && (shelf.ran.value.count == 1 || r.now.caption == "model") }
    #expect(archived.value != "Ravi")
    await r.loop.shutdown()
}

@Test func nobodyLooksAfterAStop() async {
    for close in [false, true] {
        let shelf = Shelf(), r = await base(shelf, FakeBrain([.key("cmd+n"), .done("Done.")], [.done("Done.")])) { $0.proofSeconds = 2 }
        r.ears.say("make a letter")
        await r.until { r.motor.did.value.count == 1 && r.idle && r.now.caption == "Done." }
        if close { await r.loop.shutdown() } else { r.loop.stopNow(); await r.rest(100) }
        let n = r.map.reads.value
        await r.rest(600)
        #expect(r.map.reads.value - n <= 1)
        if !close { await r.loop.shutdown() }
    }
}

/// The only "Archive" there is stands beside another room now.
@Test func theOnlyButtonCanBelongToSomethingElse() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(2))], [.done("")], [.done("model")]))
    r.map.elements.value = [el(1, "text", "Room 12", x: 0), el(2, "button", "Archive", x: 60)]
    r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
    await learn(r, shelf, "archive room 12")
    r.map.elements.value = [el(1, "text", "Room 13", x: 0), el(2, "button", "Archive", x: 60)]
    r.ears.say("archive room 12")
    #expect(await r.until { r.idle && r.now.caption == "model" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

/// A field that the person names is meant in the window in front, whichever it is.
@Test func aNamedFieldIsMeantInEveryWindow() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.fill(.element(3), "12")], [.done("")], [.done("model")]))
    let field: @Sendable (String) -> Void = { v in r.map.elements.value = [el(3, "field", "Size", x: 40, value: v)] }
    field("9"); r.map.title.value = "Letter"; r.motor.after.value = { a in if case .fill(_, let t) = a { field(t) } }
    await learn(r, shelf, "set the size to 12")
    field("9"); r.map.title.value = "Report"
    r.ears.say("set the size to 12")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.fill(.element(3), "12")])
    await r.loop.shutdown()
}

/// A new window has another name every time.
@Test func whatTheTaskItselfOpensMayHaveAnotherName() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.key("cmd+n")], [.type("milk")], [.done("")], [.done("model")]))
    let n = Box(1), text: @Sendable (String) -> Void = { v in r.map.focus.value = el(3, "field", "", x: 40, value: v); r.map.letters.value = .init(all: v.count, selected: 0) }
    let old: @Sendable () -> Void = { r.map.title.value = "Old"; text("eggs") }
    old(); r.motor.after.value = { a in
        if case .key = a { r.map.title.value = "Untitled \(n.value)"; n.with { $0 += 1 }; text("") } else if case .type(let t) = a { text((r.map.focus.value?.value ?? "") + t) }
    }
    await learn(r, shelf, "start a list with milk")
    old()
    r.ears.say("start a list with milk")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.key("cmd+n"), .type("milk")])
    await r.loop.shutdown()
}

/// "Archive" in the toolbar works on the chosen line.
private func f(_ e: UIElement) -> UIElement { var e = e; e.focused = true; return e }
private let bar = el(1, "button", "Archive", x: 80), room12 = el(2, "row", "Room 12", x: 0, y: 40), room13 = el(3, "row", "Room 13", x: 0, y: 60)

@Test func aButtonForTheChosenLineNeedsThisLine() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.done("")], [.done("model")]))
    r.map.elements.value = [bar, f(room12), room13]; r.map.focus.value = f(room12)
    r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
    await learn(r, shelf, "archive room 12")
    // The same line, and then another one.
    r.ears.say("archive room 12")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.click(.element(1))])
    r.motor.did.value = []; r.map.elements.value = [bar, room12, f(room13)]; r.map.focus.value = f(room13)
    r.ears.say("archive room 12")
    #expect(await r.until { r.idle && r.now.caption == "model" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

/// The list does not tell which line is chosen, as a row or as a text.
@Test func aTaskForALineThatNobodySeesChosenIsNotKept() async {
    for role in ["row", "text", "image"] {
        let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.done("Archived.")]))
        r.map.elements.value = [bar, el(2, role, "Room 12", x: 0, y: 40), el(3, role, "Room 13", x: 0, y: 60)]
        r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
        r.ears.say("archive room 12")
        #expect(await r.until { r.idle && r.now.caption == "Archived." })
        await r.rest(100)
        r.ears.say("remember that")
        #expect(await r.until { r.now.caption.contains("was chosen") }, "\(r.now.caption)")
        #expect(shelf.all().isEmpty && !r.now.canRemember)
        await r.loop.shutdown()
    }
}

/// The name stands above the button, and something else beside it.
@Test func aNameAboveTheButtonCountsToo() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(3))], [.done("")], [.done("model")]))
    let page: @Sendable (String) -> Void = { name in
        var title = el(1, "text", name, x: 0); title.frame.size.width = 100
        r.map.elements.value = [title, el(2, "row", "Actions", x: 0, y: 20), el(3, "button", "Archive", x: 40, y: 20)]
    }
    page("Room 12"); r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
    await learn(r, shelf, "archive room 12")
    r.ears.say("archive room 12")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption)")
    r.motor.did.value = []; page("Room 13")
    r.ears.say("archive room 12")
    #expect(await r.until { r.idle && r.now.caption == "model" })
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

/// The names of what stands on the screen, in the ways a person says them.
@Test func whatTheWordsName() {
    for (words, label) in [("archive the budget", "Budget.xlsx"), ("archive Meena's letter", "Meena Kumar"), ("archive the invoices", "Invoice"), ("archive HR", "HR"), ("archive report 2", "Report2.pdf"), ("archive the budget", "Budget2026.xlsx"), ("archive the companies", "Company"), ("archive the start page", "Start Page"),
                           ("archive room b", "Room B"), ("மீனாவுக்கு வணக்கம் சொல்", "மீனா"), ("给小明发消息", "小明"), ("archive the note", "Note")] {
        #expect(Named(in: words).word(for: label) != nil, "\(words), \(label)")
    }
    for (words, label) in [("archive room 12", "Hall"), ("make a new note", "New Note"), ("start a list with milk", "To do"), ("archive the budget", ""), ("turn it up", "It is late")] {
        #expect(Named(in: words).word(for: label) == nil, "\(words), \(label)")
    }
    // Known already, or only the title of some settings.
    #expect(Named(in: "archive room 12").word(for: "Room 12", except: ["Archive", "Room 12"]) == nil)
    for (words, label) in [("make the text bold", "Text"), ("turn on dark mode", "Mode"), ("mute the sound", "Sound")] {
        #expect(Named(in: words).word(for: label, isHeading: true) == nil && Named(in: words).word(for: label) != nil, "\(label)")
    }
}

/// When a list opens, the focus is on its first line for a moment only.
@Test func aListThatOpensIsKnownByWhatTheNextStepNeeds() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(4)), .click(.element(1))], [.click(.element(3))], [.done("")], [.done("model")]))
    let blink = Box(true), popup = el(1, "popup", "Colour", x: 0, value: "Red"), red = el(2, "row", "Red", x: 0, y: 20), green = el(3, "row", "Green", x: 0, y: 40), plum = el(4, "row", "Plum", x: 40)
    let begin: @Sendable () -> Void = { r.map.elements.value = [popup, plum]; r.map.focus.value = popup }
    begin(); r.motor.after.value = { a in
        switch a {
        case .click(.element(4), _, _): r.map.focus.value = plum
        case .click(.element(1), _, _): r.map.elements.value = [popup, plum, red, green]; r.map.focus.value = blink.value ? red : popup
        default: var new = popup; new.value = "Green"; r.map.elements.value = [new, plum]; r.map.focus.value = new
        }
    }
    await learn(r, shelf, "choose plum, and green as the colour")
    let steps = shelf.all().first?.steps ?? []
    #expect(steps.count == 3 && steps[1].signs.contains(.came(ScreenMark(green))), "\(steps)")
    blink.value = false; begin()
    // Windows can name the lines of an open list twice.
    let once = r.motor.after.value
    r.motor.after.value = { a in once(a); if case .click(.element(1), _, _) = a { r.map.elements.with { var twin = green; twin.id = 9; $0.append(twin) } } }
    r.ears.say("choose plum, and green as the colour")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption)")
    #expect(r.motor.did.value == [.click(.element(4)), .click(.element(1)), .click(.element(3))])
    await r.loop.shutdown()
}

/// The list of a slow window is not whole in the usual time.
@Test func aSlowWindowGetsMoreTime() async {
    let shelf = Shelf(), r = await base(shelf, FakeBrain([.click(.element(1))], [.done("")], [.done("model")])) { $0.proofSeconds = 1 }
    let screen = [el(1, "button", "Wave", x: 0), el(2, "text", "Hall", x: 40)]
    r.map.elements.value = screen
    r.motor.after.value = { _ in r.map.elements.with { $0.append(el(3, "button", "Again", x: 0, y: 40)) } }
    await learn(r, shelf, "wave")
    r.map.elements.value = screen; r.map.needsMs.value = 400
    r.ears.say("wave")
    #expect(await r.until { r.idle && shelf.ran.value == [true] }, "\(r.now.caption), \(r.now.phase), \(shelf.ran.value), \(r.map.reads.value)")
    #expect(r.motor.did.value == [.click(.element(1))])
    await r.loop.shutdown()
}
