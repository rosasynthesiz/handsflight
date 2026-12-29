#if canImport(AppKit)
import AppKit
import CoreGraphics
import Foundation
import HandsCore
import Testing
@testable import HandsMotor

/// What an app such as Blender makes of our events: the first letter of each, and nothing more.
private func firstLetters(_ events: [InputEvent]) -> String {
    let poster = CGEventPoster()
    return events.compactMap { e -> String? in
        guard case .text(_, _, true) = e.kind, let c = poster.make(e), let seen = NSEvent(cgEvent: c)?.characters?.unicodeScalars.first else { return nil }
        return String(seen)
    }.joined()
}

@Test func appsThatDrawTheirOwnFieldsGetEveryLetter() async {
    for text in ["Apple", "0.9", "UV Sphere", "ஆப்பிள் மாடல்"] {
        let rig = Rig()
        #expect(await rig.motor.perform(.type(text), map: nil).isOK)
        #expect(firstLetters(rig.poster.events) == text && rig.poster.nothingHeld)
        let clicked = Rig()
        #expect(await clicked.motor.perform(.fill(.point(CGPoint(x: 500, y: 500)), text), map: nil).isOK)
        #expect(firstLetters(clicked.poster.events) == text)
    }
    // The real key goes with the letter, for apps that look only at the key.
    let rig = Rig()
    #expect(await rig.motor.perform(.type("s?"), map: nil).isOK)
    #expect(rig.poster.events.map(\.kind) == [.text("s", code: 1, down: true), .text("s", code: 1, down: false),
                                              .text("?", code: 44, down: true), .text("?", code: 44, down: false)])
    #expect(rig.poster.events.map(\.flags) == [[], [], .maskShift, .maskShift])
}

@Test func systemClipboardMarksAndRestoresOnAPrivateBoard() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clip = SystemClipboard(board)
    clip.restore([["public.utf8-plain-text": Data("one".utf8)], ["public.html": Data("<b>".utf8)]])
    let saved = clip.save()
    let count = clip.write("secret")
    let types = board.types?.map(\.rawValue) ?? []
    #expect(SystemClipboard.privateTypes.allSatisfy(types.contains) && clip.changeCount == count)
    clip.restore(saved)
    #expect(clip.save() == saved)
}

/// Builds CGEvents without posting them.
@Test func realEventsCarryMarkerFlagsAndText() throws {
    let poster = CGEventPoster()
    let key = try #require(poster.make(InputEvent(.key(code: 1, down: true), flags: .maskCommand)))
    #expect(key.getIntegerValueField(.eventSourceUserData) == handsEventMarker && key.flags == .maskCommand)
    let text = try #require(poster.make(InputEvent(.text("தமிழ்", down: true))))
    var units = [UniChar](repeating: 0, count: 20)
    var length = 0
    text.keyboardGetUnicodeString(maxStringLength: 20, actualStringLength: &length, unicodeString: &units)
    #expect(String(utf16CodeUnits: units, count: length) == "தமிழ்" && text.flags == [])
    let click = try #require(poster.make(InputEvent(.down(.left, click: 2), at: CGPoint(x: 3, y: 4))))
    #expect(click.getIntegerValueField(.mouseEventClickState) == 2 && click.location == CGPoint(x: 3, y: 4))
    #expect(click.getIntegerValueField(.eventSourceUserData) == handsEventMarker)
}

@Test func judgeIgnoresOursSmallTravelAndRateLimits() {
    var j = InputJudge()
    #expect(j.judge(.keyDown, marker: handsEventMarker, location: .zero, keyCode: 53, at: 1) == [])
    #expect(j.judge(.leftMouseDown, marker: handsEventMarker, location: .zero, at: 1) == [])
    for i in 0..<50 {
        #expect(j.judge(.mouseMoved, marker: 0, location: CGPoint(x: i % 2 * 5, y: 0), at: 2 + Double(i) * 0.01) == [])
    }
    #expect(j.judge(.mouseMoved, marker: 0, location: CGPoint(x: 30, y: 0), at: 2.55) == [.touched(.move(25))])
    // Another kind of touch right after a movement says more than the movement did.
    #expect(j.judge(.scrollWheel, marker: 0, location: .zero, at: 2.7) == [.touched(.scroll)])
    #expect(j.judge(.scrollWheel, marker: 0, location: .zero, at: 2.9) == [])
    #expect(j.judge(.leftMouseDown, marker: 0, location: .zero, at: 3.1) == [.touched(.click)])
}

