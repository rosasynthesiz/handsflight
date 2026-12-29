import Foundation

/// Short questions in plain words. Screen text is cleaned and cut before it goes in.
enum Question {
    /// One line without tricks. The middle is left out of a long name: the end often tells two of them apart.
    static func clean(_ s: String, limit: Int = 60) -> String {
        var out = String.UnicodeScalarView(), space = false, marks = 0
        let all = s.unicodeScalars, most = limit * 16
        let short = all.count > most ? Array(all.prefix(most / 2)) + Array(all.suffix(most / 2)) : Array(all)
        for u in short {
            let c = u.properties.generalCategory
            // U+2800 is a Braille cell without dots: it looks like a space.
            if u.properties.isWhitespace || c == .lineSeparator || c == .paragraphSeparator || u.value == 0x2800 { space = !out.isEmpty; continue }
            if isHidden(u) { continue }
            marks = c == .nonspacingMark || c == .enclosingMark ? marks + 1 : 0
            if marks > 3 { continue }
            if space { out.append(" "); space = false }
            out.append(u == "\"" ? "'" : u)
        }
        let t = String(out), head = limit * 3 / 5
        return t.count > limit ? t.prefix(head) + "…" + t.suffix(limit - 1 - head) : t
    }

    static func press(_ label: String, _ surface: Surface) -> String {
        "Press \"\(clean(label))\" in \(clean(surface.appName))?"
    }

    private static func isHidden(_ u: Unicode.Scalar) -> Bool {
        [.control, .format, .privateUse, .unassigned, .surrogate].contains(u.properties.generalCategory) || u.properties.isDefaultIgnorableCodePoint
    }

    /// The letters of a command as they are. What cannot be seen, or looks like another letter, is shown by its number.
    static func exact(_ s: String) -> String {
        let short = 240, u = Array(s.unicodeScalars)
        guard u.count > short else { return visible(u[...]) }
        let hidden = u[150..<(u.count - 70)]
        // A long command could hide another one in the part that is left out.
        let names = commands(String(String.UnicodeScalarView(hidden)))
        let also = names.isEmpty ? "" : ", with " + names.prefix(5).joined(separator: ", ") + (names.count > 5 ? " and more" : "")
        return visible(u[..<150]) + " … \(hidden.count) more letters\(also) … " + visible(u[(u.count - 70)...])
    }

    private static func visible(_ s: ArraySlice<Unicode.Scalar>) -> String {
        var out = ""
        for (i, u) in zip(s.indices, s) {
            let isLatin = { (n: Int) in s.indices.contains(n) && s[n].isASCII && s[n].properties.isAlphabetic }
            switch u {
            case "\n", "\r": out += " ⏎ "
            case "\t": out += " ⇥ "
            case " "..."~": out.unicodeScalars.append(u)
            case _ where isHidden(u) || u.properties.isWhitespace || u.value == 0x2800 || (Text.looksLatin(u) && (isLatin(i - 1) || isLatin(i + 1))):
                let hex = String(u.value, radix: 16, uppercase: true)
                out += "[U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex + "]"
            default: out.unicodeScalars.append(u)
            }
        }
        return out
    }

    /// The first word after every sign that starts a new command.
    private static func commands(_ s: String) -> [String] {
        var out: [String] = []
        for part in s.split(omittingEmptySubsequences: false, whereSeparator: { ";|&()`{}\n\r".contains($0) }).dropFirst() {
            guard let word = part.split(whereSeparator: \.isWhitespace).first else { continue }
            let name = clean(String(word), limit: 20)
            if !name.isEmpty, !out.contains(name) { out.append(name) }
        }
        return out
    }
}
