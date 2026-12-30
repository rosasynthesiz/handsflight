import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsCore

/// Any vision model behind an OpenAI-compatible `/chat/completions`.
public final class ChatBrain: Brain, @unchecked Sendable {
    public let config: ProviderConfig
    let spend: SpendGuard
    let trace: Trace
    private let session: URLSession
    private let askKey: (@Sendable (_ name: String) async -> String?)?
    var assumedPrices: ProviderConfig.Prices?
    private var prices: ProviderConfig.Prices? { config.prices ?? assumedPrices }
    var isOpenRouter: Bool
    let pace = Pace()

    public var name: String { config.name }

    /// - Parameter askKey: who knows the keys, when they are in no file. Asked right before each request, and the answer is never kept.
    public init(config: ProviderConfig, spend: SpendGuard, trace: Trace = .shared, askKey: (@Sendable (_ name: String) async -> String?)? = nil) {
        self.config = config; self.spend = spend; self.trace = trace; self.askKey = askKey
        assumedPrices = config.assumedPrices
        isOpenRouter = URL(string: config.baseURL)?.host()?.lowercased() == "openrouter.ai"
        let s = URLSessionConfiguration.ephemeral
        s.timeoutIntervalForRequest = 30
        s.httpShouldSetCookies = false
        s.urlCache = nil
        session = HTTPReader.session(s)
    }

    deinit { session.invalidateAndCancel() }

    /// The same service, asked as somebody who has no key.
    func withoutKey() -> ChatBrain {
        var bare = config
        bare.key = nil
        return ChatBrain(config: bare, spend: spend, trace: trace)
    }

    /// Call when a new task starts, for the per-task money limit.
    public func beginTask() { spend.beginTask() }

    public func warm() async {
        guard let url = try? config.endpoint("models") else { return }
        var r = URLRequest(url: url, timeoutInterval: 5)
        r.httpMethod = "HEAD"   // No key: only the connection matters.
        let (parts, _) = HTTPReader.start(r, on: session)
        do { for try await _ in parts {} } catch {}
    }

    /// The models that can answer here, in the order of the service. OpenRouter gives the most used first.
    public func listModels() async throws -> [ModelInfo] {
        let answer = try await get("models", isOpenRouter ? [.init(name: "sort", value: "top-weekly")] : [])
        guard let list = answer["data"] as? [[String: Any]] else { throw BrainError.provider("The model list could not be read.") }
        return list.compactMap(ModelInfo.init(listed:))
    }

    /// US dollars left on this key. Nil when the service does not say, or the key has no limit. Costs nothing.
    /// Throws when the key is not accepted or the service cannot be reached.
    public func credit() async throws -> Double? {
        guard isOpenRouter else {
            // No such number here, but the free model list still shows whether the key is good.
            _ = try await get("models")
            return nil
        }
        try requireKey()
        return (try await get("key")["data"] as? [String: Any])?["limit_remaining"] as? Double
    }

    /// Without a key OpenRouter would only answer that the key is wrong.
    private func requireKey() throws {
        if isOpenRouter && config.key == nil { throw BrainError.noKey(name: "OPENROUTER_API_KEY", file: "") }
    }

