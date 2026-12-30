#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
@testable import HandsMotor

/// Records calls in order across all fakes.
final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ s: String) { lock.withLock { lines.append(s) } }
    var all: [String] { lock.withLock { lines } }
}

final class FakePoster: EventPoster, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [InputEvent] = []
    var log = Log()
    var secure = false
    var onPost: (@Sendable (InputEvent) -> Void)?
    var layout: [Character: KeyStroke] = ["a": .init(code: 0), "s": .init(code: 1), "v": .init(code: 9),
                                          "?": .init(code: 44, shift: true)]

    var events: [InputEvent] { lock.withLock { list } }
    func post(_ event: InputEvent) {
        lock.withLock { list.append(event) }
        log.add("post")
        onPost?(event)
    }
    /// The window that would get the events, which are counted from 1 on. Without it there are no numbers.
    var there: ((Int) -> Int)?
    /// Every group of events that was for one window, and whether it was sent.
    private(set) var groups: [(events: [InputEvent], window: Int?, sent: Bool)] = []
    /// How many letters of a text still go out when the window changes in the middle of it. The other side lets go of the last one.
    var cut = 0
    func post(_ events: [InputEvent], in window: Int?) -> @Sendable () async -> Landing {
        let fits = there.map { $0(groups.count + 1) == window } ?? true
        groups.append((events, window, fits))
        if fits { for e in events { post(e) }; return { .landed } }
        guard cut > 0, case .text(let s, let code, true)? = events.first?.kind else { return { .moved(letters: 0) } }
        for down in [true, false] { post(InputEvent(.text(String(s.prefix(cut)), code: code, down: down))) }
        return { [cut] in .moved(letters: cut) }
    }
    func secureInputActive() -> Bool { secure }
    var refusal: String?
    func pressingRefused() async -> String? { refusal }
    /// The points that are free of our own buttons right now, and every time that way was asked for.
    private(set) var ways: [[CGPoint]] = []
    private(set) var open = 0
    func makeWay(at points: [CGPoint]) async { lock.withLock { ways.append(points); open += 1 } }
    func closeWay() { lock.withLock { open -= 1 } }
    func halted() { log.add("halted") }
    func resumed(stops: Int) { log.add("resumed \(stops)") }
    func stroke(for character: Character, command: Bool) async -> KeyStroke? { layout[character] }
    var rewrites = false
    func rewritesTyping() async -> Bool { rewrites }

    var typed: String {
        events.compactMap { if case .text(let s, _, true) = $0.kind { s } else { nil } }.joined()
    }
    /// Everything pressed has been let go.
    var nothingHeld: Bool {
        var held: [InputEvent.Kind] = []
        for e in events {
            switch e.kind {
            case .down(let b, let c): held.append(.up(b, click: c))
            case .key(let c, true): held.append(.key(code: c, down: false))
            case .text(let s, let c, true): held.append(.text(s, code: c, down: false))
            case .up, .key(_, false), .text(_, _, false):
                if let i = held.lastIndex(of: e.kind) { held.remove(at: i) }
            default: break
            }
        }
        return held.isEmpty
    }
}

final class FakeMap: MapSource, @unchecked Sendable {
    var live: [Int: UIElement] = [:]
    var focus: UIElement?
    func front() async -> Front? { Front(appName: "", bundleID: "", windowTitle: "", focused: focus) }
    var pressWorks = false, setValueWorks = false, focusWorks = true
    var log = Log()

    func snapshot(budgetMs: Int) async throws -> ScreenMap { throw CancellationError() }
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? { log.add("refresh"); return live[id] }
    func press(_ id: Int, in map: ScreenMap) async -> Bool { log.add("press"); return pressWorks }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { log.add("focus"); return focusWorks }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool {
        log.add("setValue")
        if setValueWorks, live[id]?.role == "slider", !putsBack { live[id]?.value = text }
        return setValueWorks
    }
    /// A page that takes a slider's number and shows its own again.
    var putsBack = false
    func element(at point: CGPoint) async -> UIElement? { live.values.first { $0.frame.contains(point) } }
}

final class FakeApps: AppControl, @unchecked Sendable {
    var comesForward = true
    var front = false
    var activated = 0
    var opened: [URL] = []
    func findApp(_ name: String) -> AppRef? {
        name == "missing" ? nil : AppRef(name: name, url: URL(fileURLWithPath: "/x.app"))
    }
    func activate(_ app: AppRef) { activated += 1; if comesForward { front = true } }
    func isFrontmost(_ app: AppRef) -> Bool { front }
    func openURL(_ url: URL) -> Bool { opened.append(url); return true }
    func focusWindow(_ query: String) -> Bool { query == "notes" }
    func frontWindowFrame() -> CGRect? { CGRect(x: 100, y: 100, width: 200, height: 100) }
}

final class FakeClipboard: Clipboard, @unchecked Sendable {
    private let lock = NSLock()
    var content: [[String: Data]] = [["t": Data("mine".utf8)], ["u": Data("second".utf8)]]
    var count = 1
    var written: [String] = []
    var log = Log()
    var changeCount: Int { lock.withLock { count } }
    var arrives = true
    func wrote(_ count: Int) async -> Bool { arrives }
    func save() -> [[String: Data]] { log.add("save"); return lock.withLock { content } }
    func write(_ text: String) -> Int {
        log.add("write")
        return lock.withLock { written.append(text); content = [["t": Data(text.utf8)]]; count += 1; return count }
    }
    func restore(_ items: [[String: Data]]) { log.add("restore"); lock.withLock { content = items; count += 1 } }
}

struct Rig {
    let log = Log()
    let map = FakeMap(), poster = FakePoster(), apps = FakeApps(), board = FakeClipboard()
    let motor: EventMotor
    init(_ os: OS = .mac) {
        map.log = log; poster.log = log; board.log = log
        motor = EventMotor(map: map, poster: poster, apps: apps, clipboard: board, os: os, isAllowed: { true })
        motor.timing = .init(chunkPauseMs: 1, letterPauseMs: 0, stepPauseMs: 1, openTimeoutMs: 100, pasteTimeoutMs: 200, pasteBlindMs: 30)
    }

    /// A screen with one control that is also what a re-read returns.
    func screen(_ element: UIElement, live: UIElement? = nil) -> ScreenMap {
        map.live[element.id] = live ?? element
        return ScreenMap(seq: 1, time: 0, appName: "", bundleID: "", pid: 0, windowTitle: "", windowFrame: .zero,
                         elements: [element], complete: true, ms: 0)
    }
}

func element(_ role: String = "button", label: String = "OK", value: String? = nil, x: CGFloat = 10,
             height: CGFloat = 20, focused: Bool = false, secure: Bool = false, multiline: Bool = false) -> UIElement {
    UIElement(id: 1, role: role, label: label, value: value, frame: CGRect(x: x, y: 10, width: 40, height: height),
              focused: focused, secure: secure, multiline: multiline)
}
