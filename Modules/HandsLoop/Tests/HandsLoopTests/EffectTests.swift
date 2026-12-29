#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// A press that macOS calls done and that did nothing, and typed text that did not arrive.
// The cases of one test run one after the other, because other tests measure time and all tests start at once.

private let start = UIElement(id: 11, role: "button", label: "Start", frame: CGRect(x: 60, y: 40, width: 20, height: 10))
private let press = Action.click(.element(11)), real = Action.click(.point(start.center))
private let page = UIElement(id: 12, role: "text", label: "Welcome", frame: CGRect(x: 0, y: 70, width: 40, height: 10))

/// White, with black rectangles.
private func sheet(_ marks: CGRect...) -> Picture {
    #if canImport(CoreGraphics)
    let down = { (m: CGRect) in CGRect(x: m.minX, y: 100 - m.maxY, width: m.width, height: m.height) }
    #else
    let down = { (m: CGRect) in m }
    #endif
    // The rectangles are in screen points, from the top.
    return picture([(CGRect(x: 0, y: 0, width: 100, height: 100), white: true)] + marks.map { (down($0), white: false) })
}

private extension Rig {
    /// A motor that tells its route, as the real one does, and a control that is pressed first.
    static func telling(_ answers: [Action]..., control: UIElement = start, wait: Double = 0.3, _ tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
        let r = await Rig(FakeBrain(answers.map { $0.map { .action($0) } })) { $0.unchangedSeconds = wait; tune(&$0) }
        r.motor.tellsRoute.value = true
        r.eyes.image.value = sheet()
        r.map.elements.with { $0.append(control) }
        return r
    }
    func draw(_ marks: CGRect...) { eyes.image.value = marks.isEmpty ? sheet() : sheet(marks[0]); eyes.seq.with { $0 += 1 } }
    var did: [Action] { motor.did.value }
    func told(_ i: Int = 1) -> String { brain.requests.value.dropFirst(i).first?.history.map(\.text).joined(separator: "\n") ?? "-" }
    /// Runs the wish to its end.
    func ends(_ wish: String = "take the tour") async -> Bool {
        loop.submit(wish)
        return await until(4000) { idle && now.caption == "ok" }
    }
}
private let bothWays = "Both a press and a real mouse click", lost = "the text that you wrote is not in it", unread = "cannot show the text"

// MARK: a press that did nothing

/// A page that takes no notice of Accessibility.
@Test func aPressThatDidNothingBecomesOneRealClick() async {
    let r = await Rig.telling([press], [.done("ok")])
    r.motor.after.value = { [map = r.map] a in if a == real { map.elements.with { $0.append(page) } } }
    #expect(await r.ends())
    #expect(r.did == [press, real], "\(r.did)")
    // One step, and no extra question to the brain.
    #expect(r.brain.requests.value.count == 2 && r.brain.requests.value[1].history.count { $0.who == .hands } == 1)
    #expect(r.told().contains("new: \"Welcome\"") && !r.told().contains(bothWays), "\(r.told())")
    await r.loop.shutdown()
}

/// "The pen" is chosen already and does not say so: an app that is no page did what it said.
@Test func outsideOfPagesAPressIsBelieved() async {
    let r = await Rig.telling([press], [.done("ok")])
    r.map.isWeb.value = false
    #expect(await r.ends())
    #expect(r.did == [press], "\(r.did)")
    await r.loop.shutdown()
}

/// The first sign comes in the picture, in the list, or only as something that turns while the page loads.
@Test(.serialized, arguments: ["picture", "list", "spinner"]) func aSlowPageGetsOnePress(_ sign: String) async {
    let r = await Rig.telling([press], [.done("ok")])
    r.motor.after.value = { _ in
        Task {
            await r.rest(sign == "spinner" ? 60 : 200)
            switch sign {
            case "picture": r.draw(CGRect(x: 0, y: 70, width: 40, height: 10))
            case "list": r.map.elements.with { $0.append(page) }
            default:
                for i in 0..<8 { r.draw(CGRect(x: 2 + i, y: 2, width: 6, height: 6)); await r.rest(80) }
                r.map.elements.with { $0.append(page) }
            }
        }
    }
    #expect(await r.ends())
    await r.rest(500)
    #expect(r.did == [press], "\(sign) \(r.did)")
    await r.loop.shutdown()
}

