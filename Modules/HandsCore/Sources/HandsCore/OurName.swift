import Foundation

/// What the person calls the app. Speech recognition writes it as one word or as two: "HandsFlight", "hands flight", "hand-flight".
public enum OurName {
    public static let word = "handsflight"
    private static let usual = #"(?<![\p{L}\p{N}])hand[’']?s?[’']?[ \t-]{0,2}flight(?![\p{L}\p{N}])"#
    /// "Hans flight, open Notes" and "Hey, hands, flight, scroll down". Only where somebody is called: in front or behind a pause, and before one.
    /// "When is Hans flight" and "Hans flight is late" are about a man called Hans.
    private static let called = #"(?<=^|[.,!?…][ \t]|\bhey[ \t]|\bhi[ \t]|\bok[ \t]|\bokay[ \t]|\bstop[ \t])(?:hans|hands?,)[ \t]flight(?=[ \t]*(?:[.,!?…]|$))"#

    /// The same text with our name as one word, so that the rules know it in one form only. Everything else stays as it is.
    public static func joined(_ text: String) -> String {
        // Nearly every sentence ends here.
        guard text.range(of: "flight", options: .caseInsensitive) != nil else { return text }
        return [usual, called].reduce(text) { $0.replacingOccurrences(of: $1, with: word, options: [.regularExpression, .caseInsensitive]) }
    }
}
