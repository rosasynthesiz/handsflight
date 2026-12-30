#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsMotor

@Test func singleClickPressesThroughAccessibilityOnly() async {
    let rig = Rig(); rig.map.pressWorks = true
    let r = await rig.motor.perform(.click(.element(1)), map: rig.screen(element()))
    #expect(r.isOK && r.route == "ax" && r.point == CGPoint(x: 30, y: 20))
    #expect(rig.poster.events.isEmpty)
}

@Test func failedPressRereadsAndClicksLiveCentre() async {
    let rig = Rig()
    let r = await rig.motor.perform(.click(.element(1)), map: rig.screen(element(), live: element(x: 100)))
    #expect(r.isOK && r.route == "event" && r.point == CGPoint(x: 120, y: 20))
    #expect(rig.log.all == ["press", "refresh", "post", "post", "post"])
    #expect(rig.poster.events.map(\.kind) == [.move, .down(.left, click: 1), .up(.left, click: 1)])
    #expect(rig.poster.events.allSatisfy { $0.marker == handsEventMarker && $0.flags == [] })
}

@Test func changedOrGoneControlIsStale() async {
    let rig = Rig()
    for live in [element(label: "Delete"), element("link")] {
        let r = await rig.motor.perform(.click(.element(1)), map: rig.screen(element(), live: live))
        #expect(r.outcome == .stale)
    }
    let gone = rig.screen(element()); rig.map.live = [:]
    #expect(await rig.motor.perform(.click(.element(1)), map: gone).outcome == .stale)
    #expect(await rig.motor.perform(.click(.element(9)), map: gone).outcome == .stale)
    #expect(await rig.motor.perform(.click(.element(1)), map: nil).outcome == .stale)
    #expect(rig.poster.events.isEmpty)
}

@Test func rightAndDoubleClicksUseEvents() async {
    let rig = Rig(); rig.map.pressWorks = true
    let screen = rig.screen(element())
    _ = await rig.motor.perform(.click(.element(1), count: 2), map: screen)
    _ = await rig.motor.perform(.click(.element(1), button: .right), map: screen)
    #expect(!rig.log.all.contains("press"))
    #expect(rig.poster.events.map(\.kind) == [
        .move, .down(.left, click: 1), .up(.left, click: 1), .down(.left, click: 2), .up(.left, click: 2),
        .move, .down(.right, click: 1), .up(.right, click: 1),
    ])
}

@Test func secureFieldAndSecureInputAreRefused() async {
    let rig = Rig(); rig.map.setValueWorks = true
    let secure = rig.screen(element("field", focused: true, secure: true))
    #expect(await rig.motor.perform(.fill(.element(1), "x"), map: secure).outcome == .failed("secure field"))
    #expect(await rig.motor.perform(.type("x"), map: secure).outcome == .failed("secure field"))
    rig.poster.secure = true
    let plain = rig.screen(element("field"))
    #expect(await rig.motor.perform(.fill(.element(1), "x"), map: plain).outcome == .failed("secure input is on"))
    #expect(await rig.motor.perform(.type("x"), map: nil).outcome == .failed("secure input is on"))
    #expect(rig.poster.events.isEmpty && !rig.log.all.contains("setValue"))
}

@Test func fillSetsValueElseFocusesSelectsAllAndTypes() async {
    let rig = Rig(); rig.map.setValueWorks = true
    let screen = rig.screen(element("field"))
    let ax = await rig.motor.perform(.fill(.element(1), "hi"), map: screen)
    #expect(ax.isOK && ax.route == "ax" && rig.poster.events.isEmpty)

    rig.map.setValueWorks = false
    let typed = await rig.motor.perform(.fill(.element(1), "hi"), map: screen)
    #expect(typed.isOK && typed.route == "event")
    #expect(Array(rig.log.all.drop { $0 != "focus" }.prefix(2)) == ["focus", "post"])
    #expect(rig.poster.events.map(\.kind) == [
        .key(code: 55, down: true), .key(code: 0, down: true), .key(code: 0, down: false), .key(code: 55, down: false),
        .text("hi", down: true), .text("hi", down: false),
    ])
    #expect(rig.poster.events.map(\.flags) == [.maskCommand, .maskCommand, .maskCommand, [], [], []])
}

