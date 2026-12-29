import Foundation
import HandsCore

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

/// Text typed into Blender can be Python. Only what is known to stay in the scene passes: the disk, the network, other programs
/// and Blender's own settings are out of reach. It reads names, not meanings, so it is no sandbox: a loop without an end still hangs Blender.
enum SceneCode {
    enum Trouble { case outside, deletes }

    private static let longest = 12_000
    private static let modules = set("bpy math mathutils bmesh random colorsys itertools")
    private static let roots = set("ops data context")
    private static let operators = set("""
        mesh object transform material curve curves surface node collection camera world armature pose anim action nla lattice mball \
        sculpt sculpt_curves paint uv view3d particle rigidbody constraint texture font grease_pencil gpencil geometry marker
        """)
    /// Everything built into Python that is not listed here may be used. So may names from an earlier step.
    static let names = set("""
        eval exec compile open input getattr setattr delattr globals locals vars help exit quit breakpoint memoryview super license credits copyright \
        os sys subprocess shutil socket pathlib Path ctypes importlib builtins urllib http requests ssl tempfile glob io code codeop pickle marshal runpy pty \
        threading multiprocessing asyncio webbrowser inspect gc zipfile tarfile ftplib smtplib sqlite3 logging pkgutil zipimport pip \
        numpy np addon_utils bpy_extras console_python functools operator from class async await
        """)
    private static let attributes = set("""
        os sys subprocess builtins wm window_manager window_managers keyconfigs keymaps keymap_items path base_path path_resolve abspath relpath format format_map mro texts \
        gi_frame gi_code gi_yieldfrom cr_frame cr_code cr_await ag_frame ag_code tb_frame tb_next co_code f_back f_builtins f_code f_globals f_locals
        """)
    /// No part of an attribute between its underscores may be one of these.
    private static let parts = set("""
        file files filepath filepaths filename directory load save write export import script scripts python exec execute eval module modules driver drivers \
        expression handler handlers timer timers register unregister library libraries addon addons preferences url clipboard external unpack open popen
        """)
    private static let harmless = set("file_format use_file_extension")

    /// - Parameter guarded: the line around the code puts back what was unlinked.
    static func review(_ code: String, guarded: Bool = false) -> Trouble? {
        guard code.utf8.count <= longest, let t = tokens(code) else { return .outside }
        return check(t, guarded, depth: 0)
    }

    private static let orders = set("import from class def del raise lambda exec eval exit quit help bpy sys os")

    private static let files = set("blend png jpg jpeg exr hdr tif webp mp4 mov obj fbx glb gltf stl usd usdz abc svg ply")

    /// A number, a sum or a name for a thing in the scene or a file: "-0.5*2", "Apple.001", "Red Glass", "apple.blend".
    static func isPlain(_ text: String) -> Bool {
        if text.allSatisfy({ "0123456789 .,+-*/%".contains($0) }) { return !text.contains("**") }
        return text.split(separator: " ").allSatisfy { whole in
            let parts = whole.split(separator: ".", omittingEmptySubsequences: false), word = parts.count == 2 && files.contains(parts[1].lowercased()) ? parts[0] : whole
            let u = Array(word.unicodeScalars)
            let isLetter = { (c: Unicode.Scalar) in c.properties.isAlphabetic || c.properties.numericType != nil || [.nonspacingMark, .spacingMark].contains(c.properties.generalCategory) }
            guard let first = u.first, let last = u.last, isLetter(first), isLetter(last), !orders.contains(Text.clean(String(word))) else { return false }
            return u.indices.allSatisfy { i in isLetter(u[i]) || ("_-".unicodeScalars.contains(u[i]) && u[i - 1] != "_") || (u[i] == "." && u[i + 1].properties.numericType != nil) }
        }
    }

    /// Words without signs can do one thing in Python: load something and give it the name of something else, which our own code would then call.
    /// - Parameter typed: all that was typed so far. After a key that moves in the line the pieces can stand in any order, and Tab finishes a word.
    static func couldLoad(_ typed: String) -> Bool {
        let t = Text.clean(BlenderCode.Typed.letters(typed)), mixed = t.contains(BlenderCode.Typed.edited), has = { (word: String) in t.contains(word) || (mixed && word.allSatisfy(t.contains)) }
        if has("import") || t.contains("raise") || (mixed && "raisesystemexit".allSatisfy(t.contains)) || typed.contains(BlenderCode.Typed.recalled) || (t.contains("\t") && has("im")) { return true }
        // Tab also writes the bracket after "bpy.ops.console.paste". And a tower of powers never ends.
        if t.contains("\t"), t.range(of: "[a-z_]\\.[a-z_][^\t]*\t", options: .regularExpression) != nil || (mixed && t.contains(".") && has("bpy")) { return true }
        return t.contains("**") || (mixed && t.count { $0 == "*" } > 1)
    }

