import Foundation
import HandsCore

/// Blender runs text that is pasted into its console. A sentence, a path, a link or a picture is no danger there, so it needs no question.
/// The text is looked at and forgotten. Nothing of it is kept, logged or sent.
public enum Copied {
    /// - Parameters:
    ///   - count: the change count that is judged. What is copied later is not.
    ///   - typed: what was typed into Blender so far, as `BlenderCode.Typed` holds it.
    ///   - mayRead: macOS hands out the text without asking the person first. In every other case nothing is read, and the answer is no.
    ///   - text: nil when there is none, as with a picture.
    public static func isHarmless(count: Int, typed: String, mayRead: Bool, changeCount: () -> Int, text: () -> String?) -> Bool {
        guard mayRead, changeCount() == count else { return false }
        let copied = text() ?? ""
        return changeCount() == count && cannotRun(copied, after: BlenderCode.Typed.letters(typed))
    }

    private static let longest = 12_000
    /// Without brackets nothing can be called, without "=" nothing gets another value, without quotes and "#" nothing hides,
    /// and without "*" and "<" no number grows without end. What is left are names, numbers and signs that do nothing to them.
    private static let signs = Set(".,?!-&%+/~:_$ \t\n\r".unicodeScalars)
    private static let shell: Set<String> = ["exit", "quit", "rm", "mv", "cp", "dd", "ln", "sudo", "su", "sh", "bash", "zsh", "python", "python3", "perl", "ruby", "node", "curl", "wget", "osascript",
                                             "launchctl", "defaults", "kill", "killall", "pkill", "chmod", "chown", "open", "git", "pip", "brew", "reboot", "shutdown", "halt"]

    /// Strict: what could be code in any way is code, also in pieces, with letters taken out, or in a console that was switched to a shell.
    static func cannotRun(_ text: String, after typed: String = "") -> Bool {
        guard text.utf8.count <= longest else { return false }
        let t = Text.clean(text), whole = t.trimmingCharacters(in: .whitespacesAndNewlines), words = Text.words(t)
        let isLink = whole.wholeMatch(of: #/https?:\/\/\S+/#) != nil, isAddress = whole.wholeMatch(of: #/[^\s@:]+@[^\s@:]+/#) != nil
        guard text.unicodeScalars.allSatisfy({ signs.contains($0) || isLetterOrForeign($0) || (isLink && "=#@".unicodeScalars.contains($0)) || (isAddress && $0 == "@") }) else { return false }
        // In a link that lost its beginning, "a=exit" would give a new meaning to a name that later code uses.
        if t.matches(of: #/=\s*(\w+)/#).contains(where: { SceneCode.names.contains(String($0.1)) }) { return false }
        // "from _console_shell im" + "port execute" puts a real shell into Blender's console menu. Python knows only the small "from".
        if text.contains(#/(?:^|:)\s*from\b/#.anchorsMatchLineEndings()) { return false }
        // Words alone can load a program, end one, or go round for ever.
        if ["impor", "mport", "__"].contains(where: t.contains) || words.contains(where: { $0 == "bpy" || $0.hasPrefix("raise") }) { return false }
        if t.contains(":"), words.contains("while") || words.contains("with") { return false }
        let lines = t.split(whereSeparator: \.isNewline).map { Text.words(String($0)) }.filter { !$0.isEmpty }
        if lines.contains(where: { $0.first.map(shell.contains) ?? false }) { return false }
        // The rest of the word could be typed behind it.
        if let last = lines.last, last.count == 1, ["import", "raise", "from", "while"].contains(where: { $0.hasPrefix(last[0]) }) { return false }
        // "rom _console_shell im": the rest of "import" could be typed behind any line.
        if let end = lines.last?.last, "import".hasPrefix(end) { return false }
        return typed.isEmpty || !SceneCode.couldLoad(typed + text)
    }

    /// Python stops at every sign that is not ASCII. Invisible ones are refused, except the two that some scripts need inside words.
    private static func isLetterOrForeign(_ u: Unicode.Scalar) -> Bool {
        if u.isASCII { return u.properties.isAlphabetic || ("0"..."9").contains(u) }
        return switch u.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: u == "\u{200C}" || u == "\u{200D}"
        default: true
        }
    }
}
