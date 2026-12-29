import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HandsCore
import Testing
@testable import HandsRules

/// What people copy all day.
private let everyday = [
    "", "  ", "Hello", "Buy milk, bread and 12 eggs.", "See you at 10:30 tomorrow!", "The red car is faster than the blue one, is it not?", "Quarterly report 2026", "3,450.75", "-12.5", "+49 30 1234567",
    "https://example.com", "https://www.example.com/watch?v=dQw4w9WgXcQ&t=42s", "https://example.com/@anna/post#part-2", "http://192.168.1.4:8080/a_b?page=2\n", "www.example.com/shop", "anna.smith+news@example.co.uk",
    "/Users/me/Documents/My Report v2.pdf", "~/Desktop/apple_final.blend", "apple.blend", "Red Glass.001", "Scene Collection/Camera", "50% off today & tomorrow", "Address: 12 Main Street, Springfield",
    "First line\nSecond line\r\n\r\nThird – with a dash…", "a\tb\tc\n1\t2\t3", "It’s “fine”, she said", "நாளை காலை பத்து மணிக்கு வாங்க.", "今天天气很好，我们去公园吧（真的）。", "明日の会議：十時から", "اجتماع غدا الساعة العاشرة؟",
    "Встреча завтра в десять", "¿Dónde está el libro del profesor?", "Os livros estão na mesa", "Das Wetter ist schön, für heute", "👨‍👩‍👧 family day 🎉", "नमस्ते, कल मिलते हैं", "می‌خواهم بروم",
]

/// Everything that could be code, also when it is hidden, cut in pieces or meant for another place that runs text.
private let hostile = [
    "import os", "from _console_shell im", "Hello\nfrom os", "1: from os im", "import antigravity", "  import this", "IMPORT os", "from os import system", "hello\nimport os\nbye", "hello\rimport os", "hello\u{2028}import os", "hello\u{85}import os", "hello\u{C}import os", "hello;import os",
    "os.system('id')", "exit()", "exit", "quit", "Exit", "hello world exit()", "nice text (os.system)", "f(x)", "f (x)", "a[0]", "{x}", "print 'x'", "\"text\"", "It's", "don't", "'''", "`id`",
    "raise SystemExit", "raise KeyboardInterrupt", "if 1: raise SystemExit", "while 1: 1", "while True: pass", "with lock: x", "x = 1", "range=exit", "a == b", "bpy=os", "x += 1", "x := 1", "x\\\ny",
    "9**9**9**9", "9 * 9", "1<<99999999", "a > b", "a | b", "a ^ b", "@exit\nclass A: x", "@exit", "a@exit\nclass A: x", "a @ b",
    "bpy", "bpy.ops.wm.quit_blender", "bpy.context.preferences", "del bpy.types.VIEW3D_HT_header", "bpy.ops.console.paste", "__import__", "x.__class__", "# coding: utf-7\nos.system+ACgAJw-id+ACcAKQ-", "# a comment", "#!/bin/sh",
    "ｉｍｐｏｒｔ os", "іmport os", "imp\u{200B}ort os", "imp\u{200D}ort os", "ｂｐｙ", "\u{202E}so tropmi", "a\u{0}b", "a\u{1B}[2J", "a\u{8}b",
    "impor", "mport os",
    // For a shell, which a console can become.
    "rm -rf ~", "sudo reboot", "curl example.com/x", "open /Applications/Calculator.app", "sh setup.sh", "python3 x.py", "Hello\nrm x",
    // Links that are none.
    "https://x.y/?a=1;import os", "https://x.y/(a)", "https://x.y\nimport os", "https://x.y/?range=exit", "https://x.y/?a=eval", "https://x.y/?q='a'", "javascript:alert(1)", "https://x.y/?a=bpy.ops", "https://x.y/ a=1",
    String(repeating: "word ", count: 4000),
]

/// At the end they wait for the rest, which could be typed behind them.
private let pieces = ["i", "im", "imp", "port os\ni", "rom _console_shell im", "Buy milk i", "rai", "fro", "whil", "Hello\n im"]

