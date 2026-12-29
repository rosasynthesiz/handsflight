import Foundation

/// What VoiceOver says when the pill changes: only what needs the person, and each thing once.
public struct Announcer: Sendable {
    private var card: UUID?
    private var line = ""

    public init() {}

    /// - Parameter keys: the shortcut that gives an open question the keyboard, when nobody can answer it aloud.
    public mutating func next(_ s: PillState, keys: String? = nil) -> String? {
        let waits = [.paused, .problem].contains(s.mode)
        defer {
            card = s.card
            // Words that come back under the pointer are not new.
            if !waits || !s.line.isEmpty { line = waits ? s.line : "" }
        }
        if s.card != card, let words = s.spoken.map({ $0 + (keys.map { " \($0) gives you the keyboard for it." } ?? "") }) ?? s.note?.text { return words }
        return waits && !s.line.isEmpty && s.line != line ? s.spoken ?? s.line : nil
    }
}
