import Foundation
import HandsCore
import Testing
@testable import HandsEars

private final class Notes: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    var all: [String] { lock.withLock { list } }
    func add(_ s: String) { lock.withLock { list.append(s) } }
}

private typealias Reply = ServiceServer.Reply
private let half = [Float](repeating: 0.1, count: 8000)

@Suite struct ServiceTests {
    /// Asks a local server once and gives the error, if any.
    private func problem(_ reply: ServiceServer.Reply, key: String? = "k") async -> EarsError? {
        let server = ServiceServer { _, _ in reply }
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "m", key: { key }))
        do { _ = try await ears.transcribe(half, segment: 1, isLast: true) } catch { return error as? EarsError }
        return nil
    }

    @Test func sendsTheOpenAIFormat() async throws {
        let server = ServiceServer { _, _ in Reply(body: #"{"text":" Open notes,\n please.\n"}"#) }
        let notes = Notes()
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "whisper-1", language: "en-IN", key: { notes.add("key"); return " secret\n" },
                                                  allow: { notes.add("allow \($0)") }, spent: { notes.add("spent \($0) \($1.map { "\($0)" } ?? "-")") }))
        #expect(try await ears.transcribe(half, segment: 1, isLast: true) == "Open notes, please.")
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/audio/transcriptions")
        #expect(request.headers["authorization"] == "Bearer secret")
        #expect(request.field("model") == "whisper-1" && request.field("language") == "en" && request.field("response_format") == "json")
        #expect(request.parts.count == 4)   // a strict server gets nothing that it does not know
        let file = try #require(request.parts["file"])
        #expect(file.count == 44 + 16_000 && file.prefix(4) == Data("RIFF".utf8))
        let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: copy) }
        try file.write(to: copy)
        let back = try FileFeed.read(copy)
        #expect(back.count >= 8000 && abs(back[4000] - 0.1) < 0.001)
        #expect(notes.all == ["key", "allow 0.5", "spent 0.5 -"])
    }

    @Test func aServerWithoutNamesOrKeysGetsNone() async throws {
        let server = ServiceServer { _, _ in Reply() }
        _ = try await ServiceTranscriber(EarsService(base: server.url, model: "")).transcribe(half, segment: 1, isLast: true)
        #expect(Set(server.requests[0].parts.keys) == ["file", "response_format"])
        #expect(server.requests[0].headers["authorization"] == nil)
    }

    @Test func openRouterMayNotKeepTheSoundAndSaysTheCost() async throws {
        let notes = Notes()
        let c = ServiceFake.configuration(for: "openrouter.ai") { request, url in
            notes.add(url.absoluteString)
            notes.add(request.headers["authorization"] ?? "")
            notes.add(request.field("language") ?? "")
            let provider = request.parts["provider"].flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            notes.add("\(provider?["zdr"] as? Bool == true) \(provider?["data_collection"] as? String ?? "")")
            // First, and never only: others answer when it cannot.
            #expect(provider?["order"] as? [String] == ["groq"] && provider?["allow_fallbacks"] == nil && provider?["only"] == nil)
            return Reply(body: #"{"text":"Open notes.","usage":{"cost":0.000508,"seconds":0.5,"total_tokens":113}}"#)
        }
        let ears = ServiceTranscriber(EarsService(base: URL(string: "https://openrouter.ai/api/v1/")!, model: "openai/whisper-large-v3", language: "en-IN",
                                                  key: { "k" }, spent: { notes.add("\($0) \($1 ?? -1)") }), configuration: c)
        #expect(try await ears.transcribe(half, segment: 1, isLast: true) == "Open notes.")
        #expect(notes.all == ["https://openrouter.ai/api/v1/audio/transcriptions", "Bearer k", "en", "true deny", "0.5 0.000508"])
        #expect(!ears.isLive && ears.asksEarly)
        #expect(!ServiceTranscriber(EarsService(base: URL(string: "http://127.0.0.1:8080/v1")!, model: "")).asksEarly)
        #expect(!ServiceTranscriber(EarsService(base: URL(string: "http://192.168.1.5:8080/v1")!, model: "")).asksEarly)
    }

    @Test func openRouterWithoutAServiceThatKeepsNothing() throws {
        let router = try ServiceAddress(URL(string: "https://openrouter.ai/api/v1")!), other = try ServiceAddress(URL(string: "https://example.com/v1")!)
        let body = Data(#"{"error":{"message":"No endpoints found matching your data policy (Zero data retention) for this model"}}"#.utf8)
        let error = ServiceFormat.problem(404, body, at: router, hasKey: true)
        #expect(error == EarsError("No service for this model promises to keep nothing. Choose another model in Setup."))
        #expect(ServiceFormat.problem(404, body, at: other, hasKey: true) != error)
    }

    @Test(arguments: [
        (404, "File Not Found (/v1/x)", "has no speech service at this address", false),
        (404, #"{"detail":"Not Found"}"#, "has no speech service at this address", false),
        (404, #"{"detail":"Model 'x' is not installed locally."}"#, "cannot use this model", false),
        (400, #"{"error":{"message":"x is not a valid model ID"}}"#, "cannot use this model", false),
        (400, "Invalid request", "Check the model and the language", false),
        (401, "", "did not accept the key", false),
        (403, "", "did not accept the key", false),
        (402, #"{"error":{"message":"Insufficient credits"}}"#, "no money left", false),
        (429, #"{"error":{"code":"insufficient_quota"}}"#, "no money left", false),
        (429, "", "Wait a moment", true),
        (413, "", "shorter pieces", false),
        (500, "", "Try again in a moment", true),
        (504, "", "took too long", true),
        (200, "<html>Welcome</html>", "not like a speech service", false),
        (200, #"{"error":"no model loaded"}"#, "cannot use this model", false),
    ])
    func everyProblemSaysWhatToDo(status: Int, body: String, says: String, mayPass: Bool) async {
        let error = await problem(Reply(status: status, body: body))
        #expect(error?.description.contains(says) == true)
        #expect(error?.mayPass == mayPass)
    }

    @Test func aServiceThatNeedsAKeyAsksForOne() async {
        #expect(await problem(Reply(status: 401), key: nil)?.description.contains("needs a key") == true)
    }

    @Test func neverShowsWhatTheServerSaid() async {
        for status in [200, 400, 401, 402, 404, 418, 422, 429, 500] {
            for body in [#"{"error":{"message":"model sk-secret open the bank page"}}"#, "sk-secret open the bank page"] {
                let error = await problem(Reply(status: status, body: body))
                #expect(error != nil && !error!.description.contains("secret") && !error!.description.contains("bank"))
            }
        }
    }

    @Test func noServerSaysStartIt() async throws {
        let port = ServiceServer.freePort()
        let ears = ServiceTranscriber(EarsService(base: URL(string: "http://127.0.0.1:\(port)/v1")!, model: "m"))
        let error = await #expect(throws: EarsError.self) { try await ears.start() }
        #expect(error?.description == "No speech server answers at 127.0.0.1:\(port). Start it, then try again.")
    }

    @Test func aSlowAnswerHasALimit() async {
        let server = ServiceServer { _, n in Reply(delay: n == 0 ? 0 : 2) }
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "m"), answerTime: 0.2)
        _ = try? await ears.transcribe(half, segment: 1, isLast: true)
        let began = Mono.now
        let error = await #expect(throws: EarsError.self) { try await ears.transcribe(half, segment: 2, isLast: true) }
        #expect(error?.description.contains("took too long") == true)
        #expect(Mono.ms(since: began) < 1500)
    }

    @Test func onlyALostConnectionIsTriedAgainAndOnlyOnce() async throws {
        let once = ServiceServer { _, n in Reply(hangsUp: n == 0) }
        #expect(try await ServiceTranscriber(EarsService(base: once.url, model: "m")).transcribe(half, segment: 1, isLast: true) == "open notes")
        #expect(once.requests.count == 2)
        let never = ServiceServer { _, _ in Reply(hangsUp: true) }
        await #expect(throws: EarsError.self) { try await ServiceTranscriber(EarsService(base: never.url, model: "m")).transcribe(half, segment: 1, isLast: true) }
        #expect(never.requests.count == 2)
        let broken = ServiceServer { _, _ in Reply(status: 500) }
        await #expect(throws: EarsError.self) { try await ServiceTranscriber(EarsService(base: broken.url, model: "m")).transcribe(half, segment: 1, isLast: true) }
        #expect(broken.requests.count == 1)
    }

    @Test func theKeyIsNotTakenToAnotherAddress() async {
        let other = ServiceServer { _, _ in Reply() }
        let error = await problem(Reply(status: 307, headers: ["Location": other.url.absoluteString + "/audio/transcriptions"]))
        #expect(error?.description.contains("Check the address") == true)
        #expect(other.requests.isEmpty)
    }

    @Test func theMoneyLimitStopsBeforeSendingAndKeepsItsWords() async {
        struct Limit: Error, Equatable {}
        let server = ServiceServer { _, _ in Reply() }
        let own = EarsError("Today's limit is reached.")
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "m", allow: { _ in throw own }))
        await #expect(throws: own) { try await ears.transcribe(half, segment: 1, isLast: true) }
        let other = ServiceTranscriber(EarsService(base: server.url, model: "m", allow: { _ in throw Limit() }))
        await #expect(throws: Limit()) { try await other.transcribe(half, segment: 1, isLast: true) }
        #expect(server.requests.isEmpty)
        #expect(!own.mayPass)
    }

    @Test func cancelAndStopLetGoAtOnce() async throws {
        let server = ServiceServer { _, _ in Reply(delay: 1) }
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "m"))
        for stop in [true, false] {
            let ms = await quickest(under: 20 * slower) {
                let task = Task { try await ears.transcribe(half, segment: 1, isLast: true) }
                try? await Task.sleep(for: .milliseconds(50))
                let began = Mono.now
                if stop { ears.stop() } else { task.cancel() }
                await #expect(throws: CancellationError.self) { try await task.value }
                return Mono.ms(since: began)
            }
            #expect(ms < 20 * slower)
        }
    }

    @Test func onlyAQuickServerOfYourOwnIsLive() async throws {
        let quick = ServiceServer { _, n in Reply(delay: n == 0 ? 0.5 : 0) }   // loads its model at the first question
        let ears = ServiceTranscriber(EarsService(base: quick.url, model: "m"))
        #expect(!ears.isLive)
        try await ears.start()
        #expect(quick.requests.count == 2)
        // A busy Mac can make one answer late.
        for _ in 0..<20 where !ears.isLive { try await ears.start() }
        #expect(ears.isLive)
        let slow = ServiceServer { _, _ in Reply(delay: 0.5) }
        let other = ServiceTranscriber(EarsService(base: slow.url, model: "m"))
        try await other.start()
        #expect(!other.isLive)
    }

    @Test func theSameSoundIsNotSentTwice() async throws {
        let server = ServiceServer { _, n in n == 0 ? Reply(status: 500) : Reply() }
        let ears = ServiceTranscriber(EarsService(base: server.url, model: "m"))
        await #expect(throws: EarsError.self) { try await ears.transcribe(half, segment: 1, isLast: false) }
        for isLast in [false, true] { #expect(try await ears.transcribe(half, segment: 1, isLast: isLast) == "open notes") }
        #expect(server.requests.count == 2)
        _ = try await ears.transcribe(half + half, segment: 1, isLast: true)
        #expect(server.requests.count == 3)
    }

    @Test func theInternetIsNotAskedBeforeSomebodySpeaks() async throws {
        let notes = Notes()
        let c = ServiceFake.configuration(for: "speech.example.com") { _, _ in notes.add("asked"); return Reply() }
        let base = URL(string: "https://speech.example.com/v1")!
        let ears = ServiceTranscriber(EarsService(base: base, model: "m"), configuration: c)
        try await ears.start()
        #expect(!ears.isLive && notes.all.isEmpty)
        let keyless = ServiceTranscriber(EarsService(base: base, model: "m", key: { throw EarsError("The key file is empty.") }), configuration: c)
        await #expect(throws: EarsError("The key file is empty.")) { try await keyless.start() }
    }

    @Test func theTestCostsOneQuestion() async throws {
        let server = ServiceServer { _, _ in Reply(body: #"{"text":""}"#) }
        try await EarsEngine.service(EarsService(base: server.url, model: "m")).test()
        #expect(server.requests.count == 1 && server.requests[0].parts["file"]?.count == 32_044)
        let wrong = ServiceServer { _, _ in Reply(status: 401) }
        await #expect(throws: EarsError.self) { try await EarsEngine.service(EarsService(base: wrong.url, model: "m", key: { "k" })).test() }
    }
}

@Suite struct ServiceRulesTests {
    @Test(arguments: [
        ("http://localhost:8080/v1", ServiceAddress.Place.thisMac), ("http://127.0.0.1:8000", .thisMac), ("http://[::1]:8080/v1", .thisMac),
        ("http://10.1.2.3/v1", .home), ("http://172.16.0.9", .home), ("http://172.31.255.1", .home), ("http://192.168.1.20:8080/v1", .home),
        ("http://studio.local:8080/v1", .home), ("https://api.openai.com/v1", .internet), ("https://172.32.0.1/v1", .internet),
    ])
    func knowsWhereAServerIs(address: String, place: ServiceAddress.Place) throws {
        #expect(try ServiceAddress(URL(string: address)!).place == place)
    }

    @Test(arguments: ["http://api.openai.com/v1", "http://172.32.0.1", "http://172.15.0.1", "http://8.8.8.8", "http://127.0.0.1.example.com", "http://10.example.com",
                      "http://010.0.0.1/v1", "http://localhost.example.com", "http://192.168.1", "http://[2001:db8::1]/v1", "http://0.0.0.0:8080",
                      "ftp://localhost/v1", "file:///etc/hosts", "localhost:8080"])
    func httpIsOnlyForHome(address: String) {
        #expect(throws: EarsError.self) { try ServiceAddress(URL(string: address)!) }
    }

    @Test func aKeyNeedsASafeConnection() throws {
        try ServiceAddress(URL(string: "http://localhost:8080/v1")!).check(key: "k")
        try ServiceAddress(URL(string: "https://api.openai.com/v1")!).check(key: "k")
        try ServiceAddress(URL(string: "http://192.168.1.20/v1")!).check(key: nil)
        #expect(throws: EarsError.self) { try ServiceAddress(URL(string: "http://192.168.1.20/v1")!).check(key: "k") }
        #expect(throws: EarsError.self) { try ServiceAddress(URL(string: "http://me:pass@192.168.1.20/v1")!).check(key: nil) }
    }

    @Test(arguments: ["https://a.example/v1", "https://a.example/v1/", "https://a.example/v1/audio/transcriptions"])
    func findsTheRightPath(address: String) throws {
        #expect(try ServiceAddress(URL(string: address)!).url.absoluteString == "https://a.example/v1/audio/transcriptions")
    }

    @Test func shortLanguages() {
        let pairs: [(String?, String?)] = [("en-IN", "en"), ("zh-Hant-TW", "zh"), ("TA", "ta"), ("pt_BR", "pt"), ("nb-NO", "no"), ("", nil), (nil, nil)]
        for (long, short) in pairs { #expect(ServiceFormat.short(long) == short) }
    }

    @Test func notesAboutTheSoundAreNoWords() {
        for text in ["[BLANK_AUDIO]", "(music)", "[ Silence ] (wind blowing).", "♪", "♪ la la ♪ ♪", "*sighs*", "（音楽）", "", "..."] { #expect(ServiceFormat.isOnlyNotes(text) || text.isEmpty) }
        for text in ["Open notes.", "(music) stop", "Call Sam [home]", "Stop", "5 * 3 * 2"] { #expect(!ServiceFormat.isOnlyNotes(text)) }
        #expect(!ServiceFormat.isOnlyNotes(String(repeating: "♪", count: 5000) + "x"))
    }

    @Test func theLogNamesTheReasonAndNoAddress() {
        #expect(EarsCore.forLog("No speech server answers at tower.example:8080. Start it, then try again.") == "No speech server answers at … Start it, then try again.")
        #expect(EarsCore.forLog("https://speech.example/v1 answers, but not like a speech service.") == "… answers, but not like a speech service.")
    }
}
