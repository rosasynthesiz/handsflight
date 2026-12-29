#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

struct KeyCombo: Equatable {
    struct Modifier: Equatable {
        var code: UInt16
        var flag: CGEventFlags
    }
    enum Key: Equatable {
        case code(UInt16, flags: CGEventFlags)
        case character(Character)
    }
    var modifiers: [Modifier]
    var key: Key

    /// nil for anything not fully understood.
    static func parse(_ text: String, _ keys: KeyTable = .mac) -> KeyCombo? {
        var s = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var plusKey = false
        if s == "+" { return KeyCombo(modifiers: [], key: .character("+")) }
        if s.hasSuffix("++") { s.removeLast(2); plusKey = true }
        var parts = s.split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let last = plusKey ? "plus" : parts.removeLast()
        var modifiers: [Modifier] = []
        for part in parts {
            guard let m = keys.modifiers[part] else { return nil }
            if !modifiers.contains(m) { modifiers.append(m) }
        }
        if let key = keys.named[last] { return KeyCombo(modifiers: modifiers, key: key) }
        guard last.count == 1, let c = last.first else { return nil }
        return KeyCombo(modifiers: modifiers, key: .character(c))
    }
}

/// The keys of one system: the names we use, and the codes the system knows them by.
struct KeyTable: Sendable {
    /// The key of the usual shortcuts, such as copy and save.
    var command: KeyCombo.Modifier
    var shift: KeyCombo.Modifier
    var modifiers: [String: KeyCombo.Modifier]
    var named: [String: KeyCombo.Key]
    /// For the two shortcuts we send ourselves, when the layout cannot be read.
    var letters: [Character: UInt16]

    static let mac: KeyTable = {
        let command = KeyCombo.command, shift = KeyCombo.shift, option = KeyCombo.option, control = KeyCombo.control
        let arrow: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]
        let fn: CGEventFlags = .maskSecondaryFn
        var keys: [String: KeyCombo.Key] = [
            "return": .code(36, flags: []), "enter": .code(36, flags: []),
            "esc": .code(53, flags: []), "escape": .code(53, flags: []),
            "tab": .code(48, flags: []), "space": .code(49, flags: []),
            "delete": .code(51, flags: []), "backspace": .code(51, flags: []),
            "forwarddelete": .code(117, flags: fn),
            "left": .code(123, flags: arrow), "right": .code(124, flags: arrow),
            "down": .code(125, flags: arrow), "up": .code(126, flags: arrow),
            "home": .code(115, flags: fn), "end": .code(119, flags: fn),
            "pageup": .code(116, flags: fn), "pagedown": .code(121, flags: fn),
            "plus": .character("+"),
        ]
        let function: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (i, code) in function.enumerated() { keys["f\(i + 1)"] = .code(code, flags: fn) }
        return KeyTable(command: command, shift: shift,
                        modifiers: ["cmd": command, "command": command, "shift": shift,
                                    "alt": option, "option": option, "opt": option, "ctrl": control, "control": control],
                        named: keys, letters: ["a": 0, "v": 9])
    }()

    /// Virtual key codes. "cmd" is our name for the main key on both systems (see `Shortcut`), and here that is Ctrl.
    static let windows: KeyTable = {
        let control = KeyCombo.Modifier(code: 0x11, flag: .maskControl), shift = KeyCombo.Modifier(code: 0x10, flag: .maskShift)
        let alt = KeyCombo.Modifier(code: 0x12, flag: .maskAlternate), windows = KeyCombo.Modifier(code: 0x5B, flag: .maskCommand)
        // "delete" is the key Del here, which a Mac calls "forwarddelete".
        let codes: [String: UInt16] = ["return": 0x0D, "enter": 0x0D, "esc": 0x1B, "escape": 0x1B, "tab": 0x09, "space": 0x20,
                                       "delete": 0x2E, "forwarddelete": 0x2E, "backspace": 0x08, "left": 0x25, "up": 0x26, "right": 0x27, "down": 0x28,
                                       "home": 0x24, "end": 0x23, "pageup": 0x21, "pagedown": 0x22, "win": 0x5B]
        var keys = codes.mapValues { KeyCombo.Key.code($0, flags: []) }
        keys["plus"] = .character("+")
        for n in 1...24 { keys["f\(n)"] = .code(UInt16(0x6F + n), flags: []) }
        return KeyTable(command: control, shift: shift,
                        modifiers: ["cmd": control, "command": control, "ctrl": control, "control": control, "shift": shift,
                                    "alt": alt, "option": alt, "opt": alt, "win": windows],
                        named: keys, letters: ["a": 0x41, "v": 0x56])
    }()
}

/// The modifier keys of a Mac.
extension KeyCombo {
    static let command = Modifier(code: 55, flag: .maskCommand)
    static let shift = Modifier(code: 56, flag: .maskShift)
    static let option = Modifier(code: 58, flag: .maskAlternate)
    static let control = Modifier(code: 59, flag: .maskControl)
}
