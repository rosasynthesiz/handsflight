#if canImport(Speech)
import Foundation

/// macOS has two speech recognitions.
enum BuiltInRecognizer: CaseIterable, Sendable {
    /// The newer one, with fewer languages.
    case speech
    /// The one behind the dictation key, with more languages.
    case dictation
}

struct BuiltInChoice: Equatable, Sendable {
    /// BCP 47, as macOS names it.
    var language: String
    var recognizer: BuiltInRecognizer
    /// False when macOS has to download the language first.
    var isReady: Bool
}

/// What the ears need from the Speech framework.
protocol BuiltInSpeech: Sendable {
    func supported(by recognizer: BuiltInRecognizer) async -> [String]
    func installed(for recognizer: BuiltInRecognizer) async -> [String]
    /// The language macOS would use for this one: "en" becomes "en-IN" for a person in India.
    func closest(to language: String, for recognizer: BuiltInRecognizer) async -> String?
    func install(_ choice: BuiltInChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws
    /// The words in all of `audio`.
    func words(in audio: [Float], _ choice: BuiltInChoice) async throws -> String
    /// Gets ready to hear one piece of sound with these names in mind. That takes longer than hearing it.
    /// Only for `.dictation`: the newer recognition accepts names and does nothing with them.
    func ready(for names: [String], _ choice: BuiltInChoice) async throws -> NameHearing
}

typealias NameHearing = @Sendable ([Float]) async throws -> String

extension BuiltInSpeech {
    /// What is on this Mac already goes before what needs a download; the newer recognition goes before the other.
    func choice(for language: String) async -> BuiltInChoice? {
        var found: [BuiltInChoice] = []
        for recognizer in BuiltInRecognizer.allCases {
            // macOS also names a closest language that it does not list as supported.
            guard let id = await closest(to: language, for: recognizer), await supported(by: recognizer).contains(id) else { continue }
            found.append(BuiltInChoice(language: id, recognizer: recognizer, isReady: await installed(for: recognizer).contains(id)))
        }
        return found.first(where: \.isReady) ?? found.first
    }

    func readyChoice(for language: String) async throws -> BuiltInChoice {
        guard let choice = await choice(for: language) else { throw Self.unknown(language) }
        guard choice.isReady else {
            throw EarsError("\(Self.name(choice.language)) is not on this Mac yet. Open Setup and download it.")
        }
        return choice
    }

    /// Hears names in this language, or in a kind of it that is on this Mac: nothing is downloaded for it.
    func nameChoice(for language: String) async -> BuiltInChoice? {
        let ready = await installed(for: .dictation), code = language.prefix { $0 != "-" }
        let id = ready.contains(language) ? language : ready.filter { $0.prefix { $0 != "-" } == code }.max()
        return id.map { BuiltInChoice(language: $0, recognizer: .dictation, isReady: true) }
    }

    /// None when macOS does not say.
    func languages(own: [String], atMost seconds: Double = 20) async -> [EarsLanguage] {
        let limit = OneCall<[EarsLanguage]>.Limit(seconds: seconds, error: EarsError("macOS did not name its languages.", mayPass: true))
        return (try? await OneCall().run(limit) { await allLanguages(own: own) }) ?? []
    }

    private func allLanguages(own: [String]) async -> [EarsLanguage] {
        var all = Set<String>(), ready = Set<String>(), first: [String] = []
        for recognizer in BuiltInRecognizer.allCases {
            all.formUnion(await supported(by: recognizer))
            ready.formUnion(await installed(for: recognizer))
        }
        for language in own {
            if let id = await choice(for: language)?.language, !first.contains(id) { first.append(id) }
        }
        func entry(_ id: String) -> EarsLanguage { EarsLanguage(id: id, name: Self.name(id), isReady: ready.contains(id)) }
        let others = all.subtracting(first).map(entry).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return first.map(entry) + others
    }

    /// A download may take as long as it needs, but not stand still for longer than `pause` seconds.
    func prepare(_ language: String, pause: Double = 300, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        let call = OneCall<Void>()
        let error = EarsError("The download of \(Self.name(language)) does not move. Check the internet connection, then try again.", mayPass: true)
        try await call.run(.init(seconds: pause, error: error)) {
            guard let choice = await choice(for: language) else { throw Self.unknown(language) }
            guard !choice.isReady else { return }
            try await install(choice) {
                call.reached($0)
                progress($0)
            }
        }
        progress(1)
    }

    private static func unknown(_ language: String) -> EarsError {
        EarsError("macOS does not hear \(name(language)) yet. Open Setup and choose another language or another way to listen.")
    }

    static func name(_ language: String) -> String { Locale.current.localizedString(forIdentifier: language) ?? language }
}
#endif
