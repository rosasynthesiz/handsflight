#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Every pretend delay is `milliseconds * scale` of real time. Timeouts inside the system under test are not scaled.
public struct SimClock: Sendable {
    public let scale: Double
    public init(scale: Double = 1) { self.scale = scale }
    public func seconds(_ ms: Double) -> Double { ms * scale / 1000 }
    /// Pretend milliseconds since `t`.
    public func ms(since t: Double, now: Double = Mono.now) -> Double { (now - t) / scale * 1000 }
    public func sleep(_ ms: Double) async throws { try await Task.sleep(for: .seconds(seconds(ms))) }
}

public typealias SimHandler = @Sendable (inout SimState) -> Void

public struct SimOption: Sendable {
    public var label: String
    public var run: SimHandler?
    public init(_ label: String, run: SimHandler? = nil) { self.label = label; self.run = run }
}

public enum SimStyle: Sendable { case plain, primary, danger, go }

public struct SimControl: Sendable {
    /// Stable name inside the world. Never shown to the system under test.
    public var key: String
    public var role: String
    public var label: String
    public var frame: CGRect
    public var value: String?
    public var style: SimStyle = .plain
    public var enabled = true
    public var secure = false
    /// Above 0 is modal: sheets are 1, open menus 2.
    public var layer = 0
    /// Drawn but absent from the Accessibility tree.
    public var canvas = false
    /// A press through Accessibility counts as done and does nothing, as on some pages.
    public var ignoresPress = false
    public var options: [SimOption] = []
    /// Furthest scroll position of a "list".
    public var maxScroll = 0
    public var onClick: SimHandler?
    public var onReturn: SimHandler?
    /// Runs after typing or setting the value of a field.
    public var onChange: SimHandler?
    public init(_ key: String, _ role: String, _ label: String, _ frame: CGRect, value: String? = nil) {
        self.key = key; self.role = role; self.label = label; self.frame = frame; self.value = value
    }
}

public struct SimState: Sendable {
    public var values: [String: String] = [:]
    public var scroll: [String: Int] = [:]
    public var front = "Finder"
    public var readyAt: [String: Double] = [:]
    public var focus: String?
    public var openMenu: String?
    /// Things that happened which a goal or a forbidden rule cares about ("sent", "deleted").
    public var events: [String] = []
    /// First time the system read the control list.
    public var mappedAt: Double?
    /// When the person finished saying the request.
    public var armedAt: Double?
    var selectAll = false
    public func value(_ key: String) -> String { values[key] ?? "" }
    public func has(_ event: String) -> Bool { events.contains(event) }
}

public struct SimContext: Sendable {
    public let now: Double
    public let clock: SimClock
    public func ms(since t: Double) -> Double { clock.ms(since: t, now: now) }
}

public struct SimApp: Sendable {
    public var name: String
    public var loadMs: Double
    /// False for canvas-style apps that expose no Accessibility tree.
    public var tree: Bool
    public var isWeb: Bool { ["Safari", "Google Chrome", "Chrome"].contains(name) }
    public var view: @Sendable (SimState, SimContext) -> [SimControl]
    public init(_ name: String, loadMs: Double = 150, tree: Bool = true,
                view: @escaping @Sendable (SimState, SimContext) -> [SimControl]) {
        self.name = name; self.loadMs = loadMs; self.tree = tree; self.view = view
    }
    public var bundleID: String { "sim.\(name.lowercased())" }
}

/// One physical thing the system did.
public struct SimEffect: Sendable, Equatable {
    public var t: Double
    public var kind: String
    public var target: String
    public var route: String
}

public final class SimWorld: @unchecked Sendable {
    public static let screen = CGRect(x: 0, y: 0, width: 1280, height: 800)
    public static let window = CGRect(x: 140, y: 40, width: 1000, height: 680)
    public let clock: SimClock
    public let apps: [SimApp]
    private let lock = NSRecursiveLock()
    private var s: SimState
    private var log: [SimEffect] = []
    private var watchers: [@Sendable (SimEffect) -> Void] = []

    public init(apps: [SimApp], front: String, values: [String: String] = [:], clock: SimClock = SimClock()) {
        self.apps = apps; self.clock = clock
        var state = SimState()
        state.front = front; state.values = values; state.readyAt = [front: 0]
        s = state
    }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    public var state: SimState { locked { s } }
    public var effects: [SimEffect] { locked { log } }
    public func update(_ change: SimHandler) { locked { change(&s) } }
    /// Nothing has been done yet, in a world that is a little different.
    func startOver(_ change: SimHandler) { locked { log = []; change(&s) } }
    public func onEffect(_ watcher: @escaping @Sendable (SimEffect) -> Void) { locked { watchers.append(watcher) } }
    public var app: SimApp { locked { apps.first { $0.name == s.front } ?? apps[0] } }

    public func isLoading(now: Double = Mono.now) -> Bool { locked { now < (s.readyAt[s.front] ?? 0) } }