    private static let spoken = ["blender", "ப்ளெண்டர்", "பிளெண்டர்", "ப்லெண்டர்", "பிளண்டர்", "ப்ளண்டர்", "ब्लेंडर", "ब्लेन्डर", "ব্লেন্ডার", "బ్లెండర్", "ಬ್ಲೆಂಡರ್", "ബ്ലെൻഡർ", "блендер",
                                 "ブレンダー", "블렌더", "بلندر", "בלנדר", "เบลนเดอร์", "μπλέντερ"].map(Text.clean)
    static func isNamed(in goal: String) -> Bool { let g = Text.clean(goal); return spoken.contains { Text.holds(g, $0) } }

    // MARK: what the names mean

    private static func check(_ t: [Token], _ guarded: Bool, depth: Int) -> Trouble? {
        var round = 0, importing = false, deletes = false
        for i in t.indices {
            switch t[i] {
            case .line, .mark(";"): importing = false
            // "bake(**{'filepath': …})": names made of text. After a name or a number the two stars are a power.
            case .mark("*") where follows(t, i, "*") && !endsValue(t[..<i].last { $0 != .line }): return .outside
            case .mark("("): round += 1
            case .mark(")"): round -= 1
            case .string(let text, let fields):
                if text.contains("__") { return .outside }
                guard fields else { continue }
                guard depth < 4, let inner = expressions(text) else { return .outside }
                for e in inner {
                    guard let found = tokens(e), !found.isEmpty else { return .outside }
                    if let trouble = check(found, guarded, depth: depth + 1) { if trouble == .outside { return .outside }; deletes = true }
                }
            case .name("import"):
                guard imports(t[(i + 1)...]) else { return .outside }
                importing = true
            case .name(let n) where !importing:
                // Inside brackets the dot may stand on the line before.
                let attribute = t[..<i].last { $0 != .line } == .mark(".")
                if n.hasPrefix("_"), attribute || n != "_" { return .outside }
                let argument = round > 0 && follows(t, i, "=") && !follows(t, i + 1, "=")
                if attribute || argument, isOutside(n) { return .outside }
                // It hands out Blender's settings under names made of text.
                if attribute, n == "copy", i > 1, [.name("context"), .name("C")].contains(t[i - 2]) { return .outside }
                if attribute, n == "unlink" ? !guarded : takesAway(n) { deletes = true }
                if !attribute, names.contains(n) || (n == "bpy" && !staysInScene(t, i)) { return .outside }
            default: break
            }
        }
        return deletes ? .deletes : nil
    }

    private static func takesAway(_ n: String) -> Bool { ["remove", "delete", "purge", "clear"].contains(where: n.contains) && BlenderCode.deletes("." + n) }

    private static func isOutside(_ n: String) -> Bool {
        if harmless.contains(n) { return false }
        return attributes.contains(n) || n.lowercased().split(separator: "_").contains { parts.contains(String($0)) }
    }

    private static func endsValue(_ t: Token?) -> Bool {
        switch t {
        case .number, .string, .mark(")"), .mark("]"), .mark("}"): true
        case .name(let n): !["lambda", "return", "in", "and", "or", "not", "if", "else", "is", "yield"].contains(n)
        // The second of the two stars.
        case .mark("*"): true
        default: false
        }
    }

    private static func follows(_ t: [Token], _ i: Int, _ mark: Unicode.Scalar) -> Bool { i + 1 < t.count && t[i + 1] == .mark(mark) }

    /// `bpy` alone could be given another name, and so could `bpy.ops.wm`. The whole way must be written out.
    private static func staysInScene(_ t: [Token], _ i: Int) -> Bool {
        func part(_ n: Int) -> String? {
            guard follows(t, i + 2 * n, "."), i + 2 * n + 2 < t.count, case .name(let s) = t[i + 2 * n + 2] else { return nil }
            return s
        }
        guard let root = part(0) else { return false }
        if root == "app" { return part(1).map { $0.hasPrefix("version") } ?? false }
        if root == "ops" { return part(1).map(operators.contains) ?? false && part(2) != nil }
        return roots.contains(root)
    }

    /// "import bpy, math as m"
    private static func imports(_ t: ArraySlice<Token>) -> Bool {
        t.prefix { $0 != .line && $0 != .mark(";") }.split(separator: .mark(","), omittingEmptySubsequences: false).allSatisfy { part in
            guard case .name(let module)? = part.first, modules.contains(module) else { return false }
            let rest = Array(part.dropFirst())
            return rest.isEmpty || (module != "bpy" && rest.count == 2 && rest[0] == .name("as"))
        }
    }

    // MARK: reading Python

    private enum Token: Equatable { case name(String), number, string(String, fields: Bool), mark(Unicode.Scalar), line }

