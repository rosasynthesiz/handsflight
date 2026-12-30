#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Turns actions into single events of mouse and keyboard. The same on both systems: only the four things it is given know the system.
public final class EventMotor: Motor, @unchecked Sendable {
    struct Timing {
        var chunkPauseMs = 8.0
        var letterPauseMs = 4.0
        var stepPauseMs = 8.0
        /// How long a page gets to put its own number back into a slider.
        var sliderMs = 200.0
        var openTimeoutMs = 3000.0
        var pasteTimeoutMs = 1500.0
        /// Used when the field's value cannot be watched.
        var pasteBlindMs = 500.0
    }

    static let maxWaitMs = 5000
    /// Pixels moved per unit of scroll amount.
    static let scrollStep = 100
    static let dragSteps = 12
    /// Points of the screen between two places of the pen.
    static let penStep: CGFloat = 7

    private struct Report {
        var point: CGPoint?
        var route = ""
    }

    private let map: any MapSource
    private let poster: any EventPoster
    private let apps: any AppControl
    private let clipboard: any Clipboard
    private let keys: KeyTable
    private let isAllowed: @Sendable () -> Bool
    private let latch: Latch
    private let restoreLock = NSLock()
    private var restorePending = false
    var timing = Timing()

    /// - Parameter os: whose keys are pressed.
    public init(map: any MapSource, poster: any EventPoster, apps: any AppControl, clipboard: any Clipboard, os: OS, isAllowed: @escaping @Sendable () -> Bool) {
        self.map = map; self.poster = poster; self.apps = apps; self.clipboard = clipboard; self.isAllowed = isAllowed
        keys = os == .windows ? .windows : .mac
        latch = Latch(poster)
    }

    public func check() throws { if !isAllowed() { throw NotAllowed() } }

    struct NotAllowed: LocalizedError { var errorDescription: String? { "\(OS.here == .mac ? "Accessibility is" : "Mouse and keyboard are") not allowed yet. Open Setup from the \(OS.here.bar)." } }

    public func halt() { latch.halt() }
    public func resume() { latch.resume() }
    /// Somebody else has already stopped everything, and whoever uses this motor knows it by now.
    public func countStop() { latch.countStop() }

    public func perform(_ action: Action, map screen: ScreenMap?) async -> ActionResult { await perform(action, map: screen, window: nil) }

    public func perform(_ action: Action, map screen: ScreenMap?, window: Int?) async -> ActionResult {
        let start = Mono.now
        var report = Report()
        let outcome: ActionResult.Outcome
        var written: String?
        do {
            let ticket = try latch.begin(window: window)
            defer { latch.release(ticket) }
            try await run(action, screen, ticket, &report)
            outcome = .ok
        } catch Stop.stale {
            outcome = .stale
        } catch Stop.moved {
            outcome = .moved
        } catch Stop.cut(let units) {
            let all = switch action { case .type(let t), .fill(_, let t): t; default: "" }
            let part = String(decoding: Array(all.utf16.prefix(units)), as: UTF16.self)
            written = part
            // The log keeps what comes before the first point. The words themselves stay out of it.
            outcome = .failed("The window changed after \(part.count) letters. What is written ends with \"\(part.suffix(40))\". Look first, and write only what is missing.")
        } catch Stop.failed(let why) {
            outcome = .failed(why)
        } catch {
            outcome = .cancelled
        }
        var result = ActionResult(outcome, point: report.point, ms: Mono.ms(since: start), route: report.route)
        result.written = written
        return result
    }

    /// Everything that presses or writes goes through here.
    private func send(_ events: [InputEvent], _ t: Latch.Ticket) async throws {
        switch await (try latch.post(events, t))() {
        case .landed: latch.arrived(t, letters: events.reduce(0) { if case .text(let s, _, true) = $1.kind { $0 + s.utf16.count } else { $0 } })
        case .moved(let letters):
            let before = latch.forget(t)
            if letters + (before ?? 0) > 0 { throw Stop.cut(letters + (before ?? 0)) }
            guard before != nil else { throw Stop.moved }
            throw Stop.failed("The window changed in the middle, so only a part of it was done. Look first, and do only what is missing.")
        case .unknown:
            try latch.check(t)
            throw Stop.failed("\(OS.here.name) did not say whether it arrived. Look first.")
        }
    }

