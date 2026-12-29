import CoreGraphics
import Foundation
import HandsCore

public enum AXMapError: Error, Equatable, LocalizedError {
    case notTrusted
    case noFrontApp

    public var errorDescription: String? {
        switch self {
        case .notTrusted: return "Accessibility permission is not granted."
        case .noFrontApp: return "There is no frontmost app."
        }
    }
}

public final class AXMap: MapSource, @unchecked Sendable {
    private struct Handle {
        var node: any AXNode
        var element: UIElement
        var clip: CGRect?
    }

    private let system: any AXSystem
    private let limits: Limits
    private let queue = DispatchQueue(label: "hands.map", qos: .userInteractive)
    /// Separate, so that a key press never waits behind a snapshot.
    private let frontQueue = DispatchQueue(label: "hands.map.front", qos: .userInteractive)
    private let askedLock = NSLock()
    // Touched only on `queue`.
    /// `used`: the snapshot that the newest question or press was about.
    private var seq: UInt64 = 0, used: UInt64 = 0
    private var handles: [UInt64: [Int: Handle]] = [:]
    private var asked: Set<Int32> = []

    private static let actionTimeout = 0.25
    private static let readBudget = 0.05
    private static let frontBudget = 0.04

    public convenience init() { self.init(system: SystemAX()) }

    init(system: any AXSystem, limits: Limits = Limits()) {
        self.system = system
        self.limits = limits
    }

    public func text(for map: ScreenMap) -> String { map.compactText }

    public func snapshot(budgetMs: Int) async throws -> ScreenMap {
        let start = Mono.now
        let result: Result<ScreenMap, Error> = await run(.failure(CancellationError())) { cancel in
            Result { try self.build(start: start, budgetMs: budgetMs, cancel: cancel) }
        }
        return try result.get()
    }

    public func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? {
        await run(nil) { _ in
            guard let h = self.live(id, map.seq) else { return nil }
            var e = h.element
            if e.role != "field" { (e.selected, e.expanded) = h.node.state(timeout: Self.readBudget) }
            return e
        }
    }

    public func press(_ id: Int, in map: ScreenMap) async -> Bool {
        await run(false) { cancel in
            guard let h = self.live(id, map.seq), h.element.enabled else { return false }
            let role = h.element.role
            // In a field AXConfirm is the Return key, and elsewhere AXShowMenu is a right click. Neither is what a click does.
            guard role != "field" else { return false }
            let offered = h.node.actions(timeout: Self.readBudget)
            for action in ["AXPress", "AXPick"] + (role == "popup" || role == "menu" ? ["AXShowMenu"] : []) where offered.contains(action) {
                if cancel.isSet { return false }
                if h.node.perform(action, timeout: Self.actionTimeout) { return true }
            }
            return false
        }
    }

    public func focus(_ id: Int, in map: ScreenMap) async -> Bool {
        await run(false) { cancel in
            guard let h = self.live(id, map.seq), !cancel.isSet else { return false }
            return h.node.focus(timeout: Self.actionTimeout)
        }
    }

    public func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool {
        await run(false) { cancel in
            guard let h = self.live(id, map.seq), !h.element.secure, h.element.enabled, !cancel.isSet else { return false }
            if h.element.role == "slider" {
                guard let range = h.node.range(timeout: Self.readBudget), let n = sliderValue(text, in: range), !cancel.isSet else { return false }
                return h.node.setNumber(n, timeout: Self.actionTimeout)
            }
            guard h.element.role == "field", h.node.setValue(text, timeout: Self.actionTimeout) else { return false }
            return h.node.value(timeout: Self.actionTimeout) == text
        }
    }

    public func element(at point: CGPoint) async -> UIElement? {
        await run(nil) { _ in
            guard self.system.isTrusted(), let hit = self.system.node(at: point) else { return nil }
            // A nameless control still tells which app and window would get the click.
            var found = (self.system.isOurs(hit) ? nil : self.control(from: hit)) ?? UIElement(id: 0, role: "other", label: "", frame: .zero)
            found.place = self.system.place(of: hit, timeout: Self.readBudget)
            return found.role == "other" && found.label.isEmpty && found.place == nil ? nil : found
        }
    }

    /// The nearest thing at or above the node that can be pressed.
    private func control(from hit: any AXNode) -> UIElement? {
        var node = hit
        for _ in 0..<10 {
            guard let read = node.read(timeout: Self.readBudget) else { break }
            if isActionable(shortRole(read)) { return reread(node, clip: nil) }
            guard let parent = read.parent else { break }
            node = parent
        }
        return reread(hit, clip: nil) ?? named(hit)
    }

