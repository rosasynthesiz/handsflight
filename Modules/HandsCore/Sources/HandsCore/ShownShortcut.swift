import Foundation

public extension Shortcut {
    /// The same sentence with the shortcuts as the person and the model know them: "Pressing cmd+s" becomes "Pressing ctrl+s" on Windows.
    /// Words in quotes were written by somebody and stay as they are.
    static func shownInside(_ sentence: String) -> String {
        guard OS.here == .windows else { return sentence }
        return sentence.replacing(#/"[^"]*"|\b(?i:cmd|command|opt|option)\+[^\s,.;:"]+/#) { $0.output.hasPrefix("\"") ? String($0.output) : shown(String($0.output)) }
    }
}
