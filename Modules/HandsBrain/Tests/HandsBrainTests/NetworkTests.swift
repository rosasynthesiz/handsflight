import Foundation
import HandsCore
import Testing
@testable import HandsBrain
import HandsPretendServer

@Suite(.serialized) struct Network {
    @Test func streamsActionsAndUsage() async throws {
        let server = Server { _, c, _ in
            c.sse()
            c.write(": OPENROUTER PROCESSING\n\n".utf8)
            let reply = "data: {\"choices\":[{\"delta\":{\"content\":\"fill 7 | வணக்கம்\\nclick 12\"}}]}\n\n"
            for b in reply.utf8 { c.write([b]); Thread.sleep(forTimeInterval: 0.0002) }
            c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":100,"prompt_tokens_details":{"cached_tokens":400}}"#)
        }
        let trace = Trace()
        let spend = temp("spend.json")
        let o = await run(brain(server, spend: spend, trace: trace) {
            $0.prices = .init(input: 1, output: 10, cachedInput: 0.5)
            $0.extraBody = ["reasoning_effort": .string("none"), "stream_options": .null, "max_tokens": .number(64)]
        })
        #expect(o.error == nil)
        #expect(o.actions == [.fill(.element(7), "வணக்கம்"), .click(.element(12))])
        #expect(o.usage == Usage(inputTokens: 1000, cachedTokens: 400, outputTokens: 100, usd: 0.0018))
        #expect(try SpendGuard(file: spend).today().usd == 0.0018)
        #expect(trace.all().map(\.name) == ["brain.sent", "brain.firstToken", "brain.firstAction", "brain.finished"])
        let body = server.requests[0].json
        #expect(server.requests[0].path == "/v1/chat/completions")
        #expect(body["reasoning_effort"] as? String == "none")
        #expect(body["stream_options"] == nil)
        #expect(body["max_tokens"] as? Int == 64)
        #expect(body["temperature"] as? Int == 0)
        #expect(body["stream"] as? Bool == true)
        #expect(server.requests[0].headers["authorization"] == nil)
        let parts = (body["messages"] as! [[String: Any]])[1]["content"] as! [[String: Any]]
        #expect(parts.map { $0["type"] as! String } == ["text", "image_url", "text"])
        #expect(parts[0]["text"] as? String == "Task: send it\ndid: click 7")
    }

    @Test func actionArrivesWhileTheStreamIsStillOpen() async throws {
        let server = Server { _, c, _ in c.sse(); c.text("click 12\n"); Thread.sleep(forTimeInterval: 0.6); c.text("click 7\n"); c.end() }
        let start = Mono.now
        var times: [Double] = []
        for try await e in brain(server).act(request) { if case .action = e { times.append(Mono.ms(since: start)) } }
        print("slow stream: first action \(Int(times[0])) ms, second \(Int(times[1])) ms")
        // The time between the two tells it. How long the first one takes depends on how many other tests run right then.
        #expect(times[1] - times[0] > 400)
    }