/// Sent once, whatever the screen shows. Also when only the person's words were the reason for the question.
@Test(.serialized, arguments: [(2, "take the tour"), (11, "take the tour and ask me")]) func aConfirmedSendIsPressedOnce(_ id: Int, _ wish: String) async {
    let r = await Rig.telling([.click(.element(id))], [.done("ok")])
    r.loop.submit(wish)
    #expect(await r.until { r.now.question != nil })
    if let q = r.now.question { r.loop.answer(true, to: q.id) }
    #expect(await r.until { r.idle && r.now.caption == "ok" })
    #expect(r.did == [.click(.element(id))] && !r.told().contains(bothWays), "\(r.did)")
    await r.loop.shutdown()
}

/// The person's words allow it without a question. The name is still one of a thing that nobody takes back.
@Test func aRiskyNameIsPressedOnceAlsoWithoutAQuestion() async {
    let r = await Rig.telling([press], [.done("ok")], control: UIElement(id: 11, role: "button", label: "Invite", frame: start.frame))
    #expect(await r.ends("invite them"))
    #expect(r.did == [press] && r.now.question == nil, "\(r.did)")
    await r.loop.shutdown()
}

/// The control itself tells that it worked, and the picture shows nothing.
@Test(.serialized, arguments: ["value", "selected", "focused", "expanded", "gone"]) func aSwitchThatTellsItselfIsPressedOnce(_ what: String) async {
    let role = ["value": "checkbox", "selected": "menu", "focused": "tab"][what] ?? "popup"
    let r = await Rig.telling([press], [.done("ok")], control: UIElement(id: 11, role: role, label: "Wrap lines", value: "off", frame: start.frame), wait: 2)
    r.motor.after.value = { [map = r.map] _ in
        map.elements.with { all in
            switch what {
            case "value": all[3].value = "on"
            case "selected": all[3].selected = true
            case "focused": all[3].focused = true
            case "expanded": all[3].expanded = true
            default: all.removeLast()
            }
        }
    }
    let t = Mono.now
    #expect(await r.ends())
    #expect(r.did == [press] && Mono.ms(since: t) < 1500, "\(what) \(r.did) \(Mono.ms(since: t))")
    await r.loop.shutdown()
}

/// It switches nothing, and it says so.
@Test func aCheckboxThatDidNotSwitchIsClicked() async {
    let r = await Rig.telling([press], [.done("ok")], control: UIElement(id: 11, role: "checkbox", label: "Wrap lines", value: "off", frame: start.frame))
    r.motor.after.value = { [map = r.map] a in if a == real { map.elements.with { $0[3].value = "on" } } }
    #expect(await r.ends())
    #expect(r.did == [press, real] && r.told().contains("\"Wrap lines\" is now \"on\""), "\(r.did) \(r.told())")
    await r.loop.shutdown()
}

/// What may have worked unseen, or what cannot be told, is left to the brain. The last one says that the test itself can fail.
@Test(.serialized, arguments: ["Save", "Copy link", "", "Key 7", "Equals", "♡", "no value", "chosen", "no picture, half a list", "another display, half a list", "another list", "clipboard", "covered", "no permission", "nothing"])
func whatIsNotSureIsPressedOnce(_ why: String) async {
    let copies = Box(0), isName = ["Save", "Copy link", "", "Key 7", "Equals", "♡"].contains(why)
    var control = UIElement(id: 11, role: why == "no value" ? "checkbox" : "button", label: isName ? why : "Start", frame: start.frame)
    if why == "chosen" { control.selected = true }
    let r = await Rig.telling([press], [.done("ok")], control: control) { $0.copies = { copies.value } }
    if why == "covered" { r.map.elements.with { $0.insert(UIElement(id: 9, role: "other", label: "Notice", frame: CGRect(x: 0, y: 30, width: 100, height: 30)), at: 0) } }
    if why.hasSuffix("half a list") { r.map.whole.value = false; r.eyes.blind.value = why.hasPrefix("no picture") }
    if why.hasPrefix("another display") { r.map.elements.with { $0[3].frame.origin.x = 500 } }
    r.motor.after.value = { _ in
        if why == "another list" { r.map.title.value = "Doc 2" }
        if why == "clipboard" { copies.value += 1 }
        // Taken back after the press. The task itself hears of it with its next action.
        if why == "no permission" { r.motor.forbidden.value = "No permission." }
    }
    #expect(await r.ends(), "\(why) \(r.now)")
    #expect(r.did == (why == "nothing" ? [press, real] : [press]), "\(why) \(r.did)")
    #expect(r.told().contains(bothWays) == (why == "nothing"), "\(why)")
    await r.loop.shutdown()
}

