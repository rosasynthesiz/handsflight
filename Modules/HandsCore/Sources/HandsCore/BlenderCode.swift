#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Runs Python in Blender the way a person can: the 3D view under the pointer becomes the console, the code goes in as one line,
/// and the 3D view comes back. An error is shown in Blender's status bar, because the console is gone by then.
public enum BlenderCode {
    public static var bundleID: String { OS.here == .windows ? "blender.exe" : "org.blenderfoundation.blender" }

    /// Turns the view into the console and starts a new line there.
    public static let opening: [Action] = [.key("shift+f4"), .key("shift+return")]

    /// Blender redraws for every letter, so it is still reading after we have typed. The last wait is for the colours.
    /// - Parameter mayDelete: the person asked to delete something. Without it, code that deletes runs only where every object is ours.
    public static func steps(_ code: String, at view: CGPoint, mayDelete: Bool = false) -> [Action] {
        let line = line(code, mayDelete)
        return [.hover(.point(view))] + opening + [.type(line), .wait(milliseconds: 200 + min(line.count, 6000) / 3),
                .key("return"), .wait(milliseconds: 400), .key("shift+f5"), .key("home"), .wait(milliseconds: 700)]
    }

    /// "Don't delete the lamp" and "clear glass" are no wish to delete.
    public static func asksToDelete(_ goal: String) -> Bool {
        goal.lowercased().split(whereSeparator: { ",.;!?\n".contains($0) }).contains { clause in
            // Written without spaces between the words.
            if ["删", "刪", "移除", "清空", "削除", "消し", "消す", "삭제", "지워", "지우", "제거"].contains(where: { holds(clause, $0) }) {
                return !["不", "别", "別", "勿", "莫", "ない", "消すな", "ません", "지 마", "지마", "지 말", "지말", "지 않", "지않", "안 지", "안 삭", "못 지"].contains { holds(clause, $0) }
            }
            let w = clause.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
                .split { !($0.isLetter || $0.isNumber) }.map(String.init)
            return w.indices.contains { i in
                let next = i + 1 < w.count ? w[i + 1] : ""
                let deletes = deleting.contains(where: { w[i].utf8.starts(with: $0.utf8) }) || ["remove", "removing", "remova", "remover", "erase", "erasing", "wipe", "replace", "replacing", "sil"].contains(w[i])
                    || (w[i] == "clear" && ["the", "all", "everything", "it", "out", "this", "that", "my", "pannu", "panu"].contains(next))
                return deletes && !w[max(0, i - 3)..<min(w.count, i + 4)].contains(where: refuses)
            }
        }
    }
    private static let deleting = ["delet", "neek", "nikk", "azhi", "நீக்", "அழி", "எடுத்து", "elimin", "borra", "quita", "supprim", "effac", "enlev",
                                   "lösch", "entfern", "apag", "exclua", "exclui", "cancell", "rimuov", "verwijder", "удал", "убер", "убра", "сотр", "стира", "видал", "usuń", "हटा", "मिटा", "احذف", "امسح", "hapus", "xóa", "xoá", "ลบ", "מחק"]
    private static let refusing: Set<String> = ["dont", "not", "never", "without", "nothing", "nada", "rien", "nichts", "nulla", "ничего", "no", "ne", "pas", "nicht", "kein", "keine", "não", "non", "niet", "не", "nie", "मत", "नहीं", "لا", "jangan", "đừng", "אל",
                                                "vendam", "vendaam", "venam", "venaam", "vena", "koodathu", "kudathu", "வேண்டாம்", "வேணாம்", "கூடாது"]

    /// Tamil says no inside the verb: "நீக்காதே", "azhikkadhe", "delete pannadha". Compared sign by sign, because a vowel sign belongs to the letter before it.
    private static func refuses(_ word: String) -> Bool {
        refusing.contains(word) || ["ாத", "வேண்டா", "வேணா", "கூடாது", "கூடாத"].contains { holds(word, $0) }
            || word.range(of: "^(pann?|neekk?|nikk?|azhi|edu|vend|ven)[a-z]*a(th?|dh?)(a|e|ee|i)", options: .regularExpression) != nil
    }
    private static func holds(_ text: some StringProtocol, _ part: String) -> Bool { text.range(of: part, options: .literal) != nil }

