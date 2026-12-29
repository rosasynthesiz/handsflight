import Foundation
import HandsCore

public struct AppRef: Equatable, Sendable {
    public var name: String
    /// What the system needs to open it: the path on a Mac.
    public var id: String
    public init(name: String, id: String) { self.name = name; self.id = id }
    public init(name: String, url: URL) { self.init(name: name, id: url.path) }
    public var url: URL { URL(fileURLWithPath: id) }
}

/// No call here may block for long: the motor does the waiting.
public protocol AppControl: Sendable {
    func findApp(_ name: String) async -> AppRef?
    /// Up to three apps with a similar name, for when none or several fit.
    func nearestApps(_ name: String) async -> [String]
    /// Starts opening or activating and returns at once. Called under the halt lock.
    func activate(_ app: AppRef)
    func isFrontmost(_ app: AppRef) async -> Bool
    func openURL(_ url: URL) async -> Bool
    /// Raises the window whose title, or the app whose name, matches.
    func focusWindow(_ query: String) async -> Bool
    func frontWindowFrame() async -> CGRect?
}

public extension AppControl {
    func nearestApps(_ name: String) -> [String] { [] }
}

/// Which of the installed apps a person means.
public enum AppNames {
    private static let short = [
        "chrome": "Google Chrome", "vscode": "Visual Studio Code", "code": "Visual Studio Code", "settings": "System Settings",
        "systempreferences": "System Settings", "preferences": "System Settings", "word": "Microsoft Word", "excel": "Microsoft Excel",
        "powerpoint": "Microsoft PowerPoint", "outlook": "Microsoft Outlook", "teams": "Microsoft Teams", "edge": "Microsoft Edge",
    ]
    private static let makers: Set<String> = ["google", "microsoft", "apple", "adobe"]

    static func normal(_ name: String) -> String {
        var s = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if s.hasSuffix(".app") { s.removeLast(4) }
        return s
    }

    /// Letters and digits only: "free form", "Free-Form" and "Freeform" sound the same. Signs that belong to a letter stay, accents go.
    static func key(_ name: String) -> String {
        String(String.UnicodeScalarView(normal(name).decomposedStringWithCompatibilityMapping.unicodeScalars.filter {
            let p = $0.properties
            return !(0x300...0x36F).contains($0.value) && (p.isAlphabetic || p.numericType != nil || [.nonspacingMark, .spacingMark].contains(p.generalCategory))
        }))
    }

    /// What people call an app for short: its first or its last words, also without the maker in front and the version behind.
    private static func parts(_ name: String) -> [String] {
        let words = normal(name).split(separator: " ").map(String.init)
        let last = words.lastIndex { !$0.allSatisfy { $0.isNumber || $0 == "." } } ?? 0
        let bare = words.prefix(last + 1), plain = makers.contains(words.first ?? "") ? bare.dropFirst() : bare
        let runs = words.indices.flatMap { [words.prefix($0 + 1), words.suffix($0 + 1), bare.suffix($0 + 1), plain.prefix($0 + 1)] }
        return Set(runs.map { key($0.joined()) }).filter { $0.contains(where: \.isLetter) && !makers.contains($0) }.sorted()
    }

    /// Every name that fits, by the first rule that fits any: the whole name, a common short name, a part of whole words, one small slip.
    /// A program that removes an app is meant only by its own name.
    static func matches(_ query: String, in names: [String]) -> [Int] {
        let q = key(query)
        guard !q.isEmpty else { return [] }
        let all = names.map(key)
        for whole in [q, short[q].map(key)] {
            let hits = all.indices.filter { all[$0] == whole }
            if !hits.isEmpty { return hits }
        }
        let forms = zip(names, all).map { removes($1) && !removes(q) ? [] : [$1] + parts($0) }
        let hits = forms.indices.filter { forms[$0].contains(q) }
        guard hits.isEmpty, q.count >= 6 else { return hits }
        // Short names have too many neighbours, another first letter is another word, and another number is another version.
        let slips = forms.map { $0.filter { $0.first == q.first && digits($0) == digits(q) }.map { distance($0, q) }.min() ?? .max }
        guard let least = slips.min(), least <= (q.count >= 10 ? 2 : 1) else { return [] }
        return slips.indices.filter { slips[$0] <= least + 1 }
    }

    /// The one name that fits. Nil when two different ones do.
    public static func best(_ query: String, in names: [String]) -> Int? {
        let hits = matches(query, in: names)
        return Set(hits.map { key(names[$0]) }).count == 1 ? hits[0] : nil
    }

    public static func nearest(_ query: String, in names: [String]) -> [String] {
        let q = key(query), fits = matches(query, in: names)
        guard !q.isEmpty else { return [] }
        let near = names.indices.compactMap { i -> (String, Double)? in
            if fits.contains(i) { return (names[i], 0) }
            guard !removes(key(names[i])) else { return nil }
            let far = ([key(names[i])] + parts(names[i])).map { form in
                min(form.count, q.count) >= 4 && (form.hasPrefix(q) || q.hasPrefix(form)) ? 0.1 : Double(distance(form, q)) / Double(max(form.count, q.count))
            }.min()!
            return far <= 0.4 ? (names[i], far) : nil
        }
        var found: [String] = []
        for (name, _) in near.sorted(by: { ($0.1, $0.0) < ($1.1, $1.0) }) where !found.contains(name) { found.append(name) }
        return Array(found.prefix(3))
    }

    private static func removes(_ key: String) -> Bool { key.contains("uninstall") }
    private static func digits(_ s: String) -> String { s.filter(\.isNumber) }

    private static func distance(_ a: String, _ b: String) -> Int {
        let y = Array(b)
        var row = Array(0...y.count)
        for (i, c) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for j in y.indices {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (c == y[j] ? 0 : 1))
                diagonal = above
            }
        }
        return row[y.count]
    }
}
