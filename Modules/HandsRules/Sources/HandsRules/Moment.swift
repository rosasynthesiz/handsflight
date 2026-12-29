import Foundation
import HandsCore

/// "press Go the moment it shows": a click that waits for its button. No model is fast enough for these.
enum Moment {
    private static let press = "(?:click|press|tap|hit)(?: on)?"
    private static let shows = "(?:shows|appears|comes|pops|turns)(?: up)?|is (?:there|visible|on the screen)"
    private static let soon = "the moment|the second|as soon as|when|whenever|once"
    private static let came = "vandha ?udane?|vandha ?o?dane|vandhavudane?|vandhadhum|vandhathum|vanthathum|vantha ?udane|therinja(?:dhum|thum)"
        + "|வந்ததும்|வந்தவுடன்|வந்தவுடனே|வந்த உடனே|வந்த உடன்|தெரிந்ததும்|தெரிஞ்சதும்"
    private static let tamilPress = "(?:click|press|tap|கிளிக்|க்ளிக்|பிரஸ்|ப்ரெஸ்)(?: (?:pannu|pannunga|பண்ணு|பண்ணுங்க))?|அழுத்து|அழுத்துங்க|amukku"

    private static let forms = [
        "^(?:please )?\(press) (?:the )?(.+?)(?: button)?,? (?:\(soon)) (?:it|that|the button) (?:\(shows))$",
        "^(?:\(soon)) (?:the )?(.+?)(?: button)? (?:\(shows)),? \(press) (?:it|that)$",
        "^(.+?)(?: button| பட்டன்)? (?:\(came)),? (?:adha |adhai |அதை |அத )?(?:\(tamilPress))$",
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Nil unless the whole sentence is one such request.
    static func rule(in raw: String) -> WatchRule? {
        var text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let c = text.last, ".!…".contains(c) { text.removeLast() }
        guard text.utf16.count <= 120 else { return nil }
        for form in forms {
            guard let hit = form.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let r = Range(hit.range(at: 1), in: text) else { continue }
            let label = text[r].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            let words = label.lowercased().split(separator: " ").map(String.init)
            guard (1...4).contains(words.count), !words.contains(where: ["it", "that", "and", "then", "or", "not", "dont", "don't"].contains) else { return nil }
            return WatchRule(trigger: .label(label), response: .click)
        }
        return nil
    }
}