@Test func newlineNeverBecomesReturnAndNeedsAMultilineField() async {
    let rig = Rig()
    let refused: ActionResult.Outcome = .failed("new line in a single-line or unknown field")
    #expect(await rig.motor.perform(.type("a\nb"), map: nil).outcome == refused)
    #expect(await rig.motor.perform(.type("a\r\nb"), map: rig.screen(element("field", focused: true))).outcome == refused)
    let moved = rig.screen(element("field", height: 200, focused: true), live: element("field", height: 200))
    #expect(await rig.motor.perform(.type("a\nb"), map: moved).outcome == refused)
    #expect(await rig.motor.perform(.fill(.element(1), "a\nb"), map: rig.screen(element("field"))).outcome == refused)
    #expect(rig.poster.events.isEmpty)

    let area = rig.screen(element("field", value: "", focused: true, multiline: true))
    #expect(await rig.motor.perform(.type("a\nb"), map: area).isOK)
    #expect(rig.board.written == ["a\nb"] && rig.poster.typed == "")
    #expect(!rig.poster.events.contains { if case .key(36, _) = $0.kind { true } else { false } })
}

@Test func chunksKeepGraphemesWhole() {
    let text = String(repeating: "வணக்கம் 👨‍👩‍👧‍👦 க்ஷௌ 🇮🇳 e\u{301} ", count: 8)
    let chunks = TypedText.chunks(text)
    #expect(chunks.joined() == text)
    #expect(chunks.flatMap { Array($0) } == Array(text))
    #expect(chunks.allSatisfy { $0.utf16.count <= TypedText.chunkUnits || $0.count == 1 })
    let huge = "e" + String(repeating: "\u{301}", count: 40)
    #expect(TypedText.chunks("ab" + huge) == ["ab", huge])
}

@Test func fieldsThatMacOSKnowsStillGetWholeWords() async {
    let rig = Rig(); rig.map.focus = element("field")
    #expect(await rig.motor.perform(.type("hello"), map: nil).isOK)
    #expect(rig.poster.events.map(\.kind) == [.text("hello", down: true), .text("hello", down: false)])
}

@Test func anInputMethodNeverRewritesWhatWeType() async {
    let rig = Rig(); rig.poster.rewrites = true
    #expect(await rig.motor.perform(.type("hello"), map: rig.screen(element("field", value: "", focused: true))).isOK)
    #expect(rig.board.written == ["hello"] && rig.poster.typed.isEmpty)
}

@Test func shortTextIsTypedLongTextIsPastedAndRestored() async {
    let rig = Rig()
    let short = String(repeating: "த", count: 200)
    #expect(await rig.motor.perform(.type(short), map: nil).isOK)
    #expect(rig.poster.typed == short && rig.board.written.isEmpty)

    let before = rig.board.content
    let long = String(repeating: "x", count: 201)
    #expect(await rig.motor.perform(.type(long), map: nil).isOK)
    #expect(rig.board.written == [long] && rig.board.content == before)
    let order = rig.log.all.suffix(7)
    #expect(Array(order) == ["save", "write", "post", "post", "post", "post", "restore"])
}

@Test func someoneElsesCopyIsNotOverwritten() async {
    let rig = Rig()
    let board = rig.board
    rig.poster.onPost = { e in
        if e.kind == .key(code: 9, down: false) { _ = board.write("theirs") }
    }
    #expect(await rig.motor.perform(.type(String(repeating: "x", count: 300)), map: nil).isOK)
    #expect(board.content == [["t": Data("theirs".utf8)]] && !rig.log.all.contains("restore"))
}

@Test func cancelAfterPasteRestoresLater() async {
    let rig = Rig()
    rig.motor.timing.pasteBlindMs = 150
    let before = rig.board.content
    let task = Task { await rig.motor.perform(.type(String(repeating: "x", count: 300)), map: nil) }
    while rig.poster.events.count < 4 { try? await Task.sleep(for: .milliseconds(1)) }
    task.cancel()
    #expect(await task.value.outcome == .cancelled)
    #expect(rig.board.content != before)
    try? await Task.sleep(for: .milliseconds(300))
    #expect(rig.board.content == before)
}

