import AppKit
import HandsCore
import Testing
@testable import HandsUI

@Test func anAnswerCarriesTheIdOfTheOpenQuestion() {
    var d = ConfirmDesk()
    let a = UUID(), b = UUID()
    d.show(.init(id: a, text: "A", expires: 100), now: 0)
    #expect(d.answer(true, to: b, now: 1) == nil)
    #expect(d.answer(true, to: a, now: 1) == .init(yes: true, id: a))
    #expect(d.answer(true, to: a, now: 1) == nil, "only once")
    d.show(.init(id: a, text: "A", expires: 100), now: 2)
    #expect(d.question == nil, "an answered question does not come back")
    d.show(.init(id: b, text: "B", expires: 100), now: 3)
    #expect(d.answer(true, to: a, now: 4) == nil, "a late click for A is no answer to B")
    #expect(d.question?.id == b)
}

@Test func silenceMeansNo() {
    var d = ConfirmDesk()
    let a = UUID()
    d.show(.init(id: a, text: "A", expires: 10), now: 0)
    #expect(d.expire(now: 9.9) == nil)
    #expect(d.expire(now: 10) == .init(yes: false, id: a))
    #expect(d.expire(now: 11) == nil)

    let b = UUID()
    d.show(.init(id: b, text: "B", expires: 20), now: 12)
    #expect(d.answer(true, to: b, now: 20) == .init(yes: false, id: b), "a yes that comes too late is a no")
}

@Test func aYesRightAfterTheCardAppearsIsIgnored() {
    var d = ConfirmDesk()
    let a = UUID()
    d.show(.init(id: a, text: "Send to Priya?", expires: 100), now: 0)
    #expect(d.answer(true, to: a, now: 0.1) == nil)
    #expect(d.question != nil, "the card stays open")
    d.show(.init(id: a, text: "Send to everyone?", expires: 100), now: 5)
    #expect(d.answer(true, to: a, now: 5.1) == nil, "new words start the wait again")
    #expect(d.answer(true, to: a, now: 5.4)?.yes == true)
    let b = UUID()
    d.show(.init(id: b, text: "B", expires: 100), now: 6)
    #expect(d.answer(false, to: b, now: 6)?.yes == false, "no never waits")
}

