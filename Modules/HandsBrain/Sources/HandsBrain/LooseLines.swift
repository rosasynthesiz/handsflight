import Foundation
import HandsCore

/// Small models write a good action in many ways: `Click [12]`, `click(12)`, `key command + s`, or in the words of our own history.
/// A line that cannot be read is rewritten here in the words of the prompt, and only then read. This is done only where it has one
/// meaning. A sentence has none, text to type must be written as the prompt says, and words that stand on the screen are no action.
extension LineParser {
    private static let others = ["tap": "click", "leftclick": "click", "rightclick": "rclick", "doubleclick": "dclick", "hotkey": "key"]
    private static let verbs: Set<String> = ["click", "rclick", "dclick", "hover", "drag", "draw", "trace", "scroll", "fill", "type", "key", "open", "window", "url", "wait",
                                             "watch", "say", "ask", "answer", "show", "ignore", "done", "code"]

    func loosely(_ line: String) -> [Action]? {
        let s = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: ["*"]).replacing(#/^(?i:action):\s*/#, with: "")
        let parts = s.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Two actions in one line, when neither of them holds text.
        let several = parts.count > 1 ? parts.map { read($0) ?? [] } : []
        if !several.isEmpty, several.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isPointerOrKey) }) { return isOnScreen(s) ? nil : several.flatMap { $0 } }
        guard let actions = read(s), !actions.contains(where: { if case .type = $0 { true } else { false } }) else { return nil }
        return actions.allSatisfy(\.isForThePerson) || !isOnScreen(s) ? actions : nil
    }

    private func read(_ s: String) -> [Action]? {
        if let a = parse(s) { return [a] }
        guard let lines = plain(s) else { return nil }
        let actions = lines.compactMap(parse)
        return actions.count == lines.count ? actions : nil
    }

    /// The same line as the prompt would write it.
    private func plain(_ s: String) -> [String]? {
        // On a page an order starts with a capital: "Click Save", "Press Return", "Cmd+S". A model writes ours small.
        let isSmall = s.first?.isLowercase == true
        func place(_ t: String) -> String? { self.place(t, byName: isSmall) }
        if isSmall, s.contains("+"), let k = keys(s), k.count == 1, k[0].contains("+") { return ["key " + k[0]] }
        guard let m = s.wholeMatch(of: #/((?i:left|right|double)[ _-](?i:click)|[A-Za-z_-]+)\s*(:?)\s*(.*)/#) else { return nil }
        let word = m.1.lowercased().filter(\.isLetter), verb = Self.others[word] ?? word
        let colon = !m.2.isEmpty, text = String(m.3)
        var rest = text
        if rest.hasPrefix("("), rest.hasSuffix(")") { rest = String(rest.dropFirst().dropLast()) }
        else if rest.hasSuffix(".") { rest.removeLast() }
        rest = rest.replacing(#/\s+(?:#|\/\/|--)\s.*/#, with: "")
        switch verb {
        case "click", "rclick", "dclick", "hover": return place(rest).map { ["\(verb) \($0)"] }
        case "drag":
            let ends = rest.split(separator: #/\s*(?:->|=>|→|>|\sto\s)\s*/#)
            guard ends.count == 2, let a = place(String(ends[0])), let b = place(String(ends[1])) else { return nil }
            return ["drag \(a) > \(b)"]
        case "draw", "trace": return ["\(verb) \(rest)"]
        case "scroll": return ["scroll " + rest.lowercased().replacing(",", with: " ")]
        case "wait":
            guard let t = rest.lowercased().wholeMatch(of: #/(\d{1,5})\s*(ms|milliseconds|s|sec|seconds?)?/#), let n = Int(t.1) else { return nil }
            return ["wait \(t.2?.hasPrefix("s") == true ? n * 1000 : n)"]
        case "key": return keys(rest)?.map { "key " + $0 }
        // A control can have the name of a key, too.
        case "press" where isSmall && !isName(rest):
            return keys(rest).flatMap { k in k.allSatisfy { $0.count > 1 } ? k.map { "key " + $0 } : nil }
        case "fill":
            if let bar = text.firstIndex(of: "|") { return place(String(text[..<bar])).map { ["fill \($0) " + text[bar...]] } }
            guard place(rest) == nil, let f = rest.wholeMatch(of: #/(.+?)[\s,]+(?:with\s+)?("[^"]+")/#) else { return nil }
            return place(String(f.1)).map { ["fill \($0) | \(f.2)"] }
        case "watch":
            guard let w = rest.wholeMatch(of: #/label[\s:]+(.+?)[\s,]+(click|tell)(?:\s+(x\d{1,3}(?: \d{1,3}s)?))?/#) else { return nil }
            let name = w.1.count > 2 && w.1.hasPrefix("\"") && w.1.hasSuffix("\"") ? String(w.1.dropFirst().dropLast()) : String(w.1)
            return ["watch label \"\(name)\" \(w.2) \(w.3 ?? "x1")"]
        case "show": return text.firstIndex(of: "|").flatMap { bar in place(String(text[..<bar])).map { ["show \($0) " + text[bar...]] } }
        case "open": return Self.isTitle(rest) ? ["open " + rest] : nil
        case "switch" where rest.hasPrefix("to ") && Self.isTitle(rest.dropFirst(3)): return ["window " + rest.dropFirst(3)]
        case "url": return text.contains("://") ? ["url " + text] : nil
        case "say", "ask", "answer": return colon ? ["\(verb) \(text)"] : nil
        case "done" where colon: return ["done " + text]
        case "done", "ignore": return isName(verb) || text.contains(where: { $0.isLetter || $0.isNumber }) ? nil : [verb]
        default: return nil
        }
    }

    /// A control or a point as the prompt writes it. A name counts only when the whole list is known and one control has it.
    private func place(_ given: String, byName: Bool) -> String? {
        let s = given.trimmingCharacters(in: .whitespaces)
        if let p = s.wholeMatch(of: #/(?:point |at )?\s*[\[(<]?(\d+)[\s,]+(\d+)[\])>]?/#) { return "\(p.1) \(p.2)" }
        guard let map else { return nil }
        // "7" in quotes can be the key 7 of a calculator.
        if let q = s.wholeMatch(of: #/["'](\d+)["']/#), let id = Int(q.1) {
            return map.elements.allSatisfy { $0.id == id || $0.label != q.1 } ? "\(id)" : nil
        }
        if let n = s.wholeMatch(of: #/[\[(<]?#?(\d+)[\])>]?(?:\s*[-:]?\s*(\D.*))?/#), let id = Int(n.1), let e = map.element(id) {
            return n.2.map { Self.names(String($0), e) || $0 == e.role } ?? true ? "\(id)" : nil
        }
        let named = byName && map.complete ? map.elements.filter { Self.names(s, $0) } : []
        return named.count == 1 ? "\(named[0].id)" : nil
    }

    private func isName(_ s: String) -> Bool { map?.elements.contains { Self.names(s, $0) } ?? false }

    /// "Save", or as in the list and in the history: button "Save".
    private static func names(_ s: String, _ e: UIElement) -> Bool {
        let said = letters(s), label = letters(String(e.label.prefix(80)))
        return said.contains(where: \.isLetter) && !label.isEmpty && (said == label || said == e.role + label)
    }

    /// "Open the File menu" is a sentence: a name has no small word after its first.
    private static func isTitle(_ s: some StringProtocol) -> Bool {
        let words = s.split(separator: " ")
        return !words.isEmpty && words.dropFirst().allSatisfy { $0.first?.isLowercase != true }
    }

    private static func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    private func isOnScreen(_ s: String) -> Bool {
        let said = Self.letters(s)
        return ([map?.windowTitle ?? ""] + (map?.elements ?? []).flatMap { [$0.label, $0.value ?? ""] }).contains { Self.letters($0).contains(said) }
    }

    /// `command + s`, `cmd-s`, `arrow_down`, and several keys in a row.
    private func keys(_ s: String) -> [String]? {
        let t = s.lowercased().filter { !"\"'`".contains($0) }
            .replacing(#/\barrow[ _-]?(up|down|left|right)\b|\b(up|down|left|right)[ _-]?arrow\b/#) { ($0.1 ?? $0.2)! }
            .replacing(#/\bpage[ _-](up|down)\b/#) { "page" + $0.1 }
            .replacing(#/\s*\+\s*/#, with: "+")
        let words = t.split { $0.isWhitespace || $0 == "," }.map { word in
            let held = word.prefix { $0.isLetter }
            let parts = word.split(separator: word.contains("+") || !Self.modifiers.contains(Self.longKey(held)) ? "+" : "-")
            return parts.map(Self.longKey).joined(separator: "+")
        }
        // "cmd s" can only be cmd+s.
        if words.count > 1, words.dropLast().allSatisfy(Self.modifiers.contains), Self.isKey(words.last!) { return [words.joined(separator: "+")] }
        // Single letters in a row could be a word that is spelled out.
        return !words.isEmpty && words.allSatisfy { Self.isKey($0) && (words.count == 1 || $0.count > 1) } ? words : nil
    }

    private static func longKey(_ s: Substring) -> String {
        ["command": "cmd", "control": "ctrl", "opt": "option", "spacebar": "space"][s] ?? String(s)
    }

    /// What the log may hold about a line that could not be read: a word of ours, never one of the line.
    static func shape(_ line: String) -> String {
        let s = line.trimmingCharacters(in: .whitespaces)
        switch s.first {
        case "{", "[": return "json"
        case "<": return "tag"
        default: break
        }
        let head = s.prefix { $0.isASCII && ($0.isLetter || $0 == "_" || $0 == "-") }
        let word = head.lowercased().filter(\.isLetter), verb = others[word] ?? word
        if verb == "did" { return verb }
        guard verbs.contains(verb) else { return s.split(whereSeparator: \.isWhitespace).count > 3 ? "sentence" : "other" }
        let next = s.dropFirst(head.count).first { !$0.isWhitespace }
        return verb + (next.map { $0.isNumber ? " number" : $0.isLetter ? " word" : "\"'“".contains($0) ? " quote" : " sign" } ?? " nothing")
    }
}

private extension Action {
    var isPointerOrKey: Bool { switch self { case .click, .hover, .drag, .draw, .trace, .scroll, .key, .wait: true; default: false } }
    /// It does nothing on the Mac.
    var isForThePerson: Bool { switch self { case .say, .ask, .answer, .show, .done, .ignore: true; default: false } }
}