@Test func keyParser() {
    #expect(KeyCombo.parse("Cmd+Shift+S") == KeyCombo(modifiers: [KeyCombo.command, KeyCombo.shift], key: .character("s")))
    #expect(KeyCombo.parse("cmd++")?.key == .character("+"))
    #expect(KeyCombo.parse("f12")?.key == .code(111, flags: .maskSecondaryFn))
    for name in ["return", "esc", "tab", "space", "delete", "up", "down", "left", "right", "home", "end",
                 "pageup", "pagedown", "f1"] {
        #expect(KeyCombo.parse(name) != nil, "\(name)")
    }
    for bad in ["", "cmd+", "hyper+s", "f13", "retrun", "cmd+ss", "s+cmd"] {
        #expect(KeyCombo.parse(bad) == nil, "\(bad)")
    }
}

@Test func keysUseTheLayoutAndUnknownOnesSendNothing() async {
    let rig = Rig()
    #expect(await rig.motor.perform(.key("cmd+q"), map: nil).outcome == .failed("unknown key"))
    #expect(await rig.motor.perform(.key("bogus"), map: nil).outcome == .failed("unknown key"))
    #expect(rig.poster.events.isEmpty)
    #expect(await rig.motor.perform(.key("cmd+?"), map: nil).isOK)
    #expect(rig.poster.events.map(\.kind).prefix(3) == [
        .key(code: 55, down: true), .key(code: 56, down: true), .key(code: 44, down: true),
    ])
    #expect(rig.poster.nothingHeld && rig.poster.events.last?.flags == [])
}

@Test func scrollHoverDrag() async {
    let rig = Rig()
    let s = await rig.motor.perform(.scroll(.down, amount: 3, at: nil), map: nil)
    #expect(s.point == CGPoint(x: 200, y: 150))
    #expect(rig.poster.events.map(\.kind) == [.move] + Array(repeating: .scroll(dx: 0, dy: -100), count: 3))
    _ = await rig.motor.perform(.hover(.point(CGPoint(x: 5, y: 5))), map: nil)
    #expect(rig.poster.events.last == InputEvent(.move, at: CGPoint(x: 5, y: 5)))
    let n = rig.poster.events.count
    _ = await rig.motor.perform(.drag(from: .point(.zero), to: .point(CGPoint(x: 120, y: 0))), map: nil)
    let drag = Array(rig.poster.events.dropFirst(n))
    #expect(drag.filter { $0.kind == .drag(.left) }.count == EventMotor.dragSteps)
    #expect(drag.last == InputEvent(.up(.left, click: 1), at: CGPoint(x: 120, y: 0)))
}

@Test(arguments: [true, false]) func stopMidDragLetsGoWhereItIs(useHalt: Bool) async {
    let rig = Rig()
    rig.motor.timing.stepPauseMs = 20
    let task = Task { await rig.motor.perform(.drag(from: .point(.zero), to: .point(CGPoint(x: 1200, y: 0))), map: nil) }
    while !rig.poster.events.contains(where: { $0.kind == .drag(.left) }) { try? await Task.sleep(for: .milliseconds(1)) }
    let start = Mono.now
    if useHalt { rig.motor.halt() } else { task.cancel() }
    #expect(await task.value.outcome == .cancelled)
    #expect(Mono.ms(since: start) < 100)
    let last = rig.poster.events.last!
    #expect(last.kind == .up(.left, click: 1) && last.point.x < 1200 && rig.poster.nothingHeld)
}

@Test func haltMidChordReleasesExactlyWhatIsHeld() async {
    let rig = Rig()
    let motor = rig.motor
    rig.motor.timing.stepPauseMs = 100
    let task = Task { await motor.perform(.key("cmd+shift+s"), map: nil) }
    while rig.poster.events.count < 3 { try? await Task.sleep(for: .milliseconds(1)) }
    motor.halt()
    #expect(rig.poster.events.dropFirst(3).map(\.kind) == [
        .key(code: 1, down: false), .key(code: 56, down: false), .key(code: 55, down: false),
    ])
    #expect(rig.poster.events.dropFirst(3).allSatisfy { $0.flags == [] })
    #expect(await task.value.outcome == .cancelled)
    #expect(rig.poster.events.count == 6)
    #expect(await motor.perform(.key("esc"), map: nil).outcome == .cancelled)
    motor.resume()
    #expect(await motor.perform(.key("esc"), map: nil).isOK)
}

