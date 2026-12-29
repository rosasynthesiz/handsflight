import Foundation
import HandsCore

/// Cyrillic and Greek letters that look like Latin ones.
private let lookAlikes: [Unicode.Scalar: Unicode.Scalar] = [
    "а": "a", "в": "b", "с": "c", "ԁ": "d", "е": "e", "ѕ": "s", "і": "i", "ј": "j", "к": "k", "ӏ": "l", "м": "m", "н": "h",
    "о": "o", "р": "p", "ԛ": "q", "г": "r", "т": "t", "у": "y", "х": "x", "ѵ": "v", "ԝ": "w", "ո": "n", "ս": "u",
    "α": "a", "ε": "e", "ι": "i", "κ": "k", "ν": "v", "ο": "o", "ρ": "p", "τ": "t", "υ": "u", "χ": "x",
]

enum Text {
    static func looksLatin(_ u: Unicode.Scalar) -> Bool { lookAlikes[u] != nil }

    /// Lowercase, one Unicode form, no invisible characters, no look-alikes, no Latin accents. Tamil signs are kept.
    static func clean(_ s: String) -> String { clean(s) { lookAlikes[$0] ?? $0 } }

    /// The same for what a person says. Nobody hides letters in speech, and there "не" must not become "he".
    static func heard(_ s: String) -> String { clean(s) { $0 } }

    /// Also with its accents: "envié" is news, "envie" an order, and "já" is no "ja".
    static func spoken(_ s: String) -> String { clean(s, accents: true) { $0 }.replacingOccurrences(of: "ё", with: "е") }

    private static func clean(_ said: String, accents: Bool = false, _ letter: (Unicode.Scalar) -> Unicode.Scalar) -> String {
        let s = OurName.joined(said)
        if s.utf8.allSatisfy({ $0 < 0x80 }) { return s.lowercased() }
        var out = String.UnicodeScalarView()
        for u in s.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            if u.properties.isDefaultIgnorableCodePoint || u.properties.generalCategory == .format { continue }
            if !accents, (0x300...0x36F).contains(u.value) { continue }
            if u == "’" || u == "‘" { out.append("'") } else { out.append(letter(u)) }
        }
        return String(out).precomposedStringWithCanonicalMapping
    }

    /// Words of an already cleaned string. Apostrophes vanish ("don't" is "dont"); vowel signs and tone marks stay inside words.
    static func words(_ s: String) -> [String] {
        var out: [String] = [], word = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u == "'" { continue }
            let p = u.properties
            if p.isAlphabetic || p.numericType != nil || p.generalCategory == .nonspacingMark || p.generalCategory == .spacingMark { word.append(u) }
            else if !word.isEmpty { out.append(String(word)); word = .init() }
        }
        if !word.isEmpty { out.append(String(word)) }
        return out
    }

    /// Evens out Tanglish spellings: "nirutthu" and "niruthu", "keezha" and "keela". Tamil script is left alone.
    static func fold(_ s: String) -> String {
        guard s.utf8.allSatisfy({ $0 < 0x80 }) else { return s }
        var t = s
        for (a, b) in [("th", "t"), ("dh", "d"), ("zh", "l"), ("ee", "i"), ("oo", "u"), ("aa", "a")] where t.contains(a) {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return collapse(t)
    }

    /// Stems are compared sign by sign. `hasPrefix` compares whole letters, and in Tamil or Hindi a vowel sign belongs to the letter before it:
    /// "அனுப்பாத" is no beginning of "அனுப்பாதே" for it. Both strings must be cleaned in the same way.
    static func begins(_ word: String, _ stem: String) -> Bool { word.utf8.starts(with: stem.utf8) }
    static func ends(_ word: String, _ tail: String) -> Bool { word.utf8.count >= tail.utf8.count && word.utf8.suffix(tail.utf8.count).elementsEqual(tail.utf8) }
    /// "யூடியூப்" without the sign that a case ending replaces: "யூடியூபில்".
    static func stem(_ name: String) -> String { name.unicodeScalars.last == "\u{BCD}" ? String(name.unicodeScalars.dropLast()) : name }
    static func holds(_ text: String, _ part: String) -> Bool { text.range(of: part, options: .literal) != nil }

    private static let app: Set<String> = ["ஆப்", "ஆப்ப", "ஆப்பை", "அப்ளிகேஷன்", "அப்ளிகேஷனை"]

    /// Drops the linking consonant that Tamil adds before the next word ("ஆப்பைத் திற"), and knows the spoken word for "app".
    static func plainTamil(_ s: String) -> String {
        guard let last = s.unicodeScalars.last, last == "\u{BCD}" else { return app.contains(s) ? "app" : s }
        let u = Array(s.unicodeScalars)
        var w = s
        // Only after the case ending -ai, and not in short words such as "மைக்". Loan words like "மியூசிக்" keep their last letter.
        if u.count > 5, ["க", "ச", "த", "ப"].contains(u[u.count - 2]), u[u.count - 3] == "\u{BC8}" {
            w = String(String.UnicodeScalarView(u.dropLast(2)))
        }
        return app.contains(w) ? "app" : w
    }

    static func collapse(_ s: String) -> String {
        var out = ""
        var last: Character?
        for c in s where c != last || c.isNumber { out.append(c); last = c }
        return out
    }

    private static let consonants: [Unicode.Scalar: String] = [
        "க": "k", "ங": "n", "ச": "s", "ஜ": "j", "ஞ": "n", "ட": "t", "ண": "n", "த": "t", "ந": "n", "ன": "n", "ப": "p",
        "ம": "m", "ய": "y", "ர": "r", "ற": "r", "ல": "l", "ள": "l", "ழ": "l", "வ": "v", "ஶ": "s", "ஷ": "s", "ஸ": "s", "ஹ": "h",
    ]
    private static let vowels: [Unicode.Scalar: String] = [
        "அ": "a", "ஆ": "a", "இ": "i", "ஈ": "i", "உ": "u", "ஊ": "u", "எ": "e", "ஏ": "e", "ஐ": "ai", "ஒ": "o", "ஓ": "o", "ஔ": "au",
    ]
    private static let signs: [Unicode.Scalar: String] = [
        "\u{BBE}": "a", "\u{BBF}": "i", "\u{BC0}": "i", "\u{BC1}": "u", "\u{BC2}": "u", "\u{BC6}": "e", "\u{BC7}": "e",
        "\u{BC8}": "ai", "\u{BCA}": "o", "\u{BCB}": "o", "\u{BCC}": "au", "\u{BCD}": "",
    ]

    /// Tamil script to rough Latin sounds; anything else passes through.
    static func latin(_ s: String) -> String {
        guard !s.utf8.allSatisfy({ $0 < 0x80 }) else { return s }
        var out = "", inherent = false, aytham = false
        for u in s.precomposedStringWithCanonicalMapping.unicodeScalars {
            if let v = signs[u] { out += v; inherent = false; continue }
            if inherent { out += "a"; inherent = false }
            if u == "ஃ" { aytham = true; continue }
            if let c = consonants[u] { out += aytham && u == "ப" ? "f" : c; inherent = true }
            else if let v = vowels[u] { out += v }
            else { out.unicodeScalars.append(u) }
            aytham = false
        }
        if inherent { out += "a" }
        return out
    }
}
