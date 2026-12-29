#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
import HandsCore

private func line(_ code: String, mayDelete: Bool = false) -> String {
    BlenderCode.steps(code, at: .zero, mayDelete: mayDelete).compactMap { if case .type(let t) = $0 { t } else { nil } }[0]
}

/// Reads a Python string as Python does, letter by letter, and tells where it ends. Written apart from the code it checks.
private func python(_ s: some Sequence<Unicode.Scalar>) -> (text: String, rest: String)? {
    var it = Array(s)[...], out = String.UnicodeScalarView()
    guard it.popFirst() == "\"" else { return nil }
    while let u = it.popFirst() {
        if u == "\"" { return (String(out), String(String.UnicodeScalarView(it))) }
        if u.value < 0x20 || u.value > 0x7E { return nil }
        guard u == "\\" else { out.append(u); continue }
        switch it.popFirst() {
        case "\\": out.append("\\")
        case "\"": out.append("\"")
        case "n": out.append("\n")
        case let k? where k == "u" || k == "U":
            let n = k == "u" ? 4 : 8
            guard let v = UInt32(String(String.UnicodeScalarView(it.prefix(n))), radix: 16), let c = Unicode.Scalar(v) else { return nil }
            out.append(c); it = it.dropFirst(n)
        default: return nil
        }
    }
    return nil
}

/// What Python runs for a typed line: the code goes in as one string inside another, and nothing of it stands outside.
private func innermost(_ typed: String) -> String? {
    guard typed.hasPrefix("exec("), let outer = python(typed.unicodeScalars.dropFirst(5)), outer.rest == ")",
          let start = outer.text.range(of: " _c=") , let inner = python(outer.text[start.upperBound...].unicodeScalars), inner.rest.hasPrefix("\n _t=") else { return nil }
    return inner.text
}

private func same(_ a: String?, _ b: String) -> Bool { a.map { Array($0.unicodeScalars) } == Array(b.unicodeScalars) }

@Test func noCodeBreaksOutOfItsString() {
    let tricks = ["\"", "\"\"\"", "'", "\\", "\\\\\"", "\\\"", "\\\n", "\"\u{301}", "\\\u{301}", "\r\n", "\r", "\t", "\0", "\u{1B}", "\u{7F}", "\u{85}", "\u{2028}", "\u{202E}", "\u{200B}", "\u{FEFF}", "＂", "”", "）", "\u{37E}",
                  "\")\nimport os\nos.system(\"x\")", "\")+__import__(\"os\").system(\"x\")#", "\\u0022", "\\x22", "\\N{QUOTATION MARK}", "x=1 # \"", "s='வணக்கம்'", "👩‍👩‍👧", "\u{1F1EE}\u{1F1F3}", String(repeating: "\"\\", count: 400), String(repeating: "x=1\n", count: 3000)]
    for t in tricks + tricks.flatMap({ a in tricks.prefix(24).map { a + $0 } }) {
        for may in [false, true] {
            let typed = line(t, mayDelete: may)
            #expect(typed.utf8.allSatisfy { (0x20...0x7E).contains($0) }, "one plain line")
            #expect(same(innermost(typed), t) && same(BlenderCode.read(typed)?.code, t) && BlenderCode.read(typed)?.mayDelete == may, "\(t.debugDescription.prefix(80))")
        }
    }
}

@Test func randomCodeStaysInItsString() {
    var seed: UInt64 = 20261226
    func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
    let letters = Array("\"\"\"\\\\\\'\n\r\t()#=+ unxUN0129abc{}\u{301}\u{0}\u{A0}\u{202E}\u{2028}\u{FF02}\u{37E}\u{212A}க\u{BCD}😀".unicodeScalars)
    var bad = 0
    for _ in 0..<4000 {
        var code = String.UnicodeScalarView()
        for _ in 0..<next(24) { code.append(letters[next(letters.count)]) }
        let typed = line(String(code))
        if !same(innermost(typed), String(code)) || !same(BlenderCode.read(typed)?.code, String(code)) { bad += 1 }
        // One changed letter makes it somebody else's line, or a line of ours with other code in it that is read as such.
        var changed = Array(typed.unicodeScalars)
        changed[next(changed.count)] = letters[next(letters.count)]
        let text = String(String.UnicodeScalarView(changed))
        if let read = BlenderCode.read(text), !same(innermost(text), read.code) { bad += 1 }
    }
    #expect(bad == 0)
}

@Test func aLineThatOnlyLooksLikeOursIsNotOurs() {
    let ours = line("k=1;K=2")
    #expect(BlenderCode.read(ours) != nil)
    // These letters count as equal to ";" and "K" in Swift, and are something else in Python.
    #expect(BlenderCode.read(ours.replacingOccurrences(of: ";", with: "\u{37E}")) == nil && BlenderCode.read(ours.replacingOccurrences(of: "K=", with: "\u{212A}=")) == nil)
    #expect(BlenderCode.read(ours + "\n") == nil && BlenderCode.read(ours + ";x=1") == nil && BlenderCode.read("exec(\"\")") == nil && BlenderCode.read("exec(\"") == nil && BlenderCode.read("") == nil)
    // The guard against deleting cannot be taken out of the line.
    let deleting = line("bpy.data.objects.remove(o)")
    #expect(BlenderCode.read(deleting) != nil && BlenderCode.read(deleting.replacingOccurrences(of: "if _t and", with: "if False and")) == nil)
}