/// Raises a flag once halt() has returned; any post seen with it raised is a violation.
private final class Watch: @unchecked Sendable {
    let lock = NSLock()
    var halted = false
    var violations = 0
}

@Test func nothingIsPostedAfterHaltReturnsUnderManyThreads() async {
    var posted = 0
    for _ in 0..<40 {
        let rig = Rig()
        rig.motor.timing = .init(chunkPauseMs: 0, letterPauseMs: 0, stepPauseMs: 0)
        let watch = Watch()
        rig.poster.onPost = { _ in watch.lock.withLock { if watch.halted { watch.violations += 1 } } }
        let motor = rig.motor
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<16 {
                let actions: [Action] = [.key("cmd+shift+s"), .type(String(repeating: "அ", count: 100)),
                                         .click(.point(.zero), count: 3),
                                         .drag(from: .point(.zero), to: .point(CGPoint(x: 9, y: 9)))]
                group.addTask { for _ in 0..<20 { _ = await motor.perform(actions[i % 4], map: nil) } }
            }
            group.addTask {
                try? await Task.sleep(for: .microseconds(Int.random(in: 100...3000)))
                for _ in 0..<4 {
                    Thread.detachNewThread { motor.halt() }
                }
                motor.halt()
                watch.lock.withLock { watch.halted = true }
            }
        }
        #expect(watch.violations == 0)
        #expect(rig.poster.nothingHeld)
        posted += rig.poster.events.count
    }
    #expect(posted > 0)
}

