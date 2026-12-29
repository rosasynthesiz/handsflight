import Foundation

extension ScreenMap {
    public static let unchanged = "nothing in the list of controls changed"

    /// One short line for the brain: what is different since `old`. Small models cannot see this from two pictures.
    public func changes(since old: ScreenMap, limit: Int = 4) -> String {
        guard bundleID == old.bundleID, pid == old.pid else { return "now in \(Self.quote(appName))" }
        var out: [String] = []
        if windowTitle != old.windowTitle, !windowTitle.isEmpty { out.append("window is now \(Self.quote(windowTitle))") }

        // Controls with the same role and name are matched in reading order.
        var before = Dictionary(grouping: old.elements, by: Self.key)
        var appeared: [String] = []
        for e in elements {
            let k = Self.key(e)
            guard var same = before[k], !same.isEmpty else {
                if !e.label.isEmpty { appeared.append(Self.quote(e.label)) }
                continue
            }
            let was = same.removeFirst()
            before[k] = same
            guard !e.label.isEmpty, !e.secure, !was.secure else { continue }
            if e.value != was.value { out.append("\(Self.quote(e.label)) is now \(Self.say(e))") }
            else if e.enabled != was.enabled { out.append("\(Self.quote(e.label)) can \(e.enabled ? "now" : "no longer") be used") }
        }
        let gone = old.elements.filter { e in !e.label.isEmpty && before[Self.key(e)]?.contains(e) == true }.map { Self.quote($0.label) }
        // An unfinished list misses controls that are still there.
        if !appeared.isEmpty, old.complete { out.append("new: " + Self.list(appeared, limit)) }
        if !gone.isEmpty, complete { out.append("gone: " + Self.list(gone, limit)) }
        if out.isEmpty { return Self.unchanged }
        return out.count <= limit ? out.joined(separator: "; ") : out.prefix(limit).joined(separator: "; ") + "; and more"
    }

    private static func key(_ e: UIElement) -> String { e.role + "\u{1F}" + e.label }

    private static func say(_ e: UIElement) -> String {
        guard let v = e.value, !v.isEmpty else { return "empty" }
        if ["checkbox", "tab", "radio", "switch"].contains(e.role) { return v == "1" ? "on" : v == "0" ? "off" : quote(v) }
        return quote(v)
    }

    private static func quote(_ s: String) -> String {
        let one = s.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "\"", with: "'")
        return "\"" + (one.count > 40 ? one.prefix(39) + "…" : one) + "\""
    }

    private static func list(_ all: [String], _ limit: Int) -> String {
        all.prefix(limit).joined(separator: ", ") + (all.count > limit ? " and \(all.count - limit) more" : "")
    }
}
