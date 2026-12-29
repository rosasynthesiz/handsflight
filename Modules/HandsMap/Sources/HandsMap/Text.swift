import Foundation
import HandsCore

let labelLimit = 80

/// One line of plain text: no newlines, control or direction-override characters.
/// The zero-width joiners stay, Indic scripts need them.
func clean(_ text: String) -> String {
    var out = String.UnicodeScalarView()
    for s in text.unicodeScalars {
        let joiner = s.value == 0x200C || s.value == 0x200D
        switch s.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: out.append(" ")
        case .format where !joiner: out.append(" ")
        default: out.append(s)
        }
    }
    return String(out).split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

func cut(_ text: String) -> String { String(clean(text).prefix(labelLimit)) }

extension ScreenMap {
    /// One line per control, for prompts.
    public var compactText: String {
        elements.map { e in
            func quoted(_ s: String) -> String { "\"" + clean(s).replacingOccurrences(of: "\"", with: "'") + "\"" }
            var line = "\(e.id) \(e.role) \(quoted(e.label))"
            if let v = e.value, !e.secure, !v.isEmpty { line += " = \(quoted(v))" }
            if e.secure { line += " [secure]" }
            if e.focused { line += " [focused]" }
            if !e.enabled { line += " [disabled]" }
            return line
        }.joined(separator: "\n")
    }
}