    func readKey() async throws -> String? {
        guard let askKey, let name = config.key?.name else { return try config.readKey() }
        let key = await askKey(name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try Task.checkCancellation()
        // A line break inside would begin another header of the request.
        guard !key.isEmpty, !key.contains(where: \.isNewline) else { throw BrainError.noKey(name: name, file: "") }
        return key
    }

    private func get(_ path: String, _ query: [URLQueryItem] = []) async throws -> [String: Any] {
        let key = try await readKey()
        var request = try makeRequest(path, key: key, body: nil)
        if !query.isEmpty { request.url?.append(queryItems: query) }
        let (parts, _) = HTTPReader.start(request, on: session)
        // Outside the `try?`, which would otherwise swallow a refused key or a lost network.
        let body = try await collect(parts, key: key)
        return (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }

    /// The models of this service that turn speech into words, the cheapest known price first. Free to ask.
    public func listSpeechModels() async throws -> [SpeechModelInfo] {
        let answer = try await get("models", isOpenRouter ? [.init(name: "output_modalities", value: "transcription")] : [])
        guard let list = answer["data"] as? [[String: Any]] else { throw BrainError.provider("The model list could not be read.") }
        var models: [SpeechModelInfo]
        if isOpenRouter {
            models = list.compactMap(SpeechModelInfo.init(openRouter:))
        } else {
            let all = list.compactMap { $0["id"] as? String }
            let speech = all.filter(SpeechModelInfo.looksLikeSpeech)
            let free = config.isOnThisMac ? 0.0 : nil
            models = (speech.isEmpty ? all : speech).map { SpeechModelInfo(id: $0, usdPerMinute: free) }
        }
        return models.sorted { ($0.usdPerMinute ?? .infinity, $0.id) < ($1.usdPerMinute ?? .infinity, $1.id) }
    }

    public func act(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> { act(request, seen: []) }

    /// - Parameter seen: how the screen looked since the last answer, the oldest first.
    func act(_ request: BrainRequest, seen: [LiveBrain.Seen]) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { out in
            let task = Task.detached(priority: .userInitiated) { [self, os = OS.here] in
                do { try await OS.$here.withValue(os) { try await runAct(request, seen, out) }; out.finish() }
                catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: act

    private struct Prepared {
        var request: URLRequest
        var frame: ScreenFrame?
        var key: String?
        var inputEstimate: Int
        var costEstimate: Double
    }

    private struct Retry: Error {
        var error: BrainError
        var after: Double
        /// It was no failure, only slow. Somebody else is asked.
        var isSlow = false
    }

    /// What one reply has said about itself so far.
    private struct Reply {
        var usage: Usage?
        var cost: Double?
        var finishReason: String?
        /// The company that answered, when a service such as OpenRouter names it.
        var provider: String?
        var done = false
        var outputChars = 0
        var billable = false
    }

    private func prepare(_ r: BrainRequest, _ seen: [LiveBrain.Seen] = [], system: String, stream: Bool, maxTokens: Int) async throws -> Prepared {
        let frame = config.pictureMaxSide > 0 ? r.frame.map { Prompt.scaled($0, maxSide: config.pictureMaxSide) } : nil
        let history = Prompt.history(r, frame: frame, coordinates: config.coordinates)
        let screen = [AppTips.text(for: r.map?.bundleID, r), Prompt.screen(map: r.map, frame: frame, coordinates: config.coordinates)].compactMap { $0 }.joined(separator: "\n\n")
        var content: [[String: Any]] = [["type": "text", "text": history]]
        var imageTokens = 0
        func add(_ jpeg: Data, _ tokens: Int) {
            content.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]])
            imageTokens += tokens
        }
        if let frame, let jpeg = await Prompt.encodeJPEG(frame.image, quality: config.jpegQuality) {
            let now = Mono.now
            for s in seen {
                content.append(["type": "text", "text": String(format: "Live picture, %.1f s ago:", max(0, now - s.time))])
                add(s.jpeg, s.tokens)
            }
            if !seen.isEmpty { content.append(["type": "text", "text": "The screen now:"]) }
            add(jpeg, frame.image.width * frame.image.height / 750)
        }
        content.append(["type": "text", "text": screen])
        try Task.checkCancellation()
        var p = try await prepare(content, tokens: (history.utf8.count + screen.utf8.count) / 4 + imageTokens, system: system, stream: stream, maxTokens: maxTokens)
        p.frame = frame
        return p
    }

    private func prepare(_ content: Any, tokens: Int, system: String, stream: Bool, maxTokens: Int) async throws -> Prepared {
        if config.requirePrices && config.prices == nil { throw BrainError.priceRequired }
        try requireKey()
        let key = try await readKey()
        var body: [String: Any] = [
            "model": config.model,
            "messages": [["role": "system", "content": system], ["role": "user", "content": content]] as [[String: Any]],
            "stream": stream, "temperature": 0, "max_tokens": maxTokens,
        ]
        if stream { body["stream_options"] = ["include_usage": true] }
        for (k, v) in config.extraBody where !["model", "messages", "stream"].contains(k) {
            body[k] = v == .null ? nil : v.any
        }
        if isOpenRouter { route(&body) }
        let request = try makeRequest("chat/completions", key: key, body: try JSONSerialization.data(withJSONObject: body))
        let longest = ["max_tokens", "max_completion_tokens"].compactMap { body[$0] as? Int }.max() ?? maxTokens
        let input = system.utf8.count / 4 + tokens
        return Prepared(request: request, key: key, inputEstimate: input,
                        costEstimate: prices?.usd(input: input, cached: 0, output: longest) ?? 0)
    }

    /// Many companies run the same model. Only one that saw the start of the prompt before has it ready, and some are slow to begin.
    /// A session id keeps the requests of a session together; without it, each new screen looks like a new conversation.
    private func route(_ body: inout [String: Any]) {
        body["session_id"] = body["session_id"] ?? pace.conversation
        let wish: [String: Any] = ["preferred_max_latency": ["p50": 1]]   // Seconds. A preference: nobody is left out.
        body["provider"] = wish.merging(body["provider"] as? [String: Any] ?? [:]) { _, chosen in chosen }
    }

    private func makeRequest(_ path: String, key: String?, body: Data?) throws -> URLRequest {
        var r = URLRequest(url: try config.endpoint(path))
        if let key { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpMethod = "POST"
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private func runAct(_ r: BrainRequest, _ seen: [LiveBrain.Seen], _ out: AsyncThrowingStream<BrainEvent, Error>.Continuation) async throws {
        func ready() async throws -> Prepared {
            try await prepare(r, seen, system: Prompt.system(config.coordinates, live: config.live?.way == .steps ? .steps : nil), stream: true, maxTokens: AppTips.outputTokens(config.maxOutputTokens, for: r.map?.bundleID, r))
        }
        // `lost` is what a try cost that was given up. It belongs to the price of the answer.
        var p = try await ready(), emitted = false, lost = 0.0
        for attempt in 0... {
            try Task.checkCancellation()
            try spend.reserve(p.costEstimate, daily: config.dailyLimitUSD, perTask: config.taskLimitUSD)
            var reply = Reply()
            let sent = Mono.now
            trace.mark("brain.sent", ["try": Double(attempt), "estimate": Double(p.inputEstimate)], tag: "act", at: sent)
            do {
                defer { account(&reply, p) }
                try await stream(p, map: r.map, goal: r.goal, sent: sent, patience: attempt == 0 && isOpenRouter ? pace.patience : nil, reply: &reply) { event in
                    if case .action = event, !emitted { trace.mark("brain.firstAction", ["ms": Mono.ms(since: sent)], tag: "act") }
                    emitted = true
                    out.yield(event)
                }
            } catch let retry as Retry {
                lost += reply.usage?.usd ?? 0
                // Once only, and never after something was handed out: it could be done twice.
                guard attempt == 0, !emitted, retry.after <= 2 else { throw retry.error }
                if retry.isSlow {
                    trace.mark("brain.slow", ["ms": Mono.ms(since: sent)], tag: "act")
                    pace.moveOn()
                    p = try await ready()
                }
                try await Task.sleep(for: .seconds(retry.after))
                continue
            }
            var usage = reply.usage!
            usage.usd += lost
            trace.mark("brain.finished", ["ms": Mono.ms(since: sent), "in": Double(usage.inputTokens),
                                          "cached": Double(usage.cachedTokens), "out": Double(usage.outputTokens)], tag: "act")
            markProvider(reply)
            out.yield(.finished(usage))
            return
        }
    }

    /// Records the spend. A cut or cancelled reply reports nothing, and the server may have gone on: it counts as the most it may cost.
    private func account(_ reply: inout Reply, _ p: Prepared) {
        var usage = Usage()
        if reply.billable {
            usage = reply.usage ?? Usage(inputTokens: p.inputEstimate, outputTokens: reply.outputChars / 4)
            usage.usd = reply.cost ?? (reply.usage == nil ? p.costEstimate
                : prices?.usd(input: usage.inputTokens, cached: usage.cachedTokens, output: usage.outputTokens) ?? 0)
        }
        reply.usage = usage
        spend.settle(reserved: p.costEstimate, usd: usage.usd, tokens: usage.inputTokens + usage.outputTokens)
    }

    private func stream(_ p: Prepared, map: ScreenMap?, goal: String, sent: Double, patience: Double?, reply: inout Reply,
                        emit: (BrainEvent) -> Void) async throws {
        var sse = SSEParser()
        var lines = LineParser(frame: p.frame, map: map, coordinates: config.coordinates, goal: goal)
        let (parts, task) = HTTPReader.start(p.request, on: session)
        let start = Start(), limit = Double(config.firstTokenTimeoutMs) / 1000
        let watchdog = Task {
            if let patience, patience < limit {
                try await Task.sleep(for: .seconds(patience))
                // Another try must not take the last money of the task: then this answer is worth waiting for.
                if spend.hasRoom(p.costEstimate, daily: config.dailyLimitUSD, perTask: config.taskLimitUSD), start.giveUp(.slow) { return task.cancel() }
                try await Task.sleep(for: .seconds(limit - patience))
            } else {
                try await Task.sleep(for: .seconds(limit))
            }
            if start.giveUp(.late) { task.cancel() }
        }
        defer { watchdog.cancel(); task.cancel() }
        func isOver() throws {
            switch start.givenUp {
            case .slow: throw Retry(error: .timeout, after: 0, isSlow: true)
            case .late: throw BrainError.timeout
            case nil: break
            }
        }
        var status = 0, retryAfter: Double?, errorBody = Data(), isAlive = false, gotToken = false
        func give(_ events: [BrainEvent], cut: String = "") {
            for event in events {
                if case .unreadable(let line) = event {
                    trace.mark("brain.unreadable", ["words": Double(line.split(whereSeparator: \.isWhitespace).count)], tag: cut + LineParser.shape(line))
                }
                emit(lines.explained(event))
            }
        }
        // Cancelled before the answer began: the server may still charge for the input.
        reply.billable = true
        do {
            read: for try await part in parts {
                switch part {
                case .response(let response):
                    status = response.statusCode
                    retryAfter = Self.retryAfter(response)
                    if status != 200 { reply.billable = false }
                case .data(let data):
                    guard status == 200 else {
                        if errorBody.count < 4096 { errorBody.append(data) }
                        continue
                    }
                    for event in sse.feed(data) {
                        if event == "[DONE]" { reply.done = true; break read }
                        guard let json = try? JSONSerialization.jsonObject(with: Data(event.utf8)) as? [String: Any] else { continue }
                        if let error = json["error"], !(error is NSNull) {
                            let message = Self.clean(Self.message(error), key: p.key)
                            let code = (error as? [String: Any])?["code"]
                            let n = (code as? Int) ?? (code as? String).flatMap(Int.init) ?? 0
                            if n == 429 || (500..<600).contains(n) { throw Retry(error: failure(n, message), after: 0.2) }
                            throw [401, 402, 403, 404].contains(n) ? failure(n, message) : BrainError.provider(message)
                        }
                        Self.readUsage(json, into: &reply)
                        guard let choice = (json["choices"] as? [[String: Any]])?.first else { continue }
                        if let reason = choice["finish_reason"] as? String { reply.finishReason = reason }
                        let delta = choice["delta"] as? [String: Any]
                        let thought = delta?["reasoning"] as? String ?? "", text = delta?["content"] as? String ?? ""
                        reply.outputChars += thought.utf8.count
                        // A company that thinks aloud has begun.
                        if !isAlive, !(thought + text).isEmpty {
                            guard start.sees(.life) else { break read }
                            isAlive = true
                            pace.took(Mono.now - sent)
                        }
                        guard !text.isEmpty else { continue }
                        if !gotToken {
                            // The clock and the first word can come at the same moment. Only one of them counts.
                            guard start.sees(.words) else { break read }
                            gotToken = true
                            watchdog.cancel()
                            trace.mark("brain.firstToken", ["ms": Mono.ms(since: sent)], tag: "act")
                        }
                        reply.outputChars += text.utf8.count
                        try Task.checkCancellation()
                        give(lines.feed(text))
                    }
                }
            }
        } catch let error as URLError {
            try Task.checkCancellation()
            try isOver()
            if status == 0 || status == 200 {
                if Self.lost.contains(error.code) {
                    // Never reached the server, so nothing can be charged.
                    if status == 0 && error.code != .networkConnectionLost { reply.billable = false }
                    // A reply that had already finished is complete even if the connection then dropped.
                    if reply.finishReason == nil {
                        throw Retry(error: failure(error), after: 0.2)
                    }
                } else if reply.finishReason == nil {
                    throw failure(error)
                }
            }
        }
        // A cancelled reading ends quietly, so it has to be asked for.
        try Task.checkCancellation()
        try isOver()
        if status != 200 {
            let json = try? JSONSerialization.jsonObject(with: errorBody) as? [String: Any]
            let error = failure(status, Self.clean(json?["error"].map(Self.message) ?? "", key: p.key))
            if status == 429 || (500..<600).contains(status) { throw Retry(error: error, after: retryAfter ?? 0.2) }
            throw error
        }
        switch reply.finishReason {
        case nil where !reply.done: throw Retry(error: .connection("The reply ended early."), after: 0.2)
        case nil, "", "stop", "eos", "end_turn", "stop_sequence": give(lines.finish())
        // "length", "content_filter", "error" and the like: the last line may be cut.
        default: give(lines.abandon(), cut: "cut ")
        }
    }

    // MARK: check

    public func check(_ request: BrainRequest) async throws -> Verdict {
        let p = try await prepare(request, system: Prompt.checkSystem, stream: false, maxTokens: 120)
        guard let content = try await whole(p, "check", perTask: config.taskLimitUSD) else { return .unknown("The answer was cut off.") }
        return Self.verdict(content)
    }

    /// Only the words go out. An answer that is neither yes nor no counts as no: doing nothing is the smaller mistake.
    public func meant(_ words: String, after: String) async throws -> Bool {
        let text = Prompt.meant(words, after: after)
        let p = try await prepare(text, tokens: text.utf8.count / 4, system: Prompt.meantSystem, stream: false, maxTokens: 60)
        let content = try await whole(p, "meant", perTask: nil) ?? ""
        return content.lowercased().split { !$0.isLetter }.last { $0 == "yes" || $0 == "no" } == "yes"
    }

    /// One whole answer. Nil when it was cut off.
    private func whole(_ p: Prepared, _ tag: String, perTask: Double?) async throws -> String? {
        try spend.reserve(p.costEstimate, daily: config.dailyLimitUSD, perTask: perTask)
        var reply = Reply()
        reply.billable = true
        defer { account(&reply, p) }
        let sent = Mono.now
        trace.mark("brain.sent", ["estimate": Double(p.inputEstimate)], tag: tag, at: sent)
        var urlRequest = p.request
        urlRequest.timeoutInterval = max(15, Double(config.firstTokenTimeoutMs) / 500)
        let (parts, _) = HTTPReader.start(urlRequest, on: session)
        let body: Data
        do { body = try await collect(parts, key: p.key) }
        catch let error as BrainError {
            // The server refused, or was never reached. A connection that was lost on the way may still be charged.
            switch error { case .timeout, .connection: break; default: reply.billable = false }
            throw error
        }
        let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        Self.readUsage(json, into: &reply)
        trace.mark("brain.finished", ["ms": Mono.ms(since: sent), "in": Double(reply.usage?.inputTokens ?? 0),
                                      "cached": Double(reply.usage?.cachedTokens ?? 0), "out": Double(reply.usage?.outputTokens ?? 0)], tag: tag)
        markProvider(reply)
        let choice = (json["choices"] as? [[String: Any]])?.first
        let content = (choice?["message"] as? [String: Any])?["content"] as? String ?? ""
        reply.outputChars = content.utf8.count
        return choice?["finish_reason"] as? String == "length" ? nil : content
    }

    static func verdict(_ content: String) -> Verdict {
        var s = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = s.wholeMatch(of: #/```(?:json)?\s*([\s\S]*?)\s*```/#) { s = String(m.1) }
        guard let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let v = o["verdict"] as? String else { return .unknown("The answer was not clear.") }
        let reason = o["reason"] as? String ?? ""
        switch v {
        case "success": return .success
        case "not_yet": return .notYet(reason)
        case "unknown": return .unknown(reason)
        default: return .unknown("The answer was not clear.")
        }
    }

    // MARK: pieces

    /// A whole non-streamed body; throws on any status but 200.
    private func collect(_ parts: AsyncThrowingStream<HTTPPart, Error>, key: String?) async throws -> Data {
        var status = 0, body = Data()
        do {
            for try await part in parts {
                switch part {
                case .response(let r): status = r.statusCode
                case .data(let d): body.append(d)
                }
            }
        } catch let error as URLError {
            try Task.checkCancellation()
            throw failure(error)
        }
        try Task.checkCancellation()
        guard status == 200 else {
            let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
            throw failure(status, Self.clean(json?["error"].map(Self.message) ?? "", key: key))
        }
        return body
    }

    private func failure(_ status: Int, _ message: String) -> BrainError {
        let said = message.lowercased()
        if status == 401 || status == 403 { return .keyRefused(service: isOpenRouter ? "OpenRouter" : "The service") }
        // The service has the model, but no provider of it keeps to what the request asks about data.
        if status == 404, case .object(let provider)? = config.extraBody["provider"], provider["zdr"] == .bool(true),
           ["data policy", "data retention", "zdr", "guardrail", "allowed providers"].contains(where: said.contains) {
            return .noPrivateService
        }
        if status == 400 && said.contains("not a valid model") { return .http(404, message) }
        return .http(status, message)
    }

    func failure(_ error: URLError) -> BrainError {
        let url = URL(string: config.baseURL), local = config.isOnThisMac
        switch error.code {
        case .timedOut: return .timeout
        case .notConnectedToInternet where !local: return .offline
        case .cannotFindHost where isOpenRouter, .dnsLookupFailed where isOpenRouter: return .offline
        case .cannotFindHost where !local, .dnsLookupFailed where !local: return .notFound
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet:
            return .unreachable(ollama: url?.port == 11434)
        default: return .connection(error.localizedDescription)
        }
    }

    private static let lost: Set<URLError.Code> = [.networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
                                                   .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed]

    /// Shows in the log whether a session stays with one company.
    private func markProvider(_ reply: Reply) {
        guard let name = reply.provider?.filter({ $0.isASCII && ($0.isLetter || $0.isNumber || " .-/".contains($0)) }).prefix(40), !name.isEmpty else { return }
        trace.mark("brain.provider", tag: String(name))
    }

    private static func readUsage(_ json: [String: Any], into reply: inout Reply) {
        reply.provider = json["provider"] as? String ?? reply.provider
        guard let u = json["usage"] as? [String: Any] else { return }
        // DeepSeek itself has its own name for it.
        let cached = (u["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? u["prompt_cache_hit_tokens"] as? Int
        reply.usage = Usage(inputTokens: u["prompt_tokens"] as? Int ?? 0, cachedTokens: cached ?? 0,
                            outputTokens: u["completion_tokens"] as? Int ?? 0)
        // OpenRouter reports the charge itself.
        reply.cost = u["cost"] as? Double
    }

    private static func retryAfter(_ r: HTTPURLResponse) -> Double? {
        guard let v = r.value(forHTTPHeaderField: "Retry-After") else { return nil }
        if let s = Double(v) { return max(0, s) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: v).map { max(0, $0.timeIntervalSinceNow) }
    }

    private static func message(_ error: Any) -> String {
        (error as? [String: Any])?["message"] as? String ?? error as? String ?? ""
    }

    /// Server messages can echo the key, whole or masked.
    private static func clean(_ message: String, key: String?) -> String {
        var s = message
        if let key, !key.isEmpty { s = s.replacingOccurrences(of: key, with: "[key]") }
        s = s.replacing(#/(?:sk|pk|key)-[A-Za-z0-9_\-*.]{4,}/#, with: "[key]")
        return String(s.prefix(200))
    }
}

extension ModelInfo {
    /// One entry of a model list. Only `id` is sure to be there; OpenRouter adds the rest.
    init?(listed m: [String: Any]) {
        guard let id = m["id"] as? String else { return nil }
        let kinds = m["architecture"] as? [String: Any], price = m["pricing"] as? [String: Any], think = m["reasoning"] as? [String: Any]
        func usd(_ name: String) -> Double? {
            // A price below zero means that it changes with every request.
            (price?[name] as? String).flatMap(Double.init).flatMap { $0 >= 0 ? $0 * 1_000_000 : nil }
        }
        // Models made for pictures or sound cannot do this work, and batch models answer hours later.
        // A router has no fixed price; it lists what all its models can make.
        let router = price != nil && usd("prompt") == nil
        if let out = kinds?["output_modalities"] as? [String], out != ["text"], !(router && out.contains("text")) { return nil }
        if id.hasSuffix(":batch") { return nil }
        let efforts = think?["supported_efforts"] as? [String] ?? []
        self.init(id: id, name: m["name"] as? String,
                  seesPictures: (kinds?["input_modalities"] as? [String])?.contains("image") ?? true,
                  thinking: think == nil ? .never : think?["mandatory"] as? Bool == true ? .always : .canBeOff,
                  lowestEffort: ["minimal", "low", "medium", "high"].first(where: efforts.contains),
                  usdIn: usd("prompt"), usdOut: usd("completion"), usdCachedIn: usd("input_cache_read"))
    }
}

extension SpeechModelInfo {
    /// One entry of OpenRouter's list of models that write down speech.
    init?(openRouter m: [String: Any]) {
        guard let id = m["id"] as? String, !id.hasSuffix(":batch"),
              let out = (m["architecture"] as? [String: Any])?["output_modalities"] as? [String], out.contains("transcription") else { return nil }
        let price = m["pricing"] as? [String: Any]
        func usd(_ name: String) -> Double? { (price?[name] as? String).flatMap(Double.init) }
        var perMinute: Double?
        // A price for what comes out too means that it is counted in tokens, which says nothing about a minute.
        if let p = usd("prompt"), p >= 0, usd("completion") ?? 0 == 0 {
            // The list names no unit. Most prices are per second of sound, a few per hour; per second, one cent would
            // already be 36 dollars an hour, so a number that large is per hour.
            perMinute = p < 0.01 ? p * 60 : p / 60
        }
        self.init(id: id, name: m["name"] as? String, usdPerMinute: perMinute)
    }

    static func looksLikeSpeech(_ id: String) -> Bool {
        let id = id.lowercased()
        if id.contains("tts") { return false }
        if ["whisper", "parakeet", "voxtral", "sensevoice", "transcribe", "transcription", "scribe", "moonshine", "canary",
            "paraformer", "speech-to-text"].contains(where: id.contains) { return true }
        return id.split { !$0.isLetter }.contains { $0.hasSuffix("asr") || $0 == "stt" }
    }
}

/// Whether an answer has begun, or was given up before that. Never both.
private final class Start: @unchecked Sendable {
    enum End { case slow, late }
    /// Thoughts show that somebody is there. Only words are an answer.
    enum Sign: Int { case none, life, words }
    private let lock = NSLock()
    private var sign = Sign.none, end: End?

    var givenUp: End? { lock.withLock { end } }
    /// False when it was given up already.
    func sees(_ s: Sign) -> Bool {
        lock.withLock {
            if end != nil { return false }
            sign = s
            return true
        }
    }
    /// False when it has begun: a slow one with any sign of life, a late one with words.
    func giveUp(_ e: End) -> Bool {
        lock.withLock {
            guard end == nil, sign.rawValue < (e == .slow ? Sign.life : .words).rawValue else { return false }
            end = e
            return true
        }
    }
}
