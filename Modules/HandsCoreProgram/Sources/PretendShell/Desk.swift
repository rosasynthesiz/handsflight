#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import HandsSim
import HandsWire

/// The practice computer, as the shell sees and moves it: what is on the screen in the words of the wire, and what one key or button does.
final class Desk: @unchecked Sendable {
    private let world: SimWorld, map: SimMap, eyes: SimEyes
    private let lock = NSLock()
    private var maps: [ScreenMap] = []
    private var pressed: (at: CGPoint, button: String)?, held: Set<Int> = []
    private var clipboard: (text: String, count: Int, kept: [Int: String]) = ("", 1, [:])
    private var remade = 0

    init(_ p: SimParts) { world = p.world; map = p.map; eyes = p.screen }

    /// What was given out lately. The real shell keeps four, but the pretend model may think about an older one.
    var known: [ScreenMap] { lock.withLock { maps } }

    // MARK: looking

    static func fields(_ e: UIElement) -> [String: Any] {
        var known: [String: Any] = [:]
        if let s = e.selected { known["selected"] = s }
        if let x = e.expanded { known["expanded"] = x }
        return Fields.filled(["n": e.id, "role": e.role, "label": e.label, "value": e.secure ? nil : e.value, "area": Fields.list(e.frame), "off": !e.enabled, "focused": e.focused,
                       "secure": e.secure, "multiline": e.multiline, "closesWindow": e.closesWindow, "menuKey": e.menuKey.map(Shortcut.shown),
                       "place": e.place.map { ["app": $0.appName, "program": $0.bundleID, "title": $0.windowTitle] as [String: Any] }]).merging(known) { $1 }
    }

    /// The number of the window in front. Each program has one window here.
    var window: Int { 100 + (world.apps.firstIndex { $0.name == world.app.name } ?? 0) + lock.withLock { remade } * 1000 }
    /// All programs make their windows anew: they look the same and have other numbers.
    func remake() { lock.withLock { remade += 1 } }

    var front: (program: String, title: String) { let app = world.app; return (app.bundleID, app.name) }
    func isAboutScreen(_ p: Packet) -> Bool { ["map", "refresh", "press", "focus", "setValue", "at", "front"].contains(p.kind) }

    /// The answer to a question of the core. Throws the sentence of an `error`.
    /// - Parameter isPrivate: of the window in front only its name may be told, so that the core can say why it does nothing.
    func answer(_ p: Packet, mayMove: Bool, isPrivate: Bool) async throws -> [String: Any] {
        let f = p.fields
        if ["press", "focus", "setValue", "openURL", "focusWindow", "clipboardWrite"].contains(p.kind), !mayMove { throw Refusal(why: "stopped") }
        func ok(_ yes: Bool) -> [String: Any] { yes ? ["ok": true] : [:] }
        func control(_ e: UIElement?) -> [String: Any] { e.map { ["control": Self.fields($0)] } ?? [:] }
        var shown: ScreenMap? { lock.withLock { maps.last { Int($0.seq) == f.int("map") } } }
        let n = f.int("n") ?? 0
        if isPrivate {
            let place: [String: Any] = ["app": front.title, "program": front.program, "title": front.title]
            switch p.kind {
            case "map": return place.merging(["win": window, "pid": 4242, "window": Fields.list(SimWorld.window) ?? []]) { $1 }
            case "front": return place.merging(["win": window]) { $1 }
            case "at": return ["win": window, "control": ["role": "other", "place": place]]
            default: return [:]
            }
        }
        switch p.kind {
        case "map":
            let win = window
            let m = try await map.snapshot(budgetMs: f.int("budgetMs") ?? 120)
            lock.withLock { maps.append(m); if maps.count > 16 { maps.removeFirst() } }
            return Fields.filled(["win": win, "seq": Int(m.seq), "time": m.time, "app": m.appName, "program": m.bundleID, "pid": Int(m.pid), "title": m.windowTitle, "window": Fields.list(m.windowFrame),
                                  "controls": m.elements.map(Self.fields), "complete": m.complete, "web": m.isWeb, "ms": m.ms])
        case "refresh": return control(await shown.flatMap2 { await self.map.refresh(n, in: $0) })
        case "press": return ok(await shown.flatMap2 { await self.map.press(n, in: $0) } ?? false)
        case "focus": return ok(await shown.flatMap2 { await self.map.focus(n, in: $0) } ?? false)
        case "setValue":
            guard let shown, let e = shown.element(n) else { return [:] }
            // The practice sliders only know the mouse.
            if e.role == "slider", let v = Double(f.text("text").filter { $0 != "%" }.trimmingCharacters(in: .whitespaces)), (0...100).contains(v) {
                world.click(CGPoint(x: e.frame.minX + e.frame.width * v / 100, y: e.frame.midY))
                return ok(true)
            }
            // Typed letter by letter, as most apps on Windows need it.
            return [:]
        case "at":
            let win = window
            return control(await map.element(at: f.point("at") ?? .zero)).merging(["win": win]) { $1 }
        case "front":
            let win = window
            guard let front = await map.front() else { return [:] }
            return Fields.filled(["win": win, "app": front.appName, "program": front.bundleID, "title": front.windowTitle, "window": Fields.list(SimWorld.window),
                                  "focused": front.focused.map(Self.fields), "letters": front.letters.map { [$0.all, $0.selected] }])
        case "mayType": return Fields.filled(["secure": world.controls().first { $0.key == world.state.focus }?.secure ?? false])
        case "stroke":
            guard let c = f.text("letter").uppercased().unicodeScalars.first, c.isASCII, c.properties.isAlphabetic || (48...57).contains(c.value) || c == " " else { return [:] }
            return Fields.filled(["vk": Int(c.value), "shift": f.text("letter") != f.text("letter").lowercased()])
        case "apps": return ["names": Array(Set(Self.installed + world.apps.map(\.name))).sorted()]
        case "findApp":
            guard let app = world.apps.first(where: { $0.name.lowercased() == f.text("name").lowercased() }) else { return [:] }
            return ["app": ["name": app.name, "id": app.name, "program": app.bundleID]]
        case "isFront": return ok(world.state.front == f.text("app"))
        case "openURL":
            world.update { $0.values["url"] = f.text("url") }
            return ok(world.openApp("Safari"))
        case "focusWindow": return ok(world.openApp(f.text("name")))
        case "clipboardWrite":
            return lock.withLock {
                clipboard.kept[clipboard.count] = clipboard.text
                clipboard.text = f.text("text"); clipboard.count += 1
                return ["count": clipboard.count, "token": clipboard.count - 1]
            }
        case "clipboardRead": return lock.withLock { f.int("count") == clipboard.count ? ["text": clipboard.text] : [:] }
        case "clipboardCount": return ["count": lock.withLock { clipboard.count }]
        case "key": return ["key": "practice-key"]
        default: throw Refusal(why: "“\(p.kind)” is not known here.")
        }
    }
    private static let installed = ["Safari", "Mail", "Notes", "Calendar", "Music", "Finder", "Google Chrome", "System Settings", "Messages", "Photos", "Terminal", "TextEdit"]
    struct Refusal: Error { var why: String }

