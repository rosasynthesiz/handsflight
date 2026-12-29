#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
@testable import HandsMotor
import Testing

// On Windows everything that presses or writes goes to one window, or not at all.

private func isPress(_ e: InputEvent) -> Bool {
    switch e.kind { case .down, .key(_, true), .text(_, _, true): true; default: false }
}
private let middle = Target.point(CGPoint(x: 5, y: 5))

@Test(arguments: [Action.click(middle), .click(middle, count: 2), .click(middle, button: .right), .key("cmd+shift+s"), .type("hi"), .type("grüß dich 👋"), .type(String(repeating: "x", count: 300)),
                  .fill(middle, "hi"), .fill(middle, ""), .drag(from: middle, to: .point(CGPoint(x: 90, y: 5)))])
func everyPressNamesItsWindow(_ a: Action) async {
    let rig = Rig(.windows); rig.poster.there = { _ in 7 }
    #expect(await rig.motor.perform(a, map: nil, window: 7).isOK)
    #expect(rig.poster.groups.allSatisfy { $0.window == 7 && $0.sent })
    #expect(rig.poster.groups.flatMap(\.events).filter(isPress) == rig.poster.events.filter(isPress), "nothing is pressed beside it")
    #expect(rig.poster.nothingHeld)
}

@Test(arguments: [Action.click(middle), .click(middle, count: 2), .key("cmd+shift+s"), .type("hi"), .type(String(repeating: "x", count: 300)), .fill(middle, "hi"),
                  .drag(from: middle, to: .point(CGPoint(x: 90, y: 5)))])
func anotherWindowGetsNothing(_ a: Action) async {
    let rig = Rig(.windows); rig.poster.there = { _ in 8 }
    #expect(await rig.motor.perform(a, map: nil, window: 7).outcome == .moved)
    #expect(rig.poster.events.allSatisfy { $0.kind == .move }, "and nothing has to be let go: \(rig.poster.events)")
    #expect(rig.poster.groups.count == 1, "it does not try again by itself")
    #expect(rig.board.content == [["t": Data("mine".utf8)], ["u": Data("second".utf8)]])
}

/// A shortcut is one thing: no Ctrl alone, when the letter may not go.
@Test func aShortcutGoesWhole() async {
    let rig = Rig(.windows); rig.poster.there = { _ in 7 }
    #expect(await rig.motor.perform(.key("cmd+shift+s"), map: nil, window: 7).isOK)
    #expect(rig.poster.groups.count == 1 && rig.poster.groups[0].events.count == 3)
}

/// When the window changes after the first half, the model has to look before it writes the rest.
@Test func aHalfIsNotCalledNothing() async {
    for a in [Action.type(String(repeating: "x", count: 45)), .fill(middle, "hi"), .click(middle, count: 2)] {
        let rig = Rig(.windows); rig.poster.there = { $0 == 1 ? 7 : 8 }; rig.map.focus = element("field")
        guard case .failed(let why) = await rig.motor.perform(a, map: nil, window: 7).outcome else { Issue.record("\(a)"); continue }
        #expect(why.contains("The window changed") && why.contains("Look"), "\(why)")
        #expect(rig.poster.groups.map(\.sent) == [true, false] && rig.poster.nothingHeld)
    }
}

/// On a Mac nothing is different.
@Test func withoutNumbersNothingIsAsked() async {
    let rig = Rig()
    #expect(await rig.motor.perform(.key("cmd+s"), map: nil).isOK)
    #expect(rig.poster.groups.allSatisfy { $0.window == nil })
}

/// A window can come up in the middle of a word. The other side counts how much went out, so that nobody writes it a second time.
@Test(arguments: [(group: 1, cut: 12, all: 12), (3, 5, 45), (3, 0, 40)])
func aTextThatWasCutTellsHowFarItCame(_ t: (group: Int, cut: Int, all: Int)) async {
    let text = (0..<60).map { String($0 % 10) }.joined(), rig = Rig(.windows)
    rig.map.focus = element("field"); rig.poster.there = { $0 == t.group ? 8 : 7 }; rig.poster.cut = t.cut
    let r = await rig.motor.perform(.type(text), map: nil, window: 7)
    guard case .failed(let why) = r.outcome else { Issue.record("\(r)"); return }
    #expect(why.contains("The window changed after \(t.all) letters.") && why.contains("write only what is missing"), "\(why)")
    #expect(r.written == String(text.prefix(t.all)) && rig.poster.typed == r.written)
    #expect(rig.poster.groups.count == t.group && rig.poster.nothingHeld)
}

/// Letter by letter, and in a field that is filled.
@Test func theCountIsRightHoweverItIsWritten() async {
    let rig = Rig(.windows); rig.poster.there = { $0 == 4 ? 8 : 7 }
    #expect(await rig.motor.perform(.type("hello"), map: nil, window: 7).written == "hel")
    let fill = Rig(.windows); fill.map.focus = element("field"); fill.poster.there = { [p = fill.poster] _ in p.typed.isEmpty && p.groups.count < 2 ? 7 : 8 }; fill.poster.cut = 2
    let r = await fill.motor.perform(.fill(middle, "hello"), map: nil, window: 7)
    #expect(r.written == "he", "\(r)")
    // Nothing of the text went out, so nothing is told about it.
    let other = Rig(.windows); other.poster.there = { _ in 8 }
    #expect(await other.motor.perform(.type("hello"), map: nil, window: 7) .written == nil)
}

/// What came up under the end of a drag must not get what is dragged. The shell has taken it back then, and let go.
@Test func theEndOfADragIsLookedAtToo() async {
    let rig = Rig(.windows); rig.poster.there = { $0 == 1 ? 7 : 8 }
    guard case .failed(let why) = await rig.motor.perform(.drag(from: middle, to: .point(CGPoint(x: 90, y: 5))), map: nil, window: 7).outcome else { Issue.record("it says nothing"); return }
    #expect(why.contains("The window changed") && why.contains("Look"), "\(why)")
    #expect(rig.poster.groups.map(\.sent) == [true, false] && rig.poster.groups.last?.events.map(\.kind) == [.up(.left, click: 1)])
}