    public func front() async -> Front? {
        await run(nil, on: frontQueue) { _ in self.readFront() }
    }

    private func readFront() -> Front? {
        guard system.isTrusted(), let app = system.frontmost() else { return nil }
        if app.isOurs { return Front(appName: app.name, bundleID: app.bundleID, windowTitle: "", focused: nil) }
        var walker = Walker(deadline: Mono.now + Self.frontBudget, limits: limits)
        askForTree(app, timeout: walker.timeout)
        guard let t = walker.timeout, let parts = app.root.readApp(timeout: t) else {
            forgetTree(app.pid)
            return nil
        }
        var title = "", host: String?, usual: UIElement?
        if let window = parts.focusedWindow ?? parts.mainWindow {
            guard let t = walker.timeout, let read = window.read(timeout: t) else { return nil }
            title = clean(read.title)
            // Empty for a page that belongs to no site, such as about:blank: its title still means nothing.
            if app.isWeb, let t = walker.timeout, let address = window.document(timeout: t), !address.isEmpty { host = URL(string: address)?.host()?.lowercased() ?? "" }
            if let t = walker.timeout, let button = window.defaultButton(timeout: t) { usual = reread(button, clip: nil) }
        }
        var focused: UIElement?, letters: Front.Letters?
        if let node = parts.focusedElement {
            guard let element = walker.focusedControl(node, isWeb: app.isWeb) else { return nil }
            focused = element
            // An empty field and one that does not tell what is in it have the same value. Only this tells them apart.
            if element.role == "field", !element.secure, let t = walker.timeout { letters = node.letters(timeout: t) }
        }
        var front = Front(appName: app.name, bundleID: app.bundleID, windowTitle: title, focused: focused, defaultButton: usual)
        front.letters = letters; front.pageHost = host
        return front
    }

    // MARK: asking for the tree

    /// Once per process: Chromium and Electron build their tree only when asked.
    private func askForTree(_ app: FrontApp, timeout: Double?) {
        askedLock.lock()
        let first = timeout != nil && asked.insert(app.pid).inserted
        askedLock.unlock()
        guard first, let timeout else { return }
        if !app.root.enable("AXManualAccessibility", timeout: timeout), app.isWeb {
            _ = app.root.enable("AXEnhancedUserInterface", timeout: timeout)
        }
    }

    /// The app did not answer, so ask again next time.
    private func forgetTree(_ pid: Int32) {
        askedLock.lock(); asked.remove(pid); askedLock.unlock()
    }

    // MARK: on the queue

    /// Reads one control the same way a snapshot does, so that labels are comparable.
    private func reread(_ node: any AXNode, clip: CGRect?) -> UIElement? {
        var walker = Walker(deadline: Mono.now + Self.readBudget, limits: limits)
        walker.add(node, layer: .window, clip: clip)
        walker.run()
        guard let first = walker.entries.first, first.node.identity == node.identity else { return nil }
        return first.element(id: 0)
    }

    /// A control of a kind that is not listed, such as the Trash in the Dock. nil without a short name: that is content, or unknown.
    private func named(_ node: any AXNode) -> UIElement? {
        guard let read = node.read(timeout: Self.readBudget), shortRole(read).isEmpty else { return nil }
        let label = cut(clean(read.title).isEmpty ? read.description : read.title)
        guard (1...4).contains(label.split(separator: " ").count) else { return nil }
        return UIElement(id: 0, role: "other", label: label, frame: read.frame ?? .zero)
    }

    /// The handle with its element re-read, or nil when it is dead or is now something else.
    private func live(_ id: Int, _ seq: UInt64) -> Handle? {
        guard var h = handles[seq]?[id], var now = reread(h.node, clip: h.clip),
              now.role == h.element.role, now.label == h.element.label else { return nil }
        now.id = id; used = seq
        // Once a secret, always a secret for this handle.
        if h.element.secure { now.secure = true; now.value = nil }
        h.element = now
        return h
    }