    @Test func cancelStopsTheRequest() async throws {
        let closed = Box()
        let server = Server { _, c, _ in c.sse(); c.text("click 12\n"); closed.set(c.waitForClose()) }
        let b = brain(server)
        let first = Box()
        let task = Task { () -> Double in
            do { for try await _ in b.act(request) { first.set(Mono.now) } } catch {}
            return Mono.now
        }
        while first.value == nil { try await Task.sleep(for: .milliseconds(2)) }
        let cancelled = Mono.now
        task.cancel()
        let ended = (await task.value - cancelled) * 1000
        for _ in 0..<500 where closed.value == nil { try await Task.sleep(for: .milliseconds(2)) }
        let seen = (try #require(closed.value) - cancelled) * 1000
        print("cancel: consumer ended in \(ended) ms, server saw the close in \(seen) ms")
        #expect(ended < 20)
        #expect(seen < 20)
    }

    @Test func errorInsideTheStream() async {
        let server = Server { _, c, _ in c.sse(); c.event(#"{"error":{"message":"bad thing sk-abc***xyz","code":400}}"#) }
        let o = await run(brain(server))
        #expect(o.error == .provider("bad thing [key]"))
        #expect(server.requests.count == 1)

        let busy = Server { _, c, i in
            c.sse()
            if i == 0 { c.event(#"{"error":{"message":"busy","code":429}}"#) } else { c.text("click 12"); c.end() }
        }
        #expect(await run(brain(busy)).actions == [.click(.element(12))])
        #expect(busy.requests.count == 2)
    }

    @Test func retriesOnce() async {
        for status in [429, 500, 503] {
            let server = Server { _, c, i in
                if i == 0 { c.head(status, ["Retry-After": "0"]) } else { c.sse(); c.text("click 12"); c.end() }
            }
            #expect(await run(brain(server)).actions == [.click(.element(12))])
            #expect(server.requests.count == 2)
        }
        let down = Server { _, c, _ in c.head(500); c.write(#"{"error":{"message":"down"}}"#.utf8) }
        #expect(await run(brain(down)).error == .http(500, "down"))
        #expect(down.requests.count == 2)
    }

    @Test func retriesAfterALostConnection() async {
        let dropped = Server { _, c, i in if i > 0 { c.sse(); c.text("click 12"); c.end() } }
        #expect(await run(brain(dropped)).actions == [.click(.element(12))])
        let early = Server { _, c, i in c.sse(); if i > 0 { c.text("click 12"); c.end() } else { c.text("cli") } }
        let o = await run(brain(early))
        #expect(o.actions == [.click(.element(12))] && o.unreadable.isEmpty)
        #expect(early.requests.count == 2)
    }

    @Test func noRetryOnceAnActionIsOutOrForClientErrors() async {
        let server = Server { _, c, _ in c.sse(); c.text("click 12\ntype half") }
        let o = await run(brain(server))
        #expect(o.actions == [.click(.element(12))])   // the cut line is never typed
        #expect(o.error == .connection("The reply ended early."))
        #expect(server.requests.count == 1)

        for (status, headers) in [(400, [:]), (401, [:]), (429, ["Retry-After": "30"])] {
            let s = Server { _, c, _ in c.head(status, headers) }
            #expect(await run(brain(s)).error == (status == 401 ? .keyRefused(service: "The service") : .http(status, "")))
            #expect(s.requests.count == 1)
        }
    }

    @Test func replyCutByTheTokenLimitIsNotActedOn() async {
        let server = Server { _, c, _ in c.sse(); c.text("click 12\ntype Dear si"); c.end("length") }
        let o = await run(brain(server))
        #expect(o.actions == [.click(.element(12))])
        #expect(o.unreadable == ["type Dear si"])
        #expect(o.error == nil)
    }

    @Test func firstTokenTimeout() async {
        let server = Server { _, c, _ in c.sse(); for _ in 0..<40 { c.write(": ping\n\n".utf8); Thread.sleep(forTimeInterval: 0.05) } }
        let start = Mono.now
        let o = await run(brain(server) { $0.firstTokenTimeoutMs = 250 })
        #expect(o.error == .timeout)
        #expect(Mono.ms(since: start) < 700)
        #expect(server.requests.count == 1)
    }

    @Test func redirectsAreNotFollowed() async throws {
        let key = temp("keys.env")
        try "TEST_KEY=abc123".write(to: key, atomically: true, encoding: .utf8)
        let other = Server { _, c, _ in c.sse(); c.text("click 12"); c.end() }
        for status in [301, 302, 307, 308] {
            let server = Server { _, c, _ in c.head(status, ["Location": other.url + "/chat/completions"]) }
            let b = brain(server) { $0.key = .init(file: key.path, name: "TEST_KEY") }
            #expect(await run(b).error == .http(status, ""))
            _ = try? await b.listModels()
            _ = try? await b.check(request)
            await b.warm()
        }
        #expect(other.requests.isEmpty)
    }

    @Test func keyIsReadAsDataAtRequestTime() async throws {
        let file = temp("keys.env")
        let server = Server { r, c, _ in c.head(401); c.write(#"{"error":{"message":"wrong key \#(r.headers["authorization"]!.dropFirst(7))"}}"#.utf8) }
        let b = brain(server) { $0.key = .init(file: file.path, name: "TEST_KEY") }
        #expect(await run(b).error == .noKey(name: "TEST_KEY", file: file.path))
        #expect(server.requests.isEmpty)
        try "# TEST_KEY=no\nOTHER_TEST_KEY=no\nexport TEST_KEY=\"$(echo plain)secret\"\n".write(to: file, atomically: true, encoding: .utf8)
        let error = try #require(await run(b).error)
        #expect(server.requests[0].headers["authorization"] == "Bearer $(echo plain)secret")
        #expect(!"\(error)".contains("secret") && !"\(b.config)".contains("secret"))
    }

    @Test func keyOnlyGoesOverHTTPSOrLoopback() async {
        for url in ["http://example.com/v1", "http://192.168.1.5/v1", "ftp://127.0.0.1", "https://u:p@example.com"] {
            let b = ChatBrain(config: .init(name: "x", baseURL: url, model: "m"), spend: SpendGuard(file: temp("s.json")))
            #expect(await run(b).error == .badBaseURL, "\(url)")
        }
    }

    @Test func moneyLimits() async throws {
        let server = Server { _, c, _ in c.sse(); c.text("click 12"); c.end(usage: #"{"prompt_tokens":1000,"completion_tokens":0}"#) }
        let file = temp("spend.json")
        func priced(_ c: inout ProviderConfig) {
            // Room for the instructions, which count before the answer says what it really was.
            c.prices = .init(input: 1000, output: 1); c.dailyLimitUSD = 2.9; c.maxOutputTokens = 10
        }
        #expect(await run(brain(server, spend: file, priced)).usage?.usd == 1)
        #expect(await run(brain(server, spend: file, priced)).usage?.usd == 1)
        // A new guard reads the same file.
        let blocked = await run(brain(server, spend: file) { priced(&$0); $0.dailyLimitUSD = 2 })
        #expect(blocked.error == .dailyLimit(spent: 2, limit: 2))
        await #expect(throws: BrainError.self) { try await brain(server, spend: file) { priced(&$0); $0.dailyLimitUSD = 2 }.check(request) }
        #expect(server.requests.count == 2)

        // Next day the total starts again.
        let tomorrow = SpendGuard(file: file, now: { Date().addingTimeInterval(86_400 * 2) })
        #expect(try tomorrow.today().usd == 0)

        let task = brain(server) { priced(&$0); $0.dailyLimitUSD = nil; $0.taskLimitUSD = 1.9 }
        #expect(await run(task).error == nil)
        guard case .taskLimit? = await run(task).error else { Issue.record("task limit"); return }
        task.beginTask()
        #expect(await run(task).error == nil)

        try Data("junk".utf8).write(to: file)
        #expect(await run(brain(server, spend: file, priced)).error == .spendFileUnreadable(file.path))
    }

    @Test func missingPrices() async throws {
        let server = Server { _, c, _ in c.sse(); c.text("click 12"); c.end(usage: #"{"prompt_tokens":50,"completion_tokens":5}"#) }
        #expect(await run(brain(server) { $0.requirePrices = true }).error == .priceRequired)
        #expect(server.requests.isEmpty)
        let file = temp("spend.json")
        #expect(await run(brain(server, spend: file) { $0.dailyLimitUSD = 1 }).error == nil)
        #expect(try SpendGuard(file: file).today().tokens == 55)
    }

    @Test func cancelledRequestIsStillCounted() async throws {
        let server = Server { _, c, _ in c.sse(); c.text("click 12\n"); _ = c.waitForClose() }
        let file = temp("spend.json")
        let b = brain(server, spend: file) { $0.prices = .init(input: 1, output: 1) }
        for try await e in b.act(request) { if case .action = e { break } }
        for _ in 0..<200 where try SpendGuard(file: file).today().usd == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try SpendGuard(file: file).today().usd > 0)
    }

    @Test func theReportedChargeCountsBeforeOurPrices() async throws {
        for (usage, expected) in [(#"{"prompt_tokens":1000,"completion_tokens":0,"cost":0.25}"#, 0.25),
                                  (#"{"prompt_tokens":1000,"completion_tokens":0,"cost":0}"#, 0),
                                  (#"{"prompt_tokens":1000,"completion_tokens":0}"#, 1)] {
            let server = Server { _, c, _ in c.sse(); c.text("click 12"); c.end(usage: usage) }
            let file = temp("spend.json")
            #expect(await run(brain(server, spend: file) { $0.prices = .init(input: 1000, output: 1) }).usage?.usd == expected)
            #expect(try SpendGuard(file: file).today().usd == expected)
        }
    }

    @Test func aLimitHoldsWithoutKnownPrices() async throws {
        func config(_ url: String, _ change: (inout ProviderConfig) -> Void) -> ProviderConfig {
            var c = ProviderConfig(name: "x", baseURL: url, model: "m"); change(&c); return c
        }
        let high = ProviderConfig.Prices(input: 3, output: 15)
        #expect(config("https://example.com/v1") { $0.taskLimitUSD = 1 }.assumedPrices == high)
        #expect(config("https://example.com/v1") { $0.dailyLimitUSD = 1 }.assumedPrices == high)
        #expect(config("https://example.com/v1") { _ in }.assumedPrices == nil)
        #expect(config("https://example.com/v1") { $0.dailyLimitUSD = 1; $0.prices = .init(input: 1, output: 1) }.assumedPrices == nil)
        #expect(config("http://127.0.0.1:1/v1") { $0.dailyLimitUSD = 1 }.assumedPrices == nil)

        // A reply of a million tokens may cost 15 dollars, so a second one does not fit under 20.
        let server = Server { _, c, _ in c.sse(); c.text("click 12\n"); _ = c.waitForClose() }
        let file = temp("spend.json")
        let b = brain(server, spend: file) { $0.dailyLimitUSD = 20; $0.maxOutputTokens = 1_000_000 }
        b.assumedPrices = high
        for try await e in b.act(request) {
            guard case .action = e else { continue }
            guard case .dailyLimit? = await run(b).error else { Issue.record("a parallel request passed the limit"); break }
            break
        }
        for _ in 0..<200 where try SpendGuard(file: file).today().usd == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try SpendGuard(file: file).today().usd > 15)
        guard case .dailyLimit? = await run(b).error else { Issue.record("a cancelled request was not counted"); return }
        #expect(server.requests.count == 1)
    }

    @Test func aCancelledReplyCountsAsMuchAsItMayCost() async throws {
        let server = Server { _, c, _ in c.sse(); c.text("click 12\n"); _ = c.waitForClose() }
        let file = temp("spend.json")
        // The length that is really asked for decides, also when it comes from extraBody.
        let b = brain(server, spend: file) {
            $0.prices = .init(input: 0, output: 1000); $0.dailyLimitUSD = 3; $0.maxOutputTokens = 10; $0.extraBody = ["max_tokens": .number(2000)]
        }
        for try await e in b.act(request) { if case .action = e { break } }
        for _ in 0..<200 where try SpendGuard(file: file).today().usd == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try SpendGuard(file: file).today().usd == 2)
        guard case .dailyLimit? = await run(b).error else { Issue.record("limit passed"); return }
    }

    @Test func theDailyLimitHoldsWhenTheFileCannotBeWritten() async throws {
        let folder = temp("spend.json").deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let spend = SpendGuard(file: folder.appending(path: "spend.json"))
        try spend.reserve(1, daily: 1.5, perTask: nil)
        spend.settle(reserved: 1, usd: 1, tokens: 1)
        #expect(throws: BrainError.dailyLimit(spent: 1, limit: 1.5)) { try spend.reserve(1, daily: 1.5, perTask: nil) }
    }

    @Test func aReplyThatEndedInTroubleIsNotActedOn() async {
        for reason in ["error", "max_tokens", "insufficient_system_resource"] {
            let server = Server { _, c, _ in c.sse(); c.text("click 7\nclick 12"); c.end(reason) }
            let o = await run(brain(server))
            #expect(o.actions == [.click(.element(7))] && o.unreadable == ["click 12"], "\(reason)")
        }
    }

    @Test func checkIsStrict() async throws {
        #expect(ChatBrain.verdict(#"{"verdict":"success","reason":"x"}"#) == .success)
        #expect(ChatBrain.verdict("```json\n{\"verdict\":\"not_yet\",\"reason\":\"form open\"}\n```") == .notYet("form open"))
        for bad in ["yes", #"I think {"verdict":"success"}"#, #"{"verdict":"ok"}"#, #"{"done":true}"#, ""] {
            #expect(ChatBrain.verdict(bad) == .unknown("The answer was not clear."), "\(bad)")
        }
        let server = Server { _, c, _ in
            c.head(200)
            c.write(#"{"choices":[{"message":{"content":"{\"verdict\":\"success\"}"}}],"usage":{"prompt_tokens":9,"completion_tokens":3}}"#.utf8)
        }
        #expect(try await brain(server).check(request) == .success)
        #expect(server.requests[0].json["stream"] as? Bool == false)
    }

    /// The server may have read the words and charge for them.
    @Test func aCheckThatIsCutOffCountsAsMoney() async throws {
        let file = temp("spend.json"), dropped = Server { _, _, _ in }
        await #expect(throws: BrainError.self) { try await brain(dropped, spend: file) { $0.prices = .init(input: 1, output: 1) }.meant("hello", after: "") }
        #expect(try SpendGuard(file: file).today().usd > 0)
        let other = temp("spend.json"), refused = Server { _, c, _ in c.head(500) }
        await #expect(throws: BrainError.self) { try await brain(refused, spend: other) { $0.prices = .init(input: 1, output: 1) }.meant("hello", after: "") }
        #expect(try SpendGuard(file: other).today().usd == 0)
    }

    @Test func meantSendsOnlyTheWords() async throws {
        for (reply, want) in [("yes", true), ("Yes.", true), ("no", false), ("**No**", false), ("", false), ("maybe", false), ("Not sure. no", false)] {
            let server = Server { _, c, _ in
                c.head(200)
                c.write(#"{"choices":[{"message":{"content":"\#(reply)"}}],"usage":{"prompt_tokens":9,"completion_tokens":1}}"#.utf8)
            }
            #expect(try await brain(server).meant("what does this say", after: "It just asked the person: Which file?") == want, "\(reply)")
            let messages = try #require(server.requests[0].json["messages"] as? [[String: Any]])
            let text = try #require(messages.last?["content"] as? String, "plain text, so no picture")
            #expect(text.contains("what does this say") && text.contains("Which file?") && messages.count == 2)
        }
    }

    @Test func listsModelsLive() async throws {
        let server = Server { _, c, _ in c.head(200); c.write(#"{"data":[{"id":"a/b"},{"id":"c"}]}"#.utf8) }
        #expect(try await brain(server).listModels() == [ModelInfo(id: "a/b"), ModelInfo(id: "c")])
        #expect(server.requests[0].path == "/v1/models")
        #expect(try await brain(server).credit() == nil, "only OpenRouter tells")
        #expect(server.requests.map(\.path) == ["/v1/models", "/v1/models"], "the free list checks the key")
    }

    /// Entries copied from OpenRouter's list on 2026-12-26.
    @Test func readsOpenRouterEntries() async throws {
        let server = Server { _, c, _ in c.head(200); c.write(openRouterList.utf8) }
        let list = try await brain(server).listModels()
        #expect(list.map(\.id) == ["deepseek/deepseek-v4.1-flash-1214", "anthropic/claude-opus-5.6", "google/gemma-4-31b-it:free", "openrouter/auto",
                                   "moonshotai/kimi-k2.7-code"], "no batch models, none that make pictures")
        let flash = list[0], opus = list[1], gemma = list[2], auto = list[3]
        #expect(flash.thinking == .canBeOff && flash.seesPictures && abs((flash.usdIn ?? 0) - 0.02) < 1e-9 && abs((flash.usdOut ?? 0) - 0.1) < 1e-9)
        #expect(opus.thinking == .always && opus.lowestEffort == "low" && !opus.isFree)
        #expect(gemma.isFree && gemma.usdPer100Steps == 0)
        #expect(auto.usdIn == nil && auto.usdPer100Steps == nil, "a changing price is no price")
        #expect(list[4].thinking == .always && list[4].lowestEffort == nil)
    }

    @Test func aKeyFileIsPrivateAndKeepsOtherKeys() throws {
        let file = temp("keys.env")
        try KeyFile.save("one", name: "A_KEY", to: file)
        try KeyFile.save("two", name: "B_KEY", to: file)
        try KeyFile.save("three", name: "A_KEY", to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "B_KEY=two\nA_KEY=three\n")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["keys.env"])
        // Four letters of a short key are most of it.
        #expect(ProviderConfig.KeySource(file: file.path, name: "A_KEY").ending == "")
        try KeyFile.save("made-up-key-0123456789", name: "D_KEY", to: file)
        #expect(ProviderConfig.KeySource(file: file.path, name: "D_KEY").ending == "6789")
        #expect(ProviderConfig.KeySource(file: file.path, name: "C_KEY").ending == nil)
    }
}

let openRouterList = #"""
{"data":[{"id":"deepseek/deepseek-v4.1-flash-1214","name":"DeepSeek: DeepSeek V4.1 Flash 1214","architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},"pricing":{"prompt":"0.00000002","completion":"0.0000001","input_cache_read":"0.000000018"},"reasoning":{"mandatory":false,"default_enabled":true,"supported_efforts":["max","high","low","none"],"default_effort":"high"}},{"id":"anthropic/claude-opus-5.6","name":"Anthropic: Claude Opus 5.6","architecture":{"input_modalities":["text","image","file"],"output_modalities":["text"]},"pricing":{"prompt":"0.000004","completion":"0.00002","input_cache_read":"0.0000002"},"reasoning":{"mandatory":true,"supported_efforts":["max","xhigh","high","medium","low"],"default_effort":"medium"}},{"id":"anthropic/claude-opus-5.6:batch","name":"Anthropic: Claude Opus 5.6 (batch)","architecture":{"input_modalities":["text","image","file"],"output_modalities":["text"]},"pricing":{"prompt":"0.000002","completion":"0.00001","input_cache_read":"0.0000001"},"reasoning":{"mandatory":true,"supported_efforts":["max","xhigh","high","medium","low"],"default_effort":"medium"}},{"id":"google/gemma-4-31b-it:free","name":"Google: Gemma 4 31B (free)","architecture":{"input_modalities":["image","text","video"],"output_modalities":["text"]},"pricing":{"prompt":"0","completion":"0"},"reasoning":{"mandatory":false,"default_enabled":false}},{"id":"openrouter/auto","name":"Auto Router","architecture":{"input_modalities":["text","image","audio","file","video"],"output_modalities":["text","image"]},"pricing":{"prompt":"-1","completion":"-1"}},{"id":"google/gemini-3-pro-image","name":"Google: Nano Banana Pro (Gemini 3 Pro Image)","architecture":{"input_modalities":["image","text"],"output_modalities":["image","text"]},"pricing":{"prompt":"0.000002","completion":"0.000012","input_cache_read":"0.0000002"},"reasoning":{"mandatory":true}},{"id":"moonshotai/kimi-k2.7-code","name":"MoonshotAI: Kimi K2.7 Code","architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},"pricing":{"prompt":"0.00000063","completion":"0.0000035","input_cache_read":"0.00000015"},"reasoning":{"mandatory":true,"default_enabled":true}}]}
"""#

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var v: Double?
    var value: Double? { lock.withLock { v } }
    func set(_ new: Double?) { lock.withLock { if v == nil { v = new } } }
}
