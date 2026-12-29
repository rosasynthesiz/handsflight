import Foundation

/// Names that the person may say now: apps, and what stands on the screen. Only the speech recognition of macOS on this Mac gets them.
/// They stay in memory and are never logged.
public final class ExpectedWords: @unchecked Sendable {
    public static let most = 100
    private let isCommand: @Sendable (String) -> Bool
    let isClear: @Sendable (String) -> Bool
    private let lock = NSLock()
    private var list: [String] = []

    /// - Parameters:
    ///   - isCommand: true when words such as "stop", "yes" or "send" are among these. A name never takes their place.
    ///   - isClear: true for a whole sentence that is understood as it is, such as "scroll down". No name is looked for in it, and it does not wait.
    public init(isCommand: @escaping @Sendable (String) -> Bool, isClear: @escaping @Sendable (String) -> Bool) {
        self.isCommand = isCommand; self.isClear = isClear
    }

    /// The most useful ones first.
    public func set(_ names: [String]) { lock.withLock { list = Array(names.prefix(Self.most)) } }
    public var names: [String] { lock.withLock { list } }

    /// The sentence as it was heard, with one name from `second`, where it was heard again with the names in mind.
    /// All other words have to be the same in both, and there has to be one. So the list can neither bring a command into a sentence nor take one out.
    func named(_ second: String, in heard: String) -> String {
        var parts = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        let own = parts.map(Self.key), again = second.split(whereSeparator: \.isWhitespace).map { Self.key(String($0)) }
        let names = names.map { (text: $0, words: $0.split(separator: " ").map { Self.key(String($0)) }) }
            .filter { !$0.words.isEmpty }.sorted { $0.words.count > $1.words.count }
        for name in names {
            for start in again.indices where again[start...].starts(with: name.words) {
                let after = again[(start + name.words.count)...], end = own.count - after.count
                guard end > start, end - start <= name.words.count + 2, end - start < own.count, own[..<start] == again[..<start], own[end...].elementsEqual(after) else { continue }
                let old = parts[start..<end].joined(separator: " ")
                // A name of the list was understood the first time: "click on Joaquin" must not become "click Joaquin".
                let isKnown = names.contains { known in (start..<end).contains { own[$0..<end].starts(with: known.words) } }
                guard !isKnown, !isCommand(old) else { return heard }
                let mark = old.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()
                parts.replaceSubrange(start..<end, with: [name.text + String(mark)])
                return parts.joined(separator: " ")
            }
        }
        return heard
    }

    private static func key(_ word: String) -> String {
        word.filter { $0.isLetter || $0.isNumber }.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
