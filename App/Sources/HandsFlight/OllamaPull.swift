import Foundation
import HandsUI

/// Asks the Ollama on this Mac to get a model, through its own local address. Nothing else is ever called.
/// https://docs.ollama.com/api/pull
struct OllamaPull: ModelFetcher {
    private struct Line: Decodable { var status: String?, digest: String?, total: Int64?, completed: Int64?, error: String? }
    private struct Said: LocalizedError { var errorDescription: String? }

    func fetch(_ model: String, from brain: BrainChoice) -> AsyncThrowingStream<FetchProgress, any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { out in
            let work = Task {
                do { try await pull(model, from: brain) { out.yield($0) }; out.finish() } catch { out.finish(throwing: Self.plain(error)) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    private func pull(_ model: String, from brain: BrainChoice, _ tell: (FetchProgress) -> Void) async throws {
        guard brain.isLocal, let base = brain.url, let url = URL(string: "/api/pull", relativeTo: base) else { throw URLError(.badURL) }
        var ask = URLRequest(url: url)
        ask.httpMethod = "POST"
        ask.setValue("application/json", forHTTPHeaderField: "Content-Type")
        ask.httpBody = try JSONEncoder().encode(["model": model])
        // Checking a large file at the end takes a while without a word.
        ask.timeoutInterval = 600
        let direct = URLSessionConfiguration.ephemeral
        direct.connectionProxyDictionary = [:]
        let session = URLSession(configuration: direct, delegate: NoDetour(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var layers: [String: FetchProgress] = [:], isDone = false
        do {
            for try await text in try await session.bytes(for: ask).0.lines {
                guard let l = try? JSONDecoder().decode(Line.self, from: Data(text.utf8)) else { continue }
                if let e = l.error { throw Said(errorDescription: Self.plain(e)) }
                if l.status == "success" { isDone = true }
                guard let digest = l.digest, let total = l.total else { continue }
                layers[digest] = .init(done: l.completed ?? 0, total: total)
                tell(layers.values.reduce(.init(done: 0, total: 0)) { .init(done: $0.done + $1.done, total: $0.total + $1.total) })
            }
            if !isDone { throw URLError(.networkConnectionLost) }
        } catch let e as URLError where e.code != .cancelled {
            // Ollama was closed, before or in the middle. That is no matter of the internet.
            if await !Self.answers(base, session) { throw NotRunning("Ollama") }
            throw e
        }
    }

    private static func answers(_ base: URL, _ session: URLSession) async -> Bool {
        guard let url = URL(string: "/api/version", relativeTo: base) else { return false }
        return (try? await session.data(for: URLRequest(url: url, timeoutInterval: 3))) != nil
    }

    private static let again = "The download stopped. Check the internet connection, then press Download. It goes on where it was."
    private static func plain(_ error: any Error) -> any Error {
        error is Said || error is NotRunning ? error : Said(errorDescription: again)
    }
    private static func plain(_ said: String) -> String {
        let s = said.lowercased()
        if s.contains("newer version") { return "Ollama is too old for this model. Update Ollama, then press Download." }
        if s.contains("no space") { return "There is not enough room on this Mac. Make room for \(BrainChoice.download.size), then press Download." }
        return again
    }
}

/// A redirect would lead away from the local address.
private final class NoDetour: NSObject, URLSessionTaskDelegate {
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
}
