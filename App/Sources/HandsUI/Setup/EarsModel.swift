import Foundation
import HandsCore
import Observation

/// A language macOS can turn into words.
public struct HeardLanguage: Identifiable, Equatable, Sendable {
    /// BCP 47.
    public var id: String
    public var name: String
    /// False when macOS has to download it first.
    public var isReady: Bool
    public init(id: String, name: String, isReady: Bool) { self.id = id; self.name = name; self.isReady = isReady }
}

/// What the ears page needs from macOS and from speech services.
public protocol EarsHelper: Sendable {
    /// What macOS can hear, the person's own language first.
    func languages() async -> [HeardLanguage]
    /// Lets macOS download a missing language. Progress goes from 0 to 1.
    func prepare(_ ears: EarsChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws
    /// Asks for one answer. Throws in plain words when it does not work.
    func test(_ ears: EarsChoice) async throws
    func models(for ears: EarsChoice) async throws -> [SpeechModelInfo]
}

/// The page "How should it listen?".
@MainActor @Observable public final class EarsModel {
    public enum Trial: Equatable, Sendable { case none, running, works, failed(String) }

    public var choice: EarsChoice { didSet { if choice != oldValue { trial = .none; store.value.ears = choice } } }
    /// Nil until macOS has answered.
    public private(set) var languages: [HeardLanguage]?
    /// From 0 to 1 while macOS downloads a language.
    public private(set) var download: Double?
    public private(set) var downloadFailed: String?
    public private(set) var models: [SpeechModelInfo] = []
    public private(set) var trial = Trial.none
    /// `own`: a program instead of a server.
    public private(set) var usesProgram: Bool
    public let key: KeyDesk
    /// The address of a server that answered that it wants a key.
    private var asksForKey: String?
    /// For a server or a service, the person's own languages apart from the others.
    @ObservationIgnored public let spoken: (mine: [HeardLanguage], others: [HeardLanguage])

    /// The choices not in use, so that switching back and forth loses nothing.
    @ObservationIgnored private var kept: [EarsChoice.Kind: EarsChoice] = [:]
    @ObservationIgnored private var keptProgram = ""
    @ObservationIgnored private var keptServer = EarsChoice.start(.own)
    /// The languages the person reads, from macOS.
    @ObservationIgnored private let mine: [String]
    @ObservationIgnored private let helper: EarsHelper
    @ObservationIgnored private let keys: KeyKeeper
    @ObservationIgnored private let store: SettingsStore

