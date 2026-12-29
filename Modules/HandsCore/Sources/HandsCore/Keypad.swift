import Foundation

/// A page can ask for a secret button by button.
extension UIElement {
    /// "Four", "vier", "நான்கு": what macOS writes for the ten digits.
    private static let digits: [String: String] = {
        var out: [String: String] = [:]
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        for language in ["en", "de", "fr", "es", "it", "pt", "nl", "sv", "da", "nb", "fi", "pl", "cs", "sk", "hu", "ro", "hr", "ru", "uk", "bg", "el", "tr", "ar", "he", "hi", "ta", "te", "ml", "kn", "bn", "gu", "mr", "zh", "ja", "ko", "th", "vi", "id", "ms", "ca"] {
            f.locale = Locale(identifier: language)
            for n in 0...9 { if let name = f.string(from: n as NSNumber).map({ parts($0).joined() }), !name.isEmpty { out[name] = String(n) } }
        }
        return out
    }()

    /// Words and numbers. "Key4" is two of them.
    private static func parts(_ s: String) -> [String] {
        var out: [String] = [], wasNumber = false
        for piece in s.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            for (i, c) in piece.enumerated() {
                if i == 0 || c.isNumber != wasNumber { out.append(String(c)) } else { out[out.count - 1].append(c) }
                wasNumber = c.isNumber
            }
        }
        return out
    }

    /// "×", "plus", "=": a sign on a calculator.
    public var isCalculatorSign: Bool {
        ["+", "-", "−", "–", "×", "*", "x", "÷", "/", "=", "%", "c", "ac", "ce", "plus", "add", "minus", "subtract", "times", "multiply", "divide", "divided by", "equals", "equal", "percent", "percentage", "clear", "all clear", "clear entry"]
            .contains(label.lowercased().trimmingCharacters(in: .whitespaces))
    }

    /// The letter or the number of up to two digits on a button of a keypad. Signs around it do not count.
    public var keypadKey: String? {
        guard label.count <= 24 else { return nil }
        let words = Self.parts(label), numbers = words.compactMap { w in Self.digits[w] ?? (w.count <= 2 && w.allSatisfy(\.isNumber) ? w : nil) }
        // "Key 4", "4 ABC".
        if (2...3).contains(words.count), numbers.count == 1, numbers[0].count == 1 { return numbers[0] }
        guard label.count <= 12 else { return nil }
        let s = words.joined()
        return Self.digits[s] ?? (s.count == 1 || (s.count == 2 && s.allSatisfy(\.isNumber)) ? s : nil)
    }
}
