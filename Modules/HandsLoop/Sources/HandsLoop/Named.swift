import Foundation
import HandsCore

/// Whether the words of a request name something that stands on the screen: "archive the budget" names "Budget.xlsx".
/// When in doubt it says yes. Then a remembered step is bound to more, or the task is not kept.
struct Named {
    private let words: [String], request: String

    init(in request: String) {
        words = Self.parts(request).filter { !Self.small.contains($0) }
        self.request = " " + Self.parts(request).joined(separator: " ") + " "
    }

    /// The word that names it, at least a part of it.
    /// - Parameters:
    ///   - seen: names that are looked at again the next time, so they leave no doubt.
    ///   - isHeading: a plain text can be the title of some settings: "Sound".
    func word(for label: String, except seen: [String] = [], isHeading: Bool = false) -> String? {
        let all = Self.parts(label), name = all.joined(separator: " ")
        guard !all.isEmpty, !seen.contains(where: { Self.parts($0) == all }) else { return nil }
        let known = Set(seen.flatMap(Self.parts))
        let open = words.filter { !known.contains($0) && !Self.common.contains($0) && !(isHeading && Self.settings.contains($0)) }
        if let w = open.first(where: { w in all.contains { Self.isAlike(w, $0) } }) { return w }
        // All of it was said, although each word is a common one: "the start page". A button "New Note" makes one.
        if all[0] != "new", all.count > 1 || !isHeading, request.contains(" " + name + " "), !all.allSatisfy(known.contains) { return name }
        // Some languages write without spaces.
        let bare = name.replacingOccurrences(of: " ", with: "")
        return bare.count > 1 && !bare.allSatisfy(\.isASCII) && request.contains(bare) && !seen.contains(where: { Self.parts($0).joined().contains(bare) }) ? name : nil
    }

    /// "Invoices" and "invoice", "Meena's" and "Meena", "companies" and "company". A number has to be the same.
    private static func isAlike(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let (a, b) = (one(a), one(b))
        return min(a.unicodeScalars.count, b.unicodeScalars.count) >= 3 && !a.contains(where: \.isNumber) && !b.contains(where: \.isNumber) && (a.hasPrefix(b) || b.hasPrefix(a))
    }
    private static func one(_ w: String) -> String { w.hasSuffix("ies") ? w.dropLast(3) + "y" : w }
    /// Split at every sign, and between letters and numbers: "Report2.pdf" is "report", "2" and "pdf".
    private static func parts(_ s: String) -> [String] {
        var all: [String] = [], word = String.UnicodeScalarView(), wasNumber = false
        func isNumber(_ c: Unicode.Scalar) -> Bool { c.properties.numericType != nil }
        for c in s.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            let isPart = CharacterSet.alphanumerics.contains(c) || CharacterSet.nonBaseCharacters.contains(c)
            if !word.isEmpty, !isPart || isNumber(c) != wasNumber { all.append(String(word)); word = .init() }
            if isPart { word.append(c); wasNumber = isNumber(c) }
        }
        return word.isEmpty ? all : all + [String(word)]
    }

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let small = set("a an the and or for with from into onto to in on of at by up as is it its i my me we our us you your he she his her so do be if this that these those please now s t")
    /// What to do, or what kind of thing. A line of a list can have such a word too: "New Note".
    private static let common = set("new all start open make create add show set put turn go note notes file document page window list")
    private static let settings = set("text mode sound volume size color colour font view style format")
}
