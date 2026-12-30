#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
@testable import HandsLoop

final class Box<T>: @unchecked Sendable {
    private let l = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { l.withLock { v } } set { l.withLock { v = newValue } } }
    func with<R>(_ f: (inout T) -> R) -> R { l.withLock { f(&v) } }
}

/// 100 by 100 pixels, black where nothing is painted. The last rectangle lies on top.
func picture(_ painted: [(CGRect, white: Bool)] = []) -> Picture {
    #if canImport(CoreGraphics)
    let c = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for (r, white) in painted { c.setFillColor(CGColor(gray: white ? 1 : 0, alpha: 1)); c.fill(r) }
    return c.makeImage()!
    #else
    var p = [UInt8](repeating: 0, count: 40_000)
    for (r, white) in painted { for y in Int(r.minY)..<Int(r.maxY) { for i in (y * 100 + Int(r.minX)) * 4..<(y * 100 + Int(r.maxX)) * 4 { p[i] = white ? 255 : 0 } } }
    return Picture(width: 100, height: 100, pixels: p)
    #endif
}
let blank = picture()

final class FakeEyes: ScreenSource, @unchecked Sendable {
    let out = Broadcast<ScreenFrame>(), startDelay = Box(Duration.zero), stopDelay = Box(Duration.zero)
    let on = Box(false), problem = Box<String?>(nil), image = Box(blank), seq = Box<UInt64>(1), blind = Box(false)
    func frame() -> ScreenFrame { ScreenFrame(seq: seq.value, time: Mono.now, image: image.value, bounds: CGRect(x: 0, y: 0, width: 100, height: 100)) }
    func start() async throws {
        try? await Task.sleep(for: startDelay.value)
        if let p = problem.value { throw Said(p) }
        on.value = true
    }
    func stop() async { try? await Task.sleep(for: stopDelay.value); on.value = false }
    func latest() -> ScreenFrame? { blind.value ? nil : frame() }
    func frames() -> AsyncStream<ScreenFrame> { out.stream() }
    func settled(after: Double, quietMs: Int, timeoutMs: Int) async -> ScreenFrame? { frame() }
    /// The lines of whatever is asked for, and where they were looked for.
    let seen = Box<[[CGPoint]]>([]), asked = Box<[CGRect]>([])
    func lines(in area: CGRect, pen: CGFloat?) async -> [[CGPoint]] { asked.with { $0.append(area) }; pens.with { $0.append(pen) }; return seen.value }
    let pens = Box<[CGFloat?]>([]), page = Box<(CGRect) -> CGFloat?>({ _ in nil })
    func ink(in area: CGRect) async -> CGFloat? { page.value(area) }
    let empty = Box<CGRect?>(nil)
    func emptyPage(around box: CGRect) async -> CGRect? { empty.value }
}

final class FakeMap: MapSource, @unchecked Sendable {
    let elements = Box([UIElement(id: 1, role: "button", label: "Save", frame: CGRect(x: 0, y: 0, width: 10, height: 10)),
                        UIElement(id: 2, role: "button", label: "Send", frame: CGRect(x: 20, y: 0, width: 10, height: 10)),
                        UIElement(id: 3, role: "field", label: "Name", frame: CGRect(x: 40, y: 0, width: 10, height: 10))])
    /// The numbers of the window in front and of the one that every point lies in.
    let window = Box<Int?>(nil), under = Box<Int?>(nil)
    let noFocus = Box(false), app = Box("Notes"), bundle = Box("app.notes"), title = Box("Doc"), host = Box<String?>(nil), focus = Box<UIElement?>(nil), letters = Box<Front.Letters?>(nil), frontDelay = Box(Duration.zero), silent = Box(0)
    /// A focus that the app reports only from this time on.
    let nextFocus = Box<(at: Double, element: UIElement)?>(nil)
    /// How long the window takes to be read, and how often it was.
    let reading = Box(Duration.zero), reads = Box(0), whole = Box(true)
    /// A slow window: the list is only whole when it may take this long.
    let needsMs = Box(0)
    func snapshot(budgetMs: Int) async throws -> ScreenMap {
        reads.with { $0 += 1 }
        if reading.value > .zero { try await Task.sleep(for: reading.value) }
        var m = map()
        if budgetMs < needsMs.value { m.complete = false }
        return m
    }
    /// Only pages get a second click.
    let isWeb = Box(true)
    private func map() -> ScreenMap {
        var m = ScreenMap(seq: 1, time: Mono.now, appName: app.value, bundleID: bundle.value, pid: 1, windowTitle: title.value, windowFrame: .zero, elements: elements.value, complete: whole.value, ms: 0)
        m.isWeb = isWeb.value; m.window = window.value
        return m
    }
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? { elements.value.first { $0.id == id } }
    func press(_ id: Int, in map: ScreenMap) async -> Bool { true }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { true }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool { true }
    func element(at point: CGPoint) async -> UIElement? {
        var e = elements.value.first { $0.frame.contains(point) }
        e?.window = under.value ?? window.value
        return e
    }
    func front() async -> Front? {
        if frontDelay.value > .zero { try? await Task.sleep(for: frontDelay.value) }
        if silent.with({ $0 -= 1; return $0 >= 0 }) { return nil }
        if let n = nextFocus.value, Mono.now >= n.at { focus.value = n.element }
        var f = Front(appName: app.value, bundleID: bundle.value, windowTitle: title.value, focused: noFocus.value ? nil : focus.value ?? elements.value.last)
        f.letters = letters.value; f.pageHost = host.value; f.window = window.value
        return f
    }
}