/// Without a picture a whole list is enough. A text cursor that blinks is no change.
@Test(.serialized, arguments: [true, false]) func aCursorAndAMissingPictureDoNotHideThatNothingHappened(_ blind: Bool) async {
    let r = await Rig.telling([press], [.done("ok")])
    r.eyes.blind.value = blind
    r.motor.after.value = { [map = r.map] a in if a == real { map.elements.with { $0.append(page) } } }
    let blinking = Task { while !Task.isCancelled { r.draw(CGRect(x: 41, y: 2, width: 2, height: 8)); await r.rest(50); r.draw(); await r.rest(50) } }
    #expect(await r.ends())
    blinking.cancel()
    #expect(r.did == [press, real], "\(r.did)")
    await r.loop.shutdown()
}

@Test func aStopEndsItBeforeTheSecondClick() async {
    let r = await Rig.telling([press], [.done("ok")])
    r.loop.submit("take the tour")
    #expect(await r.until { r.did == [press] })
    await r.rest(100)
    let t = Mono.now
    r.loop.stopNow()
    // From here on the motor takes nothing.
    #expect(r.motor.halted.value && Mono.ms(since: t) < 20)
    #expect(await r.until { r.idle })
    await r.rest(500)
    #expect(r.did == [press] && r.brain.requests.value.count == 1, "\(r.did)")
    await r.loop.shutdown()
}

/// A small move, a long one, a scroll, a key and a click, all between the press and the click. Also words that are for us or not.
@Test(.serialized, arguments: [Touch.move(20), .move(300), .scroll, .key, .click, nil]) func thePersonsHandOrVoiceEndsItToo(_ touch: Touch?) async {
    let r = await Rig.telling([press], [.done("ok")]) { $0.nudgeSeconds = 0.05; $0.restSeconds = 0.05 }
    r.loop.submit("take the tour")
    #expect(await r.until { r.did == [press] })
    await r.rest(100)
    if let touch { r.person.out.send(.touched(touch)) } else { let u = r.ears.begin(); r.ears.partial(u, "she told me about it", quiet: 0) }
    await r.rest(700)
    #expect(r.did == [press], "\(r.did)")
    await r.loop.shutdown()
}

/// The control looks different under the mouse, and nothing else happens. What was written for the time after the press is not done.
@Test(.serialized, arguments: [true, false]) func whenBothWaysDidNothingTheBrainHearsIt(_ glows: Bool) async {
    let r = await Rig.telling([press, .key("cmd+p")], [.done("ok")])
    r.motor.after.value = { a in
        guard a == real else { return }
        if glows { r.draw(start.frame.insetBy(dx: -2, dy: -2)) }
        r.map.elements.with { $0[3].focused = true }
    }
    #expect(await r.ends())
    #expect(r.did == [press, real] && r.told().components(separatedBy: bothWays).count == 2, "\(r.did) \(r.told())")
    await r.loop.shutdown()
}

/// A tool that is chosen already has nothing to change. A control that only the mouse can press needs it each time.
@Test(.serialized, arguments: [true, false]) func thePressAfterOneThatWorkedIsBelieved(_ works: Bool) async {
    let r = await Rig.telling([press], [press], [.done("ok")])
    r.brain.verdict.value = .notYet("one page is missing")
    let n = Box(0)
    r.motor.after.value = { [map = r.map] a in
        guard a == (works ? press : real), n.with({ $0 += 1; return $0 }) == 1 || !works else { return }
        map.elements.with { $0.append(UIElement(id: 20 + n.value, role: "text", label: "Page \(n.value)", frame: CGRect(x: 0, y: 60 + 10 * n.value, width: 40, height: 10))) }
    }
    #expect(await r.ends())
    #expect(r.did == (works ? [press, press] : [press, real, press, real]), "\(r.did)")
    await r.loop.shutdown()
}

