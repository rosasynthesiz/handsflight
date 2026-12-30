#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Reads the action lines described in `Prompt.system`. Incremental; anything not fully understood is `.unreadable`.
public struct LineParser {
    private let frame: ScreenFrame?
    let map: ScreenMap?
    private let coordinates: ProviderConfig.Coordinates
    private let mayDelete: Bool
    private var buffer: [UInt8] = []
    private var ended = false
    private var thinking = false

    /// `frame` must be the picture that was actually sent, at the size it was sent.
    public init(frame: ScreenFrame?, map: ScreenMap?, coordinates: ProviderConfig.Coordinates, goal: String = "") {
        mayDelete = BlenderCode.asksToDelete(goal)
        self.frame = frame; self.map = map; self.coordinates = coordinates
    }

    public mutating func feed(_ text: String) -> [BrainEvent] { feed(Array(text.utf8)) }

    public mutating func feed(_ bytes: [UInt8]) -> [BrainEvent] {
        var out: [BrainEvent] = []
        for b in bytes {
            if b == 0x0A {
                out += line(buffer)
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(b)
            }
        }
        return out
    }

    /// Call only when the stream ended properly. A reply cut short must use `abandon()`.
    public mutating func finish() -> [BrainEvent] {
        defer { buffer = [] }
        return buffer.isEmpty ? [] : line(buffer)
    }

    /// The last line is incomplete, so it is never acted on.
    public mutating func abandon() -> [BrainEvent] {
        defer { buffer = [] }
        return buffer.isEmpty || ended ? [] : [.unreadable(String(decoding: buffer, as: UTF8.self))]
    }