final class FakeMotor: Motor, @unchecked Sendable {
    let did = Box<[Action]>([]), halted = Box(true), delay: Duration, forbidden = Box<String?>(nil)
    func check() throws { if let s = forbidden.value { throw Said(s) } }
    let after = Box<@Sendable (Action) -> Void>({ _ in })
    /// It is done, and still ends with an error.
    let breaks = Box<Action?>(nil)
    /// It says by which way it acted, as the real one does: a numbered control is pressed through Accessibility.
    let tellsRoute = Box(false)
    init(delay: Duration = .zero) { self.delay = delay }
    /// The windows that it was told to press in. Before each press comes `slips`, which says what is there by then.
    let windows = Box<[Int?]>([]), slips = Box<(@Sendable (Action) -> Int?)?>(nil)
    /// What of the next text is written when the window changes in the middle of it.
    let cut = Box<String?>(nil)
    func perform(_ a: Action, map: ScreenMap?, window: Int?) async -> ActionResult {
        windows.with { $0.append(window) }
        if let now = slips.value?(a), now != window { return ActionResult(.moved) }
        if let part = cut.with({ let c = $0; $0 = nil; return c }) {
            after.value(.type(part))
            var r = ActionResult(.failed("The window changed after \(part.count) letters.")); r.written = part
            return r
        }
        return await perform(a, map: map)
    }
    func perform(_ a: Action, map: ScreenMap?) async -> ActionResult {
        if halted.value || Task.isCancelled { return ActionResult(.cancelled) }
        if delay > .zero { try? await Task.sleep(for: delay) }
        if halted.value || Task.isCancelled { return ActionResult(.cancelled) }
        did.with { $0.append(a) }
        after.value(a)
        var route = tellsRoute.value ? "event" : ""
        if tellsRoute.value, case .click(.element, .left, 1) = a { route = "ax" }
        return ActionResult(a == breaks.value ? .failed("cut short") : .ok, route: route)
    }
    func halt() { halted.value = true }
    func resume() { halted.value = false }
}

final class FakePerson: UserInputSource, @unchecked Sendable {
    let out = Broadcast<UserInputEvent>(), on = Box(false), problem = Box<String?>(nil)
    func start() throws { if let p = problem.value { throw Said(p) }; on.value = true }
    func stop() { on.value = false }
    func events() -> AsyncStream<UserInputEvent> { out.stream() }
}

/// An error with a sentence for the person, and one without.
struct Said: LocalizedError, Equatable { let errorDescription: String?; init(_ d: String) { errorDescription = d } }
struct Oops: Error, CustomStringConvertible { let description: String; init(_ d: String) { description = d } }