@Test func escIsNoAndNoKeyIsYes() {
    for code in UInt16(0)...UInt16(255) { #expect(ConfirmDesk.answer(forKeyCode: code) == (code == 53 ? false : nil)) }
}

@MainActor @Test func returnSendsNothingAndEscSendsNo() {
    let s = FakeSession(), m = PillModel(session: s), id = UUID()
    m.apply(asking(id, expires: Mono.now + 60), now: Mono.now - 1)
    for key in [36, 76, 49] as [UInt16] { #expect(!m.key(key)) }
    #expect(s.answers.isEmpty)
    #expect(m.state.mode == .asking)
    #expect(m.key(53))
    #expect(s.answers == [.init(yes: false, id: id)])
    #expect(m.state.question == nil, "the card closes before the session reports back")
    #expect(!m.key(53))
}

@MainActor @Test func timeRunningOutSendsNoOnce() async {
    let s = FakeSession(), m = PillModel(session: s), id = UUID()
    m.apply(asking(id, expires: Mono.now + 0.08))
    #expect(s.answers.isEmpty)
    #expect(await soon { !s.answers.isEmpty })
    try? await Task.sleep(for: .milliseconds(120))
    #expect(s.answers == [.init(yes: false, id: id)])
    m.apply(asking(UUID(), expires: Mono.now - 1))
    #expect(s.answers.count == 2)
    #expect(s.answers.last?.yes == false)
}

// MARK: the click areas, without showing them

private func mouse(_ kind: CGEventType, pid: Int64) -> NSEvent {
    let h = CGDisplayBounds(CGMainDisplayID()).height
    let e = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: CGPoint(x: 9, y: h - 9), mouseButton: .left)!
    e.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
    return NSEvent(cgEvent: e)!
}
private func click(_ v: NSView, pid: Int64) {
    v.mouseDown(with: mouse(.leftMouseDown, pid: pid))
    v.mouseUp(with: mouse(.leftMouseUp, pid: pid))
}

@MainActor @Test func yesNeedsARealClick() throws {
    let s = FakeSession(), m = PillModel(session: s), w = PillWindow(model: m, store: scratchStore()), id = UUID()
    m.apply(asking(id, expires: Mono.now + 60), now: Mono.now - 1)
    let yes = try #require(w.hits[.yes]?.contentView)
    #expect(!yes.accessibilityPerformPress())
    click(yes, pid: Int64(getpid()))
    #expect(s.answers.isEmpty, "our own hands cannot approve")
    click(yes, pid: 4242)
    #expect(s.answers.isEmpty, "no other program can either")
    click(yes, pid: 0)
    #expect(s.answers == [.init(yes: true, id: id)])
    #expect(!w.panel.isVisible)
}

@MainActor @Test func anyClickCanSayNo() throws {
    let s = FakeSession(), m = PillModel(session: s), w = PillWindow(model: m, store: scratchStore()), id = UUID()
    m.apply(asking(id, expires: Mono.now + 60))
    click(try #require(w.hits[.no]?.contentView), pid: 4242)
    #expect(s.answers == [.init(yes: false, id: id)])
}

@MainActor @Test func aClickBelongsToTheQuestionItStartedOn() throws {
    let s = FakeSession(), m = PillModel(session: s), w = PillWindow(model: m, store: scratchStore()), b = UUID()
    let yes = try #require(w.hits[.yes]?.contentView)
    m.apply(asking(expires: Mono.now + 60), now: Mono.now - 2)
    yes.mouseDown(with: mouse(.leftMouseDown, pid: 0))
    m.apply(asking(b, expires: Mono.now + 60), now: Mono.now - 1)
    yes.mouseUp(with: mouse(.leftMouseUp, pid: 0))
    #expect(s.answers.isEmpty)
    #expect(m.desk.question?.id == b)
    click(yes, pid: 0)
    #expect(s.answers == [.init(yes: true, id: b)], "a whole click on the new question counts")
}

@MainActor @Test func stopActsOnPress() throws {
    let s = FakeSession(), m = PillModel(session: s), w = PillWindow(model: m, store: scratchStore())
    let stop = try #require(w.hits[.stop]?.contentView)
    click(stop, pid: 0)
    #expect(s.stops == 1)
    #expect(stop.accessibilityPerformPress())
    #expect(s.stops == 2)
}

/// The pill lay over what had to be clicked, so our click pressed our own button.
@MainActor @Test func ourOwnClicksDoNothingOnOurOwnButtons() throws {
    let s = FakeSession(), m = PillModel(session: s), w = PillWindow(model: m, store: scratchStore())
    var listens = 0
    m.listen = { listens += 1 }
    let own = Int64(getpid()), up = mouse(.leftMouseUp, pid: 0)
    for c in PillControl.allCases { click(try #require(w.hits[c]?.contentView), pid: own) }
    #expect(s.stops == 0 && listens == 0 && m.pressed == nil)
    click(try #require(w.hits[.start]?.contentView), pid: 0)
    #expect(listens == 1 && !up.isOurOwn)
}

@MainActor @Test func aButtonLetsThroughWhatIsPressedBelowIt() throws {
    let w = PillWindow(model: PillModel(session: FakeSession()), store: scratchStore())
    let stop = try #require(w.hits[.stop]), grip = try #require(w.hits[.grip]), top = try #require(NSScreen.screens.first?.frame.maxY)
    stop.setFrame(CGRect(x: 300, y: 200, width: 32, height: 32), display: false)
    grip.setFrame(CGRect(x: 100, y: 200, width: 52, height: 52), display: false)
    let onStop = CGPoint(x: 316, y: top - 216), onGrip = CGPoint(x: 120, y: top - 220)

    _ = FloatingPanel.stepAside(at: [onStop])
    #expect(stop.ignoresMouseEvents && !grip.ignoresMouseEvents, "only the one in the way")
    _ = FloatingPanel.stepAside(at: [onGrip])
    FloatingPanel.comeBack()
    #expect(!stop.ignoresMouseEvents && grip.ignoresMouseEvents, "the first press is over, the second is not")
    // The pill moves while it lets through.
    stop.setFrameOrigin(CGPoint(x: 110, y: 210))
    FloatingPanel.letThrough()
    #expect(stop.ignoresMouseEvents)
    FloatingPanel.comeBack()
    #expect(!stop.ignoresMouseEvents && !grip.ignoresMouseEvents)
    FloatingPanel.comeBack()
    #expect(w.panel.ignoresMouseEvents, "what only draws never takes a click")
}