    private mutating func line(_ bytes: [UInt8]) -> [BrainEvent] {
        if ended { return [] }
        guard var s = String(bytes: bytes, encoding: .utf8) else { return [.unreadable(String(decoding: bytes, as: UTF8.self))] }
        if s.unicodeScalars.last == "\r" { s.unicodeScalars.removeLast() }
        s = String(s.drop(while: \.isWhitespace))
        // Local models may put their draft in the reply; draft lines are not actions.
        if s.hasPrefix("<think>") { thinking = true }
        if thinking {
            if let r = s.range(of: "</think>") {
                thinking = false
                s = String(s[r.upperBound...].drop(while: \.isWhitespace))
            } else { return [] }
        }
        if let m = s.prefixMatch(of: #/(?:[-*•]|\d{1,2}[.)])[ \t]+/#) { s = String(s[m.range.upperBound...]) }
        if s.hasPrefix("```") || s.allSatisfy(\.isWhitespace) { return [] }
        if s.count > 2, s.hasPrefix("`"), s.hasSuffix("`") { s = String(s.dropFirst().dropLast()) }
        if let steps = blenderCode(s) { return steps.map { .action($0) } }
        guard let actions = parse(s).map({ [$0] }) ?? loosely(s) else { return [.unreadable(s)] }
        switch actions.last {
        case .done, .ask, .answer, .show, .ignore: ended = true
        default: break
        }
        return actions.map { .action($0) }
    }

    /// `code X Y | PYTHON`, offered only in Blender.
    private func blenderCode(_ s: String) -> [Action]? {
        guard map?.bundleID == BlenderCode.bundleID, s.hasPrefix("code "), let bar = s.firstIndex(of: "|"),
              case .point(let p)? = target(s[..<bar].split(whereSeparator: \.isWhitespace).dropFirst().map(String.init)[...]) else { return nil }
        let code = unquoted(unescape(s[s.index(after: bar)...].trimmingCharacters(in: .whitespaces)))
        return code.isEmpty ? nil : BlenderCode.steps(code, at: p, mayDelete: mayDelete)
    }

    func parse(_ s: String) -> Action? {
        let verb: String, rest: String
        if let i = s.unicodeScalars.firstIndex(of: " ") {
            verb = String(s.unicodeScalars[..<i])
            rest = String(s.unicodeScalars[s.unicodeScalars.index(after: i)...])
        } else {
            verb = s; rest = ""
        }
        let words = rest.split(whereSeparator: \.isWhitespace).map(String.init)
        let name = rest.trimmingCharacters(in: .whitespaces)
        let blank = name.isEmpty

        switch verb {
        case "type": return blank && rest.isEmpty ? nil : .type(unquoted(unescape(rest)))
        case "say": return blank ? nil : .say(unescape(rest))
        case "ask": return blank ? nil : .ask(unescape(rest))
        case "done": return .done(unescape(rest))
        case "answer": return blank ? nil : .answer(unescape(rest))
        case "ignore": return blank ? .ignore : nil
        case "show":
            let parts = rest.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let t = target(parts[0].split(whereSeparator: \.isWhitespace).map(String.init)[...]) else { return nil }
            let text = parts[1].trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : .show(t, unescape(text))
        case "open" where words.count == 1 && ["http://", "https://"].contains(where: name.lowercased().hasPrefix): return .openURL(name)
        case "open": return blank ? nil : .openApp(unquoted(name))
        case "window": return blank ? nil : .focusWindow(unquoted(name))
        case "url":
            return words.count == 1 && (words[0].contains(":") || words[0].contains(".")) ? .openURL(words[0]) : nil
        case "click": return target(words[...]).map { .click($0) }
        case "rclick": return target(words[...]).map { .click($0, button: .right) }
        case "dclick": return target(words[...]).map { .click($0, count: 2) }
        case "hover": return target(words[...]).map { .hover($0) }
        case "drag":
            let ends = words.split(separator: ">", omittingEmptySubsequences: false)
            guard ends.count == 2, let a = target(ends[0]), let b = target(ends[1]) else { return nil }
            return .drag(from: a, to: b)
        case "draw":
            guard let n = numbers(rest), n.count >= 4, n.count <= 120, n.count % 2 == 0 else { return nil }
            let points = stride(from: 0, to: n.count, by: 2).compactMap { point(n[$0], n[$0 + 1]) }
            return points.count * 2 == n.count ? .draw(points) : nil
        case "trace":
            guard let n = numbers(rest), n.count == 8, let photo = box(Array(n[..<4])), let page = box(Array(n[4...])) else { return nil }
            return .trace(photo, onto: page)
        case "scroll":
            guard words.count >= 2, let dir = ScrollDirection(rawValue: words[0]),
                  let n = number(words[1]), (1...100).contains(n) else { return nil }
            if words.count == 2 { return .scroll(dir, amount: n, at: nil) }
            return target(words.dropFirst(2)).map { .scroll(dir, amount: n, at: $0) }
        case "fill":
            guard let bar = rest.unicodeScalars.firstIndex(of: "|") else { return nil }
            let head = String(rest.unicodeScalars[..<bar]).split(whereSeparator: \.isWhitespace).map(String.init)
            var text = rest.unicodeScalars[rest.unicodeScalars.index(after: bar)...]
            if text.first == " " { text.removeFirst() }
            // A line break at the end would send or submit, and fill only puts text into a field.
            var filled = Substring(unquoted(unescape(String(text))))
            while filled.last?.isNewline == true { filled.removeLast() }
            return target(head[...]).map { .fill($0, String(filled)) }
        case "key":
            let key = Shortcut.inner(words.first ?? "").lowercased()
            return words.count == 1 && Self.isKey(key) ? .key(key) : nil
        case "wait":
            guard words.count == 1, let n = number(words[0]), (1...60_000).contains(n) else { return nil }
            return .wait(milliseconds: n)
        case "watch": return watch(name).map { .watch($0) }
        default: return nil
        }
    }

    static var modifiers: Set<String> { OS.here == .windows ? ["cmd", "shift", "alt", "ctrl", "win"] : ["cmd", "shift", "alt", "option", "ctrl", "fn"] }
    private static let namedKeys: Set<String> = Set(["return", "enter", "tab", "space", "delete", "backspace", "forwarddelete",
                                                     "esc", "escape", "up", "down", "left", "right", "home", "end",
                                                     "pageup", "pagedown"] + (1...19).map { "f\($0)" })

    static func isKey(_ s: String) -> Bool {
        var t = s.lowercased()
        var plus = false
        if t == "+" || t.hasSuffix("++") { plus = true; t = String(t.dropLast()) }
        var parts = t.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        let key = parts.removeLast()
        let isNamed = namedKeys.contains(key) || (OS.here == .windows && ["win", "plus"].contains(key))
        return (plus ? key.isEmpty : key.count == 1 || isNamed) && parts.allSatisfy(modifiers.contains)
    }

    /// The history shows typed text in quotes, and models copy that. The quotes are not part of the text.
    private func unquoted(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count > 2 && t.first == "\"" && t.last == "\"" && t.count(where: { $0 == "\"" }) == 2 ? String(t.dropFirst().dropLast()) : s
    }

    /// Only `\n` and `\\` are escapes; every other character stays as written.
    private func unescape(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var slash = false
        for c in s.unicodeScalars {
            if slash {
                slash = false
                if c == "n" { out.append("\n"); continue }
                if c != "\\" { out.append("\\") }
                out.append(c)
            } else if c == "\\" {
                slash = true
            } else {
                out.append(c)
            }
        }
        if slash { out.append("\\") }
        return String(out)
    }

    private func number(_ s: String) -> Int? {
        s.utf8.allSatisfy { (48...57).contains($0) } ? Int(s) : nil
    }

    private func target(_ given: ArraySlice<String>) -> Target? {
        // "320,360" and "320, 360" are points too.
        let pair = given.joined(separator: " ").split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let words = pair.count == 2 ? pair[...] : given
        let n = words.compactMap(number)
        guard n.count == words.count else { return nil }
        if n.count == 1 { return map?.element(n[0]) == nil ? nil : .element(n[0]) }
        if n.count == 2 { return point(n[0], n[1]).map { .point($0) } }
        return nil
    }

    private func point(_ x: Int, _ y: Int) -> CGPoint? {
        guard let frame else { return nil }
        let p = CGPoint(x: x, y: y)
        switch coordinates {
        case .pixels: return x < frame.image.width && y < frame.image.height ? frame.globalPoint(pixel: p) : nil
        case .norm1000: return x <= 1000 && y <= 1000 ? frame.globalPoint(norm1000: p) : nil
        case .controlsOnly: return nil
        }
    }

    /// What was wrong with a place outside of the picture, in words for the model. Without them it writes the same one again.
    func explained(_ e: BrainEvent) -> BrainEvent {
        if case .unreadable(let line) = e, let why = mistake(in: line) { .unreadable("\(line) (\(why))") } else { e }
    }
    private func mistake(in line: String) -> String? {
        guard let frame, coordinates != .controlsOnly, let m = line.wholeMatch(of: #/(?:[rd]?click|hover)\s+(\d{1,5})[\s,]+(\d{1,5})/#),
              let x = Int(m.1), let y = Int(m.2), point(x, y) == nil else { return nil }
        let end = coordinates == .norm1000 ? "1000 1000" : "\(frame.image.width - 1) \(frame.image.height - 1)"
        return "outside of the picture: X Y goes from 0 0 at the top left to \(end) at the bottom right"
            + (coordinates == .norm1000 ? ", whatever its size in pixels" : "")
    }

    /// Many points in a row are written in many ways: with commas, in brackets, with arrows between them.
    private func numbers(_ s: String) -> [Int]? {
        let words = s.replacing(#/->|=>|[→>,;|()\[\]{}<]/#, with: " ").split(whereSeparator: \.isWhitespace).map(String.init), n = words.compactMap(number)
        return n.count == words.count ? n : nil
    }

    /// Models know a box by two of its corners. One that gives the width and the height all the same is understood where only that makes a box.
    private func box(_ n: [Int]) -> CGRect? {
        guard let frame, coordinates != .controlsOnly else { return nil }
        let w = coordinates == .pixels ? frame.image.width : 1000, h = coordinates == .pixels ? frame.image.height : 1000
        guard n[0] < w, n[1] < h, n.allSatisfy({ $0 < 100_000 }) else { return nil }
        let isCorner = n[2] > n[0] && n[3] > n[1]
        // A picture that goes on below the edge of the screen can only be seen up to there.
        let right = min(isCorner ? n[2] : n[0] + n[2], w), low = min(isCorner ? n[3] : n[1] + n[3], h)
        return rect([n[0], n[1], right - n[0], low - n[1]].map(String.init))
    }

    private func rect(_ words: [String]) -> CGRect? {
        let n = words.compactMap(number)
        guard let frame, coordinates != .controlsOnly, n.count == 4, words.count == 4, n[2] > 0, n[3] > 0,
              n[0] < 100_000, n[1] < 100_000, n[2] < 100_000, n[3] < 100_000 else { return nil }
        let w = coordinates == .pixels ? frame.image.width : 1000
        let h = coordinates == .pixels ? frame.image.height : 1000
        guard n[0] + n[2] <= w, n[1] + n[3] <= h else { return nil }
        let unit = CGSize(width: frame.bounds.width / CGFloat(w), height: frame.bounds.height / CGFloat(h))
        return CGRect(x: frame.bounds.minX + CGFloat(n[0]) * unit.width, y: frame.bounds.minY + CGFloat(n[1]) * unit.height,
                      width: CGFloat(n[2]) * unit.width, height: CGFloat(n[3]) * unit.height)
    }

    private func watch(_ s: String) -> WatchRule? {
        guard let m = s.wholeMatch(of: #/(.+) (click|tell) x(\d{1,3})(?: (\d{1,3})s)?/#),
              let response = WatchRule.Response(rawValue: String(m.2)),
              let fires = Int(m.3), (1...200).contains(fires) else { return nil }
        let seconds = m.4.flatMap { Int($0) } ?? 60
        guard (1...600).contains(seconds) else { return nil }
        let what = String(m.1)
        let trigger: WatchRule.Trigger
        if let l = what.wholeMatch(of: #/label "(.+)"/#) {
            trigger = .label(String(l.1))
        } else if what.hasPrefix("change "), let r = rect(what.split(separator: " ").dropFirst().map(String.init)) {
            trigger = .change(r)
        } else if let c = what.wholeMatch(of: ##/color #([0-9a-fA-F]{6}) (.+)/##), let v = Int(c.1, radix: 16),
                  let r = rect(c.2.split(separator: " ").map(String.init)) {
            trigger = .color(r: v >> 16, g: v >> 8 & 255, b: v & 255, tolerance: 30, minPixels: 20, in: r)
        } else {
            return nil
        }
        return WatchRule(trigger: trigger, response: response, maxFires: fires, timeoutMs: seconds * 1000)
    }
}
