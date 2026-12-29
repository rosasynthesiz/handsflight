import Foundation
import HandsCore

// The Explorer shows a program called "invoice.pdf.exe" as "invoice.pdf". The shell tells the real name, and the rules go by that one.

extension UIElement {
    /// The real name, and what it starts when it is a shortcut. Nil when nobody could tell. ">" cannot stand in the name of a file.
    var realFile: (name: String, starts: String?)? {
        guard let file, file != "?" else { return nil }
        guard let cut = file.range(of: " > ") else { return (file, nil) }
        return (String(file[..<cut.lowerBound]), String(file[cut.upperBound...]))
    }
    /// A folder, or a shortcut to one.
    var isFolder: Bool { realFile.map { ($0.starts ?? $0.name).hasSuffix("\\") } ?? false }

    /// The same row, called by its real name.
    var byRealName: UIElement {
        guard let name = realFile?.name else { return self }
        var e = self
        e.label = name.hasSuffix("\\") ? String(name.dropLast()) : name
        return e
    }

    /// Whether these words in the address bar can mean this row: its name with or without the ending. Words behind it go to the program.
    func isMeant(by words: String) -> Bool {
        let said = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'."))
        for name in [label.lowercased(), byRealName.label.lowercased()] {
            for n in [name, name.lastIndex(of: ".").map { String(name[..<$0]) } ?? name] where !n.isEmpty {
                if said == n || said.hasPrefix(n + " ") || said.hasPrefix(n + "\" ") { return true }
            }
        }
        return false
    }
}

extension SafetyGate {
    /// What the person has to know before this row is opened. Nil when it only shows something, or when it stands for no file.
    func reviewFile(_ row: UIElement, _ context: GateContext) -> GateDecision? {
        guard let file = row.file else { return nil }
        guard let (name, target) = row.realFile else {
            // "setup.exe" says enough already.
            if Programs.namesRunnable(row.label) { return nil }
            return .confirm(question: "Open \(file.isEmpty || row.label.isEmpty ? "this" : "\"\(Question.clean(row.label))\"")? I cannot see what kind of file it is.")
        }
        let shown = "Open \"" + [name, target].compactMap { $0.map { Question.clean($0) } }.joined(separator: " > ") + "\"?"
        let runs = GateDecision.confirm(question: shown + " It could run a program.")
        guard let target else { return !row.isFolder && Programs.starts(name) ? runs : nil }
        if target.hasPrefix("\\\\") { return .confirm(question: shown + " It could reach another computer or start a program.") }
        if row.isFolder { return nil }
        if target.contains("://"), Link(target).isWeb { let d = reviewLink(target, context); return d == .allow ? nil : d }
        // "ms-settings:privacy". The name of a file has no colon.
        if target.contains(":") { return runs }
        return Programs.starts(target) && !Programs.isNamed(target, in: context.goal) ? runs : nil
    }

    /// Something is let go over this row. A program starts with it.
    func reviewDrop(on row: UIElement?, called label: String) -> GateDecision? {
        if row?.file == "?" { return .confirm(question: "Drag onto \"\(Question.clean(label))\"? I cannot see what kind of file it is.") }
        guard row.map({ !$0.isFolder }) ?? true, row?.realFile.map({ Programs.starts($0.name) }) ?? Programs.namesRunnable(label) || Surface.namesTerminal(label) else { return nil }
        return .confirm(question: "Drag onto \"\(Question.clean(label))\"? It would start with that file.")
    }
}

extension Programs {
    /// Opening a file with this real name starts something. Only its last ending counts: "setup.exe.txt" is a text.
    static func starts(_ name: String) -> Bool {
        name.lastIndex(of: ".").map { windowsEnding(String(name[$0...].dropFirst()).lowercased().trimmingCharacters(in: .whitespaces)) } ?? false
    }

    /// Programs whose file is called otherwise than people call them.
    private static let called = ["winword": "word", "powerpnt": "powerpoint", "msedge": "edge", "olk": "outlook", "mspaint": "paint", "code": "vs code", "wmplayer": "media player", "acrord32": "adobe reader", "acrobat": "adobe reader"]
    /// These names say nothing: every other program brings a file with one of them.
    private static let nameless: Set<String> = ["setup", "installer", "install", "update", "updater", "launcher", "app", "main", "program", "game", "file", "open"]

    /// The person said the name of this program: "open chrome" for "chrome.exe". What a shortcut is called proves nothing, because anybody can call one "Invoice".
    static func isNamed(_ exe: String, in goal: String) -> Bool {
        guard exe.lowercased().hasSuffix(".exe") else { return false }
        let stem = String(exe.lowercased().dropLast(4))
        // PowerShell and its like do what stands behind their name in the shortcut, and nobody sees that here.
        guard !isCommand(stem), !nameless.contains(stem) else { return false }
        let names = [stem, called[stem]].compactMap { $0 }, plain = { (s: String) in " " + Text.words(Text.clean(s)).joined(separator: " ") + " " }
        let said = plain(goal)
        return names.contains { let n = plain($0); return n.count > 2 && Text.holds(said, n) } || !CommandReflex(apps: names).apps(in: goal).isEmpty
    }
}
