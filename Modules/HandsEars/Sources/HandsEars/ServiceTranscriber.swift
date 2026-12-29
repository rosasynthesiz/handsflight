import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsCore

/// A speech server with the OpenAI format: OpenRouter, OpenAI, Groq, or whisper.cpp, Speaches and LocalAI on a computer of the person's own.
final class ServiceTranscriber: Transcriber, @unchecked Sendable {
    /// Asked again and again while the person speaks, a slower server would answer about the past and hold up the last words.
    static let quickEnough = 0.3

    private let service: EarsService
    private let answerTime: Double
    private let loadTime: Double
    private let session: URLSession
    private let call = OneCall<String>()
    private let lock = NSLock()
    // Guarded by `lock`.
    private var quick = false
    private var answered = false

    init(_ service: EarsService, answerTime: Double = 20, loadTime: Double = 120, configuration: URLSessionConfiguration = .ephemeral) {
        self.service = service
        self.answerTime = answerTime
        self.loadTime = loadTime
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForResource = loadTime
        session = HTTPReader.session(configuration)
    }

    deinit { session.invalidateAndCancel() }

    /// Never for the internet, where every question costs. A server of the person's own is measured when it starts.
    var isLive: Bool { lock.withLock { quick } }

    /// A service on the internet answers many at once. A server of the person's own would first finish the old question.
    var asksEarly: Bool { service.isOnTheInternet }

    func start() async throws {
        lock.withLock { quick = false }
        let address = try ServiceAddress(service.base)
        // A missing key is told now and not after the first sentence.
        try address.check(key: await key())
        guard address.place != .internet else { return }
        _ = try await call.run { [self] in
            // The first answer can include loading the model; the second one shows how fast it is.
            for _ in 0..<2 where !isLive {
                let began = Mono.now
                _ = try await ask(EarsEngine.madeSound)
                lock.withLock { quick = Mono.now - began < Self.quickEnough }
            }
            return ""
        }
    }

    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        try await call.run(audio, segment: segment) { [self] in try await ask(audio) }
    }

    func stop() { call.stop() }

    /// A server that goes away shows at the next question.
    func onExit(_ handler: @escaping @Sendable () -> Void) {}

    private func key() async throws -> String? {
        let told = if let ask = service.askKey { try await ask() } else { try service.key() }
        let key = told?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return key.isEmpty ? nil : key
    }

    private func ask(_ audio: [Float]) async throws -> String {
        let address = try ServiceAddress(service.base)
        let seconds = Double(audio.count) / Double(EarsAudio.rate)
        // A new model has to be loaded first.
        let limit = address.place == .internet || lock.withLock { answered } ? answerTime : loadTime
        var again = true
        while true {
            let key = try await key()
            try address.check(key: key)
            var request = ServiceFormat.request(to: address, audio, model: service.model, language: service.language)
            request.timeoutInterval = limit
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            try service.allow(seconds)
            do {
                let (data, status) = try await HTTPReader.whole(request, on: session)
                guard 200..<300 ~= status else { throw ServiceFormat.problem(status, data, at: address, hasKey: key != nil) }
                let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
                service.spent(seconds, ServiceFormat.cost(json))
                lock.withLock { answered = true }
                return try ServiceFormat.words(json, data, at: address)
            } catch let error as URLError {
                try Task.checkCancellation()
                guard error.code == .networkConnectionLost, again else { throw ServiceFormat.problem(error, at: address) }
                again = false
            }
        }
    }
}