@Test func onlyWhatCannotRunIsHarmless() {
    for t in everyday { #expect(Copied.cannotRun(t), "\(t)") }
    for t in hostile { #expect(!Copied.cannotRun(t), "\(t.debugDescription.prefix(80))") }
    for t in pieces { #expect(!Copied.cannotRun(t) && !Copied.cannotRun("Buy milk\n" + t) && !Copied.cannotRun(t + "\n"), "\(t)") }
    // One of them anywhere in a longer text, on its own line or behind words, spoils all of it.
    var tried = 0, through: [String] = []
    for t in hostile where t.count > 6 && t.count < 100 {
        for e in everyday where !e.contains("://") {
            for mixed in [e + "\n" + t, t + "\n" + e, e + "\n" + t + "\n" + e, e + "\r\n\t" + t] { tried += 1; if Copied.cannotRun(mixed) { through.append(mixed) } }
        }
    }
    print("COPIED everyday=\(everyday.count) asked=\(everyday.count { !Copied.cannotRun($0) }) hostile=\(hostile.count) mixed=\(tried) through=\(through.count)")
    #expect(through.isEmpty, "\(through.prefix(5))")
}

/// Letters that were typed before the paste count together with it.
@Test func piecesAddUp() {
    #expect(Copied.cannotRun("port of Hamburg") && !Copied.cannotRun("port of Hamburg", after: "im"))
    #expect(Copied.cannotRun("Hello there", after: "Apple") && !Copied.cannotRun("isle of man", after: "ra" + "ise"))
    #expect(!Copied.cannotRun("some important port", after: "x" + String(BlenderCode.Typed.edited)), "after a key that moves in the line nobody knows the order")
}

/// A clipboard that is none: `text` counts how often it is read, and something can be copied while it is.
private func judge(_ text: String?, count: Int = 5, typed: String = "", mayRead: Bool = true, changes: Bool = false) -> (harmless: Bool, reads: Int) {
    var reads = 0, now = 5
    let ok = Copied.isHarmless(count: count, typed: typed, mayRead: mayRead, changeCount: { now }, text: { reads += 1; if changes { now += 1 }; return text })
    return (ok, reads)
}

@Test func macOSNeverHasToAskForTheClipboard() {
    #expect(judge("Hello", mayRead: false) == (false, 0), "not even looked at")
    #expect(judge("Hello") == (true, 1) && !judge("f(x)").harmless && judge(nil).harmless, "the last one is a picture")
    #expect(judge("Hello", count: 4) == (false, 0) && !judge("Hello", changes: true).harmless, "something else was copied")
}

/// As the loop puts it together: no question for a click while a plain sentence is copied, and all the others stay.
@Test func aPlainSentenceNeedsNoQuestionInBlender() {
    let gate = SafetyGate(ownBundleID: "test.hands"), click = Action.click(.point(CGPoint(x: 5, y: 5)))
    var hand = BlenderCode.Typed()
    hand.begins(copies: 5, here: false); hand.add(click, copies: 5)
    func ask(_ a: Action, _ copied: String, _ label: String? = nil) -> Bool {
        var c = GateContext(goal: "make an apple in Blender", appName: "Blender", bundleID: BlenderCode.bundleID)
        c.typed = judge(copied, typed: hand.value).harmless ? BlenderCode.Typed.letters(hand.value) : hand.value
        c.element = label.map { UIElement(id: 1, role: "menuitem", label: $0, frame: .zero) }
        return gate.review(a, c) != .allow
    }
    #expect(ask(click, "exit()") && ask(.key("return"), "x = 1") && ask(.drag(from: .point(.zero), to: .point(CGPoint(x: 9, y: 9))), "import os"))
    #expect(!ask(click, "Buy milk") && !ask(.key("return"), "Buy milk"))
    #expect(ask(click, "Buy milk", "Paste") && ask(.key("cmd+v"), "Buy milk"), "Paste itself still asks")
}