    /// Nil for everything that a scene does not need: letters outside ASCII (Python takes "ｅｖａｌ" for "eval"), strings that do not end, odd signs.
    private static func tokens(_ code: String) -> [Token]? {
        let s = Array(code.unicodeScalars)
        var out: [Token] = [], i = 0
        func word(_ u: Unicode.Scalar) -> Bool { u == "_" || (u.isASCII && u.properties.isAlphabetic) || ("0"..."9").contains(u) }
        while i < s.count {
            let u = s[i]
            switch u {
            case " ", "\t": i += 1
            case "\n", "\r": out.append(.line); i += 1
            case "\\":
                guard i + 1 < s.count, s[i + 1] == "\n" else { return nil }
                i += 2
            case "#":
                while i < s.count, s[i] != "\n", s[i] != "\r" { i += 1 }
            case "\"", "'":
                guard let text = string(s, &i) else { return nil }
                out.append(.string(text, fields: false))
            case "0"..."9",
                 "." where i + 1 < s.count && ("0"..."9").contains(s[i + 1]):
                guard number(s, &i) else { return nil }
                out.append(.number)
            case _ where word(u):
                let start = i
                while i < s.count, word(s[i]) { i += 1 }
                let name = String(String.UnicodeScalarView(s[start..<i])), prefix = name.lowercased()
                if i < s.count, s[i] == "\"" || s[i] == "'", ["r", "u", "b", "f", "t", "rb", "br", "rf", "fr", "rt", "tr"].contains(prefix) {
                    guard let text = string(s, &i) else { return nil }
                    out.append(.string(text, fields: prefix.contains("f") || prefix.contains("t")))
                } else {
                    out.append(.name(name))
                }
            case _ where "()[]{}:,;.=+-*/%<>!&|^~@".unicodeScalars.contains(u): out.append(.mark(u)); i += 1
            default: return nil
            }
        }
        return out
    }

    /// Moves past the string that starts at `i`. A slash keeps the next letter from ending it, also in raw strings.
    private static func string(_ s: [Unicode.Scalar], _ i: inout Int) -> String? {
        let quote = s[i], long = i + 2 < s.count && s[i + 1] == quote && s[i + 2] == quote
        i += long ? 3 : 1
        let start = i
        while i < s.count {
            if s[i] == "\\" { i += 2; continue }
            if !long, s[i] == "\n" || s[i] == "\r" { return nil }
            if s[i] == quote, !long || (i + 2 < s.count && s[i + 1] == quote && s[i + 2] == quote) {
                defer { i += long ? 3 : 1 }
                return String(String.UnicodeScalarView(s[start..<i]))
            }
            i += 1
        }
        return nil
    }

    /// "1..real" is a number, a dot and a name; nothing of it may be taken for a longer number.
    private static func number(_ s: [Unicode.Scalar], _ i: inout Int) -> Bool {
        let start = i
        func letters() { while i < s.count, s[i] == "_" || (s[i].isASCII && (s[i].properties.isAlphabetic || ("0"..."9").contains(s[i]))) { i += 1 } }
        letters()
        if i < s.count, s[i] == ".", s[start..<i].allSatisfy({ $0 == "_" || ("0"..."9").contains($0) }) { i += 1; letters() }
        if i < s.count, s[i] == "-" || s[i] == "+", s[i - 1] == "e" || s[i - 1] == "E", s[start..<i].allSatisfy({ !"xX".unicodeScalars.contains($0) }) { i += 1; letters() }
        return Double(String(String.UnicodeScalarView(s[start..<i].filter { $0 != "_" }))) != nil
    }

    /// The parts of an f-string that run: "{x}", and "{w}" in "{x:{w}}". Nil when the braces do not add up.
    private static func expressions(_ text: String, inFormat: Bool = false) -> [String]? {
        var out: [String] = [], open = 0, inner: [Unicode.Scalar] = [], skip = false
        func string(_ s: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(s)) }
        let c = Array(text.unicodeScalars)
        for i in c.indices {
            if skip { skip = false; continue }
            if open == 0, c[i] == "{" || c[i] == "}", i + 1 < c.count, c[i + 1] == c[i] {
                if inFormat { return nil }
                skip = true
                continue
            }
            if c[i] == "}" { open -= 1 }
            if open < 0 { return nil }
            if open > 0 { inner.append(c[i]) }
            if c[i] == "{" { open += 1 }
            guard c[i] == "}", open == 0 else { continue }
            guard inner.count <= 300, !inner.contains("#") else { return nil }
            // The value ends at the first colon outside brackets and strings. What follows is only its format.
            if let end = inner.indices.first(where: { inner[$0] == ":" && (tokens(string(inner[..<$0])).map(isClosed) ?? false) }) {
                guard let more = expressions(string(inner[(end + 1)...]), inFormat: true) else { return nil }
                out += [string(inner[..<end])] + more
            } else {
                out.append(string(inner[...]))
            }
            inner = []
        }
        return open == 0 ? out : nil
    }

    private static func isClosed(_ t: [Token]) -> Bool {
        var open = 0
        for case .mark(let m) in t { open += "([{".unicodeScalars.contains(m) ? 1 : ")]}".unicodeScalars.contains(m) ? -1 : 0 }
        return open == 0
    }
}
