import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import HandsCore

private func frame() -> ScreenFrame {
    #if canImport(CoreGraphics)
    let image = CGContext(data: nil, width: 1000, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    #else
    let image = Picture(width: 1000, height: 500, pixels: [UInt8](repeating: 0, count: 2_000_000))
    #endif
    return ScreenFrame(seq: 1, time: 0, image: image, bounds: CGRect(x: 100, y: 50, width: 2000, height: 1000))
}

@Test func coordinates() {
    let f = frame()
    #expect(f.globalPoint(pixel: CGPoint(x: 500, y: 250)) == CGPoint(x: 1100, y: 550))
    #expect(f.globalPoint(norm1000: CGPoint(x: 500, y: 500)) == CGPoint(x: 1100, y: 550))
    #expect(f.pixelPoint(global: CGPoint(x: 1100, y: 550)) == CGPoint(x: 500, y: 250))
}

@Test func earlyActionsNeverPressOrEnter() {
    let unsafe: [Action] = [.click(.element(1)), .type("x"), .fill(.element(1), "x"), .key("return"),
                            .openURL("https://a.b"), .drag(from: .element(1), to: .element(2)), .draw([.zero, .zero]), .trace(.zero, onto: .zero), .done("")]
    for a in unsafe { #expect(!a.isSafeEarly, "\(a.kind)") }
    #expect(Action.openApp("Finder").isSafeEarly)
}

@Test func watchIsAlwaysBounded() {
    let w = WatchRule(trigger: .label("x"), response: .click, maxFires: 100_000, timeoutMs: .max)
    #expect(w.maxFires == 200)
    #expect(w.timeoutMs == 600_000)
}

@Test func broadcastReachesEveryReader() async {
    let b = Broadcast<Int>()
    let s1 = b.stream(), s2 = b.stream()
    b.send(7); b.finish()
    var a: [Int] = [], c: [Int] = []
    for await x in s1 { a.append(x) }
    for await x in s2 { c.append(x) }
    #expect(a == [7])
    #expect(c == [7])
}

@Test func theLogFileHasOneLineForEachMarkAndStaysSmall() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "hands-log-\(UUID().uuidString)"), file = folder.appending(path: "HandsFlight.log")
    defer { try? FileManager.default.removeItem(at: folder) }
    let t = Trace()
    t.mark("before")
    try t.open(file, maxBytes: 4000)
    t.mark("effect", ["ms": 12, "usd": 0.00123], tag: "click window-close-button ax ok")
    t.mark("task", tag: "failed: one\ntwo")
    let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
    #expect(lines.count == 2 && lines[0].hasSuffix(" effect click window-close-button ax ok ms=12 usd=0.00123") && lines[1].hasSuffix(" task failed: one two"))
    #expect(lines[0].hasPrefix(String(Calendar(identifier: .gregorian).component(.year, from: Date())) + "-"))
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)

    for i in 0..<400 { t.mark("look", ["i": Double(i)]) }
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(names == ["HandsFlight.log", "HandsFlight.old.log"])
    for n in names { #expect(try Data(contentsOf: folder.appending(path: n)).count <= 4000) }
    #expect(try String(contentsOf: file, encoding: .utf8).contains("i=399"))
    // The next start goes on in the same file.
    let next = Trace(); try next.open(file, maxBytes: 100_000); next.mark("app.start")
    let all = try String(contentsOf: file, encoding: .utf8)
    #expect(all.contains("i=399") && all.hasSuffix("app.start\n"))
}

@Test func codeForBlenderCanBeReadBack() {
    for code in ["x=1", "for v in o:\n v.co.z=1\nprint(\"a\\n\")", "s='\\\\'", ""] {
        let steps = BlenderCode.steps(code, at: CGPoint(x: 5, y: 6), mayDelete: code == "x=1")
        guard case .type(let line) = steps[3] else { Issue.record("no text"); continue }
        #expect(!line.contains("\n") && BlenderCode.read(line)?.code == code && BlenderCode.read(line)?.mayDelete == (code == "x=1"))
        #expect(BlenderCode.read( line + " ") == nil && BlenderCode.read( line.replacingOccurrences(of: "undo_push", with: "x")) == nil)
    }
    #expect(BlenderCode.read( "exec(\"import os\")") == nil && BlenderCode.read( "exec(") == nil)
}

@Test func aKeypadButtonIsKnownHoweverItIsWritten() {
    func key(_ label: String) -> String? { UIElement(id: 1, role: "button", label: label, frame: .zero).keypadKey }
    for label in ["4", "Key4", "Key 4", "key_4", "4 ABC", "four", "Vier", "quatre", "cuatro", "четыре", "四", "நான்கு", "चार", "(4)"] { #expect(key(label) == "4", "\(label): \(key(label) ?? "nil")") }
    for label in ["Send", "Page 1 of 20", "iPhone 17 Pro", "Version 26.1", "Friday", "Add 4 more people", ""] { #expect(key(label) == nil, "\(label)") }
}

@Test func ourNameIsOneWord() {
    for t in ["hands flight", "Hands-Flight", "HandsFlight", "hand flight", "Hand's flight", "handflight"] { #expect(OurName.joined(t).lowercased() == OurName.word, "\(t)") }
    #expect(OurName.joined("Hey Hands Flight, open Notes") == "Hey handsflight, open Notes")
    for t in ["book a flight", "both hands", "secondhand flight", "hand flights over", "the flight, hands down", "beforehand flight"] { #expect(OurName.joined(t) == t, "\(t)") }
}

@Test func shortcutsHaveOneNameInside() {
    OS.$here.withValue(.mac) { #expect(Shortcut.inner("ctrl+s") == "ctrl+s" && Shortcut.shown("cmd+s") == "cmd+s") }
    OS.$here.withValue(.windows) {
        for (theirs, ours) in [("Ctrl+Shift+S", "cmd+shift+s"), ("ctrl+tab", "ctrl+tab"), ("alt+f4", "alt+f4"), ("Win+R", "win+r"), ("windows", "win"), ("ctrl++", "cmd+plus"), ("cmd+c", "cmd+c"), ("return", "return"), ("+", "plus")] {
            #expect(Shortcut.inner(theirs) == ours, "\(theirs)")
        }
        #expect(Shortcut.shown("cmd+shift+s") == "ctrl+shift+s" && Shortcut.shown("opt+f4") == "alt+f4")
    }
}

/// As the recognition of macOS wrote it for nine voices.
@Test func ourNameIsKnownWhereItIsCalled() {
    for (heard, joined) in [("Hans flight.", "handsflight."), ("Hans flight, open notes.", "handsflight, open notes."), ("Hey, Hans flight, scroll down.", "Hey, handsflight, scroll down."),
                            ("Hey, hands, flight, scroll down.", "Hey, handsflight, scroll down."), ("Stop, Hans flight.", "Stop, handsflight."), ("Stop, hands, flight.", "Stop, handsflight."),
                            ("okay Hans flight", "okay handsflight")] { #expect(OurName.joined(heard) == joined) }
    for t in ["Hans's flight is late", "Hans' flight is late.", "Hans flight is late", "When is Hans flight?", "Hans, his flight is late.", "Hanses, flight is late.", "my hand", "the flight", "hand it over",
              "hands free flight", "A hands-free flight.", "His hands were cold on the flight.", "The hand luggage for the flight.", "Hannah's flight was canceled.", "Hands up, flight mode is on",
              "Han's flight.", "Hans flights, please"] { #expect(OurName.joined(t) == t, "\(t)") }
}