    /// Attributes that take things out of the scene, however they are called.
    public static func deletes(_ code: String) -> Bool {
        code.range(of: #"\.\W*(?:(?!remove_doubles)\w*(?:remove|delete|purge)|user_clear|clear_geometry)"#, options: .regularExpression) != nil
    }

    // Which objects are ours is kept in Blender's memory, not in the person's file. A new scene that nobody touched may lose its cube.
    private static let before = """
    import bpy
    _m=bpy.app.driver_namespace.setdefault('handsflight',set())
    _o={o.session_uid for o in bpy.data.objects}
    _l={o.session_uid for o in bpy.data.objects if o.users_scene}-_m
    try:
     _c=
    """
    private static func after(_ code: String, _ mayDelete: Bool) -> String { """

     _t=[o.name for o in bpy.data.objects if o.session_uid not in _m]
     if \(!mayDelete && deletes(code) ? "_t" : "False") and (bpy.data.is_dirty or bpy.data.filepath):raise PermissionError('nobody asked to delete, and these belong to the person: '+', '.join(_t[:4])+'. Write the code without deleting')
     if bpy.context.mode!='OBJECT':bpy.ops.object.mode_set(mode='OBJECT')
     exec(_c)
     _m.update({o.session_uid for o in bpy.data.objects}-_o)
     \(mayDelete ? "pass" : "[bpy.context.scene.collection.objects.link(o) for o in bpy.data.objects if o.session_uid in _l and not o.users_scene]")
     bpy.ops.ed.undo_push(message='HandsFlight')
    except BaseException as e:
     bpy.context.workspace.status_text_set('CODE ERROR '+type(e).__name__+': '+str(e)[:200])
    else:
     bpy.context.workspace.status_text_set(None)

    """ }

    static func line(_ code: String, _ mayDelete: Bool) -> String { "exec(" + quoted(before + quoted(code) + after(code, mayDelete)) + ")" }

    /// The code inside a line that we made. Nil for any other text, also when it only looks similar.
    public static func read(_ text: String) -> (code: String, mayDelete: Bool)? {
        guard text.utf8.allSatisfy({ (0x20...0x7E).contains($0) }), text.hasPrefix("exec("), text.hasSuffix(")"),
              let outer = unquoted(text.dropFirst(5).dropLast()), outer.hasPrefix(before) else { return nil }
        // Our own part holds only single quotes, so the last double quote ends the code.
        let rest = outer.dropFirst(before.count)
        guard let end = rest.lastIndex(of: "\""), let code = unquoted(rest[...end]) else { return nil }
        return [false, true].first { line(code, $0) == text }.map { (code, $0) }
    }

    /// What went into Blender by hand. Blender shows neither its focus nor its console, and a line of code can arrive in pieces that look harmless.
    /// Nobody can see which part of the window took the letters, so nothing clears it but a Return that the person agreed to.
    public struct Typed: Sendable {
        /// Stands for a key that moves in the line or takes letters out. After it the order of the letters says nothing.
        public static let edited: Character = "\u{8}"
        /// Stands for the arrows that bring back an earlier line, which nobody knows here.
        public static let recalled: Character = "\u{B}"
        /// Stands at the end. Once: something may be copied that nobody said yes to yet. Twice: a menu may be open too, and Paste could be in it.
        /// In the console Paste alone already runs every line but the last.
        public static let copied: Character = "\u{E}"
        private var text = "", line: String?, isOpen = false
        /// Change counts of the clipboard: now, and when somebody said yes to pasting. What is in it is never read.
        private var count: Int?, trusted: Int?, wasHere = false
        public init() {}
        /// Our own line while it waits for its Return, else all letters so far.
        public var value: String { (line ?? text) + String(repeating: Self.copied, count: count == trusted ? 0 : isOpen ? 2 : 1) }

        /// A wish comes to Blender. Nobody knows who filled the clipboard: a page can do it too, long before the wish. So only a yes makes it safe,
        /// and that yes holds for later wishes too while nothing new is copied and they are said in Blender.
        /// - Parameter here: this one was said in Blender.
        public mutating func begins(copies: Int, here: Bool) {
            if !here { trusted = nil }
            // Two wishes in Blender, and the person was away in between to copy something: no menu of the first one is open any more.
            if here, wasHere, copies != count { isOpen = false }
            wasHere = here; count = copies
        }

        /// The clipboard as it is now.
        public mutating func sees(copies: Int) { count = copies }

        /// The letters alone.
        public static func letters(_ value: String) -> String { value.filter { $0 != copied } }

        /// This action could paste what was copied: it chooses from a menu that may be open, or it opens one and chooses in one go.
        public static func couldPaste(_ a: Action, after value: String) -> Bool {
            let signs = value.reversed().prefix { $0 == copied }.count
            guard signs > 0 else { return false }
            let isOpen = signs > 1
            switch a {
            case .click(_, let button, let count): return button == .left && (isOpen || count > 1)
            case .drag, .draw, .trace, .fill: return true
            case .type: return isOpen
            case .key(let combo):
                let parts = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }, key = parts.last ?? "+"
                let chooses = ["return", "enter", "space"].contains(key) || (key.count == 1 && !parts.dropLast().contains { ["cmd", "command", "ctrl", "control"].contains($0) })
                return isOpen && chooses
            default: return false
            }
        }

        /// - Parameters:
        ///   - agreed: the person said yes to this very action.
        ///   - copies: the change count of the clipboard after it. Long or foreign text is typed by way of the clipboard, which is put back.
        public mutating func add(_ a: Action, agreed: Bool = false, copies: Int? = nil) {
            if agreed, Self.couldPaste(a, after: value) { trusted = count; isOpen = false }
            if let copies {
                switch a { case .type, .fill: if count != nil, trusted == count { trusted = copies }; default: break }
                count = copies
            }
            switch a {
            case .click, .drag: isOpen = true
            case .key(let combo) where ["f3", "esc", "escape"].contains(combo.lowercased()): isOpen = combo.lowercased() == "f3"
            default: break
            }
            switch a {
            case .type(let t), .fill(_, let t):
                line = read(t) == nil ? nil : t
                if line == nil { text += t }
            case .key(let combo):
                line = nil
                let parts = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }, key = parts.last ?? "+"
                let isTyped = parts.dropLast().allSatisfy { ["shift", "opt", "option", "alt"].contains($0) }
                switch key {
                case "return", "enter": if agreed { text = "" }
                case "space" where isTyped: text += " "
                case "tab": text += "\t"
                case "up", "down": if text.last != Self.recalled { text.append(Self.recalled) }
                case _ where isTyped && key.count == 1: text += key
                // It opens a menu or another editor.
                case _ where key.first == "f" && key.dropFirst().allSatisfy(\.isNumber), "esc", "escape": break
                default: if !text.isEmpty, text.last != Self.edited { text.append(Self.edited) }
                }
            default: break
            }
        }
    }

    /// True for the keys around the code, which say nothing to someone who reads what was done.
    public static func isRoutine(_ described: String) -> Bool {
        described.hasPrefix("hover point ") || described.hasPrefix("wait ") || ["key shift+f4", "key shift+return", "key return", "key shift+f5", "key home"].contains(described)
    }

    /// A Python string in plain ASCII. It goes letter by letter: "\"" with an accent on top is one `Character`, and so is "\r\n".
    private static func quoted(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case " "..."~": out.unicodeScalars.append(u)
            default:
                let hex = String(u.value, radix: 16), long = hex.count > 4
                out += (long ? "\\U" : "\\u") + String(repeating: "0", count: (long ? 8 : 4) - hex.count) + hex
            }
        }
        return out + "\""
    }

    private static func unquoted(_ s: Substring) -> String? {
        let all = Array(s.unicodeScalars)
        guard all.count >= 2, all.first == "\"", all.last == "\"" else { return nil }
        var out = String.UnicodeScalarView(), i = 1
        while i < all.count - 1 {
            guard all[i] == "\\" else { out.append(all[i]); i += 1; continue }
            let kind = all[i + 1], digits = kind == "u" ? 4 : kind == "U" ? 8 : 0
            i += 2
            if digits == 0 { out.append(kind == "n" ? "\n" : kind); continue }
            guard i + digits < all.count, let n = UInt32(String(String.UnicodeScalarView(all[i..<i + digits])), radix: 16), let u = Unicode.Scalar(n) else { return nil }
            out.append(u); i += digits
        }
        // A slash before the last quote would have swallowed it.
        return i == all.count - 1 ? String(out) : nil
    }
}