    private func run(_ action: Action, _ screen: ScreenMap?, _ t: Latch.Ticket, _ report: inout Report) async throws {
        switch action {
        case .click(let target, let button, let count):
            if case .element(let id) = target, button == .left, count <= 1, let screen, let known = screen.element(id) {
                try latch.check(t)
                if await map.press(id, in: screen) {
                    report = Report(point: known.center, route: "ax")
                    return
                }
            }
            let p = try await resolve(target, screen, t).point
            report = Report(point: p, route: "event")
            try await click(p, button, count: min(max(count, 1), 3), t)

        case .hover(let target):
            let p = try await resolve(target, screen, t).point
            report = Report(point: p, route: "event")
            try await refuseWhereNobodyMayPress()
            try latch.post(InputEvent(.move, at: p), t)

        case .drag(let from, let to):
            let a = try await resolve(from, screen, t).point
            let b = try await resolve(to, screen, t).point
            report = Report(point: b, route: "event")
            try await refuseWhereNobodyMayPress()
            await poster.makeWay(at: [a, b])
            defer { poster.closeWay() }
            try latch.post(InputEvent(.move, at: a), t)
            try await pause(timing.stepPauseMs, t)
            try await send([InputEvent(.down(.left, click: 1), at: a)], t)
            for i in 1...Self.dragSteps {
                try await pause(timing.stepPauseMs, t)
                let f = CGFloat(i) / CGFloat(Self.dragSteps)
                try latch.post(InputEvent(.drag(.left), at: CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)), t)
            }
            try await pause(timing.stepPauseMs, t)
            // What lies at the end is looked at once more too, and then we want to hear of it.
            try await send([InputEvent(.up(.left, click: 1), at: b)], t)

        case .draw(let points):
            // A straight line needs fewer places on its way than a bent one.
            let way = Curve.through(points, step: points.count == 2 ? Self.penStep * 3 : Self.penStep)
            guard way.count > 1, let a = way.first, let b = way.last else { throw Stop.failed("a line needs two points") }
            report = Report(point: b, route: "event")
            try await refuseWhereNobodyMayPress()
            await poster.makeWay(at: points)
            defer { poster.closeWay() }
            try latch.post(InputEvent(.move, at: a), t)
            try await pause(timing.stepPauseMs * 2, t)
            try await send([InputEvent(.down(.left, click: 1), at: a)], t)
            for p in way.dropFirst() {
                try await pause(timing.stepPauseMs, t)
                try latch.post(InputEvent(.drag(.left), at: p), t)
            }
            // A page takes the pointer once for each picture it draws, and the end of the line has to be among them.
            try await pause(timing.stepPauseMs * 3, t)
            try await send([InputEvent(.up(.left, click: 1), at: b)], t)

        // The loop takes it apart into lines.
        case .trace: throw Stop.failed("a picture is traced line by line")

        case .scroll(let direction, let amount, let target):
            let p: CGPoint
            if let target {
                p = try await resolve(target, screen, t).point
            } else {
                let live = await apps.frontWindowFrame()
                guard let frame = live ?? screen?.windowFrame, !frame.isEmpty else { throw Stop.failed("no window to scroll") }
                p = CGPoint(x: frame.midX, y: frame.midY)
            }
            report = Report(point: p, route: "event")
            try await refuseWhereNobodyMayPress()
            await poster.makeWay(at: [p])
            defer { poster.closeWay() }
            try latch.post(InputEvent(.move, at: p), t)
            let step = Self.scrollStep
            let (dx, dy) = switch direction {
            case .up: (0, step)
            case .down: (0, -step)
            case .left: (step, 0)
            case .right: (-step, 0)
            }
            for _ in 0..<min(max(amount, 1), 100) {
                try await pause(timing.stepPauseMs, t)
                try latch.post(InputEvent(.scroll(dx: dx, dy: dy), at: p), t)
            }

        case .type(let text):
            try await refuseSecureInput()
            var focused: UIElement?
            if let screen, let known = screen.elements.first(where: \.focused),
               let live = await map.refresh(known.id, in: screen), live.focused {
                focused = live
            }
            if focused?.secure == true { throw Stop.failed("secure field") }
            try refuseNewline(text, in: focused)
            report.route = "event"
            try await enter(text, into: focused, watching: focused?.id, screen, t)

        case .fill(let target, let text):
            try await fill(target, text, screen, t, &report)

        case .key(let combo):
            guard let parsed = KeyCombo.parse(combo, keys) else { throw Stop.failed("unknown key") }
            report.route = "event"
            try await press(parsed, t)

        case .openApp(let name):
            guard let app = await apps.findApp(name) else {
                let near = await apps.nearestApps(name)
                throw Stop.failed("app not found" + (near.isEmpty ? "" : ". Similar apps here: " + near.joined(separator: ", ")))
            }
            try latch.check(t)
            if await apps.isFrontmost(app) { return }
            try latch.locked(t) { apps.activate(app) }
            let deadline = Mono.now + timing.openTimeoutMs / 1000
            while await !apps.isFrontmost(app) {
                if Mono.now >= deadline { throw Stop.failed("app did not come to the front") }
                try await pause(20, t)
            }

        case .openURL(let text):
            guard let url = Self.allowedURL(text) else { throw Stop.failed("address not allowed") }
            try latch.check(t)
            guard await apps.openURL(url) else { throw Stop.failed("could not open address") }

        case .focusWindow(let query):
            try latch.check(t)
            guard await apps.focusWindow(query) else { throw Stop.failed("window not found") }

        case .wait(let ms):
            try await pause(Double(min(max(ms, 0), Self.maxWaitMs)), t)

        case .watch, .say, .ask, .done, .answer, .show, .ignore:
            break
        }
    }

    static func allowedURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case "http", "https": return url.host()?.isEmpty == false ? url : nil
        case "mailto": return url
        default: return nil
        }
    }

    // MARK: targets and pointer

    /// Where a target is now. A numbered control is read again so that a moved or replaced one is not hit.
    private func resolve(_ target: Target, _ screen: ScreenMap?, _ t: Latch.Ticket) async throws
        -> (point: CGPoint, element: UIElement?) {
        switch target {
        case .point(let p):
            return (p, nil)
        case .element(let id):
            guard let screen, let known = screen.element(id), let live = await map.refresh(id, in: screen),
                  live.role == known.role, live.label == known.label else { throw Stop.stale }
            try latch.check(t)
            return (live.center, live)
        }
    }

    private func click(_ p: CGPoint, _ button: MouseButton, count: Int, _ t: Latch.Ticket) async throws {
        try await refuseWhereNobodyMayPress()
        await poster.makeWay(at: [p])
        defer { poster.closeWay() }
        try latch.post(InputEvent(.move, at: p), t)
        for n in 1...count {
            try await pause(timing.stepPauseMs, t)
            try await send([InputEvent(.down(button, click: n), at: p), InputEvent(.up(button, click: n), at: p)], t)
        }
    }

    // MARK: text

    private func refuseSecureInput() async throws {
        if let why = await poster.typingRefused() { throw Stop.failed(why) }
    }

    private func refuseWhereNobodyMayPress() async throws {
        if let why = await poster.pressingRefused() { throw Stop.failed(why) }
    }

    private func refuseNewline(_ text: String, in field: UIElement?) throws {
        guard text.contains(where: \.isNewline) else { return }
        if let field, field.role == "field",
           field.multiline || field.value?.contains(where: \.isNewline) == true { return }
        throw Stop.failed("new line in a single-line or unknown field")
    }

    private func fill(_ target: Target, _ text: String, _ screen: ScreenMap?, _ t: Latch.Ticket,
                      _ report: inout Report) async throws {
        try await refuseSecureInput()
        var (point, element) = try await resolve(target, screen, t)
        if case .point(let p) = target { element = await map.element(at: p) }
        if element?.secure == true { throw Stop.failed("secure field") }
        try refuseNewline(text, in: element)
        report = Report(point: point, route: "event")

        var id: Int?
        if case .element(let n) = target, let screen {
            id = n
            try latch.check(t)
            if await map.setValue(n, text, in: screen) {
                report.route = "ax"
                if element?.role == "slider", let goal = Double(text.trimmingCharacters(in: .whitespaces)), try await slide(n, to: goal, in: screen, t) { report.route = "event" }
                return
            }
            if element?.role == "slider" { throw Stop.failed("a slider needs a number it can reach") }
            try latch.check(t)
            if await !map.focus(n, in: screen) { try await click(point, .left, count: 1, t) }
        } else {
            try await click(point, .left, count: 1, t)
        }
        try await pause(timing.stepPauseMs, t)
        try await press(KeyCombo(modifiers: [keys.command], key: .character("a")), t)
        if text.isEmpty {
            try await press(KeyCombo.parse("backspace", keys)!, t)
        } else {
            try await enter(text, into: element, watching: id, screen, t)
        }
    }

    /// Some web pages take the number of a slider and put their own back a moment later. They listen to the arrow keys only.
    /// - Returns: false when the number stayed, and no key was needed.
    private func slide(_ id: Int, to goal: Double, in screen: ScreenMap, _ t: Latch.Ticket) async throws -> Bool {
        func number() async -> Double? { await map.refresh(id, in: screen)?.value.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } }
        try await pause(timing.sliderMs, t)
        guard var at = await number(), abs(at - goal) > max(abs(goal) * 0.01, 0.01) else { return false }
        guard await map.focus(id, in: screen) else { throw Stop.failed("the slider went back to \(at.formatted())") }
        var still = 0
        for _ in 0..<150 {
            try await press(KeyCombo.parse(goal > at ? "right" : "left", keys)!, t)
            try await pause(timing.stepPauseMs * 2, t)
            guard let now = await number(), now != at else {
                still += 1
                if still > 4 { break }
                continue
            }
            still = 0
            // There, or as near as its steps allow.
            if abs(now - goal) <= abs(now - at) / 2 || (now > goal) != (at > goal) { return true }
            at = now
        }
        throw Stop.failed("the slider stopped at \(at.formatted())")
    }

    /// Types or pastes into whatever has focus. `id` is the field to watch for a paste landing.
    private func enter(_ text: String, into field: UIElement?, watching id: Int?, _ screen: ScreenMap?, _ t: Latch.Ticket) async throws {
        let rewritten = await poster.rewritesTyping()
        if TypedText.needsPaste(text) || rewritten {
            try await paste(text, watching: id, screen, t)
            return
        }
        // Only a field that macOS knows is sure to take many letters at once.
        var known = field?.role == "field"
        if !known { known = await map.front()?.focused?.role == "field" }
        guard known else { return try await spell(text, t) }
        for (i, chunk) in TypedText.chunks(text).enumerated() {
            if i > 0 { try await pause(timing.chunkPauseMs, t) }
            try await refuseSecureInput()
            try await send([InputEvent(.text(chunk, down: true)), InputEvent(.text(chunk, down: false))], t)
        }
    }

    private func spell(_ text: String, _ t: Latch.Ticket) async throws {
        var strokes: [String: KeyStroke] = [:]
        for (i, letter) in TypedText.letters(text).enumerated() {
            if i > 0 { try await pause(timing.letterPauseMs, t) }
            if strokes[letter] == nil { strokes[letter] = await poster.stroke(for: Character(letter), command: false) ?? KeyStroke(code: 0) }
            let stroke = strokes[letter]!, flags: CGEventFlags = stroke.shift ? .maskShift : []
            try await refuseSecureInput()
            try await send([true, false].map { InputEvent(.text(letter, code: stroke.code, down: $0), flags: flags) }, t)
        }
    }

    private func paste(_ text: String, watching id: Int?, _ screen: ScreenMap?, _ t: Latch.Ticket) async throws {
        // Saving while our own earlier text is still there would lose the person's content.
        while restoreLock.withLock({ restorePending }) { try await pause(10, t) }
        var before: String?
        if let id, let screen { before = await map.refresh(id, in: screen)?.value }
        let stroke = await poster.stroke(for: "v", command: true) ?? KeyStroke(code: keys.letters["v"]!)
        try await refuseSecureInput()

        let saved = clipboard.save()
        let count = try latch.locked(t) { clipboard.write(text) }
        var sent = false
        do {
            // Without this the old content would be pasted.
            guard await clipboard.wrote(count) else { throw Stop.failed("could not use the clipboard") }
            // Set first: a cancel inside the chord can come after V is already down.
            sent = true
            try await chord([keys.command], code: stroke.code, flags: [], t)
            try await waitForPaste(id, screen, before, t)
        } catch {
            // Cancelled after cmd+V: restoring now could paste the person's old content into the field,
            // so it happens later, off this action.
            if case Stop.moved = error { sent = false }
            if sent { restoreLater(saved, ifStill: count, afterMs: timing.pasteBlindMs) } else { await clipboard.restore(saved, ifStill: count) }
            throw error
        }
        await clipboard.restore(saved, ifStill: count)
    }

    private func waitForPaste(_ id: Int?, _ screen: ScreenMap?, _ before: String?, _ t: Latch.Ticket) async throws {
        let deadline = Mono.now + (before == nil ? timing.pasteBlindMs : timing.pasteTimeoutMs) / 1000
        while Mono.now < deadline {
            try await pause(20, t)
            if let before, let id, let screen, let now = await map.refresh(id, in: screen)?.value, now != before {
                try await pause(50, t)
                break
            }
        }
    }

    private func restoreLater(_ saved: [[String: Data]], ifStill count: Int, afterMs: Double) {
        restoreLock.withLock { restorePending = true }
        Task.detached { [self] in
            try? await Task.sleep(for: .milliseconds(afterMs))
            await clipboard.restore(saved, ifStill: count)
            restoreLock.withLock { restorePending = false }
        }
    }

    // MARK: keys

    private func press(_ combo: KeyCombo, _ t: Latch.Ticket) async throws {
        try await refuseWhereNobodyMayPress()
        var modifiers = combo.modifiers
        switch combo.key {
        case .code(let code, let flags):
            try await chord(modifiers, code: code, flags: flags, t)
        case .character(let c):
            let command = modifiers.contains(keys.command)
            var stroke = await poster.stroke(for: c, command: command)
            // The two shortcuts we send ourselves must work even if the layout cannot be read.
            if stroke == nil, command, let code = keys.letters[c] { stroke = KeyStroke(code: code) }
            guard let stroke else { throw Stop.failed("unknown key") }
            // With Ctrl and the like a digit means its key, also where a layout has it behind Shift, as the French one does.
            let isDigitOfShortcut = c.isASCII && c.isNumber && modifiers.contains { $0 != keys.shift }
            if stroke.shift, !isDigitOfShortcut, !modifiers.contains(keys.shift) { modifiers.append(keys.shift) }
            try await chord(modifiers, code: stroke.code, flags: [], t)
        }
    }

    private func chord(_ modifiers: [KeyCombo.Modifier], code: UInt16, flags: CGEventFlags, _ t: Latch.Ticket) async throws {
        var active: CGEventFlags = [], downs: [InputEvent] = []
        for m in modifiers {
            active.insert(m.flag)
            downs.append(InputEvent(.key(code: m.code, down: true), flags: active))
        }
        try await send(downs + [InputEvent(.key(code: code, down: true), flags: active.union(flags))], t)
        try await pause(timing.stepPauseMs, t)
        try latch.post(InputEvent(.key(code: code, down: false), flags: active.union(flags)), t)
        for m in modifiers.reversed() {
            active.remove(m.flag)
            try latch.post(InputEvent(.key(code: m.code, down: false), flags: active), t)
        }
    }

    /// Ends within about 10 ms of halt() and at once on cancellation.
    private func pause(_ ms: Double, _ t: Latch.Ticket) async throws {
        let deadline = Mono.now + ms / 1000
        while true {
            try latch.check(t)
            let left = deadline - Mono.now
            if left <= 0 { return }
            try await Task.sleep(for: .seconds(min(left, 0.01)))
        }
    }
}
