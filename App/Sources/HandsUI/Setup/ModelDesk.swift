import Foundation
import Observation

public struct FetchProgress: Equatable, Sendable {
    /// Bytes. The whole is 0 until it is known.
    public var done: Int64, total: Int64
    public init(done: Int64, total: Int64) { self.done = done; self.total = total }

    public var share: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    var words: String {
        if total <= 0 { return "Starting" }
        return done >= total ? "Almost done" : String(format: "%.1f of %.1f GB", Double(done) / 1e9, Double(total) / 1e9)
    }
}

/// Gets a model through the program on this Mac that keeps it.
public protocol ModelFetcher: Sendable {
    /// Ends when the model is there. Leaving early stops the download, and a later one goes on where it was.
    func fetch(_ model: String, from brain: BrainChoice) -> AsyncThrowingStream<FetchProgress, any Error>
}

/// One model on its way to this Mac. It goes on when the page or the window is closed.
@MainActor @Observable public final class ModelDesk {
    public enum State: Equatable, Sendable { case none, running(FetchProgress), done, failed(String) }
    public private(set) var state = State.none
    /// Nothing has come for a while.
    public private(set) var waits = false
    public var isRunning: Bool { if case .running = state { true } else { false } }
    /// How long nothing may come before the page says so, in seconds.
    @ObservationIgnored var patience = 4.0
    @ObservationIgnored private let fetcher: ModelFetcher
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?

    init(_ fetcher: ModelFetcher) { self.fetcher = fetcher }

    /// - Parameter ended: called before the state changes, with the error if there was one. Not after `stop`.
    func start(_ model: String, from brain: BrainChoice, ended: @escaping @MainActor ((any Error)?) async -> Void) {
        guard !isRunning else { return }
        state = .running(.init(done: 0, total: 0))
        work = Task { [weak self, fetcher] in
            var end = State.done, error: (any Error)?
            do { for try await p in fetcher.fetch(model, from: brain) where !Task.isCancelled { self?.took(p) } }
            catch let e { error = e; end = .failed((e as? LocalizedError)?.errorDescription ?? "The download stopped. Try again.") }
            // `stop` has said so already, and another one may be on its way.
            if !Task.isCancelled { await ended(error) }
            if !Task.isCancelled { self?.rest(end) }
        }
        expectMore()
    }

    private func took(_ p: FetchProgress) {
        guard state != .running(p) else { return }
        state = .running(p)
        if waits { waits = false }
        // At the end the file is checked, and that needs no internet.
        if p.total == 0 || p.done < p.total { expectMore() } else { watch?.cancel() }
    }

    private func expectMore() {
        watch?.cancel()
        watch = Task { [weak self, patience] in
            if (try? await Task.sleep(for: .seconds(patience))) != nil { self?.waits = true }
        }
    }

    private func rest(_ end: State) {
        watch?.cancel()
        waits = false
        state = end
    }

    public func stop() { work?.cancel(); rest(.none) }
    /// The good news was read.
    func seen() { if state == .done { state = .none } }
}