final class FakeEars: Ears, @unchecked Sendable {
    let out = Broadcast<EarEvent>()
    let on = Box(false)
    private let n = Box(0)
    /// How long the speech model loads, and what goes wrong then.
    let loading = Box(0), problem = Box<String?>(nil), said = Box<String?>(nil)
    /// Like a real load, which cannot be interrupted everywhere.
    let stubborn = Box(false)
    /// How long the microphone takes to open. As with the real one, a stop before that has nothing to close yet, and it opens all the same.
    let device = Box(0)
    private let begun = Box(false)
    func start() async throws {
        begun.value = true
        // Real ears count from the beginning each time.
        n.value = 0
        await sleep(device.value)
        on.value = true
        do {
            if stubborn.value { await sleep(loading.value) } else { try await Task.sleep(for: .milliseconds(loading.value)) }
            if let p = problem.value { throw Oops(p) }
            if let p = said.value { throw Said(p) }
            if !begun.value { throw CancellationError() }
        } catch { await stop(); throw error }
    }
    func stop() async { if begun.with({ b in defer { b = false }; return b }) { on.value = false } }
    private func sleep(_ ms: Int) async { if ms > 0 { await Task { try? await Task.sleep(for: .milliseconds(ms)) }.value } }
    func events() -> AsyncStream<EarEvent> { out.stream() }
    func begin(at time: Double = Mono.now) -> Int { let u = n.with { $0 += 1; return $0 }; out.send(.speechStarted(utterance: u, time: time)); return u }
    func partial(_ u: Int, _ t: String, quiet: Double = 0.2) { let now = Mono.now; out.send(.partial(Heard(utterance: u, text: t, speechEnd: now - quiet, time: now))) }
    func final(_ u: Int, _ t: String, isFaint: Bool = false) { let now = Mono.now; out.send(.final(Heard(utterance: u, text: t, speechEnd: now - 0.5, time: now, isFaint: isFaint))) }
    func say(_ t: String, isFaint: Bool = false) { let u = begin(); final(u, t, isFaint: isFaint) }
    /// With a voice that was there for only so many seconds.
    func say(_ t: String, for seconds: Double) {
        let now = Mono.now, u = begin(at: now - seconds - 0.5)
        out.send(.final(Heard(utterance: u, text: t, speechEnd: now - 0.5, time: now)))
    }
}

/// Answers each request from a script. The last answer repeats.
final class FakeBrain: Brain, @unchecked Sendable {
    let name = "fake"
    let script: [[BrainEvent]], first: Duration, gap: Duration
    /// What was asked about talk, and the answer to it.
    let judged = Box<[(words: String, after: String)]>([]), forUs = Box(false), judging = Box(Duration.milliseconds(10)), judgeFails = Box(false)
    /// The words that were for us, when only some were, and how long some of them take.
    let mine = Box<Set<String>?>(nil), judgeTimes = Box<[String: Duration]>([:])
    /// What it still judges.
    let inLine = Box<[String]>([])
    /// "prepare", "act", "rest", "close", in their order.
    let watch = Box<[String]>([])
    func prepare() { watch.with { $0.append("prepare") } }
    func rest() { watch.with { $0.append("rest") } }
    func close() { watch.with { $0.append("close") } }
    let requests = Box<[BrainRequest]>([]), cancelled = Box(0), verdict = Box(Verdict.success)
    /// Looks at the result, how long one takes, and what goes wrong with it or with a request.
    let checks = Box(0), checking = Box(Duration.zero), checkFails = Box<(any Error)?>(nil), actFails = Box<(any Error)?>(nil)
    init(_ script: [[BrainEvent]], first: Duration = .milliseconds(10), gap: Duration = .milliseconds(5)) { self.script = script; self.first = first; self.gap = gap }
    convenience init(_ actions: [Action]..., first: Duration = .milliseconds(10), gap: Duration = .milliseconds(5)) {
        self.init(actions.map { $0.map { .action($0) } }, first: first, gap: gap)
    }
    func act(_ r: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        watch.with { $0.append("act") }
        let i = requests.with { $0.append(r); return $0.count - 1 }
        let events = script[min(i, script.count - 1)]
        return AsyncThrowingStream { c in
            let t = Task {
                try? await Task.sleep(for: self.first)
                for e in events { if Task.isCancelled { break }; c.yield(e); try? await Task.sleep(for: self.gap) }
                if Task.isCancelled { self.cancelled.with { $0 += 1 } }
                c.finish(throwing: self.actFails.value)
            }
            c.onTermination = { _ in t.cancel() }
        }
    }
    func check(_ r: BrainRequest) async throws -> Verdict {
        checks.with { $0 += 1 }
        if checking.value > .zero { try await Task.sleep(for: checking.value) }
        if let e = checkFails.value { throw e }
        return verdict.value
    }
    func meant(_ words: String, after: String) async throws -> Bool {
        judged.with { $0.append((words, after)) }
        inLine.with { $0.append(words) }
        defer { inLine.with { l in l.firstIndex(of: words).map { _ = l.remove(at: $0) } } }
        try await Task.sleep(for: judgeTimes.value[words] ?? judging.value)
        if judgeFails.value { throw URLError(.notConnectedToInternet) }
        return mine.value.map { $0.contains(words) } ?? forUs.value
    }
    func warm() async {}
}

