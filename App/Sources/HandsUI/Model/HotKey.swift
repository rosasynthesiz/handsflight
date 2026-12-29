import Foundation

/// A global shortcut, written the way it is stored: "control+option+space".
public struct HotKey: Equatable, Hashable, Sendable {
    public enum Modifier: String, CaseIterable, Sendable {
        case control, option, shift, command
        var symbol: String { switch self { case .control: "⌃"; case .option: "⌥"; case .shift: "⇧"; case .command: "⌘" } }
        var carbon: UInt32 { switch self { case .control: 0x1000; case .option: 0x0800; case .shift: 0x0200; case .command: 0x0100 } }
        init?(word: String) {
            switch word {
            case "control", "ctrl": self = .control
            case "option", "opt", "alt": self = .option
            case "shift": self = .shift
            case "command", "cmd": self = .command
            default: return nil
            }
        }
    }

    public let key: String
    public let modifiers: Set<Modifier>

    public static let typeDefault = HotKey("control+option+space")!
    public static let stopDefault = HotKey("control+option+.")!
    public static let listenDefault = HotKey("control+option+l")!

    /// nil when a word is unknown, there is no key, or the shortcut would take a plain key away from other apps.
    public init?(_ text: String) {
        var mods: Set<Modifier> = [], found: String?
        for word in text.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let m = Modifier(word: word) { mods.insert(m) }
            else if Self.codes[word] != nil, found == nil { found = word }
            else { return nil }
        }
        guard let found, !mods.isDisjoint(with: [.control, .option, .command]) else { return nil }
        key = found; modifiers = mods
    }

    public init?(keyCode: UInt16, modifiers: Set<Modifier>) {
        guard let name = Self.codes.first(where: { $0.value == keyCode })?.key else { return nil }
        self.init((modifiers.map(\.rawValue) + [name]).joined(separator: "+"))
    }

    public var keyCode: UInt16 { Self.codes[key]! }
    public var carbonModifiers: UInt32 { modifiers.reduce(0) { $0 | $1.carbon } }
    public var text: String { (Modifier.allCases.filter(modifiers.contains).map(\.rawValue) + [key]).joined(separator: "+") }
    /// As menus show it: ⌃⌥Space.
    public var symbols: String {
        Modifier.allCases.filter(modifiers.contains).map(\.symbol).joined() + (Self.symbols[key] ?? key.capitalized)
    }

    /// A global shortcut is taken away from all other apps. This one would stop copying, typing a letter such as @ or é, or moving in a text.
    public var isNeededElsewhere: Bool {
        // The keys F1 to F12.
        if key.count > 1, key.hasPrefix("f") { return false }
        switch modifiers.subtracting([.shift]) {
        case [.command]: return true
        case [.control], [.option]: return key != "space"
        case [.option, .command]: return ["h", "m", "w", "v", "c", "f", "q", "space", "left", "right"].contains(key)
        case [.control, .command]: return ["q", "f", "d", "space"].contains(key)
        default: return false
        }
    }

    private static let symbols = ["return": "↩", "delete": "⌫", "tab": "⇥", "left": "←", "right": "→", "up": "↑", "down": "↓"]
    private static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
        "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
        "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100, "f9": 101, "f11": 103, "f10": 109, "f12": 111, "f4": 118, "f2": 120, "f1": 122,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]
}

extension HotKey: Codable {
    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer(), text = try c.decode(String.self)
        guard let k = HotKey(text) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown shortcut") }
        self = k
    }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(text) }
}