@Test func openAppURLWindowWaitAndTalk() async {
    let rig = Rig(), m = rig.motor
    #expect(await m.perform(.openApp("safari"), map: nil).isOK)
    #expect(rig.apps.activated == 1)
    #expect(await m.perform(.openApp("missing"), map: nil).outcome == .failed("app not found"))
    rig.apps.front = false; rig.apps.comesForward = false
    let slow = await m.perform(.openApp("safari"), map: nil)
    #expect(slow.outcome == .failed("app did not come to the front") && slow.ms < 1000)

    for good in ["https://example.com", "HTTP://example.com/a", "mailto:a@example.com"] {
        #expect(await m.perform(.openURL(good), map: nil).isOK)
    }
    for bad in ["file:///etc/hosts", "javascript:alert(1)", "example.com", "x-apple.systempreferences:x", "https:", ""] {
        #expect(await m.perform(.openURL(bad), map: nil).outcome == .failed("address not allowed"), "\(bad)")
    }
    #expect(rig.apps.opened.count == 3)
    #expect(await m.perform(.focusWindow("notes"), map: nil).isOK)
    #expect(await m.perform(.focusWindow("zzz"), map: nil).outcome == .failed("window not found"))
    for a: Action in [.say("x"), .ask("x"), .done("x")] { #expect(await m.perform(a, map: nil).isOK) }
    #expect(rig.poster.events.isEmpty)

    let task = Task { await m.perform(.wait(milliseconds: 60_000), map: nil) }
    try? await Task.sleep(for: .milliseconds(30))
    let start = Mono.now
    task.cancel()
    #expect(await task.value.outcome == .cancelled)
    #expect(Mono.ms(since: start) < 100)
}

@Test func appNames() {
    let names = ["Google Chrome", "Visual Studio Code", "System Settings", "Safari", "Xcode", "Microsoft Word"]
    let found = ["CHROME", "vs code", "settings", "safari.app", "Code", "word"].map { AppNames.best($0, in: names) }
    #expect(found == [0, 1, 2, 3, 1, 5])
    #expect(AppNames.best("saf", in: names) == nil && AppNames.best("", in: names) == nil)
}

/// A speech recogniser writes a name as words of the language. The same list is in the tests of HandsRules: both must open the same app.
@Test func appNamesAsTheyAreHeard() {
    let names = ["Freeform", "TextEdit", "YouTube Music", "DaVinci Resolve", "Adobe Photoshop 2026", "Music", "Notes", "Notion", "Pokémon", "Wi-Fi Explorer", "Numbers",
                 "Adobe Premiere Pro 2026", "Bluetooth File Exchange", "FL Studio 2026", "ஓவியம்"]
    for (said, app) in [("free form", "Freeform"), ("Free Form.", "Freeform"), ("\"Freeform\"", "Freeform"), ("text edit", "TextEdit"), ("text-edit", "TextEdit"),
                        ("you tube music", "YouTube Music"), ("davinci resolve", "DaVinci Resolve"), ("da vinci resolve", "DaVinci Resolve"), ("resolve", "DaVinci Resolve"),
                        ("photo shop", "Adobe Photoshop 2026"), ("Photoshop", "Adobe Photoshop 2026"), ("adobe photo shop", "Adobe Photoshop 2026"), ("premiere", "Adobe Premiere Pro 2026"),
                        ("fl studio", "FL Studio 2026"), ("pokemon", "Pokémon"), ("wifi explorer", "Wi-Fi Explorer"), ("ஓவியம்", "ஓவியம்"),
                        // One small slip in a long name.
                        ("photoshob", "Adobe Photoshop 2026"), ("davinchi resolve", "DaVinci Resolve"), ("freeforme", "Freeform"), ("nombers", "Numbers")] {
        #expect(AppNames.best(said, in: names).map { names[$0] } == app, "\(said)")
    }
    for said in ["note", "noton", "file", "form", "tube", "photo", "photoshop 2025", "musik", "umbers", "blender", "adobe", "2026", "", "."] {
        #expect(AppNames.best(said, in: names) == nil, "\(said): \(AppNames.best(said, in: names).map { names[$0] } ?? "")")
    }
}

/// Two that fit are a question, not a guess. The names go back, so that the next answer can be right.
@Test func aProgramThatRemovesAnAppIsNotTheApp() {
    let names = ["Uninstall Adobe Photoshop 2026", "Zoom Uninstaller", "Notes"]
    for said in ["photoshop", "adobe photoshop", "photoshop 2026", "zoom"] { #expect(AppNames.best(said, in: names) == nil && AppNames.nearest(said, in: names).isEmpty, "\(said)") }
    #expect(AppNames.best("uninstall adobe photoshop 2026", in: names) == 0 && AppNames.best("zoom uninstaller", in: names) == 1)
}

@Test func twoCloseAppNamesOpenNeither() {
    let names = ["Adobe Photoshop 2025", "Adobe Photoshop 2026", "Musicly", "Musicls", "Notes", "Notion", "Claude", "Android Studio", "Visual Studio", "Safari", "Safari"]
    for said in ["photoshop", "photo shop", "musiclx", "studio"] { #expect(AppNames.best(said, in: names) == nil, "\(said)") }
    #expect(AppNames.best("photoshop 2026", in: names) == 1 && AppNames.best("safari", in: names) == 9, "the same app twice is no question")
    #expect(AppNames.nearest("photo shop", in: names) == ["Adobe Photoshop 2025", "Adobe Photoshop 2026"])
    #expect(AppNames.nearest("studio", in: names) == ["Android Studio", "Visual Studio"])
    #expect(AppNames.nearest("cloud", in: names) == ["Claude"] && AppNames.nearest("note", in: names) == ["Notes"])
    #expect(AppNames.nearest("notes app", in: names).first == "Notes")
    #expect(AppNames.nearest("blender", in: names).isEmpty && AppNames.nearest("", in: names).isEmpty)
}

/// The pill lay over a row of System Settings, caught the click on it, and the task went in circles.
@Test func ourOwnButtonsMakeWayForEveryPress() async {
    let rig = Rig(), a = CGPoint(x: 3, y: 4), b = CGPoint(x: 90, y: 4)
    // The way is open while anything goes out.
    rig.poster.onPost = { [poster = rig.poster] e in _ = e; #expect(poster.open == 1) }
    _ = await rig.motor.perform(.click(.point(a), count: 2), map: nil)
    _ = await rig.motor.perform(.scroll(.down, amount: 2, at: .point(b)), map: nil)
    _ = await rig.motor.perform(.drag(from: .point(a), to: .point(b)), map: nil)
    #expect(rig.poster.ways == [[a], [b], [a, b]])
    #expect(rig.poster.open == 0)

    // A press through Accessibility needs no way, and one that does not come off gives it back too.
    rig.map.pressWorks = true
    _ = await rig.motor.perform(.click(.element(1)), map: rig.screen(element()))
    #expect(rig.poster.ways.count == 3)
    rig.poster.onPost = nil
    rig.poster.there = { _ in 2 }
    #expect(await rig.motor.perform(.click(.point(a)), map: nil, window: 1).outcome == .moved)
    #expect(rig.poster.ways.count == 4 && rig.poster.open == 0)
}

@Test func aPenLineIsOneStroke() async {
    let rig = Rig(), points = [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40), CGPoint(x: 120, y: 10)]
    let r = await rig.motor.perform(.draw(points), map: nil), e = rig.poster.events
    #expect(r.outcome == .ok && r.point == points[2])
    #expect(e[0] == InputEvent(.move, at: points[0]) && e[1] == InputEvent(.down(.left, click: 1), at: points[0]) && e.last == InputEvent(.up(.left, click: 1), at: points[2]))
    let way = e.dropFirst(2).dropLast()
    #expect(way.allSatisfy { $0.kind == .drag(.left) } && points.dropFirst().allSatisfy { q in way.contains { $0.point == q } })
    #expect(way.count > 12 && rig.poster.nothingHeld && rig.poster.ways == [points] && rig.poster.open == 0)
    for bad in [[], [points[0]], [points[0], points[0]]] {
        if case .failed = await rig.motor.perform(.draw(bad), map: nil).outcome {} else { Issue.record("a dot is no line") }
    }
    if case .failed = await rig.motor.perform(.trace(CGRect(x: 0, y: 0, width: 9, height: 9), onto: .zero), map: nil).outcome {} else { Issue.record("the loop does that") }
    #expect(rig.poster.events.count == e.count)
}

@Test func aStopInAPenLineLiftsThePen() async {
    let rig = Rig()
    rig.motor.timing.stepPauseMs = 20
    let task = Task { await rig.motor.perform(.draw([.zero, CGPoint(x: 600, y: 50), CGPoint(x: 1200, y: 0)]), map: nil) }
    while !rig.poster.events.contains(where: { $0.kind == .drag(.left) }) { try? await Task.sleep(for: .milliseconds(1)) }
    rig.motor.halt()
    #expect(await task.value.outcome == .cancelled)
    let last = rig.poster.events.last!
    #expect(last.kind == .up(.left, click: 1) && last.point.x < 1200 && rig.poster.nothingHeld)
}

/// Found in Canva: the slider said yes, and a moment later it showed its old number again.
@Test func aSliderThatGoesBackIsMovedWithTheArrows() async {
    let rig = Rig(), arrows: Set<UInt16> = [123, 124]
    rig.motor.timing.sliderMs = 1; rig.map.setValueWorks = true
    var slider = element("slider"); slider.value = "4"
    let screen = rig.screen(slider)
    rig.map.live[1] = slider
    let kept = await rig.motor.perform(.fill(.element(1), "9"), map: screen)
    #expect(kept.isOK && kept.route == "ax" && rig.poster.events.isEmpty && rig.map.live[1]?.value == "9")

    rig.map.putsBack = true; rig.map.live[1]?.value = "4"
    rig.poster.onPost = { e in
        guard case .key(let c, true) = e.kind, arrows.contains(c), let v = rig.map.live[1]?.value.flatMap(Double.init) else { return }
        rig.map.live[1]?.value = "\(max(1, v + (c == 124 ? 1 : -1)))"
    }
    let moved = await rig.motor.perform(.fill(.element(1), "2"), map: screen)
    #expect(moved.isOK && moved.route == "event" && rig.map.live[1]?.value == "2.0" && rig.poster.events.count == 4 && rig.poster.nothingHeld)
    // It ends at 1.
    if case .failed(let why) = await rig.motor.perform(.fill(.element(1), "-5"), map: screen).outcome { #expect(why.contains("stopped at 1")) } else { Issue.record("it never got there") }
    rig.map.focusWorks = false
    if case .failed(let why) = await rig.motor.perform(.fill(.element(1), "8"), map: screen).outcome { #expect(why.contains("went back to 1")) } else { Issue.record("nothing was changed") }
}
