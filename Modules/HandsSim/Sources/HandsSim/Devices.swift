#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

public struct SimMapOptions: Sendable {
    public var delayMs: Double
    /// The app exposes no tree at all.
    public var noTree: Bool
    /// Only this many controls come back and the map says it is incomplete.
    public var limit: Int?
    /// Ids are renumbered on every snapshot, and an older map can no longer be used.
    public var staleIDs: Bool
    public init(delayMs: Double = 15, noTree: Bool = false, limit: Int? = nil, staleIDs: Bool = false) {
        self.delayMs = delayMs; self.noTree = noTree; self.limit = limit; self.staleIDs = staleIDs
    }
}

public final class SimMap: MapSource, @unchecked Sendable {
    private let world: SimWorld
    private let options: SimMapOptions
    private let lock = NSLock()
    private var seq: UInt64 = 0
    private var keys: [UInt64: [Int: String]] = [:]

    public init(world: SimWorld, options: SimMapOptions = SimMapOptions()) { self.world = world; self.options = options }

    private func element(_ c: SimControl, id: Int, state: SimState) -> UIElement {
        UIElement(id: id, role: c.role == "list" ? "other" : c.role, label: c.label,
                  value: c.secure ? nil : (c.value.map { String($0.prefix(80)) }), frame: c.frame,
                  enabled: c.enabled, focused: state.focus == c.key, secure: c.secure)
    }

    public func snapshot(budgetMs: Int) async throws -> ScreenMap {
        let start = Mono.now
        let delay = world.clock.seconds(options.delayMs)
        let budget = Double(budgetMs) / 1000
        try await Task.sleep(for: .seconds(min(delay, budget)))
        world.update { if $0.mappedAt == nil { $0.mappedAt = Mono.now } }
        let state = world.state
        var controls = options.noTree || !world.app.tree ? [] : world.controls().filter { !$0.canvas }
        var complete = !options.noTree && world.app.tree && !world.isLoading() && delay <= budget
        if delay > budget { controls = Array(controls.prefix(controls.count / 2)) }
        if let limit = options.limit, controls.count > limit { controls = Array(controls.prefix(limit)); complete = false }
        let (number, elements) = lock.withLock {
            seq += 1
            let base = options.staleIDs ? Int(seq) * 1000 : 0
            var table: [Int: String] = [:]
            let elements = controls.enumerated().map { i, c in
                table[base + i + 1] = c.key
                return element(c, id: base + i + 1, state: state)
            }
            keys[seq] = table
            if seq > 16 { keys[seq - 16] = nil }
            return (seq, elements)
        }
        var map = ScreenMap(seq: number, time: Mono.now, appName: world.app.name, bundleID: world.app.bundleID, pid: 4242,
                            windowTitle: world.app.name, windowFrame: SimWorld.window, elements: elements,
                            complete: complete, ms: Mono.ms(since: start))
        map.isWeb = world.app.isWeb
        return map
    }

    public func key(of id: Int, in map: ScreenMap) -> String? {
        lock.withLock { options.staleIDs && map.seq != seq ? nil : keys[map.seq]?[id] }
    }

    public func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? {
        guard let key = key(of: id, in: map), let c = world.control(key), !c.canvas else { return nil }
        return element(c, id: id, state: world.state)
    }
    public func press(_ id: Int, in map: ScreenMap) async -> Bool { key(of: id, in: map).map(world.press) ?? false }
    public func focus(_ id: Int, in map: ScreenMap) async -> Bool { key(of: id, in: map).map(world.focus) ?? false }
    public func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool {
        key(of: id, in: map).map { world.setValue($0, text) } ?? false
    }
    /// Always the world as it is now, never what an earlier snapshot saw.
    public func front() async -> Front? {
        let app = world.app, state = world.state
        let focused = options.noTree || !app.tree ? nil : world.controls().first { $0.key == state.focus && !$0.canvas }
        var front = Front(appName: app.name, bundleID: app.bundleID, windowTitle: app.name, focused: focused.map { element($0, id: 0, state: state) })
        if let focused, focused.role == "field", !focused.secure { front.letters = Front.Letters(all: state.value(focused.key).count, selected: 0) }
        return front
    }
    public func element(at point: CGPoint) async -> UIElement? {
        guard let c = world.hit(point), !c.canvas else { return nil }
        return element(c, id: 0, state: world.state)
    }
}

