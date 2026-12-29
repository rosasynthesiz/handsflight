#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import HandsMotor

/// Mouse and keyboard. The shell presses, at once and in the order in which we send.
struct WirePoster: EventPoster {
    let wire: Wire

    func post(_ event: InputEvent) { wire.send("input", ["e": [Self.fields(event)]]) }

    /// The shell looks once more which window gets it. Without a number nobody could check, so nothing is sent.
    func post(_ events: [InputEvent], in window: Int?) -> @Sendable () async -> Landing {
        guard let window else { return { .moved(letters: 0) } }
        let id = wire.begin("input", ["e": events.map(Self.fields), "win": window], within: 2)
        return { [wire] in
            do { _ = try await wire.answer(to: id); return .landed }
            catch WireError.moved(let letters) { return .moved(letters: letters) }
            catch { return .unknown }
        }
    }

    private static func fields(_ event: InputEvent) -> [String: Any] {
        let at = Fields.list(event.point)
        return switch event.kind {
        case .move: ["t": "move", "at": at]
        case .down(let b, let count): ["t": "down", "b": b.rawValue, "at": at, "count": count]
        case .up(let b, let count): ["t": "up", "b": b.rawValue, "at": at, "count": count]
        case .drag(let b): ["t": "drag", "b": b.rawValue, "at": at]
        case .scroll(let dx, let dy): ["t": "scroll", "by": [dx, dy], "at": at]
        case .key(let code, let down): Fields.filled(["t": "key", "vk": Int(code), "down": down])
        // Some programs look at the key and not at the text. Which key it is, the shell looks up for each letter, and it falls back to text itself.
        case .text(let s, let code, let down): Fields.filled(["t": "text", "s": s, "down": down, "key": s.utf16.count == 1])
        }
    }

    /// The answer, or what the person reads when there is none. Then nobody knows where the letters would go.
    /// A program is often busy for a moment, so an `error` of the shell is asked about once more before it counts.
    private func mayType() async -> (fields: Fields?, why: String?) {
        for again in [true, false] {
            do { return (try await wire.ask("mayType", within: 1).fields, nil) }
            catch WireError.refused(let why) {
                if !again { return (nil, why) }
                try? await Task.sleep(for: .milliseconds(300))
            }
            catch { break }
        }
        return (nil, "Windows does not answer")
    }

    func secureInputActive() async -> Bool { await mayType().fields?.isOn("secure") ?? true }
    func rewritesTyping() async -> Bool { await mayType().fields?.isOn("rewrites") ?? false }
    func typingRefused() async -> String? {
        let answer = await mayType()
        return answer.fields?.isOn("secure") == true ? "secure input is on" : answer.why
    }
    func pressingRefused() async -> String? { await mayType().why }
    func stroke(for character: Character, command: Bool) async -> KeyStroke? {
        guard let f = try? await wire.ask("stroke", ["letter": String(character)], within: 1).fields,
              let vk = f.int("vk").flatMap(UInt16.init(exactly:)), vk > 0 else { return nil }
        return KeyStroke(code: vk, shift: f.isOn("shift"))
    }

    func halted() { wire.send("release") }
    func resumed(stops: Int) { wire.send("resume", ["stops": stops]) }
}

/// The programs of the Start menu. Which of them the person means is decided here, by the same rules as on a Mac.
final class WireApps: AppControl, @unchecked Sendable {
    private let wire: Wire
    private let lock = NSLock()
    private var names: [String] = [], readAt = -Double.infinity
    init(_ wire: Wire) { self.wire = wire }

    /// Somebody may install a program while we run, so a list from long ago is read again.
    func all(newerThan seconds: Double = 300) async -> [String] {
        let known = lock.withLock { Mono.now - readAt < seconds ? names : nil }
        if let known { return known }
        guard let new = try? await wire.ask("apps", within: 5).fields.strings("names") else { return lock.withLock { names } }
        lock.withLock { names = new; readAt = Mono.now }
        return new
    }

    func findApp(_ name: String) async -> AppRef? {
        var known = await all()
        if AppNames.best(name, in: known) == nil { known = await all(newerThan: 10) }
        let exact = AppNames.best(name, in: known).map { known[$0] } ?? name
        guard let app = try? await wire.ask("findApp", ["name": exact], within: 3).fields.inner("app"), let id = app.string("id") else { return nil }
        return AppRef(name: app.text("name"), id: id)
    }

    func nearestApps(_ name: String) async -> [String] {
        let near = AppNames.nearest(name, in: await all())
        return near.isEmpty ? (try? await wire.ask("findApp", ["name": name], within: 3).fields.strings("near")) ?? [] : near
    }

    func activate(_ app: AppRef) { wire.send("activate", ["app": app.id]) }
    func isFrontmost(_ app: AppRef) async -> Bool { await ok("isFront", ["app": app.id], within: 1) }
    func openURL(_ url: URL) async -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased()) else { return false }
        return await ok("openURL", ["url": url.absoluteString], within: 5)
    }
    func focusWindow(_ query: String) async -> Bool { await ok("focusWindow", ["name": query], within: 3) }
    func frontWindowFrame() async -> CGRect? { try? await wire.ask("front", within: 1).fields.area("window") }

    private func ok(_ kind: String, _ fields: [String: Any], within seconds: Double) async -> Bool {
        (try? await wire.ask(kind, fields, within: seconds).fields.isOn("ok")) ?? false
    }
}

/// The content of the clipboard stays in the shell, and we know only the number under which it is kept there. The one exception is `text`.
final class WireClipboard: Clipboard, @unchecked Sendable {
    private let wire: Wire
    private let lock = NSLock()
    private var copies = 0, writes = 0
    private var answers: [Int: Task<Fields?, Never>] = [:]
    init(_ wire: Wire) { self.wire = wire }

    /// How often somebody else has copied something. The shell tells it.
    var changeCount: Int { lock.withLock { copies } }
    func copied(_ count: Int) { lock.withLock { copies = count } }

    /// What the person has copied, for the check whether it could run as code in Blender. Not kept, not logged and not sent on.
    /// Nil when the shell does not give it: something else was copied since, or a password manager has marked it.
    func text(of count: Int) async -> String? {
        try? await wire.ask("clipboardRead", ["count": count], within: 1).fields.string("text")
    }

    func save() -> [[String: Data]] { [] }
    func restore(_ items: [[String: Data]]) {}

    func write(_ text: String) -> Int {
        let id = wire.begin("clipboardWrite", ["text": text], within: 2)
        return lock.withLock {
            writes += 1
            // Apart from the action that asked, which may be stopped: the old content still has to come back.
            answers[writes] = Task.detached { [wire] in try? await wire.answer(to: id).fields }
            return writes
        }
    }
    func wrote(_ count: Int) async -> Bool { await lock.withLock { answers[count] }?.value?.int("token") != nil }
    func restore(_ items: [[String: Data]], ifStill count: Int) async {
        let answer = lock.withLock { answers.removeValue(forKey: count) }
        guard let f = await answer?.value, let token = f.int("token") else { return }
        wire.send("clipboardRestore", ["token": token, "ifCount": f.int("count") ?? -1])
    }
}