/// The person's hand rests on the mouse and trembles, while we move the pointer or an app does.
@Test func judgeDoesNotTakeAJumpOfThePointerForAHand() {
    var j = InputJudge()
    let places = [CGPoint(x: 100, y: 100), CGPoint(x: 700, y: 400), CGPoint(x: 300, y: 50)]
    for i in 0..<30 {
        let at = 1 + Double(i) * 0.05, p = places[i % 3]
        // Ours, then a tremble at the new place. A tool that sends no distance does the same.
        #expect(j.judge(.mouseMoved, marker: handsEventMarker, location: p, at: at) == [])
        #expect(j.judge(.mouseMoved, marker: 0, location: CGPoint(x: p.x + 1, y: p.y), delta: i % 2 == 0 ? .zero : CGVector(dx: i % 4 - 2, dy: 0), at: at + 0.01) == [])
    }
    // An app warps the pointer and sends nothing. The hand moved by one point.
    var w = InputJudge()
    for i in 0..<30 {
        #expect(w.judge(.mouseMoved, marker: 0, location: places[i % 3], delta: CGVector(dx: i % 2 == 0 ? 1 : -1, dy: 0), at: 1 + Double(i) * 0.05) == [])
    }
    // The first event after a rest gives no distance, and the pointer is far from where it was.
    #expect(w.judge(.mouseMoved, marker: 0, location: CGPoint(x: 900, y: 600), at: 9) == [])
}

@Test func judgeIgnoresSlowDrift() {
    var j = InputJudge()
    // 10 points a second, for ten seconds.
    for i in 0..<100 { #expect(j.judge(.mouseMoved, marker: 0, location: CGPoint(x: i, y: 0), delta: CGVector(dx: 1, dy: 0), at: 1 + Double(i) * 0.1) == []) }
}

/// Told at once, then again when it gets longer. A click right after it is not lost.
@Test func judgeTellsHowFarAHandMoved() {
    var j = InputJudge(), told: [Double] = [], first = 0.0
    for i in 1...40 {
        let at = 1 + Double(i) * 0.01
        for case .touched(.move(let far)) in j.judge(.mouseMoved, marker: 0, location: CGPoint(x: i * 10, y: 0), delta: CGVector(dx: 10, dy: 0), at: at) {
            if told.isEmpty { first = at }
            told.append(far)
        }
    }
    #expect(first < 1.03 && told.first == 20 && told.last! >= 160 && told.count <= 6, "\(told)")
    #expect(told.contains { $0 >= 50 && $0 <= 100 })
    #expect(j.judge(.leftMouseDown, marker: 0, location: .zero, at: 1.41) == [.touched(.click)])
}

/// Built here and never posted.
@Test func eventsThatAreNoTouch() throws {
    func scroll(_ lines: Int32) throws -> CGEvent { try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)) }
    let rolls = try scroll(3), rests = try scroll(0)
    #expect(!InputJudge.isIdleScroll(rolls) && InputJudge.isIdleScroll(rests))
    rolls.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
    #expect(InputJudge.isIdleScroll(rolls))

    // One of ours without the marker, as after a tool that rewrites events.
    let key = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 1, keyDown: true))
    #expect(key.getIntegerValueField(.eventSourceUserData) == 0 && InputJudge.marker(key) == handsEventMarker)
}

@Test func judgeEscapeTwice() {
    var j = InputJudge()
    func esc(_ at: Double, repeated: Bool = false, marker: Int64 = 0) -> [UserInputEvent] {
        j.judge(.keyDown, marker: marker, location: .zero, keyCode: 53, repeated: repeated, at: at)
    }
    #expect(esc(1) == [.touched(.key)])
    #expect(esc(1.1, repeated: true) == [])
    #expect(esc(1.15, marker: handsEventMarker) == [])
    #expect(esc(1.2) == [.escapeTwice])
    #expect(esc(1.4) == [.touched(.key)])
    #expect(esc(2.6) == [.touched(.key)])
}

@Test func watcherWithoutPermissionThrows() {
    let watcher = PersonWatcher(permitted: { false })
    #expect(throws: PersonWatcherError.noPermission) { try watcher.start() }
    watcher.stop()
}

@Test func oneAppUnderTwoNamesIsNoQuestion() {
    func app(_ name: String, _ path: String) -> AppRef { AppRef(name: name, url: URL(fileURLWithPath: path)) }
    let apps = [app("Studio Pro", "/Applications/Studio Pro 7.app"), app("Studio Pro 7", "/Applications/Studio Pro 7.app"), app("Notes", "/a/Notes.app"), app("Notes", "/b/Notes.app")]
    #expect(MacAppControl.pick("studio", apps) == apps[0] && MacAppControl.pick("notes", apps) == apps[2])
    #expect(MacAppControl.pick("studio", apps + [app("Studio Light", "/Applications/Studio Light.app")]) == nil)
}
#endif