public final class SimMotor: Motor, @unchecked Sendable {
    private let world: SimWorld
    private let map: SimMap
    private let lock = NSLock()
    private var halted = false
    private static let pressable: Set<String> = ["button", "checkbox", "tab", "row", "link", "menuitem", "menu", "popup"]

    public init(world: SimWorld, map: SimMap) { self.world = world; self.map = map }

    public func halt() { lock.lock(); halted = true; lock.unlock() }
    public func resume() { lock.lock(); halted = false; lock.unlock() }
    private var stopped: Bool { lock.lock(); defer { lock.unlock() }; return halted || Task.isCancelled }

    /// False when stopped while waiting.
    private func pause(_ ms: Double) async -> Bool {
        let end = Mono.now + world.clock.seconds(ms)
        while !stopped {
            let left = end - Mono.now
            if left <= 0 { return true }
            try? await Task.sleep(for: .seconds(min(left, 0.004)))
        }
        return false
    }

    private struct Spot { var point: CGPoint; var key: String?; var role: String; var frame = CGRect.zero }
    private func resolve(_ target: Target, _ screen: ScreenMap?) async -> Spot? {
        switch target {
        case .point(let p): return Spot(point: p, key: nil, role: "")
        case .element(let id):
            guard let screen, let old = screen.element(id), let live = await map.refresh(id, in: screen),
                  live.role == old.role, live.label == old.label else { return nil }
            return Spot(point: live.center, key: map.key(of: id, in: screen), role: live.role, frame: live.frame)
        }
    }

    public func perform(_ action: Action, map screen: ScreenMap?) async -> ActionResult {
        let start = Mono.now
        func done(_ outcome: ActionResult.Outcome, _ point: CGPoint? = nil, _ route: String = "event") -> ActionResult {
            ActionResult(outcome, point: point, ms: Mono.ms(since: start), route: route)
        }
        if stopped { return done(.cancelled) }
        switch action {
        case .click(let target, let button, let count):
            guard let spot = await resolve(target, screen) else { return done(.stale) }
            guard await pause(12) else { return done(.cancelled) }
            if let key = spot.key, button == .left, count == 1, Self.pressable.contains(spot.role) {
                return world.press(key) ? done(.ok, spot.point, "ax") : done(.failed("cannot press"), spot.point, "ax")
            }
            for _ in 0..<max(count, 1) { world.click(spot.point, kind: button == .right ? "right-click" : "click") }
            return done(.ok, spot.point)
        case .hover(let target):
            guard let spot = await resolve(target, screen) else { return done(.stale) }
            guard await pause(12) else { return done(.cancelled) }
            world.hover(spot.point)
            return done(.ok, spot.point)
        case .drag(let from, let to):
            guard let a = await resolve(from, screen), let b = await resolve(to, screen) else { return done(.stale) }
            guard await pause(60) else { return done(.cancelled) }
            world.drag(from: a.point, to: b.point)
            return done(.ok, b.point)
        case .draw(let points):
            guard points.count > 1, let a = points.first, let b = points.last else { return done(.failed("a line needs two points")) }
            guard await pause(60) else { return done(.cancelled) }
            world.drag(from: a, to: b)
            return done(.ok, b)
        case .trace: return done(.failed("a picture is traced line by line"))
        case .scroll(let direction, let amount, let at):
            var point: CGPoint?
            if let at {
                guard let spot = await resolve(at, screen) else { return done(.stale) }
                point = spot.point
            }
            guard await pause(12) else { return done(.cancelled) }
            world.scroll(direction, amount: amount, at: point)
            return done(.ok, point)
        case .type(let text):
            return await typeOut(text) ? done(.ok) : done(.cancelled)
        case .fill(let target, let text):
            guard let spot = await resolve(target, screen) else { return done(.stale) }
            guard await pause(12) else { return done(.cancelled) }
            if spot.role == "slider" {
                guard let n = Double(text.trimmingCharacters(in: .init(charactersIn: " %"))), (0...100).contains(n) else { return done(.failed("a slider needs a number")) }
                let p = CGPoint(x: spot.frame.minX + spot.frame.width * n / 100, y: spot.frame.midY)
                world.click(p)
                return done(.ok, p, "ax")
            }
            if let key = spot.key { guard world.focus(key) else { return done(.failed("not a field"), spot.point) } }
            else { world.click(spot.point) }
            guard world.state.focus != nil else { return done(.failed("not a field"), spot.point) }
            world.key("cmd+a"); world.key("delete")
            return await typeOut(text) ? done(.ok, spot.point) : done(.cancelled, spot.point)
        case .key(let combo):
            guard await pause(8) else { return done(.cancelled) }
            world.key(combo)
            return done(.ok)
        case .openApp(let name), .focusWindow(let name):
            guard await pause(20) else { return done(.cancelled) }
            return world.openApp(name) ? done(.ok) : done(.failed("no such app"))
        case .openURL(let url):
            guard await pause(20) else { return done(.cancelled) }
            world.update { $0.values["url"] = url }
            return world.openApp("Safari") ? done(.ok) : done(.failed("no browser"))
        case .wait(let ms):
            return await pause(Double(ms)) ? done(.ok) : done(.cancelled)
        case .say, .ask, .done, .answer, .show, .ignore:
            return done(.ok)
        case .watch:
            return done(.failed("watch rules run in the loop"))
        }
    }

