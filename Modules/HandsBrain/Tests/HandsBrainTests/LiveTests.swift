#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
@testable import HandsBrain
import HandsPretendServer
import Testing

/// Eyes that see what the test shows them.
private final class Shown: ScreenSource, @unchecked Sendable {
    private let out = Broadcast<ScreenFrame>(keep: 1), lock = NSLock()
    private var newest: ScreenFrame?
    func start() async throws {}
    func stop() async {}
    func latest() -> ScreenFrame? { lock.withLock { newest } }
    func frames() -> AsyncStream<ScreenFrame> { out.stream() }
    func settled(after: Double, quietMs: Int, timeoutMs: Int) async -> ScreenFrame? { nil }
    func show(_ f: ScreenFrame) { lock.withLock { newest = f }; out.send(f) }
    /// Something changed, but the picture of it was taken back before anybody looked.
    func flash(_ f: ScreenFrame) { takeBack(); out.send(f) }
    /// A private window came to the front: what was seen last may not be used any more.
    func takeBack() { lock.withLock { newest = nil } }
}

/// A picture that differs from every other `n`.
private func scene(_ n: Int) -> ScreenFrame {
    let w = 800, h = 600, edge = 40 * (n + 1)
    #if canImport(CoreGraphics)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: edge, height: h))
    let image = c.makeImage()!
    #else
    Picture.jpeg = { p, _ in Data([0xFF, 0xD8, 0xFF]) + Data(repeating: 1, count: p.width) }
    let row = [UInt8](repeating: 0, count: edge * 4) + [UInt8](repeating: 255, count: (w - edge) * 4)
    let image = Picture(width: w, height: h, pixels: [[UInt8]](repeating: row, count: h).flatMap { $0 })
    #endif
    return ScreenFrame(seq: UInt64(n), time: Mono.now, image: image, bounds: CGRect(x: 100, y: 50, width: 1600, height: 1200))
}

/// A live model at the other end. It says what the test wants, and keeps all it was told.
private final class Model: @unchecked Sendable {
    typealias Reply = @Sendable (Model, Talk, [String: Any], Int) -> Void
    private let lock = NSLock()
    private var told: [[String: Any]] = [], calls = 0, answers = 0, gone = 0
    private(set) var server: Server!
    var all: [[String: Any]] { lock.withLock { told } }
    var lines: Int { lock.withLock { calls } }
    var ended: Int { lock.withLock { gone } }
    func kinds(_ type: String) -> [[String: Any]] { all.filter { $0["type"] as? String == type } }
    /// Texts and numbers of pictures in each message of the person.
    var messages: [(id: String, text: String, pictures: Int)] {
        kinds("conversation.item.create").compactMap { m in
            guard let item = m["item"] as? [String: Any], let content = item["content"] as? [[String: Any]] else { return nil }
            return (item["id"] as? String ?? "", content.compactMap { $0["text"] as? String }.joined(), content.filter { $0["type"] as? String == "input_image" }.count)
        }
    }

