import Foundation

/// Finds the installed app a spoken name means, across Latin and Tamil script.
struct AppMatcher: Sendable {
    /// `whole` is a full name or an alias; the rest is a name for short, which two apps can share.
    private struct Entry: Sendable { var app: String, whole: Bool, plain: String, sound: String, frame: String }
    private let entries: [Entry]
    /// The names that mean one app only.
    private let known: [String: String]
    private static let suffixes = ["yai", "kku", "ai", "ah", "ya", "ku", "la", "a", "யை", "ை"]
    /// "மெயிலை" is "மெயில்" with an ending.
    private static func cut(_ said: String, _ suffix: String) -> String { String(said.unicodeScalars.dropLast(suffix.unicodeScalars.count)) + (suffix == "ை" ? "\u{BCD}" : "") }

    init(apps: [String], aliases: [String: String]) {
        var names = apps.map { ($0, $0, true) } + aliases.map { ($0.key, $0.value, true) }
        for a in apps {
            // "Photoshop" for "Adobe Photoshop 2026".
            let plain = a.replacing(#/(?: [\d.]+)+$/#, with: "")
            for name in [plain, plain.replacing(#/^(?:Google|Microsoft|Apple|Adobe) /#, with: ""), a.replacing(#/^(?:Google|Microsoft|Apple|Adobe) /#, with: "")] where name != a {
                names.append((name, a, false))
            }
        }
        entries = names.map { name, app, whole in
            let plain = Text.words(Text.clean(name)).map(Text.fold).joined()
            let sound = Self.sound(plain)
            return Entry(app: app, whole: whole, plain: plain, sound: sound, frame: Self.frame(sound))
        }
        known = Dictionary(grouping: entries, by: \.plain).compactMapValues(Self.one)
    }

    func match(_ words: [String]) -> String? {
        let said = words.joined()
        if let hit = best(said) { return hit }
        for suffix in Self.suffixes where Text.ends(said, suffix) && said.count > suffix.count + 2 {
            if let hit = best(Self.cut(said, suffix)) { return hit }
        }
        return nil
    }

    /// The apps that a sentence names, by spelling only: a name that merely sounds alike proves nothing here.
    func named(in words: [String]) -> [String] {
        var found: [String] = []
        for i in words.indices {
            for n in 1...3 where i + n <= words.count {
                if let app = exact(Array(words[i..<(i + n)])), !found.contains(app) { found.append(app) }
            }
        }
        return found
    }
    /// The app with exactly this name.
    func exact(_ words: [String]) -> String? {
        let said = words.joined()
        let forms = [said] + Self.suffixes.filter { Text.ends(said, $0) }.map { Self.cut(said, $0) }
        return forms.lazy.filter { $0.count >= 4 }.compactMap { known[$0] }.first
    }

    /// The app that all of them mean. Nil when they are two: then nobody guesses.
    private static func one(_ same: [Entry]) -> String? {
        if let whole = same.first(where: \.whole) { return whole.app }
        return Set(same.map(\.app)).count == 1 ? same[0].app : nil
    }

    private func best(_ said: String) -> String? {
        let exact = entries.filter { $0.plain == said }
        if !exact.isEmpty { return Self.one(exact) }
        let sound = Self.sound(said), frame = Self.frame(sound)
        guard !frame.isEmpty else { return nil }
        var scores: [String: Double] = [:]
        for e in entries {
            // The cheap test first: most names differ already in their consonants.
            // Another number is another version.
            guard said.filter(\.isNumber) == e.plain.filter(\.isNumber) else { continue }
            let same = frame == e.frame
            // One wrong consonant is forgiven only in long names.
            guard same || (e.frame.count >= 4 && Self.distance(frame, e.frame) <= 1) else { continue }
            let close = Self.similarity(sound, e.sound)
            if close >= (same ? 0.6 : 0.75) { scores[e.app] = max(scores[e.app] ?? 0, close) }
        }
        let ranked = scores.sorted { $0.value > $1.value }
        guard let first = ranked.first else { return nil }
        if ranked.count > 1, first.value - ranked[1].value < 0.1 { return nil }
        return first.key
    }

    private static let spellings: [([UInt8], [UInt8])] = [
        ("ph", "p"), ("f", "p"), ("chr", "kr"), ("ck", "k"), ("ch", "s"), ("sh", "s"), ("th", "t"), ("dh", "d"), ("zh", "l"),
        ("ges", "ses"), ("ce", "se"), ("ci", "si"), ("cy", "si"), ("c", "k"), ("q", "k"), ("x", "ks"), ("w", "v"), ("z", "s"),
        ("j", "s"), ("b", "p"), ("d", "t"), ("g", "k"), ("ee", "i"), ("oo", "u"),
    ].map { (Array($0.0.utf8), Array($0.1.utf8)) }

    /// Spelling reduced to what is heard. Voiced and unvoiced letters merge because Tamil script does not tell them apart.
    private static func sound(_ s: String) -> String {
        var t = Array(Text.latin(s).utf8)
        if t.first == UInt8(ascii: "x") { t.replaceSubrange(0..<1, with: Array("eks".utf8)) }
        for (from, to) in spellings {
            var i = 0
            while i + from.count <= t.count {
                if t[i..<(i + from.count)].elementsEqual(from) {
                    t.replaceSubrange(i..<(i + from.count), with: to)
                    i += to.count
                } else {
                    i += 1
                }
            }
        }
        if let first = t.first { t = [first] + t.dropFirst().filter { $0 != UInt8(ascii: "h") } }
        return Text.collapse(String(decoding: t, as: UTF8.self))
    }

    private static func frame(_ sound: String) -> String {
        guard let first = sound.first else { return "" }
        let rest = sound.dropFirst().filter { !"aeiouy".contains($0) }
        return Text.collapse(String("aeiou".contains(first) ? "a" : first) + rest)
    }

    private static func similarity(_ a: String, _ b: String) -> Double {
        1 - Double(distance(a, b)) / Double(max(a.count, b.count, 1))
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a.utf8), y = Array(b.utf8)
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        // Names are short; anything far longer is not one.
        if abs(x.count - y.count) > 8 { return max(x.count, y.count) }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...y.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row[y.count]
    }
}