    private func typeOut(_ text: String) async -> Bool {
        for c in text {
            guard await pause(8) else { return false }
            world.type(c)
        }
        return true
    }
}

public final class SimPerson: UserInputSource, @unchecked Sendable {
    private let out = Broadcast<UserInputEvent>()
    public init() {}
    public func start() throws {}
    public func stop() { out.finish() }
    public func events() -> AsyncStream<UserInputEvent> { out.stream() }
    public func takeOver() { out.send(.tookOver) }
    public func touch(_ t: Touch) { out.send(.touched(t)) }
    public func escapeTwice() { out.send(.escapeTwice) }
}

public struct SimSpeech: Sendable {
    public var text: String
    /// What the ears believe after each word; the last one need not match `text`.
    public var partials: [String]
    public init(_ text: String, partials: [String]? = nil) {
        self.text = text
        let words = text.split(separator: " ")
        self.partials = partials ?? words.indices.map { words[0...$0].joined(separator: " ") }
    }
}

public final class SimEars: Ears, @unchecked Sendable {
    public static let wordMs = 320.0
    public static let endSilenceMs = 250.0
    private let clock: SimClock
    private let out = Broadcast<EarEvent>(keep: 256)
    private let lock = NSLock()
    private var count = 0
    /// Set to speak through real audio and real ears instead. Same return value as `say`.
    public var voice: (@Sendable (SimSpeech) async -> (speechEnd: Double, final: Double)?)?

    public init(clock: SimClock = SimClock()) { self.clock = clock }
    public func start() async throws { out.send(.ready) }
    public func stop() async { out.finish() }
    public func events() -> AsyncStream<EarEvent> { out.stream() }

    private func next() -> Int { lock.lock(); defer { lock.unlock() }; count += 1; return count }

    /// Speaks at human speed. Returns the time of the last word and of the final text; nil when cancelled.
    @discardableResult
    public func say(_ speech: SimSpeech) async -> (speechEnd: Double, final: Double)? {
        if let voice { return await voice(speech) }
        let id = next()
        out.send(.speechStarted(utterance: id, time: Mono.now))
        var end = Mono.now
        for partial in speech.partials {
            guard (try? await clock.sleep(Self.wordMs)) != nil else { return nil }
            end = Mono.now
            out.send(.partial(Heard(utterance: id, text: partial, speechEnd: end, time: end)))
        }
        guard (try? await clock.sleep(Self.endSilenceMs)) != nil else { return nil }
        let now = Mono.now
        out.send(.final(Heard(utterance: id, text: speech.text, speechEnd: end, time: now)))
        return (end, now)
    }
}

public final class SimSpeaker: Speaker, @unchecked Sendable {
    private let lock = NSLock()
    private var lines = 0
    public var count: Int { lock.lock(); defer { lock.unlock() }; return lines }
    public init() {}
    public func say(_ text: String) async { lock.withLock { lines += 1 } }
    public func stop() {}
}
