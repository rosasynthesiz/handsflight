#if canImport(Speech)
import Foundation
import HandsCore

/// The speech recognition of macOS. Everything stays on this Mac and no permission is needed.
///
/// macOS can also be fed piece by piece, but then it gives words only once in 0.9 s and holds the last ones back.
/// Hearing all of the sound again takes 60 ms for 3 s of it, gives the first words much sooner, and never leaves any out.
final class BuiltInTranscriber: Transcriber, @unchecked Sendable {
    /// Hearing 20 s again would take 600 ms, so what was said longer ago is kept as words.
    static let longest = 10 * EarsAudio.rate
    private static let earliestCut = 4 * EarsAudio.rate
    private static let latestCut = 8 * EarsAudio.rate

    private struct Kept {
        var segment: Int
        var count = 0
        var words = ""
        func adding(_ more: String) -> String { [words, more].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    let isLive = true
    private let language: String
    private let speech: BuiltInSpeech
    private let expected: ExpectedWords?
    private let loadTime: Double
    private let answerTime: Double
    /// Names that take longer than this at the end of a sentence are not waited for. They need 80 ms when the person has spoken long enough to get ready.
    private let nameTime: Double
    private let call = OneCall<String>()
    private let lock = NSLock()
    // Guarded by `lock`.
    private var choice: BuiltInChoice?
    private var kept = Kept(segment: 0)
    private var ready: (names: [String], hearing: Task<NameHearing, Error>)?

    init(language: String, speech: BuiltInSpeech, expecting expected: ExpectedWords? = nil, loadTime: Double = 120, answerTime: Double = 20, nameTime: Double = 0.6) {
        self.language = language
        self.speech = speech
        self.expected = expected
        self.loadTime = loadTime
        self.answerTime = answerTime
        self.nameTime = nameTime
    }

    func start() async throws {
        // Once it has worked it needs only a moment, and the person may be waiting for an answer.
        let isKnown = lock.withLock { choice != nil }
        _ = try await call.run(limit(isKnown ? answerTime : loadTime)) { [self] in
            let found = try await speech.readyChoice(for: language)
            // Loads the model, so that the first words come as quickly as the others.
            _ = try await speech.words(in: EarsEngine.madeSound, found)
            lock.withLock { choice = found }
            return ""
        }
        getReady()
    }

    /// Every answer covers all of `audio`, so the last one needs nothing special.
    func transcribe(_ audio: [Float], segment: Int, isLast: Bool) async throws -> String {
        guard let choice = lock.withLock({ choice }) else { throw EarsError("The speech recognition of macOS is not started yet.", mayPass: true) }
        if !isLast { getReady() }
        let heard = try await call.run(audio, segment: segment, limit(answerTime)) { [self] in
            var kept = lock.withLock { self.kept }
            if kept.segment != segment || kept.count > audio.count { kept = Kept(segment: segment) }
            while audio.count - kept.count > Self.longest {
                let cut = SpeechText.pauseCut(audio, in: kept.count + Self.earliestCut..<kept.count + Self.latestCut)
                kept.words = kept.adding(try await speech.words(in: Array(audio[kept.count..<cut]), choice))
                kept.count = cut
                lock.withLock { self.kept = kept }
            }
            return kept.adding(try await speech.words(in: Array(audio[kept.count...]), choice))
        }
        return isLast && audio.count <= Self.longest ? try await named(heard, audio) : heard
    }

    /// Hears a finished sentence once more with the names in mind. Whatever goes wrong with that, the words are there already.
    private func named(_ heard: String, _ audio: [Float]) async throws -> String {
        // "Yes" and "stop" are never heard twice.
        guard let expected, heard.contains(" "), !expected.isClear(heard) else { return heard }
        getReady()
        // macOS lets each one hear only once.
        guard let hearing = lock.withLock({ () -> Task<NameHearing, Error>? in
            defer { ready = nil }
            return ready?.hearing
        }) else { return heard }
        do {
            let limit = OneCall<String>.Limit(seconds: nameTime, error: EarsError("The names took too long.", mayPass: true))
            return expected.named(try await call.run(limit) { try await hearing.value(audio) }, in: heard)
        } catch where !(error is CancellationError) { return heard }
    }

    /// While the person still speaks, and only when the list is new or was used up.
    private func getReady() {
        guard let names = expected?.names else { return }
        lock.withLock {
            guard let choice, ready?.names ?? [] != names else { return }
            ready?.hearing.cancel()
            ready = names.isEmpty ? nil : (names, Task(priority: .utility) { [speech] in
                guard let other = await speech.nameChoice(for: choice.language) else { throw EarsError("No recognition on this Mac knows names in this language.", mayPass: true) }
                return try await speech.ready(for: names, other)
            })
        }
    }

    func stop() {
        call.stop()
        lock.withLock {
            kept = Kept(segment: 0)
            ready?.hearing.cancel()
            ready = nil
        }
    }

    /// The person has waited long enough by then, so this is told and not tried again.
    private func limit(_ seconds: Double) -> OneCall<String>.Limit {
        .init(seconds: seconds, error: EarsError("The speech recognition of macOS took too long. Try again, or choose another way to listen in Setup."))
    }

    /// macOS runs the model in a process of its own and starts it again by itself.
    func onExit(_ handler: @escaping @Sendable () -> Void) {}
}
#endif