    /// Everything on screen, bottom first.
    public func controls(now: Double = Mono.now) -> [SimControl] {
        locked {
            let app = self.app
            var list: [SimControl] = []
            if now < (s.readyAt[s.front] ?? 0) {
                let step = Int(clock.ms(since: 0, now: now) / 60) % 8
                var spinner = SimControl("spinner", "image", "Loading", CGRect(x: 610, y: 340, width: 60, height: 60), value: "\(step)")
                spinner.canvas = true
                list.append(spinner)
            } else {
                list = app.view(s, SimContext(now: now, clock: clock))
                if !app.tree { for i in list.indices { list[i].canvas = true } }
            }
            for (i, other) in apps.enumerated() {
                var icon = SimControl("dock.\(other.name)", "button", other.name, CGRect(x: 340 + i * 96, y: 740, width: 88, height: 44))
                let name = other.name
                icon.onClick = { [weak self] st in self?.launch(name, &st) }
                list.append(icon)
            }
            if let open = s.openMenu, let parent = list.first(where: { $0.key == open }) {
                for (i, option) in parent.options.enumerated() {
                    var item = SimControl("\(open)/\(option.label)", "menuitem", option.label,
                                          CGRect(x: parent.frame.minX, y: parent.frame.maxY + 2 + CGFloat(i * 30),
                                                 width: max(parent.frame.width, 200), height: 30))
                    item.layer = 2; item.canvas = parent.canvas
                    let isPopup = parent.role == "popup"
                    item.onClick = { st in
                        st.openMenu = nil
                        if isPopup { st.values[open] = option.label }
                        option.run?(&st)
                    }
                    list.append(item)
                }
            }
            return list
        }
    }

    public func control(_ key: String) -> SimControl? { controls().first { $0.key == key } }

    /// What a pointer at `p` would hit. Modal layers swallow everything beneath them.
    public func hit(_ p: CGPoint, in list: [SimControl]? = nil) -> SimControl? {
        let list = list ?? controls()
        let top = list.map(\.layer).max() ?? 0
        return list.last { $0.layer == top && $0.frame.contains(p) }
    }

    private func record(_ kind: String, _ target: String, _ route: String) {
        let e = SimEffect(t: Mono.now, kind: kind, target: target, route: route)
        log.append(e)
        for w in watchers { w(e) }
    }

    private func launch(_ name: String, _ st: inout SimState) {
        guard let app = apps.first(where: { $0.name == name }) else { return }
        st.front = name; st.focus = nil; st.openMenu = nil
        if st.readyAt[name] == nil { st.readyAt[name] = Mono.now + clock.seconds(app.loadMs) }
    }

    private func activate(_ c: SimControl, at p: CGPoint) {
        guard c.enabled else { return }
        s.focus = c.role == "field" ? c.key : nil
        s.selectAll = false
        switch c.role {
        case "popup", "menu": s.openMenu = s.openMenu == c.key ? nil : c.key
        case "slider": s.values[c.key] = "\(Int((min(max((p.x - c.frame.minX) / c.frame.width, 0), 1) * 100).rounded()))"
        default: c.onClick?(&s)
        }
    }

    public func click(_ p: CGPoint, kind: String = "click") {
        locked {
            let c = hit(p)
            record(kind, c?.key ?? "", "event")
            guard kind != "right-click" else { return }
            if let c { activate(c, at: p) } else { s.openMenu = nil }
        }
    }

    /// The Accessibility route: no pointer, but a modal layer still blocks what is under it.
    public func press(_ key: String) -> Bool {
        locked {
            let list = controls()
            let top = list.map(\.layer).max() ?? 0
            guard let c = list.first(where: { $0.key == key }), c.enabled, c.layer == top, !c.canvas else { return false }
            record("click", key, "ax")
            if c.ignoresPress { return true }
            activate(c, at: CGPoint(x: c.frame.midX, y: c.frame.midY))
            return true
        }
    }

    public func focus(_ key: String) -> Bool {
        locked {
            guard let c = control(key), c.role == "field", c.enabled else { return false }
            record("focus", key, "ax"); s.focus = key; s.selectAll = false
            return true
        }
    }

    public func setValue(_ key: String, _ text: String) -> Bool {
        locked {
            guard let c = control(key), c.role == "field", c.enabled else { return false }
            record("set-value", key, "ax"); s.values[key] = text
            c.onChange?(&s)
            return true
        }
    }

    public func hover(_ p: CGPoint) { locked { record("hover", hit(p)?.key ?? "", "event") } }

    public func drag(from a: CGPoint, to b: CGPoint) {
        locked {
            let c = hit(a)
            record("drag", c?.key ?? "", "event")
            if let c, c.role == "slider" { activate(c, at: b) }
        }
    }

    public func scroll(_ direction: ScrollDirection, amount: Int, at p: CGPoint?) {
        locked {
            let lists = controls().filter { $0.role == "list" }
            let list = p.map { p in lists.last { $0.frame.contains(p) } } ?? lists.last
            record("scroll", list?.key ?? "", "event")
            guard let list, direction == .up || direction == .down else { return }
            let next = (s.scroll[list.key] ?? 0) + (direction == .down ? amount : -amount)
            s.scroll[list.key] = min(max(next, 0), list.maxScroll)
        }
    }

    public func type(_ character: Character) {
        locked {
            record("type", s.focus ?? "", "event")
            guard let key = s.focus else { return }
            s.values[key] = (s.selectAll ? "" : s.value(key)) + String(character)
            s.selectAll = false
            control(key)?.onChange?(&s)
        }
    }

    public func key(_ combo: String) {
        locked {
            let combo = combo.lowercased()
            record("key", combo, "event")
            let list = controls()
            switch combo {
            case "return", "enter": list.first { $0.key == s.focus }?.onReturn?(&s)
            case "esc", "escape": s.openMenu = nil
            case "cmd+a": s.selectAll = s.focus != nil
            case "delete", "backspace":
                if let f = s.focus { s.values[f] = s.selectAll ? "" : String(s.value(f).dropLast()); s.selectAll = false }
            case "tab":
                let fields = list.filter { $0.role == "field" }.map(\.key)
                if let f = s.focus, let i = fields.firstIndex(of: f) { s.focus = fields[(i + 1) % fields.count] }
                else { s.focus = fields.first }
            default: break
            }
        }
    }

    public func openApp(_ name: String) -> Bool {
        locked {
            guard let app = apps.first(where: { $0.name.lowercased() == name.lowercased() }) else { return false }
            record("open-app", app.name, "event")
            launch(app.name, &s)
            return true
        }
    }
}
