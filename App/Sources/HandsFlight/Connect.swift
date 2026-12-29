import AppKit
import HandsBrain
import HandsCore
import HandsEars
import HandsJoin
import HandsUI

/// The one place where the real session is plugged in. Called at launch, and again after the brain or the ears were changed in Setup.
/// Nothing is watched, heard or asked for until the session starts.
@MainActor func makeSession(folder: URL = HandsConfig.folder) -> SessionControl {
    guard let options = try? HandsConfig.load(from: folder) else { return UnreadableOptions() }
    let s = SettingsStore().value
    return makeMacSession(provider(s.brain), options: options, ears: s.ears, usdPerDay: s.brain.usdPerDay, ownShortcuts: { SettingsStore.shortcuts() },
                          stepAside: { FloatingPanel.stepAside(at: $0) }, comeBack: { FloatingPanel.comeBack() })
}

/// Stands in for a session while config.json has a mistake. The file may name private apps, so nothing is watched without it.
final class UnreadableOptions: SessionControl, @unchecked Sendable {
    static let why = "The file config.json in the app's folder has a mistake, so nothing was started. Correct or delete it, then try again."
    private let out = Broadcast<SessionSnapshot>(keep: 1)
    func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }
    func start() async {
        var s = SessionSnapshot()
        s.phase = .failed; s.problem = Self.why
        out.send(s)
    }
    func shutdown() async { out.send(SessionSnapshot()) }
    func stopNow() {}
    func pause() {}
    func resume() {}
    func answer(_ yes: Bool, to question: UUID) {}
    func submit(_ text: String, byHand: Bool) {}
}

private func provider(_ b: BrainChoice) -> ProviderConfig {
    HandsConfig.provider(name: b.name, address: b.address.trimmingCharacters(in: .whitespacesAndNewlines), model: b.model,
                         key: b.keyFile.isEmpty ? nil : .init(file: b.keyFile, name: b.keyName),
                         usdPerTask: b.usdPerTask, usdPerDay: b.usdPerDay, info: b.info, privateOnly: b.privateOnly, live: b.liveModel)
}

/// For questions that cost nothing: this guard's file is never written.
private func asking(_ b: BrainChoice) -> ChatBrain {
    ChatBrain(config: provider(b), spend: SpendGuard(file: FileManager.default.temporaryDirectory.appending(path: "handsflight-listing")))
}

/// Asks the chosen server for its models. Costs nothing.
struct LiveModels: ModelLister {
    func models(for brain: BrainChoice) async throws -> [ModelInfo] {
        do {
            let all = try await asking(brain).listModels()
            return brain.isLocal ? all.sorted { $0.id < $1.id } : all
        } catch { throw Self.plain(error, for: brain) }
    }
    func tryLive(_ brain: BrainChoice) async throws { try await LiveBrain.tryOut(asking(brain)) }
    static func plain(_ error: any Error, for brain: BrainChoice) -> any Error {
        switch error {
        case BrainError.unreachable: brain.program.map { NotRunning($0.name) } ?? error
        case BrainError.provider: Unreadable(who: brain.program?.name ?? (brain.isLocal ? "your server" : brain.name), isHere: brain.isLocal)
        default: error
        }
    }
    struct Unreadable: LocalizedError {
        var who: String, isHere: Bool
        var errorDescription: String? { "The list of models from \(who) could not be read. " + (isHere ? "Look for an update of \(who), then try again." : "Check the address, then try again.") }
    }
}

/// Pasted keys live in the app's own folder, in a file only this person can read.
struct OwnKeys: KeyKeeper {
    private func source(_ b: BrainChoice) -> ProviderConfig.KeySource? {
        // Two servers on one computer have two keys.
        b.url.flatMap { u in u.host().map { HandsConfig.ownKey(for: $0.lowercased() + (u.port.map { ":\($0)" } ?? "")) } }
    }

    func placed(_ brain: BrainChoice) -> BrainChoice {
        guard let s = source(brain), s.ending != nil else { return brain }
        var b = brain
        b.keyFile = s.file; b.keyName = s.name
        return b
    }

    func save(_ key: String, for brain: BrainChoice) throws -> BrainChoice {
        guard let s = source(brain) else { return brain }
        try KeyFile.save(key, name: s.name, to: URL(fileURLWithPath: s.file))
        return placed(brain)
    }

    func ending(for b: BrainChoice) -> String? {
        b.keyFile.isEmpty ? nil : ProviderConfig.KeySource(file: b.keyFile, name: b.keyName).ending
    }

    func credit(for brain: BrainChoice) async throws -> Double? {
        switch try await asking(brain).judgeKey() {
        case .good(let left): return left
        case .refused: throw KeyRefused()
        case .untold: throw KeyUntold()
        }
    }
}

/// What a request gets while its model is not there yet.
let modelNotFound = BrainError.http(404, "").description

struct MacPrograms: ProgramKeeper {
    private func place(_ p: BrainChoice.LocalProgram) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.bundleID) }
    func isHere(_ p: BrainChoice.LocalProgram) -> Bool { place(p) != nil }
    func open(_ p: BrainChoice.LocalProgram) { if let app = place(p) { NSWorkspace.shared.openApplication(at: app, configuration: .init()) } }
    func get(_ p: BrainChoice.LocalProgram) { NSWorkspace.shared.open(p.page) }
}

struct LiveEars: EarsHelper {
    func languages() async -> [HeardLanguage] {
        await EarsEngine.builtInLanguages().map { HeardLanguage(id: $0.id, name: $0.name, isReady: $0.isReady) }
    }
    func prepare(_ ears: EarsChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws { try await engine(ears).prepare(progress) }
    func test(_ ears: EarsChoice) async throws { try await engine(ears).test() }
    func models(for ears: EarsChoice) async throws -> [SpeechModelInfo] {
        do { return try await asking(ears.service).listSpeechModels() } catch BrainError.keyRefused { throw KeyRefused() }
    }

    private func engine(_ c: EarsChoice) async throws -> EarsEngine {
        let limit = await MainActor.run { SettingsStore().value.brain.usdPerDay }
        guard let e = earsEngine(c, dailyUSD: limit) else { throw Incomplete() }
        return e
    }
    private struct Incomplete: LocalizedError { var errorDescription: String? { "This address cannot be used. Check it and try again." } }
}