/// Words that begin with "she" could be talk between people.
struct FakeReflex: Reflex {
    func apps(in text: String) -> [String] { ["Notes", "TextEdit"].filter(text.contains) }
    func named(in text: String) -> [NamedApp] {
        apps(in: text).map { app in
            let later = text.range(of: " and ").map { $0.lowerBound < text.range(of: app)!.lowerBound } ?? false
            return NamedApp(app, isLater: later, isOpened: text.contains("open " + app))
        }
    }
    func address(_ text: String) -> Address { text == "hmm" ? .noise : text.hasPrefix("she") || text.hasPrefix("one moment she") ? .unsure : .request }
    func isForComputer(_ text: String, isFinal: Bool) -> Bool { text.contains("bigger") || (isFinal && ["send it", "close this app", "add a title"].contains(text)) }
    func urgentStop(_ text: String, isFinal: Bool) -> Bool { text == "weight stop" || text.hasPrefix("please stop") || (isFinal && (text == "stock" || text.hasPrefix("stop, "))) }
    func pausing(_ text: String) -> Pausing? { text.hasPrefix("pause, I need") ? .busy : text.hasPrefix("pause, not") ? .remark : nil }
    func holding(_ text: String) -> Holding? {
        (text.hasPrefix("wait") && text.count > 5) || text.hasPrefix("one moment ") ? Holding(.pause, closesAtHome: text.contains("window")) : text.hasPrefix("no! ") ? Holding(.no, closesAtHome: text.contains("window")) : nil
    }
    func wish(behindStop text: String) -> String? { text.hasPrefix("stop, ") ? String(text.dropFirst(6)) : text == "stop the music" ? text : nil }
    func answer(_ text: String, to question: String) -> Answer {
        switch text {
        case "yes", "yes, send": .yes
        case "close it": question.hasPrefix("Close") ? .yes : .other
        case "no", "leave it": .no
        case let t where t.hasPrefix("ok"): .unclear
        default: .other
        }
    }
    func reach(ofClosing text: String, named: Bool) -> Closing.Reach {
        let isPart = text.contains("tab") || text.contains("window")
        return text.contains("app") || (named && !isPart) ? .app : text.contains("tab") ? (text.contains("all") ? .tabs : .tab) : text.contains("all") ? .windows : .window
    }
    func closes(_ text: String) -> Bool { ["close", "quit", "shut"].contains(where: text.contains) }
    func phrase(for question: String) -> String { question.contains("Send") ? "yes, send" : question.hasPrefix("Close") ? "yes, close" : "yes" }
    func match(_ text: String, isFinal: Bool, map: ScreenMap?) -> ReflexResult {
        switch text.lowercased() {
        case "stop": return .control(.stop)
        case "stop listening": return isFinal ? .control(.sleep) : .none
        case "pause", "one moment", "one moment please": return .control(.pause)
        case "continue": return .control(.resume)
        case "yes": return .control(.yes)
        case "no": return .control(.no)
        case "undo": return .control(.undo)
        case "remember that": return isFinal ? .control(.remember) : .none
        case "forget that": return isFinal ? .control(.forget) : .none
        case "scroll down": return isFinal ? .act([.scroll(.down, amount: 3, at: nil)]) : .none
        case "scroll up": let up = [Action.scroll(.up, amount: 3, at: nil)]; return isFinal ? .act(up) : .prepare(up)
        case "zoom in": return isFinal ? .act([.key("cmd+=")]) : .none
        case "open mail": return isFinal ? .act([.openApp("Mail")]) : .prepare([.openApp("Mail")])
        case let t where t.hasPrefix("open mail and"): return .prepare([.openApp("Mail")])
        case "open textedit": return isFinal ? .none : .prepare([.openApp("TextEdit")])
        case let t where t.hasPrefix("open textedit and") || t.hasPrefix("textedit open panni"): return .prepare([.openApp("TextEdit")])
        case "click save": if isFinal, let e = map?.elements.first(where: { $0.label == "Save" }) { return .act([.click(.element(e.id))]) }; return .none
        default: return .none
        }
    }
}

