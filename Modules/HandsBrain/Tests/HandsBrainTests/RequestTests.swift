#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsBrain
import HandsPretendServer

/// The request as it leaves. Nothing here calls a real service.
@Suite(.serialized) struct RequestTests {
    private let answers: @Sendable (Server.Request, Server.Connection, Int) -> Void = { r, c, _ in
        guard r.json["stream"] as? Bool == true else {
            c.head(200)
            c.write(#"{"provider":"Fast Co","choices":[{"message":{"content":"yes"}}],"usage":{"prompt_tokens":9,"completion_tokens":1}}"#.utf8)
            return
        }
        c.sse(); c.event(#"{"provider":"Fast Co","choices":[{"delta":{"content":"click 12"}}]}"#)
        c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":3,"prompt_tokens_details":{"cached_tokens":896}}"#)
    }
    private let privately: JSONValue = .object(["zdr": .bool(true), "data_collection": .string("deny")])

    /// The service keeps the start of a prompt for the next request, but only one that saw it before has it.
    @Test func aSessionStaysWithOneProviderThatStartsFast() async throws {
        let server = Server(answers), trace = Trace()
        let b = brain(server, trace: trace) { $0.extraBody = ["provider": privately]; $0.key = testKey() }
        b.isOpenRouter = true
        _ = await run(b); _ = await run(b, BrainRequest(goal: "something else", history: [], frame: nil, map: nil))
        _ = try await b.check(request); _ = try await b.meant("hello", after: "")
        let sent = server.requests.map(\.json)
        let ids = Set(sent.compactMap { $0["session_id"] as? String })
        #expect(sent.count == 4 && ids.count == 1 && UUID(uuidString: ids.first ?? "") != nil && sent.allSatisfy { $0["session_id"] != nil })
        for body in sent {
            let provider = try #require(body["provider"] as? [String: Any])
            #expect(provider["zdr"] as? Bool == true && provider["data_collection"] as? String == "deny", "privacy stays")
            #expect((provider["preferred_max_latency"] as? [String: Any])?["p50"] as? Int == 1 && provider.count == 3)
        }
        let other = brain(server) { $0.key = testKey() }
        other.isOpenRouter = true
        _ = await run(other)
        #expect(server.requests.last?.json["session_id"] as? String != ids.first, "it lives as long as the app and says nothing about the person")
        // So the log shows whether it worked.
        #expect(trace.all().filter { $0.name == "brain.provider" }.map(\.tag) == ["Fast Co", "Fast Co", "Fast Co", "Fast Co"])
        #expect(trace.all().first { $0.name == "brain.finished" }?.numbers["cached"] == 896)
    }

    /// The fourth answer does not begin. The third company would be asked for the rest of the day.
    @Test(arguments: [true, false]) func aCompanyThatIsSlowTodayIsLeft(_ isOpenRouter: Bool) async {
        let answers = answers
        let server = Server { r, c, n in
            if n == 3 { c.sse(); for _ in 0..<12 { c.write(": ping\n\n".utf8); Thread.sleep(forTimeInterval: 0.05) } }
            answers(r, c, n)
        }
        let trace = Trace(), b = brain(server, trace: trace) { $0.key = testKey() }
        b.isOpenRouter = isOpenRouter; b.pace.least = 0.15
        for _ in 0..<3 { _ = await run(b) }
        let start = Mono.now, o = await run(b)
        #expect(o.actions == [.click(.element(12))] && o.error == nil)
        #expect(server.requests.count == (isOpenRouter ? 5 : 4))
        let ids = server.requests.map { $0.json["session_id"] as? String }
        if isOpenRouter {
            #expect(Mono.now - start < 0.5 && Set(ids.prefix(4)).count == 1 && ids[4] != ids[3])
            #expect(trace.all().contains { $0.name == "brain.slow" })
        }
    }

    /// It has begun when its thoughts come, also when the words take longer.
    @Test func aCompanyThatThinksAloudIsNotLeft() async {
        let server = Server { r, c, n in
            if n == 3 {
                c.sse()
                for _ in 0..<8 { c.event(#"{"choices":[{"delta":{"reasoning":"hm "}}]}"#); Thread.sleep(forTimeInterval: 0.05) }
            }
            answers(r, c, n)
        }
        let b = brain(server) { $0.key = testKey() }
        b.isOpenRouter = true; b.pace.least = 0.15
        for _ in 0..<3 { _ = await run(b) }
        let o = await run(b)
        #expect(o.actions == [.click(.element(12))] && o.error == nil && server.requests.count == 4)
    }

    /// A second try would pass the limit of the task, so the first one is waited for.
    @Test(arguments: [0.025, 0.05]) func nearTheLimitASlowAnswerIsWaitedFor(_ limit: Double) async throws {
        let server = Server { _, c, n in
            if n == 3 { c.sse(); Thread.sleep(forTimeInterval: 0.4) } else { c.sse() }
            c.text("click 12"); c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":3,"cost":0.001}"#)
        }
        let file = temp("spend.json")
        let b = brain(server, spend: file) { $0.key = testKey(); $0.prices = .init(input: 1, output: 10); $0.maxOutputTokens = 1000; $0.taskLimitUSD = limit }
        b.isOpenRouter = true; b.pace.least = 0.15
        for _ in 0..<3 { _ = await run(b) }
        let before = try SpendGuard(file: file).today().usd, o = await run(b), paid = try SpendGuard(file: file).today().usd - before
        #expect(o.error == nil && o.actions == [.click(.element(12))])
        #expect(server.requests.count == (limit > 0.03 ? 5 : 4))
        // What the pill shows is what the day counts.
        #expect(abs((o.usage?.usd ?? 0) - paid) < 1e-9 && (limit > 0.03 ? paid > 0.002 : abs(paid - 0.001) < 1e-9), "\(paid)")
    }

    /// The first word and the end of the patience can come at the same moment.
    @Test func anAnswerThatHasBegunIsNeverCut() async {
        var bad = 0
        for i in 0..<60 {
            let wait = 0.05 + Double(i % 12) * 0.0005 - 0.003
            let server = Server { _, c, n in
                c.sse()
                if n == 0 { Thread.sleep(forTimeInterval: wait) }
                c.text("click 12\n"); c.text("click 7\n"); c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":3,"cost":0.001}"#)
            }
            let b = brain(server) { $0.key = testKey() }
            b.isOpenRouter = true; b.pace.least = 0.05
            for _ in 0..<9 { b.pace.took(0.001) }
            let o = await run(b)
            if o.error != nil || o.actions.count != 2 { bad += 1 }
        }
        #expect(bad == 0)
    }

    /// A model that thinks for long is slow with every company.
    @Test func patienceGrowsWithWhatIsUsual() {
        let p = Pace()
        #expect(p.patience == nil)
        for _ in 0..<3 { p.took(1.2) }
        #expect(p.patience == 2.5)
        for _ in 0..<9 { p.took(6) }
        #expect(p.patience == 12)
    }

    @Test func otherServersGetNothingExtra() async {
        let server = Server(answers)
        _ = await run(brain(server))
        #expect(Set(server.requests[0].json.keys) == ["model", "messages", "stream", "temperature", "max_tokens", "stream_options"])
    }

    @Test func aChoiceInTheSettingsWins() async throws {
        let server = Server(answers)
        let b = brain(server) { $0.key = testKey(); $0.extraBody = ["provider": .object(["preferred_max_latency": .number(5)]), "session_id": .string("mine")] }
        b.isOpenRouter = true
        _ = await run(b)
        #expect(server.requests[0].json["session_id"] as? String == "mine")
        #expect((server.requests[0].json["provider"] as? [String: Any])?["preferred_max_latency"] as? Int == 5)
    }

    /// What does not change comes first, or nothing after it can be kept.
    @Test func eachRequestBeginsLikeTheOneBefore() async throws {
        let server = Server(answers), b = brain(server)
        var r = request
        _ = await run(b, r)
        r.history.append(Turn(.note, "After that: something.")); r.frame = picture(400, 300); r.map = map([])
        _ = await run(b, r)
        func parts(_ i: Int) throws -> (String, [[String: Any]]) {
            let m = try #require(server.requests[i].json["messages"] as? [[String: Any]])
            return (try #require(m[0]["content"] as? String), try #require(m[1]["content"] as? [[String: Any]]))
        }
        let (system, first) = try parts(0), (again, second) = try parts(1)
        #expect(system == again && system == Prompt.system(.pixels))
        let old = try #require(first[0]["text"] as? String), new = try #require(second[0]["text"] as? String)
        #expect(new.hasPrefix(old) && new != old, "the history only grows")
        #expect(second.map { $0["type"] as? String } == ["text", "image_url", "text"])
    }

    /// DeepSeek itself counts in its own field.
    @Test func whatWasKeptIsReadFromEitherField() async {
        let server = Server { _, c, _ in c.sse(); c.text("click 12"); c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":3,"prompt_cache_hit_tokens":640}"#) }
        #expect(await run(brain(server)).usage?.cachedTokens == 640)
    }

    @Test func anUnreadableLineLeavesItsShapeInTheLog() async {
        let server = Server { _, c, _ in c.sse(); c.text("I will press the secret button\nclick Secret\nclick 1"); c.end("length") }
        let trace = Trace()
        #expect(await run(brain(server, trace: trace)).unreadable.count == 3)
        let marks = trace.all().filter { $0.name == "brain.unreadable" }
        #expect(marks.map(\.tag) == ["sentence", "click word", "cut click number"] && marks.map { $0.numbers["words"] } == [6, 2, 2])
    }
}

private func testKey() -> ProviderConfig.KeySource {
    let file = temp("keys.env")
    try! "TEST_KEY=x\n".write(to: file, atomically: true, encoding: .utf8)
    return .init(file: file.path, name: "TEST_KEY")
}

/// A model repeats what it reads. A point of the screen, read as a point of the picture, would be a click in the wrong place.
@Test func pointsInTheHistoryArePointsOfThePicture() {
    let did = ["click point 900,650", "drag button \"A\" to point 100,50", "type \"point 900,650\"", "fill point 900,650 with \"point 900,650\"", "click point 5000,5"].map { Turn(.hands, $0) }
        + [Turn(.note, "click point 900,650 failed: it moved"), Turn(.user, "click point 900,650")]
    let r = BrainRequest(goal: "g", history: did, frame: nil, map: nil)
    #expect(Prompt.history(r, frame: picture(), coordinates: .pixels) == """
    Task: g
    did: click 400 300
    did: drag button "A" to 0 0
    did: type "point 900,650"
    did: fill 400 300 with "point 900,650"
    did: click outside the picture
    note: click 400 300 failed: it moved
    user: click point 900,650
    """)
    #expect(Prompt.history(r, frame: picture(), coordinates: .norm1000).contains("did: click 500 500\n"))
}

@Test func thePromptSaysThatNewWordsCanReplaceTheTask() {
    #expect(Prompt.system(.pixels).contains("The last user line counts most. It can correct the task, or be a new wish that replaces it."))
}
