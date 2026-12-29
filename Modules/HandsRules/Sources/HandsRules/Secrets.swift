import Foundation
import HandsCore

/// Things that must never be typed: passwords, one-time codes, card numbers and keys.
enum Secrets {
    /// Also when some letters only look like the ones of the word.
    static func isSecretField(_ label: String) -> Bool { SecretField.isNamed(label) || SecretField.isNamed(Text.clean(label)) }

    static func looksSecret(_ text: String) -> Bool {
        // "Taj%20Mahal" in a link is no password.
        let text = text.contains("://") ? text.removingPercentEncoding ?? text : text
        return hasCardNumber(text) || hasKey(text) || saysSecret(text)
    }

    /// 13 to 19 digits, in any script, that pass the Luhn check.
    static func hasCardNumber(_ text: String) -> Bool {
        var digits: [Int] = [], gap = 0
        func valid() -> Bool {
            guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }
            var sum = 0
            for (i, d) in digits.reversed().enumerated() {
                sum += i % 2 == 0 ? d : (d * 2 > 9 ? d * 2 - 9 : d * 2)
            }
            return sum % 10 == 0
        }
        for u in text.unicodeScalars {
            if u.properties.numericType == .decimal, let v = u.properties.numericValue {
                digits.append(Int(v)); gap = 0
            } else if (u == " " || u == "-" || u == "." || u.value == 0xA0 || u.properties.generalCategory == .format), gap < 2 {
                gap += 1
            } else {
                if valid() { return true }
                digits.removeAll(keepingCapacity: true); gap = 0
            }
        }
        return valid()
    }

    private static func hasKey(_ text: String) -> Bool {
        if text.contains("-----BEGIN") { return true }
        let isFormula = Formula.isOne(text)
        for part in text.split(whereSeparator: { $0.isWhitespace || "\"'=,;()".contains($0) }) {
            // "Sheet2!A1:A9" in a formula is a place in the table.
            if isFormula, part.range(of: #"^[\w.]{1,40}!\$?[A-Z]{1,3}\$?\d{0,7}(:\$?[A-Z]{1,3}\$?\d{0,7})?([-+*/^&<>][\w.!:$]*)*$"#, options: .regularExpression) != nil { continue }
            let n = part.utf8.count
            guard n >= 10 else { continue }
            if n >= 16, ["sk-", "sk_", "rk_live", "ghp_", "gho_", "ghs_", "github_pat_", "xoxb-", "xoxp-", "AKIA", "ASIA", "AIza", "hf_", "rpa_", "xai-", "gsk_"]
                .contains(where: part.hasPrefix) { return true }
            if n > 30, part.hasPrefix("eyJ"), part.split(separator: ".").count == 3 { return true }
            // A mixed-up single word of the kind password managers make. Links, paths and mail addresses are not.
            if n <= 64, !part.contains("/"), !(part.contains("@") && part.contains(".")),
               part.contains(where: \.isUppercase), part.contains(where: \.isLowercase), part.contains(where: \.isNumber),
               part.contains(where: { "!@#$%^&*+?".contains($0) }) { return true }
        }
        return false
    }

    private static func saysSecret(_ text: String) -> Bool {
        let t = Text.clean(text)
        let names = ["password", "passcode", "passphrase", "otp", "cvv", "pin", "api key", "secret key", "கடவுச்சொல்"]
        guard names.contains(where: { Text.holds(t, $0) }) else { return false }
        let w = t.split(whereSeparator: \.isWhitespace).map(String.init)
        for (i, raw) in w.enumerated() {
            let word = raw.trimmingCharacters(in: .punctuationCharacters)
            let named = names.contains(word) || (word == "key" && i > 0 && ["api", "secret"].contains(w[i - 1]))
            guard named else { continue }
            let rest = w[(i + 1)...]
            if let next = rest.first, raw.hasSuffix(":") || next.hasPrefix(":") || next.hasPrefix("=") { return true }
            // "password is sunshine" tells a secret; "password is not working" does not.
            if rest.first == "is", rest.count == 2 || rest.dropFirst().first?.contains(where: \.isNumber) == true { return true }
            if let next = rest.first, next.count >= 3, next.allSatisfy(\.isNumber) { return true }
        }
        return false
    }
}
