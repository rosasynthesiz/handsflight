#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import HandsPretendServer

/// A model service on this computer. Behind it is a scripted brain of the practice tasks, so the core speaks its real language with it:
/// a prompt over HTTP, and action lines that come one after the other.
public final class PretendModel: @unchecked Sendable {
    private let server: Server
    public var url: String { server.url }
    /// The real hands need no time for a long text. It comes in pieces, so that there is time to say "stop" in the middle.
    private static let longText = 60, lettersInOneLine = 20, msForOneLetter = 8.0

    /// - Parameters:
    ///   - maps: the lists of controls that the shell has given out, the newest last.
    ///   - scale: how fast the pretend time runs.
    public init(_ brain: any Brain, scale: Double, maps: @escaping @Sendable () -> [ScreenMap], frame: @escaping @Sendable () -> ScreenFrame?) {
        server = Server { request, c, _ in
            guard request.path.hasSuffix("chat/completions") else {
                c.head(200, ["Content-Type": "application/json"])
                if request.method != "HEAD" { c.write(#"{"data":[{"id":"practice"}]}"#.utf8) }
                return
            }
            let messages = request.json["messages"] as? [[String: Any]] ?? [], system = messages.first?["content"] as? String ?? ""
            let content = messages.last?["content"], parts = (content as? [[String: Any]])?.compactMap { $0["text"] as? String } ?? [content as? String ?? ""]
            let done = DispatchSemaphore(value: 0)
            let work = Task {
                defer { done.signal() }
                if system.hasPrefix("An assistant on") {
                    let words = Self.between(parts[0], "Newest words: \"", "\""), before = Self.between(parts[0], "Before: ", "\n")
                    guard let yes = try? await brain.meant(words, after: before) else { return }
                    return Self.whole(c, yes ? "yes" : "no")
                }
                let asked = Self.request(parts, maps: maps(), frame: frame())
                if system.hasPrefix("Judge") {
                    let verdict = (try? await brain.check(asked)) ?? .unknown("")
                    let (name, why) = switch verdict { case .success: ("success", ""); case .notYet(let w): ("not_yet", w); case .unknown(let w): ("unknown", w) }
                    return Self.whole(c, #"{"verdict":"\#(name)","reason":"\#(why)"}"#)
                }
                c.sse()
                do {
                    for try await event in brain.act(asked) {
                        switch event {
                        case .action(.type(let text)) where text.count > Self.longText:
                            var rest = Substring(text)
                            while !rest.isEmpty {
                                c.text("type " + Self.escaped(String(rest.prefix(Self.lettersInOneLine))) + "\n")
                                rest = rest.dropFirst(Self.lettersInOneLine)
                                try await Task.sleep(for: .milliseconds(Double(Self.lettersInOneLine) * Self.msForOneLetter * scale))
                            }
                        case .action(let a): c.text(Self.line(a) + "\n")
                        case .unreadable(let s): c.text(s + "\n")
                        case .finished(let u): c.end(usage: #"{"prompt_tokens":\#(u.inputTokens),"completion_tokens":\#(u.outputTokens),"cost":0}"#)
                        }
                    }
                } catch {}
            }
            // The core hangs up when it does not want the answer any more. A real service stops then too.
            let closed = DispatchSemaphore(value: 0)
            Thread.detachNewThread { if c.waitForClose(seconds: 120) != nil { work.cancel() }; closed.signal() }
            done.wait()
            c.finish()
            _ = closed.wait(timeout: .now() + 5)
        }
    }

    private static func whole(_ c: Server.Connection, _ text: String) {
        let json: [String: Any] = ["choices": [["message": ["content": text], "finish_reason": "stop"]], "usage": ["prompt_tokens": 100, "completion_tokens": 1, "cost": 0]]
        c.head(200, ["Content-Type": "application/json"])
        if let d = try? JSONSerialization.data(withJSONObject: json) { c.write(d) }
    }

    private static func between(_ s: String, _ from: String, _ to: String) -> String {
        guard let a = s.range(of: from), let b = s.range(of: to, range: a.upperBound..<s.endIndex) else { return "" }
        return String(s[a.upperBound..<b.lowerBound])
    }

    /// Reads the prompt back.
    static func request(_ parts: [String], maps: [ScreenMap], frame: ScreenFrame?) -> BrainRequest {
        let lines = (parts.first ?? "").components(separatedBy: "\n"), screen = parts.last ?? ""
        let history = lines.dropFirst().compactMap { line -> Turn? in
            for (name, who) in [("user: ", Turn.Who.user), ("did: ", .hands), ("note: ", .note)] where line.hasPrefix(name) { return Turn(who, String(line.dropFirst(name.count))) }
            return nil
        }
        let shown = screen.range(of: "Screen now.").map { screen[$0.upperBound...] } ?? ""
        let controls = shown.components(separatedBy: "\n").compactMap { $0.prefixMatch(of: #/\d+ [a-z]+/#).map { String($0.output) } }
        let map = shown.contains("\nApp: ") ? maps.last { $0.elements.map { "\($0.id) \($0.role)" } == controls } : nil
        return BrainRequest(goal: String((lines.first ?? "").dropFirst("Task: ".count)), history: history, frame: frame, map: map)
    }

    /// An action as a model writes it.
    static func line(_ a: Action) -> String {
        func n(_ v: CGFloat, _ all: CGFloat) -> Int { Int((v / all * 1000).rounded()) }
        func at(_ p: CGPoint) -> String { "\(n(p.x, 1280)) \(n(p.y, 800))" }
        func t(_ t: Target) -> String { switch t { case .element(let id): "\(id)"; case .point(let p): at(p) } }
        func area(_ r: CGRect) -> String { "\(at(r.origin)) \(n(r.width, 1280)) \(n(r.height, 800))" }
        switch a {
        case .click(let x, let button, let count): return (button == .right ? "rclick " : count > 1 ? "dclick " : "click ") + t(x)
        case .hover(let x): return "hover " + t(x)
        case .drag(let from, let to): return "drag \(t(from)) > \(t(to))"
        case .scroll(let d, let amount, let x): return "scroll \(d.rawValue) \(amount)" + (x.map { " " + t($0) } ?? "")
        case .type(let s): return "type " + escaped(s)
        case .fill(let x, let s): return "fill \(t(x)) | " + escaped(s)
        case .key(let k): return "key " + Shortcut.shown(k)
        case .openApp(let s): return "open " + s
        case .openURL(let s): return "url " + s
        case .focusWindow(let s): return "window " + s
        case .wait(let ms): return "wait \(ms)"
        case .watch(let rule):
            let what = switch rule.trigger {
            case .label(let s): "label \"\(s)\""
            case .change(let r): "change " + area(r)
            case .color(let r, let g, let b, _, _, let place): "color #" + String(format: "%02X%02X%02X ", r, g, b) + area(place)
            }
            return "watch \(what) \(rule.response.rawValue) x\(rule.maxFires) \(max(1, rule.timeoutMs / 1000))s"
        case .say(let s): return "say " + escaped(s)
        case .ask(let s): return "ask " + escaped(s)
        case .answer(let s): return "answer " + escaped(s)
        case .show(let x, let s): return "show \(t(x)) | " + escaped(s)
        case .ignore: return "ignore"
        case .done(let s): return "done " + escaped(s)
        }
    }
    private static func escaped(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\n", with: "\\n") }
}