struct FakeGate: Gate {
    /// What the loop told the gate, action by action.
    let seen = Box<[(action: Action, context: GateContext)]>([])
    /// Typing is only allowed when the goal has this word.
    let needs = Box<String?>(nil)
    func review(_ a: Action, _ c: GateContext) -> GateDecision {
        seen.with { $0.append((a, c)) }
        // The wish "shut it" is one to close something.
        if Closing.by(a, on: c.element) != nil, !c.goal.contains("shut") { return .confirm(question: "Close this window of \(c.appName)?") }
        if let name = c.element?.label, ["Send", "Remove line", "Delete"].contains(name) || c.goal.contains("ask me") { return .confirm(question: "Press \"\(name)\" in \(c.appName)?") }
        if c.element?.label == "Invite", !c.goal.contains("invite") { return .confirm(question: "Press \"Invite\" in \(c.appName)?") }
        if a == .key("return"), c.focused?.role == "menuitem", c.focused?.label == "" { return .confirm(question: "Click in \(c.appName)?") }
        if a == .key("return"), c.focused?.label == "Send" { return .confirm(question: "Press \"Send\" in \(c.appName)?") }
        if case .type(let s) = a, s.contains("4111") { return .block(reason: "card number") }
        if case .type(let s) = a, BlenderCode.read(s) != nil, c.bundleID == BlenderCode.bundleID, c.askedIn != c.bundleID { return .confirm(question: "Run code?") }
        if BlenderCode.Typed.couldPaste(a, after: c.typed ?? "") { return .confirm(question: "Paste in \(c.appName)?") }
        if let n = c.replaces { return .confirm(question: "Replace \(n)?") }
        if case .type = a, let word = needs.value, !c.goal.contains(word) { return .confirm(question: "Type this?") }
        return .allow
    }
    func mayLook(bundleID: String, windowTitle: String) -> Bool { bundleID != "app.secrets" }
}

struct Rig {
    let eyes = FakeEyes(), map = FakeMap(), motor: FakeMotor, person = FakePerson(), ears = FakeEars(), brain: FakeBrain, gate = FakeGate(), loop: HandsLoop
    init(_ brain: FakeBrain, motorDelay: Duration = .zero, deaf: Bool = false, started: Bool = true, jobs: (any JobStore)? = nil, _ tune: (inout LoopConfig) -> Void = { _ in }) async {
        FineTimer.start()
        self.brain = brain; motor = FakeMotor(delay: motorDelay)
        var c = LoopConfig(); c.takeoverGrace = 0.05; c.copies = { 0 }; tune(&c)
        var parts = Parts(eyes: eyes, map: map, motor: motor, person: person, ears: ears, brain: brain, reflex: FakeReflex(), gate: gate)
        parts.jobs = jobs
        loop = HandsLoop(parts: parts, config: c)
        if started { await loop.start(deaf: deaf) }
    }
    var now: SessionSnapshot { loop.state }
    @discardableResult func until(_ ms: Int = 2000, _ f: () -> Bool) async -> Bool {
        // How long to wait before giving up, not how fast it has to be: hundreds of tests share the computer, and Windows wakes them later.
        #if os(Windows)
        let end = Mono.now + Double(ms) / 1000 * 4
        #else
        let end = Mono.now + Double(ms) / 1000
        #endif
        while Mono.now < end { if f() { return true }; try? await Task.sleep(for: .milliseconds(2)) }
        return f()
    }
    func rest(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    var idle: Bool { now.phase == .idle }
}