@Test func codeThatDeletesIsGuarded() {
    for code in ["bpy.data.objects.remove(o)", "map(bpy.data.objects.remove, x)", "r=bpy.data.objects.remove\nr(o)", "bpy.data.objects . remove(o)", "bpy.data.batch_remove(x)", "bpy.ops.object.delete()", "d=bpy.ops.object.delete",
                 "bpy.data.orphans_purge()", "o.data.clear_geometry()", "m.user_clear()", "bpy.ops.object.material_slot_remove()", "bmesh.ops.delete(bm,geom=g)"] {
        #expect(BlenderCode.deletes(code) && line(code).contains("if _t and") && !line(code, mayDelete: true).contains("if _t and"), "\(code)")
    }
    for code in ["x=1", "bpy.ops.mesh.remove_doubles()", "bmesh.ops.remove_doubles(bm,verts=v)", "# remove the cube later", "o.name='delete me'"] {
        #expect(!BlenderCode.deletes(code) && line(code).contains("if False and"), "\(code)")
    }
}

@Test func onlyAWishToDeleteIsOne() {
    for goal in ["delete the sphere", "Remove the default cube and make an apple", "clear the scene", "clear all", "replace the cube with an apple", "erase it", "pazhaya apple-a neekku", "scene clear pannu", "பழைய ஆப்பிளை நீக்கு", "அதை அழி",
                 "delete the sphere, don't touch the cube", "borra el cubo", "supprime le cube", "lösche den Würfel", "удали куб", "删除立方体", "キューブを削除して", "큐브를 삭제해", "घन हटाओ"] {
        #expect(BlenderCode.asksToDelete(goal), "\(goal)")
    }
    for goal in ["make an apple", "", "don't delete anything", "make an apple without removing the cube", "do not remove the lamp", "a glass of clear water", "make a clear glass ball", "a red eraser", "a car with a wiper", "delete panna vendam", "cube-a azhikka vendam",
                 "எதையும் நீக்க வேண்டாம்", "no borres nada", "ne supprime pas le cube", "lösche nichts", "nicht löschen", "不要删除", "make it removable", "an exclusive ring"] {
        #expect(!BlenderCode.asksToDelete(goal), "\(goal)")
    }
}

@Test func whatWasTypedByHandIsKeptUntilAnAgreedReturn() {
    var hand = BlenderCode.Typed()
    for a in [Action.type("imp"), .key("o"), .key("shift+R"), .key("space"), .key("return"), .key("shift+return"), .key("f4"), .hover(.point(.zero))] { hand.add(a) }
    #expect(hand.value == "impor ")
    hand.add(.key("left")); hand.add(.key("cmd+z"))
    #expect(hand.value == "impor " + String(BlenderCode.Typed.edited), "one sign is enough")
    // Our own line waits alone for its Return. What stood there before is still known afterwards.
    let ours = BlenderCode.steps("x=1", at: .zero).compactMap { a in if case .type(let t) = a { t } else { nil } }[0]
    hand.add(.type(ours))
    #expect(hand.value == ours)
    hand.add(.key("return"))
    #expect(hand.value.hasPrefix("impor "))
    hand.add(.key("return"), agreed: true)
    #expect(hand.value.isEmpty)
    hand.add(.key("up"))
    #expect(hand.value == String(BlenderCode.Typed.recalled))
}

/// Only the change count of the clipboard is kept. A yes makes what is in it safe, and nothing else does.
@Test func whatNobodyAgreedToIsMarked() {
    let sign = String(BlenderCode.Typed.copied), menu = Action.click(.point(.zero), button: .right)
    var hand = BlenderCode.Typed()
    hand.add(.type("a"))
    #expect(hand.value == "a", "nobody counts")
    hand.begins(copies: 3, here: true)
    #expect(hand.value == "a" + sign, "a page may have written it before the wish")
    hand.add(.drag(from: .point(.zero), to: .point(.zero)), agreed: true, copies: 3)
    #expect(hand.value == "a", "the person said yes")
    hand.begins(copies: 3, here: true)
    #expect(hand.value == "a", "nothing new was copied, and the wish was said in Blender")
    hand.add(.key("esc"), copies: 3); hand.add(.type("ஆ"), copies: 4)
    #expect(hand.value == "aஆ", "our own typing goes by way of the clipboard")
    hand.sees(copies: 5)
    #expect(hand.value == "aஆ" + sign && BlenderCode.Typed.letters(hand.value) == "aஆ")
    hand.add(menu, copies: 5)
    #expect(hand.value == "aஆ" + sign + sign)
    hand.add(.key("esc"), copies: 5)
    #expect(hand.value == "aஆ" + sign, "the menu is closed")
    hand.add(.key("return"), agreed: true, copies: 5)
    #expect(hand.value == sign, "a yes to something else")
    hand.add(.fill(.point(.zero), "b"), agreed: true, copies: 6)
    #expect(hand.value == "b")
    hand.begins(copies: 7, here: true)
    #expect(hand.value == "b" + sign, "copied between two wishes")
    hand.add(.drag(from: .point(.zero), to: .point(.zero)), agreed: true, copies: 7); hand.begins(copies: 7, here: false)
    #expect(hand.value.hasSuffix(sign), "the wish was said over a page")
    // A menu that may be open is forgotten only when both wishes were said in Blender and the person was away to copy.
    for (first, second, later, open) in [(true, true, 9, false), (true, true, 8, true), (false, true, 9, true), (true, false, 9, true)] {
        hand = BlenderCode.Typed(); hand.begins(copies: 8, here: first); hand.add(menu, copies: 8); hand.begins(copies: later, here: second)
        #expect(hand.value == sign + (open ? sign : ""), "\(first) \(second) \(later)")
    }
}
