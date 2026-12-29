import Foundation
import HandsCore

/// What turns a voice into words. The person chooses it; none comes with the app.
public enum EarsEngine: Sendable {
    #if canImport(Speech)
    /// The speech recognition of macOS. `language` is a BCP 47 code such as "en-IN".
    case builtIn(language: String)
    #endif
    /// A speech server with the OpenAI format, on this computer or on the internet.
    case service(EarsService)
    #if !os(Windows)
    /// A program of the person's own that talks over its pipes. The format is in docs/EARS.md.
    case program(URL)
    #endif
}

public struct EarsService: Sendable {
    /// Everything before `/audio/transcriptions`, for example `https://openrouter.ai/api/v1`.
    public var base: URL
    public var model: String
    /// Nil lets the service find out.
    public var language: String?
    /// Read right before each request and never kept.
    public var key: @Sendable () throws -> String?
    /// Used instead where another program has the keys and has to be asked.
    public var askKey: (@Sendable () async throws -> String?)?
    /// Asked before sound is sent, with its length in seconds. Throws when the money limit is reached.
    public var allow: @Sendable (Double) throws -> Void
    /// Told after each answer: seconds sent, and the cost in US dollars when the service says it.
    public var spent: @Sendable (Double, Double?) -> Void

    public init(base: URL, model: String, language: String? = nil, key: @escaping @Sendable () throws -> String? = { nil },
                allow: @escaping @Sendable (Double) throws -> Void = { _ in }, spent: @escaping @Sendable (Double, Double?) -> Void = { _, _ in }) {
        self.base = base; self.model = model; self.language = language; self.key = key; self.allow = allow; self.spent = spent
    }

    /// False on this Mac and in the home network: nothing there sends a bill.
    public var isOnTheInternet: Bool { (try? ServiceAddress(base).place) ?? .internet == .internet }
}

public struct EarsLanguage: Identifiable, Equatable, Sendable {
    /// BCP 47.
    public var id: String
    /// As the person reads it, for example "English (India)".
    public var name: String
    /// False when macOS has to download it first.
    public var isReady: Bool
    public init(id: String, name: String, isReady: Bool) { self.id = id; self.name = name; self.isReady = isReady }
}

extension EarsEngine {
    /// One second of a quiet tone: enough to load a model or to see that it answers.
    static let madeSound = (0..<EarsAudio.rate).map { 0.05 * sin(Float($0) * 0.17) }

    #if canImport(Speech)
    /// The languages macOS can hear, the person's own first.
    public static func builtInLanguages() async -> [EarsLanguage] {
        await MacSpeech().languages(own: Locale.preferredLanguages + [Locale.current.identifier(.bcp47)])
    }

    /// Makes ready what can be made ready: macOS downloads a missing language. Progress goes from 0 to 1.
    public func prepare(_ progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        if case .builtIn(let language) = self { try await MacSpeech().prepare(language, progress) }
    }
    #endif

    /// Loads what takes long to load, before the person wants to talk. The microphone stays closed, and nothing is asked for that could cost money.
    public func getReady() {
        #if !os(Windows)
        if case .program = self { VoiceModel.shared(for: self).getReady() }
        #endif
    }

    /// Asks for an answer with one second of made sound. Throws an `EarsError` in plain words when it does not work.
    public func test() async throws {
        let transcriber = transcriber()
        defer { transcriber.stop() }
        // A service is asked once and not more, because it may cost money.
        #if !os(Windows)
        if case .service = self {} else { try await transcriber.start() }
        #endif
        _ = try await transcriber.transcribe(Self.madeSound, segment: 1, isLast: true)
    }

    /// Names on the screen are only for the recognition of macOS. A server or a program never gets them.
    func transcriber(expecting expected: ExpectedWords? = nil) -> Transcriber {
        switch self {
        #if canImport(Speech)
        case .builtIn(let language): BuiltInTranscriber(language: language, speech: MacSpeech(), expecting: expected)
        #endif
        case .service(let service): ServiceTranscriber(service)
        #if !os(Windows)
        case .program(let file): ProcessTranscriber(executable: file, arguments: [])
        #endif
        }
    }
}
