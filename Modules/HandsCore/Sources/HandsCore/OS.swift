import Foundation

/// The system we run on. The rules and the tests can ask for the other one, so both are tested on every computer.
public enum OS: Sendable {
    case mac, windows

    @TaskLocal public static var here = OS.computer

    private static let computer: OS = {
        #if os(Windows)
        // The tests with the names of Mac apps run on Windows too. A finished program does not listen to this.
        #if DEBUG
        if ProcessInfo.processInfo.environment["HANDS_TEST_OS"] == "mac" { return .mac }
        #endif
        return .windows
        #else
        return .mac
        #endif
    }()

    /// "You used the Mac."
    public var computerName: String { self == .mac ? "Mac" : "computer" }
    public var name: String { self == .mac ? "macOS" : "Windows" }
    /// Where our icon is.
    public var bar: String { self == .mac ? "menu bar" : "taskbar" }
}

/// Inside the core a shortcut has the names of a Mac on both systems: "cmd" is the main key, which is Ctrl on Windows. So each rule exists once.
/// Only the hands, the model and the person see the names of their own system.
public enum Shortcut {
    /// From the model, a menu or the person: "Ctrl+Shift+S" on Windows becomes "cmd+shift+s".
    public static func inner(_ text: String) -> String {
        guard OS.here == .windows else { return text }
        // "ctrl++" is Ctrl and plus.
        var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count > 1, parts.suffix(2) == ["", ""] { parts.removeLast(2); parts.append("plus") }
        guard let key = parts.last else { return text }
        // Ctrl+Tab and Ctrl+Esc have the same name on both systems.
        let main = ["tab", "esc", "escape"].contains(key) ? "ctrl" : "cmd"
        return (parts.dropLast().map {
            switch $0 {
            case "ctrl", "control", "strg", "cmd", "command": main
            case "win", "windows", "super", "meta": "win"
            case "option", "opt": "alt"
            default: $0
            }
        } + [["windows", "super", "meta"].contains(key) ? "win" : key]).joined(separator: "+")
    }

    /// For the model and the person: "cmd+shift+s" on Windows is "ctrl+shift+s".
    public static func shown(_ text: String) -> String {
        guard OS.here == .windows else { return text }
        return text.split(separator: "+", omittingEmptySubsequences: false).map {
            switch $0.lowercased() { case "cmd", "command", "control": "ctrl"; case "opt", "option": "alt"; default: String($0) }
        }.joined(separator: "+")
    }
}