    private func build(start: Double, budgetMs: Int, cancel: Flag) throws -> ScreenMap {
        guard system.isTrusted() else { throw AXMapError.notTrusted }
        guard let app = system.frontmost() else { throw AXMapError.noFrontApp }
        if app.isOurs {
            seq += 1
            return ScreenMap(seq: seq, time: Mono.now, appName: app.name, bundleID: app.bundleID, pid: app.pid, windowTitle: "",
                             windowFrame: .zero, elements: [], complete: true, ms: Mono.ms(since: start))
        }
        // A few milliseconds are kept back for sorting what was found.
        var walker = Walker(deadline: start + Double(max(budgetMs - 3, 1)) / 1000, limits: limits)
        walker.cancelled = { cancel.isSet }

        askForTree(app, timeout: walker.timeout)

        var window: AXRead?
        let parts = walker.timeout.flatMap { app.root.readApp(timeout: $0) }
        if parts == nil { forgetTree(app.pid) }
        if let parts {
            let main = parts.focusedWindow ?? parts.mainWindow ?? parts.windows.first
            for child in parts.children {
                if let t = walker.timeout, child.read(timeout: t)?.role == "AXMenu" { walker.add(child, layer: .menu, clip: nil) }
            }
            for other in parts.windows where other.identity != main?.identity {
                guard let t = walker.timeout, let r = other.read(timeout: t) else { continue }
                if r.modal || r.subrole == "AXDialog" || r.subrole == "AXSystemDialog" {
                    walker.add(other, layer: .dialog, clip: nil)
                }
            }
            if let bar = parts.menuBar, let t = walker.timeout, let r = bar.read(timeout: t) {
                for item in r.children {
                    guard let t = walker.timeout, let i = item.read(timeout: t) else { break }
                    if i.selected { i.children.forEach { walker.add($0, layer: .menu, clip: nil) } }
                    // Read directly: the titles are few and must not wait behind a large window.
                    walker.add(item, layer: .menuBar, clip: nil)
                }
            }
            if let main {
                window = walker.timeout.flatMap { main.read(timeout: $0) }
                // Without its title nobody can tell whether the window is private.
                if let window { walker.add(main, layer: .window, clip: window.frame) }
            }
        }
        walker.run()
        if cancel.isSet { throw CancellationError() }

        let kept = arrange(walker.entries, limit: limits.elements)
        let droppedControls = walker.entries.filter { isActionable($0.role) }.count > kept.filter { isActionable($0.role) }.count
        let webPending = walker.emptyWebAreas > 0 || (app.isWeb && walker.webAreas == 0)
        // An app that draws its own controls, such as Blender, shows us nothing but the buttons of its window.
        let drawsItself = !walker.entries.contains { $0.layer != .menuBar && $0.windowButton == nil && isActionable($0.role) }
        let complete = walker.complete && window != nil && !webPending && !droppedControls && !drawsItself

        seq += 1
        var elements: [UIElement] = []
        var map: [Int: Handle] = [:]
        for (i, entry) in kept.enumerated() {
            let element = entry.element(id: i + 1)
            elements.append(element)
            map[i + 1] = Handle(node: entry.node, element: element, clip: entry.clip)
        }
        handles[seq] = map
        // Before each action the screen is looked at again, while the action still speaks of the picture that the brain saw.
        handles = handles.filter { $0.key + 2 > seq || $0.key == used }

        var out = ScreenMap(seq: seq, time: start, appName: app.name, bundleID: app.bundleID, pid: app.pid,
                            windowTitle: clean(window?.title ?? ""), windowFrame: window?.frame ?? .zero,
                            elements: elements, complete: complete, ms: Mono.ms(since: start))
        out.isWeb = app.isWeb || walker.webAreas > 0
        return out
    }

    // MARK: leaving the caller's thread

    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var set = false
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return set }
        func raise() { lock.lock(); set = true; lock.unlock() }
    }

    private final class Once<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        private var early: T?
        private var done = false
        func install(_ c: CheckedContinuation<T, Never>) {
            lock.lock()
            let value = early
            if value == nil { continuation = c }
            lock.unlock()
            if let value { c.resume(returning: value) }
        }
        func finish(_ value: T) {
            lock.lock()
            if done { lock.unlock(); return }
            done = true
            let c = continuation
            continuation = nil
            if c == nil { early = value }
            lock.unlock()
            c?.resume(returning: value)
        }
    }

    /// Runs on the map queue. Cancellation answers at once; the queued work then sees the flag and does nothing.
    private func run<T>(_ fallback: T, on target: DispatchQueue? = nil, _ work: @escaping (Flag) -> T) async -> T {
        let flag = Flag()
        let once = Once<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                once.install(c)
                (target ?? queue).async {
                    if !flag.isSet { once.finish(work(flag)) }
                }
            }
        } onCancel: {
            flag.raise()
            once.finish(fallback)
        }
    }
}