/// A change somewhere else after the click is its result.
@Test func aClickThatShowsSomewhereElseWorked() async {
    let r = await Rig.telling([press, .key("cmd+p")], [.done("ok")])
    r.motor.after.value = { a in if a == real { r.draw(CGRect(x: 0, y: 70, width: 40, height: 10)) } }
    #expect(await r.ends())
    #expect(r.did == [press, real, .key("cmd+p")] && !r.told().contains(bothWays), "\(r.did)")
    await r.loop.shutdown()
}

@Test func theLogTellsKindAndRouteOfTheSecondClick() async {
    let r = await Rig.telling([press], [.done("ok")], control: UIElement(id: 11, role: "button", label: "Quagga", frame: start.frame))
    #expect(await r.ends())
    #expect(Trace.shared.all().contains { $0.name == "effect" && $0.tag == "second click button by-point event ok" })
    #expect(!Trace.shared.all().contains { ($0.name + $0.tag).contains("Quagga") })
    await r.loop.shutdown()
}

/// What it costs when all goes well: the time until the first change shows, and not even that when the control tells it.
@Test func aPressThatWorksIsNotHeldUp() async {
    for what in ["seen", "told"] {
        let r = await Rig.telling([press, .key("cmd+p")], [.done("ok")], control: UIElement(id: 11, role: "checkbox", label: "Wrap lines", value: "off", frame: start.frame), wait: 1.5)
        let at = Box((press: 0.0, key: 0.0))
        r.motor.after.value = { a in
            if a != press { return at.with { $0.key = Mono.now } }
            at.with { $0.press = Mono.now }
            if what == "told" { r.map.elements.with { $0[3].value = "on" } } else { Task { await r.rest(20); r.draw(CGRect(x: 0, y: 70, width: 40, height: 10)) } }
        }
        #expect(await r.ends())
        let ms = (at.value.key - at.value.press) * 1000
        #expect(r.did == [press, .key("cmd+p")] && ms < 400, "\(what) \(ms)")
        await r.loop.shutdown()
    }
}

// MARK: typed text

private let words = "Happy birthday, dear friend"

private extension Rig {
    /// The field "Name" has the keyboard. It is empty and says so, unless it has a value.
    static func typing(_ answers: [Action]..., value: String? = nil, _ tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
        let r = await Rig(FakeBrain(answers.map { $0.map { .action($0) } })) { $0.unchangedSeconds = 0.3; tune(&$0) }
        r.motor.tellsRoute.value = true
        r.eyes.image.value = sheet()
        r.shows(value)
        return r
    }
    func shows(_ value: String?) {
        map.elements.with { $0[2].value = value }
        map.letters.value = Front.Letters(all: value?.count ?? 0, selected: 0)
    }
}

/// Nothing arrives. The Return after it would have sent an empty line, and the brain may write it once more.
@Test(.serialized, arguments: [nil, "Chennai"]) func aFieldThatDropsTheTextIsTold(_ value: String?) async {
    let r = await Rig.typing([.type(words), .key("return")], [.type(words)], [.done("ok")], value: value)
    r.brain.verdict.value = .notYet("the name is missing")
    let n = Box(0)
    r.motor.after.value = { _ in if n.with({ $0 += 1; return $0 }) == 2 { r.shows(words) } }
    #expect(await r.ends())
    #expect(r.did == [.type(words), .type(words)], "\(r.did)")
    #expect(r.told().contains(lost) && !r.told().contains(unread), "\(r.told())")
    // The same text again is asked about once, as always. Then it is there, and nothing is said.
    #expect(r.told(2).components(separatedBy: lost).count == 2 && !r.told(2).contains(unread) && r.brain.checks.value == 1, "\(r.told(2))")
    await r.loop.shutdown()
}