    // MARK: moving

    /// What the core sends without waiting for an answer.
    func activate(_ id: String) { _ = world.openApp(id) }
    func putBack(_ f: Fields) {
        lock.withLock {
            guard let token = f.int("token"), let old = clipboard.kept.removeValue(forKey: token), f.int("ifCount") == clipboard.count else { return }
            clipboard.text = old; clipboard.count += 1
        }
    }

    func press(_ e: Fields) {
        let at = e.point("at") ?? .zero, down = e.isOn("down")
        switch e.text("t") {
        case "down": pressed = (at, e.text("b"))
        case "up":
            guard let from = pressed else { return }
            pressed = nil
            if hypot(from.at.x - at.x, from.at.y - at.y) > 3 { world.drag(from: from.at, to: at) } else { world.click(at, kind: from.button == "right" ? "right-click" : "click") }
        case "scroll":
            guard let by = e.numbers("by"), by.count == 2 else { return }
            for (d, up, back) in [(by[1], ScrollDirection.up, ScrollDirection.down), (by[0], .left, .right)] where d != 0 {
                world.scroll(d > 0 ? up : back, amount: max(1, Int(abs(d) / 100)), at: at)
            }
        case "text": if down { for c in e.text("s") { world.type(c) } }
        case "key": key(e.int("vk") ?? 0, down)
        default: break
        }
    }

    private static let modifiers = [(0x11, "ctrl"), (0x10, "shift"), (0x12, "alt"), (0x5B, "win")]
    private static let names = [0x0D: "return", 0x1B: "esc", 0x09: "tab", 0x08: "backspace", 0x2E: "delete", 0x20: "space", 0x25: "left", 0x26: "up", 0x27: "right", 0x28: "down",
                                0x21: "pageup", 0x22: "pagedown", 0x23: "end", 0x24: "home"]

    private func key(_ vk: Int, _ down: Bool) {
        guard down else { held.remove(vk); return }
        held.insert(vk)
        if Self.modifiers.contains(where: { $0.0 == vk }) { return }
        let name = Self.names[vk] ?? ((0x70...0x87).contains(vk) ? "f\(vk - 0x6F)" : UnicodeScalar(vk).map { String(Character($0)).lowercased() } ?? "?")
        let combo = OS.$here.withValue(.windows) { Shortcut.inner((Self.modifiers.filter { held.contains($0.0) }.map(\.1) + [name]).joined(separator: "+")) }
        if combo == "cmd+v" { for c in lock.withLock({ clipboard.text }) { world.type(c) } } else { world.key(combo) }
    }

    /// Everything that is held goes up. Nothing happens by that: a click needs a button that goes up over its place.
    func letGo() { held = []; pressed = nil }
    var isHolding: Bool { !held.isEmpty || pressed != nil }

    // MARK: pictures

    /// The screen now, and its number, which only changes when something is different.
    func look() -> ScreenFrame? { eyes.latest() }

    static func bytes(_ p: Picture) -> [UInt8] {
        #if canImport(CoreGraphics)
        guard let data = p.dataProvider?.data as Data? else { return [] }
        let row = p.width * 4
        return p.bytesPerRow == row ? [UInt8](data.prefix(row * p.height)) : (0..<p.height).flatMap { data[($0 * p.bytesPerRow)..<($0 * p.bytesPerRow + row)] }
        #else
        return p.pixels
        #endif
    }
}

extension Optional {
    fileprivate func flatMap2<T>(_ f: (Wrapped) async -> T?) async -> T? { if let self { await f(self) } else { nil } }
    fileprivate func flatMap2(_ f: (Wrapped) async -> Bool) async -> Bool? { if let self { await f(self) } else { nil } }
}
