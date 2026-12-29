#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// The controls on the screen, as the shell reads them.
final class WireMap: MapSource, @unchecked Sendable {
    private let wire: Wire
    init(_ wire: Wire) { self.wire = wire }

    private static let roles: Set<String> = ["button", "field", "link", "checkbox", "menu", "menuitem", "tab", "row", "text", "image", "slider", "popup"]

    /// `n` is missing where nobody asked for a number.
    static func control(_ f: Fields?) -> UIElement? {
        let place = f?.inner("place").map { Place(appName: $0.text("app"), bundleID: $0.text("program"), windowTitle: $0.text("title")) }
        // Of a thing in a private window only the place is told. That is what holds a click there back, so it must not get lost.
        guard let f, let area = f.area("area") ?? (place == nil ? nil : .zero) else { return nil }
        let role = f.text("role")
        // Many pages ask for a code or a card number in a plain field.
        let secure = f.isOn("secure") || (role == "field" && SecretField.isNamed(f.text("label")))
        // The shell never sends the value of a password field. If it does so by mistake, it ends here.
        var e = UIElement(id: f.int("n") ?? 0, role: roles.contains(role) ? role : "other", label: f.text("label"),
                          value: secure ? nil : f.string("value").map { String($0.prefix(80)) }, frame: area,
                          enabled: !f.isOn("off"), focused: f.isOn("focused"), secure: secure, multiline: f.isOn("multiline"))
        e.closesWindow = f.isOn("closesWindow"); e.file = f.string("file"); e.oneClick = f.isOn("oneClick"); e.chrome = f.isOn("chrome")
        // Missing means that nobody knows, and only then may it be missing.
        e.selected = f.all["selected"] as? Bool
        e.expanded = f.all["expanded"] as? Bool
        e.menuKey = f.string("menuKey").map(Shortcut.inner)
        e.place = place
        return e
    }

    func snapshot(budgetMs: Int) async throws -> ScreenMap {
        let f = try await wire.ask("map", ["budgetMs": budgetMs], within: Double(budgetMs) / 1000 + 1).fields
        // A private window comes without a number and without controls.
        let seq = f.int("seq").flatMap(UInt64.init(exactly:)), controls = seq == nil ? [] : f.list("controls")
        guard seq != nil || f.string("program") != nil else { throw WireError.badMessage }
        var map = ScreenMap(seq: seq ?? 0, time: f.number("time") ?? Mono.now, appName: f.text("app"), bundleID: f.text("program"),
                         pid: f.int("pid").flatMap(Int32.init(exactly:)) ?? 0, windowTitle: f.text("title"), windowFrame: f.area("window") ?? .zero,
                         elements: controls.compactMap { $0.int("n") == nil ? nil : Self.control($0) }, complete: f.isOn("complete"), ms: f.number("ms") ?? 0)
        map.isWeb = f.isOn("web"); map.window = f.int("win")
        return map
    }

    private func one(_ kind: String, _ id: Int, in map: ScreenMap, _ more: [String: Any] = [:]) async throws -> Fields {
        try await wire.ask(kind, ["map": Int(map.seq), "n": id].merging(more) { $1 }, within: 2).fields
    }

    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? {
        var e = Self.control(try? await one("refresh", id, in: map).inner("control"))
        e?.id = id
        return e
    }

    func press(_ id: Int, in map: ScreenMap) async -> Bool {
        do { return try await one("press", id, in: map).isOn("ok") }
        // An app that opens a question does not come back before it is answered. The press was made, and the mouse must not make another one.
        catch WireError.noAnswer { return true }
        catch { return false }
    }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { (try? await one("focus", id, in: map).isOn("ok")) ?? false }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool { (try? await one("setValue", id, in: map, ["text": text]).isOn("ok")) ?? false }

    func element(at point: CGPoint) async -> UIElement? {
        let f = try? await wire.ask("at", ["at": Fields.list(point)], within: 1).fields
        var e = Self.control(f?.inner("control"))
        e?.window = f?.int("win")
        return e
    }

    func front() async -> Front? {
        guard let f = try? await wire.ask("front", within: 1).fields, let program = f.string("program") else { return nil }
        var front = Front(appName: f.text("app"), bundleID: program, windowTitle: f.text("title"),
                          focused: Self.control(f.inner("focused")), defaultButton: Self.control(f.inner("defaultButton")))
        if front.focused?.secure != true, let n = f.numbers("letters"), n.count == 2, let all = Int(exactly: n[0]), let selected = Int(exactly: n[1]) { front.letters = .init(all: all, selected: selected) }
        front.pageHost = f.string("host"); front.window = f.int("win")
        front.hidesDefault = f.isOn("dialog") && front.defaultButton == nil
        return front
    }
}