/// Capitals, spaces, commas, the rest of a word, and the end that is cut off.
@Test(.serialized, arguments: [("happy birthday", "HAPPY BIRTHDAY"), ("9000000000", "+91 90000 00000"), ("1234567", "1,234,567.00"), ("chenn", "Chennai"), ("cafe noir", "Café Noir"),
                  (String(repeating: "a long story ", count: 12), String(String(repeating: "a long story ", count: 7).prefix(80)))])
func aFieldThatWritesItItsOwnWayIsFine(_ text: String, _ value: String) async {
    let r = await Rig.typing([.type(text), .key("tab")], [.done("ok")]) { $0.unchangedSeconds = 3 }
    r.motor.after.value = { _ in r.shows(value) }
    let t = Mono.now
    #expect(await r.ends())
    #expect(r.did.count == 2 && !r.told().contains(lost) && !r.told().contains(unread) && Mono.ms(since: t) < 1500, "\(r.told()) \(Mono.ms(since: t))")
    await r.loop.shutdown()
}

/// Not sure: all goes on as before, and the brain hears that the list cannot show it.
@Test(.serialized, arguments: ["tells nothing", "drawn", "another text", "a long text", "terminal", "another field", "no picture", "a return"]) func whatIsNotSureIsNotCalledLost(_ why: String) async {
    let typed = Action.type(why == "a return" ? words + "\n" : words)
    let r = await Rig.typing([typed], [.done("ok")], value: why == "a long text" ? String(repeating: "once more ", count: 8) : nil)
    if why == "tells nothing" { r.map.letters.value = nil }
    if why == "terminal" { r.map.bundle.value = "com.apple.Terminal" }
    if why == "no picture" { r.eyes.blind.value = true }
    r.motor.after.value = { _ in
        if why == "drawn" { r.draw(CGRect(x: 0, y: 70, width: 40, height: 10)) }
        if why == "another text" { r.shows("3 May 2027") }
        if why == "another field" { r.map.focus.value = UIElement(id: 0, role: "field", label: "Search", frame: .zero) }
    }
    #expect(await r.ends())
    #expect(r.did == [typed] && r.told().contains(unread) && !r.told().contains(lost), "\(why) \(r.told())")
    await r.loop.shutdown()
}

/// A secret is not compared with anything, and a drawing or a game has no field.
@Test(.serialized, arguments: [true, false]) func secretsAndDrawingsAreNotRead(_ secret: Bool) async {
    let r = await Rig.typing([.type(words), .key("tab")], [.done("ok")])
    r.map.focus.value = UIElement(id: 0, role: secret ? "field" : "other", label: "Pad", frame: .zero, secure: secret)
    #expect(await r.ends())
    #expect(r.did.count == 2 && !r.told().contains(lost), "\(r.told())")
    await r.loop.shutdown()
}

/// An app that tells the new text late.
@Test func aFieldThatTellsItLateIsFine() async {
    let r = await Rig.typing([.type(words), .key("tab")], [.done("ok")])
    r.motor.after.value = { a in if a == .type(words) { Task { await r.rest(150); r.shows(words) } } }
    #expect(await r.ends())
    #expect(r.did == [.type(words), .key("tab")] && !r.told().contains(lost), "\(r.told())")
    await r.loop.shutdown()
}

/// The picture finds one changed dot, and tells where it is.
@Test func twoPicturesTellWhereTheyDiffer() {
    func frame(_ i: Picture) -> ScreenFrame { ScreenFrame(seq: 1, time: 0, image: i, bounds: CGRect(x: 1000, y: 0, width: 200, height: 200)) }
    let old = frame(sheet())
    #expect(Pixels.changed(from: old, to: frame(sheet())).isNull)
    #expect(Pixels.changed(from: old, to: frame(sheet(CGRect(x: 10, y: 20, width: 1, height: 1)))) == CGRect(x: 1020, y: 40, width: 2, height: 2))
    #expect(Pixels.changed(from: old, to: frame(sheet(CGRect(x: 10, y: 20, width: 5, height: 1), CGRect(x: 60, y: 90, width: 10, height: 10)))) == CGRect(x: 1020, y: 40, width: 120, height: 160))
    #expect(Pixels.changed(from: old, to: ScreenFrame(seq: 2, time: 0, image: old.image, bounds: .zero)) == .infinite)
}