    init(store: SettingsStore, helper: EarsHelper, keys: KeyKeeper, mine: [String] = Locale.preferredLanguages) {
        self.store = store; self.helper = helper; self.keys = keys; self.mine = mine
        choice = store.value.ears
        usesProgram = !store.value.ears.program.isEmpty
        key = KeyDesk(keys)
        var own: [String] = []
        for id in mine.map(Self.code) where !own.contains(id) { own.append(id) }
        func named(_ ids: [String]) -> [HeardLanguage] { ids.map { .init(id: $0, name: EarsChoice.name(ofLanguage: $0), isReady: true) } }
        spoken = (named(own), named(EarsChoice.spoken.filter { !own.contains($0) }).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    public func pick(_ kind: EarsChoice.Kind) {
        guard kind != choice.kind else { return }
        kept[choice.kind] = choice
        choice = kept[kind] ?? .start(kind)
        key.forget()
        placeKey()
    }

    /// Takes back a choice made on this page.
    func restore(_ c: EarsChoice) {
        choice = c
        usesProgram = !c.program.isEmpty
        key.forget()
    }

    /// Whether these ears can be used now.
    public var isReady: Bool {
        switch choice.kind {
        case .off: true
        case .builtIn: language?.isReady == true && download == nil
        case .own where usesProgram: !choice.program.isEmpty && choice.isComplete
        case .own, .service: choice.isComplete && !wantsKey && key.allows(choice.service)
        }
    }
    /// A server may ask for a key only for its list of models; a test shows whether it listens without one.
    public var canTry: Bool { isReady || (wantsKey && choice.isComplete) }

    /// For the launch: whether the saved ears can work. A version that asked for no language gets the person's own.
    public func canWork() async -> Bool {
        if choice.isComplete { return true }
        guard choice.kind == .builtIn else { return false }
        await loadLanguages()
        return isReady
    }

    // MARK: this Mac

    public var language: HeardLanguage? { languages?.first { $0.id == choice.language } }

    /// The person's own language when macOS cannot hear it.
    public var unknownLanguage: String? {
        guard let languages, let first = mine.first, !languages.contains(where: { Self.same($0.id, first) }) else { return nil }
        return Locale.current.localizedString(forLanguageCode: Self.code(first)) ?? first
    }

    public func loadLanguages() async {
        let found = await helper.languages()
        guard !Task.isCancelled else { return }
        languages = found
        guard choice.kind == .builtIn, language == nil, !found.isEmpty else { return }
        let wanted = choice.language.isEmpty ? mine : [choice.language]
        let fits = wanted.lazy.compactMap { w in found.first { $0.id == w } ?? found.first { Self.same($0.id, w) } }.first
        choice.language = fits?.id ?? ""
    }

    public func choose(_ id: String) { choice.language = id; downloadFailed = nil }

    /// Only after a click: macOS downloads the chosen language.
    public func getLanguage() async {
        guard let wanted = language, !wanted.isReady, download == nil else { return }
        let asked = choice
        download = 0; downloadFailed = nil
        do {
            try await helper.prepare(asked) { p in Task { @MainActor [weak self] in self?.progress(p) } }
            languages = await helper.languages()
        } catch {
            downloadFailed = (error as? LocalizedError)?.errorDescription ?? "The download did not finish. Try again."
        }
        download = nil
    }
    private func progress(_ p: Double) { if let d = download { download = min(1, max(d, p)) } }

    private static func code(_ id: String) -> String { Locale.Language(identifier: id).languageCode?.identifier ?? id }
    private static func same(_ a: String, _ b: String) -> Bool { code(a) == code(b) }

    // MARK: an own model

    public func use(program wanted: Bool) {
        guard wanted != usesProgram else { return }
        usesProgram = wanted
        if wanted {
            keptServer = choice
            var c = EarsChoice.start(.own)
            c.program = keptProgram
            choice = c
        } else { keptProgram = choice.program; choice = keptServer }
    }
    public func choose(program file: URL) { choice.program = file.path(percentEncoded: false) }

    // MARK: a server

    public var wantsKey: Bool { choice.keyFile.isEmpty && asksForKey == choice.address }
    /// False for a server in the home network without https: there anybody could read the key on its way.
    public var takesKey: Bool { choice.service.url != nil }
    /// Most servers at home need no key, so for them the row comes only when there is a reason.
    public var showsKey: Bool {
        guard choice.kind == .own else { return choice.kind == .service }
        return !usesProgram && takesKey && (wantsKey || !choice.keyFile.isEmpty || choice.url?.scheme?.lowercased() == "https")
    }

    public func setAddress(_ text: String) {
        guard text != choice.address else { return }
        choice.address = text
        choice.usdPerMinute = nil
        models = []
        // A key belongs to one service, so another address must not get it.
        choice.keyFile = ""; choice.keyName = ""
        key.forget()
        placeKey()
    }

    private func placeKey() {
        guard choice.kind == .service || (choice.kind == .own && !usesProgram) else { return }
        let b = keys.placed(choice.service)
        choice.keyFile = b.keyFile; choice.keyName = b.keyName
    }

    public func paste(_ text: String?) async {
        // People give their own servers short keys.
        guard let b = key.save(text, for: choice.service, atLeast: choice.kind == .own ? 6 : 16) else { return }
        choice.keyFile = b.keyFile; choice.keyName = b.keyName
        await key.check(choice.service)
        await loadModels()
    }

    /// Asks the server about its key and its models.
    public func look() async {
        guard choice.kind == .service || (choice.kind == .own && !usesProgram) else { return }
        if choice.keyFile.isEmpty { placeKey() }
        await key.check(choice.service)
        await loadModels()
    }

    /// A server may have no such list; then the name is typed.
    private func loadModels() async {
        guard choice.url != nil else { return }
        let asked = choice
        var found: [SpeechModelInfo] = [], refused = false
        do { found = try await helper.models(for: asked) } catch { refused = error is KeyRefused }
        guard !Task.isCancelled, asked.address == choice.address, asked.kind == choice.kind else { return }
        models = found
        if refused { asksForKey = asked.address }
        if let m = found.first(where: { $0.id == choice.model }) { choice.usdPerMinute = m.usdPerMinute }
    }

    public func choose(_ m: SpeechModelInfo) { choice.model = m.id; choice.usdPerMinute = m.usdPerMinute }
    /// Typed by hand: the price is known only when the model is in the list.
    public func setModel(_ id: String) { choice.model = id; choice.usdPerMinute = models.first { $0.id == id }?.usdPerMinute }

    /// One second of made sound, so nobody has to speak.
    public func tryOut() async {
        guard trial != .running else { return }
        let asked = choice
        trial = .running
        var result = Trial.works, wants = false
        do { try await helper.test(asked) } catch {
            let why = (error as? LocalizedError)?.errorDescription ?? "It did not answer. Check the address and try again."
            result = .failed(SetupStep.here(why))
            wants = why.contains("needs a key")
        }
        guard asked == choice else { return }
        trial = result
        if wants { asksForKey = asked.address } else if result == .works { asksForKey = nil }
    }
}