    /// - Parameter refuse: a status in place of an open line.
    init(refuse: Int? = nil, unknown: String? = nil, reply: @escaping Reply) {
        server = Server { [weak self] r, c, _ in
            guard let self else { return c.finish() }
            guard r.headers["upgrade"] != nil else { c.sse(); c.text("click 7\n"); c.end(usage: #"{"prompt_tokens":10,"completion_tokens":2}"#); return c.finish() }
            lock.withLock { self.calls += 1 }
            if let refuse { c.head(refuse); return c.finish() }
            let t = c.talk(r)
            t.say(["type": "session.created"])
            while let m = t.hearJSON() {
                lock.withLock { self.told.append(m) }
                switch m["type"] as? String {
                case "session.update":
                    if let unknown, (m["session"] as? [String: Any])?[unknown] != nil { t.say(["type": "error", "error": ["message": "Unknown parameter: \(unknown)"]]) }
                    else { t.say(["type": "session.updated"]) }
                case "response.create": reply(self, t, m, lock.withLock { self.answers += 1; return self.answers - 1 })
                case "conversation.item.create" where (m["item"] as? [String: Any])?["type"] as? String == "function_call_output":
                    reply(self, t, m, lock.withLock { self.answers += 1; return self.answers - 1 })
                default: break
                }
            }
            lock.withLock { self.gone += 1 }
        }
    }
    static func say(_ t: Talk, _ n: Int, _ pieces: [String], status: String = "completed", usage: [String: Any]? = nil) {
        t.say(["type": "response.created", "response": ["id": "r\(n)"]])
        for p in pieces { t.say(["type": "response.output_text.delta", "response_id": "r\(n)", "delta": p]) }
        end(t, n, status, usage)
    }
    static func end(_ t: Talk, _ n: Int, _ status: String = "completed", _ usage: [String: Any]? = nil, output: [[String: Any]]? = nil) {
        var r: [String: Any] = ["id": "r\(n)", "status": status, "output": output ?? [["id": "out\(n)", "type": "message"]]]
        r["usage"] = usage
        t.say(["type": "response.done", "response": r])
    }
}

/// What a server heard.
private final class Told: @unchecked Sendable {
    private let lock = NSLock()
    private var heard: [[String: Any]] = []
    var all: [[String: Any]] { lock.withLock { heard } }
    func add(_ m: [String: Any]) { lock.withLock { heard.append(m) } }
}

private let usage: [String: Any] = ["input_tokens": 3000, "output_tokens": 10, "input_token_details": ["cached_tokens": 1000, "image_tokens": 1400, "cached_tokens_details": ["image_tokens": 0]]]
private let mini = LiveModel.known(at: "https://api.openai.com/v1")[0]

private struct Bench {
    var brain: LiveBrain, eyes: Shown, money: SpendGuard, trace: URL
}
private func made(_ m: Model, _ model: LiveModel = mini, key: String? = nil, times: (inout LiveBrain.Times) -> Void = { _ in }, change: (inout ProviderConfig) -> Void = { _ in }) -> Bench {
    var c = ProviderConfig(name: "test", baseURL: m.server.url, model: "m"), t = LiveBrain.Times()
    t.look = 0.05
    if let key {
        let f = temp("keys.env")
        try! "K=\(key)\n".write(to: f, atomically: true, encoding: .utf8)
        c.key = .init(file: f.path, name: "K")
    }
    change(&c); times(&t)
    let spend = SpendGuard(file: temp("spend.json")), trace = Trace(), log = temp("log")
    try! trace.open(log)
    let eyes = Shown()
    return Bench(brain: LiveBrain(ChatBrain(config: c, spend: spend, trace: trace), model, eyes: eyes, times: t), eyes: eyes, money: spend, trace: log)
}
private func run(_ b: LiveBrain, _ r: BrainRequest = request) async -> Outcome {
    var o = Outcome()
    do {
        for try await e in b.act(r) {
            switch e {
            case .action(let a): o.actions.append(a)
            case .unreadable(let s): o.unreadable.append(s)
            case .finished(let u): o.usage = u
            }
        }
    } catch { o.error = error as? BrainError }
    return o
}
/// Ten seconds are for a busy computer; it is over as soon as it is right.
private func until(_ seconds: Double = 10, _ ok: () -> Bool) async -> Bool {
    let end = Mono.now + seconds
    while Mono.now < end { if ok() { return true }; try? await Task.sleep(for: .milliseconds(5)) }
    return ok()
}
private let click12 = Action.click(.element(12)), click7 = Action.click(.element(7))

@Suite struct LiveTests {
    @Test func aStepGoesAlongTheLine() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["cli", "ck 12\ncl", "ick 7"], usage: usage) }
        let s = made(model, key: "sk-very-secret-key")
        let o = await run(s.brain)
        #expect(o.actions == [click12, click7] && o.error == nil)
        let session = try #require(model.kinds("session.update").first?["session"] as? [String: Any])
        let words = session["instructions"] as? String ?? "", thinking = session["reasoning"] as? [String: Any]
        let hearing = (session["audio"] as? [String: Any])?["input"] as? [String: Any]
        #expect(session["output_modalities"] as? [String] == ["text"])
        #expect(words.contains("You watch the screen live"))
        #expect(thinking?["effort"] as? String == "minimal")
        #expect(hearing?["turn_detection"] is NSNull)
        let ask = try #require(model.messages.first)
        #expect(ask.pictures == 1 && ask.text.contains("Task: send it") && ask.text.contains("12 button \"Send\""))
        #expect(model.server.requests[0].headers["authorization"] == "Bearer sk-very-secret-key")
        #expect(model.server.requests[0].path == "/v1/realtime?model=gpt-realtime-2.1-mini")
        // 1600 text tokens of which 1000 are old, 1400 of pictures, 10 out.
        let usd = (600 * 0.6 + 1000 * 0.06 + 1400 * 0.8 + 10 * 2.4) / 1_000_000
        #expect(abs((o.usage?.usd ?? 0) - usd) < 1e-9)
        #expect(abs(try s.money.today().usd - usd) < 1e-9)
        // What was seen and said is taken out of the talk again.
        #expect(await until { Set(model.kinds("conversation.item.delete").compactMap { $0["item_id"] as? String }) == [ask.id, "out0"] })
        #expect(try !String(contentsOf: s.trace, encoding: .utf8).contains("secret"))
    }

    /// What happens between two answers is seen too. A screen that looks the same is not sent again.
    @Test func itSeesTheScreenChange() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model)
        let on = s.brain.watching()
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve))
        for await isOn in on { #expect(isOn); break }
        // The pump may need a moment before it looks.
        #expect(await until { s.eyes.show(scene(0)); s.eyes.show(scene(1)); return model.messages.count == 2 })
        for n in 2...6 { #expect(await until { s.eyes.show(scene(n)); return model.messages.count == n + 1 }) }
        for _ in 0..<10 { s.eyes.show(scene(6)); try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.messages.count == 7)
        #expect(model.messages.dropFirst().allSatisfy { $0.pictures == 1 && $0.text.hasPrefix("Live picture, ") })
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(6), map: twelve))
        #expect(model.messages.last?.text.contains("The live pictures show how the screen changed") == true)
        // The newest three stay, and after the answer nothing does.
        #expect(await until { Set(model.kinds("conversation.item.delete").compactMap { $0["item_id"] as? String }).isSuperset(of: model.messages.map(\.id)) })
        #expect(model.lines == 1)
    }

    @Test func itLooksAwayWhenTheWorkRests() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model, times: { $0.linger = 0.3 })
        var on = s.brain.watching().makeAsyncIterator()
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve))
        #expect(await until { s.eyes.show(scene(1)); return model.messages.count == 2 })
        s.brain.rest()
        #expect(await on.next() == false)
        let count = model.messages.count
        for n in 2...8 { s.eyes.show(scene(n)); try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.messages.count == count)
        // Nobody asks any more, so the line is closed.
        #expect(await until { model.ended == 1 })
        // The next task opens another one.
        _ = await run(s.brain)
        #expect(model.lines == 2)
        s.brain.close()
        #expect(await until { model.ended == 2 })
    }

    @Test func aNewTaskSoonAfterKeepsTheLine() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model, times: { $0.linger = 0.2 })
        _ = await run(s.brain)
        s.brain.rest(); s.brain.prepare()
        try await Task.sleep(for: .milliseconds(400))
        #expect(await run(s.brain).actions == [click12])
        #expect(model.lines == 1 && model.ended == 0)
    }

    /// Before the first question nothing about the person goes out.
    @Test func openingTheLineSaysNothingOfTheTask() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model)
        s.brain.prepare()
        #expect(await until { model.all.count == 1 })
        s.eyes.show(scene(3))
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.all.count == 1 && model.messages.isEmpty)
    }

    @Test(arguments: [401, 403, 500]) func aRefusedLineIsNoTrouble(_ status: Int) async throws {
        let model = Model(refuse: status) { _, _, _, _ in }
        let s = made(model)
        for _ in 0..<3 {
            let o = await run(s.brain)
            #expect(o.actions == [click7] && o.error == nil)
        }
        #expect(model.lines == 1)
        #expect(try String(contentsOf: s.trace, encoding: .utf8).contains("refused \(status)"))
    }

    @Test func aServerThatNeverGetsReady() async throws {
        let model = Model(unknown: "instructions") { _, _, _, _ in }
        let s = made(model)
        #expect(await run(s.brain).actions == [click7])
        #expect(model.kinds("session.update").count == 2)
    }

    /// An older server does not know every wish.
    @Test func aWishThatIsUnknownIsLeftOut() async throws {
        let model = Model(unknown: "reasoning") { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        #expect(await run(made(model).brain).actions == [click12])
        #expect(model.kinds("session.update").count == 2)
    }

    @Test func aSlowLineDoesNotHoldUpAStep() async throws {
        let server = Server { r, c, _ in
            guard r.headers["upgrade"] != nil else { c.sse(); c.text("click 7\n"); c.end(); return c.finish() }
            _ = c.waitForClose(seconds: 30)
        }
        var t = LiveBrain.Times(); t.patience = 0.2
        let still = ChatBrain(config: ProviderConfig(name: "test", baseURL: server.url, model: "m"), spend: SpendGuard(file: temp("spend.json")), trace: Trace())
        let b = LiveBrain(still, mini, eyes: Shown(), times: t), began = Mono.now
        #expect(await run(b).actions == [click7])
        #expect(Mono.now - began < 8)
        b.close()
    }

    @Test func aLineLostBeforeTheAnswer() async throws {
        let model = Model { _, t, _, n in t.close() }
        let o = await run(made(model).brain)
        #expect(o.actions == [click7] && o.error == nil)
    }

    /// Something was done already, so nobody else may start from the beginning.
    @Test func aLineLostInTheMiddleOfTheAnswer() async throws {
        let model = Model { _, t, _, n in
            t.say(["type": "response.output_text.delta", "delta": "click 12\nclick"])
            Thread.sleep(forTimeInterval: 0.1)
            t.close()
        }
        let o = await run(made(model).brain)
        #expect(o.actions == [click12])
        #expect(o.error?.kind == "connection" && o.error?.worthRetry == true)
    }

    @Test func anAnswerThatFailed() async throws {
        let model = Model { _, t, _, n in t.say(["type": "response.done", "response": ["id": "r", "status": "failed", "status_details": ["error": ["message": "quota"]]]]) }
        #expect(await run(made(model).brain).actions == [click7])
    }

    /// The last line may be half a line.
    @Test func aCutAnswerLosesItsLastLine() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\nclick 7"], status: "incomplete", usage: usage) }
        #expect(await run(made(model).brain).actions == [click12])
    }

    @Test func aStopStopsTheAnswer() async throws {
        let model = Model { m, t, _, n in
            t.say(["type": "response.created", "response": ["id": "r\(n)"]])
            if n == 1 { t.say(["type": "response.output_text.delta", "response_id": "r1", "delta": "click 7\n"]); return Model.end(t, n, "completed", usage) }
            t.say(["type": "response.output_text.delta", "response_id": "r0", "delta": "click 12\n"])
        }
        let s = made(model)
        let task = Task { () -> Int in
            var n = 0
            for try await e in s.brain.act(request) { if case .action = e { n += 1; withUnsafeCurrentTask { $0?.cancel() } } }
            return n
        }
        #expect(try await task.value == 1)
        #expect(await until { model.kinds("response.cancel").count == 1 })
        // No end was heard of the first answer: a new line takes over, or the usual brain does.
        let o = await run(s.brain)
        #expect(o.actions == [click7])
        // What was broken off counts as the most it may have cost.
        #expect(try s.money.today().usd > 0.001)
    }

    @Test func wordsOfABrokenAnswerAreNotTakenForTheNext() async throws {
        let model = Model { _, t, _, n in
            t.say(["type": "response.created", "response": ["id": "r\(n)"]])
            t.say(["type": "response.output_text.delta", "response_id": "r\(n)", "delta": n == 0 ? "click 12\n" : "click 7\n"])
            if n == 0 { Thread.detachNewThread { Thread.sleep(forTimeInterval: 0.15); t.say(["type": "response.output_text.delta", "response_id": "r0", "delta": "click 12\n"]); Model.end(t, 0, "cancelled", usage) } }
            else { Model.end(t, n, "completed", usage) }
        }
        let s = made(model)
        let task = Task { for try await e in s.brain.act(request) { if case .action = e { withUnsafeCurrentTask { $0?.cancel() } } } }
        try await task.value
        #expect(await run(s.brain).actions == [click7])
        #expect(model.lines == 1)
    }

    // MARK: when nobody may look

    /// Somebody said stop while the first question was on its way.
    @Test func aRestInTheMiddleKeepsTheEyesShut() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model)
        let answer = s.brain.act(BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve))
        s.brain.rest()
        for try await _ in answer {}
        for n in 1...8 { s.eyes.show(scene(n)); try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.messages.count == 1)
    }

    /// Talk in the room gets one picture at the most, and the sign "Live" would be hidden.
    @Test(arguments: [LiveModel.Way.pictures, .steps]) func wordsThatMayBeForOthersAreNoReasonToWatch(_ way: LiveModel.Way) async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model, way == .steps ? .same : mini)
        var on = s.brain.watching().makeAsyncIterator()
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve, isCertain: false))
        for n in 1...8 { s.eyes.show(scene(n)); try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.messages.count == (way == .steps ? 0 : 1))
        s.brain.close()
        #expect(await on.next() == nil)
    }

    @Test func aPictureThatWasTakenBackNeverGoesOut() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model)
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve))
        #expect(await until { s.eyes.show(scene(1)); return model.messages.count == 2 })
        for n in 2...8 { s.eyes.flash(scene(n)); try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.messages.count == 2)
    }

    /// The pictures of a busy screen never come between a question and the word that asks for its answer.
    @Test func nothingComesBetweenTheParts() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model, times: { $0.look = 0 })
        let busy = Task { var n = 0; while !Task.isCancelled { n += 1; s.eyes.show(scene(n % 12)); try? await Task.sleep(for: .milliseconds(3)) } }
        for _ in 0..<12 {
            let before = model.messages.count
            _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve))
            #expect(await until { model.messages.count > before + 1 })
        }
        busy.cancel()
        let all = model.all, asked = all.indices.filter { all[$0]["type"] as? String == "response.create" }
        #expect(asked.count == 12)
        for i in asked { #expect(((all[i - 1]["item"] as? [String: Any])?["id"] as? String) == all[i]["event_id"] as? String) }
    }

    /// It began to answer and then said nothing more.
    @Test func aLineThatGoesSilent() async throws {
        let model = Model { _, t, _, n in t.say(["type": "response.output_text.delta", "delta": "click 12\ncli"]) }
        let s = made(model, times: { $0.silence = 0.3 }), began = Mono.now
        let o = await run(s.brain)
        #expect(o.actions == [click12] && o.error?.kind == "connection")
        #expect(Mono.now - began < 8)
    }

    // MARK: the usual model watches

    @Test func theUsualModelSeesWhatHappenedInBetween() async throws {
        let model = Model { _, _, _, _ in }
        let s = made(model, .same, change: { $0.live = .same })
        func pictures(_ i: Int) throws -> (count: Int, words: String, system: String) {
            let body = try #require([String: Any].read(String(decoding: model.server.requests[i].body, as: UTF8.self)))
            let all = body["messages"] as? [[String: Any]] ?? [], content = all.last?["content"] as? [[String: Any]] ?? []
            return (content.filter { $0["type"] as? String == "image_url" }.count, content.compactMap { $0["text"] as? String }.joined(separator: "\n"), all.first?["content"] as? String ?? "")
        }
        #expect(await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve)).actions == [click7])
        let first = try pictures(0)
        #expect(first.count == 1 && !first.words.contains("Live picture"))
        #expect(first.system.contains("You watch the screen live"))
        for n in 1...5 { for _ in 0..<12 { s.eyes.show(scene(n)); try await Task.sleep(for: .milliseconds(10)) } }
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(6), map: twelve))
        let second = try pictures(1)
        #expect(second.count == 4 && second.words.contains("Live picture, 0.") && second.words.contains("The screen now:"))
        #expect(second.system == first.system, "the same words, so the service has them ready")
        // The newest one is the screen as it still is. It comes as the sharp picture, and takes no place from an older one.
        for n in [1, 2, 3, 4] { for _ in 0..<12 { s.eyes.show(scene(n)); try await Task.sleep(for: .milliseconds(10)) } }
        _ = await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(4), map: twelve))
        #expect(try pictures(2).count == 4)
        // They were seen now. And what belongs to a task that is over is never shown to the next one.
        for _ in 0..<12 { s.eyes.show(scene(7)); try await Task.sleep(for: .milliseconds(10)) }
        s.brain.rest()
        _ = await run(s.brain, BrainRequest(goal: "open it", history: [], frame: scene(8), map: twelve))
        #expect(try pictures(3).count == 1)
        #expect(model.lines == 0)
    }

    @Test func aModelWithoutEyesCannotWatch() {
        func live(_ sees: Bool) -> LiveModel? {
            ProviderConfig.known(name: "A", address: "https://example.com/v1", model: "m", key: nil, usdPerTask: 1, usdPerDay: 1,
                                 info: ModelInfo(id: "m", name: "M", seesPictures: sees), live: "same").live
        }
        #expect(live(true) == .same && live(false) == nil)
        #expect(LiveModel.offered(at: "https://example.com/v1") == [.same] && LiveModel.offered(at: "https://example.com/v1", seesPictures: false) == [])
    }

    // MARK: Google's own words

    @Test func geminiGetsAFunctionAndAnswersWithIt() async throws {
        let told = Told(), server = Server { r, c, _ in
            guard r.headers["upgrade"] != nil else { c.sse(); c.text("click 7\n"); c.end(usage: #"{"prompt_tokens":10,"completion_tokens":2}"#); return c.finish() }
            let t = c.talk(r)
            var n = 0
            while let m = t.hearJSON() {
                told.add(m)
                if m["setup"] != nil { t.say(["setupComplete": [String: Any]()]) }
                if m["clientContent"] != nil || m["toolResponse"] != nil {
                    n += 1
                    t.say(["serverContent": ["modelTurn": ["parts": [["inlineData": ["mimeType": "audio/pcm;rate=24000", "data": "AAAA"]]]]]])
                    t.say(["toolCall": ["functionCalls": [["id": "f\(n)", "name": "act", "args": ["lines": "click 12\nclick 7"]] as [String: Any]]]])
                    t.say(["usageMetadata": ["promptTokenCount": 2000, "responseTokenCount": 100, "promptTokensDetails": [["modality": "IMAGE", "tokenCount": 1000]]] as [String: Any]])
                }
            }
        }
        var c = ProviderConfig(name: "test", baseURL: server.url, model: "m"), times = LiveBrain.Times()
        times.look = 0.05
        let f = temp("keys.env")
        try "K=sk-very-secret-key\n".write(to: f, atomically: true, encoding: .utf8)
        c.key = .init(file: f.path, name: "K")
        let spend = SpendGuard(file: temp("spend.json")), eyes = Shown()
        let gemini = LiveModel(id: "gemini-live-1", name: "g", way: .video, dialect: .google, prices: LiveModel.known(at: "https://generativelanguage.googleapis.com/v1beta/openai")[0].prices)
        let brain = LiveBrain(ChatBrain(config: c, spend: spend, trace: Trace()), gemini, eyes: eyes, times: times)
        for _ in 0..<2 {
            #expect(await run(brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve)).actions == [click12, click7])
            #expect(await until { eyes.show(scene(3)); eyes.show(scene(4)); return told.all.contains { $0["realtimeInput"] != nil } })
        }
        let head = server.requests[0]
        #expect(head.path == "/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent", "no key in the address")
        #expect(head.headers["x-goog-api-key"] == "sk-very-secret-key" && head.headers["authorization"] == nil)
        let setup = try #require(told.all.first?["setup"] as? [String: Any])
        #expect(setup["model"] as? String == "models/gemini-live-1")
        let result = try #require(((told.all.last { $0["toolResponse"] != nil }?["toolResponse"] as? [String: Any])?["functionResponses"] as? [[String: Any]])?.first)
        #expect(result["id"] as? String == "f1" && (result["parts"] as? [Any])?.count == 1)
        #expect(((result["response"] as? [String: Any])?["result"] as? String)?.contains("Task: send it") == true)
        // Two answers with 1000 text tokens, 1000 of pictures and 100 out. The numbers came after the answers.
        let once: Double = 1000 * 0.75 + 1000 * 1 + 100 * 12, usd: Double = 2 * once / 1_000_000
        func today() -> Double { (try? spend.today().usd) ?? 0 }
        #expect(await until { abs(today() - usd) < 0.002 })
        // Where nothing has a name the usual model does the step.
        #expect(await run(brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: nil)).actions == [])
        brain.close()
    }

    // MARK: Qwen's own words

    @Test func qwenIsAskedInItsInstructions() async throws {
        let told = Told(), server = Server { r, c, _ in
            let t = c.talk(r)
            var n = 0
            t.say(["type": "session.created"])
            while let m = t.hearJSON() {
                told.add(m)
                if m["type"] as? String == "session.update" { t.say(["type": "session.updated"]) }
                guard m["type"] as? String == "response.create" else { continue }
                n += 1
                t.say(["type": "response.created", "response": ["id": "r\(n)"]])
                t.say(["type": "response.text.delta", "response_id": "r\(n)", "delta": "click 12\n"])
                t.say(["type": "response.done", "response": ["id": "r\(n)", "status": "completed", "usage": ["input_tokens": 1000, "output_tokens": 10]] as [String: Any]])
            }
        }
        let address = "https://dashscope-intl.aliyuncs.com/compatible-mode/v1", qwen = try #require(LiveModel.known(at: address).first)
        #expect(LiveModel.known(at: "https://abc.cn-beijing.maas.aliyuncs.com/v1") == [qwen] && LiveModel.known(at: "https://aliyuncs.com.example.org/v1").isEmpty)
        let c = ProviderConfig(name: "test", baseURL: server.url + "/compatible-mode/v1", model: "m")
        var times = LiveBrain.Times(); times.look = 0.05
        let eyes = Shown(), brain = LiveBrain(ChatBrain(config: c, spend: SpendGuard(file: temp("spend.json")), trace: Trace()), qwen, eyes: eyes, times: times)
        #expect(await run(brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve)).actions == [click12])
        #expect(await until { eyes.show(scene(3)); eyes.show(scene(4)); return told.all.last?["type"] as? String == "input_image_buffer.append" })
        #expect(await run(brain, BrainRequest(goal: "send it now", history: [], frame: scene(0), map: twelve)).actions == [click12])
        #expect(server.requests.map(\.path) == ["/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime"])
        let all = told.all, kinds = all.compactMap { $0["type"] as? String }
        #expect(kinds.first == "session.update" && Array(kinds.suffix(5)) == ["input_audio_buffer.append", "input_image_buffer.append", "input_audio_buffer.commit", "session.update", "response.create"])
        for (i, k) in kinds.enumerated() where k == "input_image_buffer.append" { #expect(kinds[i - 1] == "input_audio_buffer.append") }
        let words = try #require((all.last { $0["type"] as? String == "session.update" }?["session"] as? [String: Any])?["instructions"] as? String)
        #expect(words.contains("Task: send it now") && words.contains("You watch the screen live"))
        brain.close()
    }

    /// Google opens the line for everybody and hangs up when the key is wrong.
    @Test func aWrongKeyAtGoogle() async throws {
        let server = Server { r, c, _ in
            guard r.headers["upgrade"] != nil else { c.sse(); c.text("click 7\n"); c.end(); return c.finish() }
            let t = c.talk(r)
            _ = t.hear()
            t.close(1007, "API key not valid. Please pass a valid API key.")
            _ = t.hear()
        }
        var c = ProviderConfig(name: "Google", baseURL: server.url, model: "m")
        c.live = LiveModel(id: "gemini-live-1", name: "g", way: .video, dialect: .google)
        let still = ChatBrain(config: c, spend: SpendGuard(file: temp("spend.json")), trace: Trace())
        do { try await LiveBrain.tryOut(still); Issue.record("The key is wrong.") }
        catch { #expect((error as? LocalizedError)?.errorDescription == "Google did not accept the key for this live model.") }
        // The end is told twice, and still nobody knocks again soon.
        let brain = LiveBrain(still, c.live!, eyes: Shown())
        for _ in 0..<3 { #expect(await run(brain).actions == [click7]) }
        #expect(server.requests.filter { $0.headers["upgrade"] != nil }.count == 2)
    }

    // MARK: money

    /// Nobody can tell what a service had done already.
    @Test func aFaultInTheMiddleCountsAsTheMost() async throws {
        let model = Model { _, t, _, n in
            t.say(["type": "response.output_text.delta", "delta": "click 12\n"])
            t.say(["type": "error", "error": ["message": "server trouble"]])
        }
        let s = made(model), o = await run(s.brain)
        #expect(o.actions == [click12] && o.error != nil)
        #expect(try s.money.today().usd > 0.001)
        #expect(await until { model.ended == 1 })
    }

    /// Such a line cannot forget, so it is left early.
    @Test func aLongVideoBeginsAgain() async throws {
        let model = Model { _, t, _, n in
            Model.end(t, n, "completed", ["input_tokens": 17_000, "output_tokens": 5], output: [["id": "o\(n)", "type": "function_call", "name": "act", "call_id": "c\(n)", "arguments": #"{"lines":"click 12"}"#]])
        }
        let s = made(model, LiveModel(id: "google/gemini-4-live", name: "g", way: .video))
        for _ in 0..<2 { #expect(await run(s.brain).actions == [click12]) }
        #expect(model.lines == 2)
    }

    @Test func aLimitIsReachedBeforeAnythingIsSent() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let s = made(model, change: { $0.taskLimitUSD = 0.0005 })
        let o = await run(s.brain)
        #expect(o.error?.kind == "task money limit")
        #expect(model.messages.isEmpty && model.server.requests.count == 1)
    }

    /// The service says what the whole session has cost. It may say it before or after its answer, and it is never counted twice.
    @Test func whatTheServiceSaysCounts() async throws {
        let model = Model { _, t, _, n in
            t.say(["type": "openrouter.session.cost", "cost_dollars": 0.01 * Double(n + 1)])
            Model.say(t, n, ["click 12\n"], usage: usage)
        }
        let s = made(model)
        #expect(abs((await run(s.brain).usage?.usd ?? 0) - 0.01) < 1e-9)
        #expect(abs((await run(s.brain).usage?.usd ?? 0) - 0.01) < 1e-9)
        #expect(abs(try s.money.today().usd - 0.02) < 1e-9)
    }

    @Test func anUnknownPriceIsGuessedHigh() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: usage) }
        let o = await run(made(model, LiveModel(id: "mine", name: "mine")).brain)
        #expect((o.usage?.usd ?? 0) > 0.01)
    }

    /// Such a line keeps all it has seen, so a new one takes over when it has become dear.
    @Test func aLongTalkBeginsAgain() async throws {
        let model = Model { _, t, _, n in Model.say(t, n, ["click 12\n"], usage: ["input_tokens": 70_000, "output_tokens": 5]) }
        let s = made(model)
        _ = await run(s.brain)
        _ = await run(s.brain)
        #expect(model.lines == 2)
    }

    // MARK: video

    @Test func aVideoModelCallsOurFunction() async throws {
        let model = Model { _, t, _, n in
            t.say(["type": "response.created", "response": ["id": "r\(n)"]])
            t.say(["type": "response.output_audio.delta", "response_id": "r\(n)", "delta": "AAAA"])
            let call: [String: Any] = ["id": "out\(n)", "type": "function_call", "name": "act", "call_id": "c\(n)", "arguments": #"{"lines":"click 12\nclick 7"}"#]
            if n == 0 { t.say(["type": "response.function_call_arguments.done", "response_id": "r0", "call_id": "c0", "arguments": call["arguments"]!]) }
            Model.end(t, n, "completed", usage, output: [call])
        }
        let s = made(model, LiveModel(id: "google/gemini-3.8-live", name: "g", way: .video))
        for _ in 0..<2 {
            #expect(await run(s.brain, BrainRequest(goal: "send it", history: [], frame: scene(0), map: twelve)).actions == [click12, click7])
        }
        let session = try #require(model.kinds("session.update").first?["session"] as? [String: Any])
        let tools = session["tools"] as? [[String: Any]] ?? []
        #expect(tools.first?["name"] as? String == "act")
        #expect(model.kinds("response.create").count == 1)
        // The second question is the result of the first call.
        let result = try #require(model.kinds("conversation.item.create").last?["item"] as? [String: Any])
        let output = result["output"] as? String ?? ""
        #expect(result["call_id"] as? String == "c0")
        #expect(output.contains("Task: send it"))
        #expect(await until { s.eyes.show(scene(4)); return model.kinds("input_video_buffer.append").count >= 2 })
        #expect(model.kinds("conversation.item.delete").isEmpty)
    }

    // MARK: trying it out

    @Test func tryingItOutAsksNothing() async throws {
        let model = Model { _, _, _, _ in }
        var c = ProviderConfig(name: "test", baseURL: model.server.url, model: "m")
        c.live = mini
        let file = temp("spend.json")
        try await LiveBrain.tryOut(ChatBrain(config: c, spend: SpendGuard(file: file), trace: Trace()))
        #expect(model.lines == 1 && model.all.count == 1)
        #expect(await until { model.ended == 1 })
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test(arguments: [(401, "key"), (404, "not found"), (500, "(500)")]) func whatIsSaidWhenItIsRefused(_ status: Int, _ words: String) async throws {
        let model = Model(refuse: status) { _, _, _, _ in }
        var c = ProviderConfig(name: "test", baseURL: model.server.url, model: "m")
        c.live = mini
        do {
            try await LiveBrain.tryOut(ChatBrain(config: c, spend: SpendGuard(file: temp("spend.json")), trace: Trace()))
            Issue.record("It was refused.")
        } catch { #expect((error as? LocalizedError)?.errorDescription?.contains(words) == true) }
    }

    // MARK: addresses

    @Test func theAddressOfTheLine() throws {
        func address(_ base: String, _ id: String) throws -> String { try ProviderConfig(name: "", baseURL: base, model: "").liveAddress(LiveModel(id: id, name: "")).absoluteString }
        #expect(try address("https://openrouter.ai/api/v1", "openai/gpt-realtime-2.1") == "wss://openrouter.ai/api/alpha/realtime?model=openai/gpt-realtime-2.1")
        #expect(try address("https://api.openai.com/v1", "gpt-realtime-2.1") == "wss://api.openai.com/v1/realtime?model=gpt-realtime-2.1")
        #expect(try address("http://127.0.0.1:8000/v1", "mine") == "ws://127.0.0.1:8000/v1/realtime?model=mine")
        #expect(throws: BrainError.badBaseURL) { try address("http://example.com/v1", "mine") }
    }

    @Test func whatThePersonChose() {
        #expect(LiveModel.chosen(" ", at: "https://openrouter.ai/api/v1") == nil)
        #expect(LiveModel.chosen("google/gemini-3.8-live", at: "https://openrouter.ai/api/v1")?.way == .video)
        #expect(LiveModel.chosen("my-model", at: "http://127.0.0.1:8000/v1") == LiveModel(id: "my-model", name: "my-model"))
        func live(_ address: String) -> LiveModel? {
            ProviderConfig.known(name: "A", address: address, model: "m", key: nil, usdPerTask: 1, usdPerDay: 1, live: "my-model").live
        }
        #expect(live("http://127.0.0.1:8000/v1")?.prices == .free)
        #expect(live("https://example.com/v1") == LiveModel(id: "my-model", name: "my-model"), "counted with a high guess")
    }
}
