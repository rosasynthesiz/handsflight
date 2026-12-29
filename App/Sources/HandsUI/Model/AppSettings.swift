import Foundation
import HandsCore

/// The brain the person chose. The key itself is never stored, only where its file is.
public struct BrainChoice: Codable, Equatable, Sendable {
    public var name = "This Mac"
    public var address = "http://127.0.0.1:11434/v1"
    public var model = "gemma4:e4b-it-qat"
    /// What the service said about the model. Nil for a model on this Mac.
    public var info: ModelInfo?
    /// Empty for a model that needs no key.
    public var keyFile = ""
    /// The key file holds `NAME=value` lines; this is the name.
    public var keyName = "OPENROUTER_API_KEY"
    public var usdPerTask = 0.10
    public var usdPerDay = 1.00
    /// OpenRouter passes a request on to one of many services. True: only to those that keep nothing.
    public var privateOnly = true
    /// Watches the screen while a task runs. Nil: the model above gets one picture for each step.
    public var liveModel: String?
    /// The free model on this Mac.
    public init() {}

    /// A starting point for a paid service; the person still picks the key file and the model.
    public static var cloud: BrainChoice {
        var b = BrainChoice()
        b.address = "https://openrouter.ai/api/v1"; b.model = ""; b.named()
        return b
    }

    /// Takes the name from the address, so nobody has to type one.
    public mutating func named() {
        guard let host = url?.host() else { return }
        name = isLocal ? "This Mac" : host.hasSuffix("openrouter.ai") ? "OpenRouter" : host
    }

    /// The first model: what it is called, how much it loads, and the line for the app Terminal that gets it too.
    public static let download = (name: "Gemma 4", size: "about 6 GB", line: "ollama pull " + BrainChoice().model)

    /// Programs that run models on this Mac, at the address each one uses by itself.
    public struct LocalProgram: Equatable, Hashable, Sendable {
        public var name: String, address: String, page: URL, bundleID: String
        public static let all = [
            LocalProgram(name: "Ollama", address: "http://127.0.0.1:11434/v1", page: URL(string: "https://ollama.com/download")!, bundleID: "com.electron.ollama"),
            LocalProgram(name: "LM Studio", address: "http://127.0.0.1:1234/v1", page: URL(string: "https://lmstudio.ai/download")!, bundleID: "ai.elementlabs.lmstudio"),
        ]
    }
    public var program: LocalProgram? {
        guard isLocal, let port = url?.port else { return nil }
        return LocalProgram.all.first { URL(string: $0.address)?.port == port }
    }

    public var url: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: text), let host = u.host(), !host.isEmpty else { return nil }
        // A key or a picture of the screen must never travel unencrypted.
        return u.scheme == "https" || (u.scheme == "http" && Self.isLocal(host)) ? u : nil
    }
    public var isLocal: Bool { url?.host().map(Self.isLocal) ?? false }
    /// Ollama also passes requests on to its own computers. The names of those models end in "cloud", like "gpt-oss:120b-cloud".
    static func isPassedOn(_ model: String) -> Bool { model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix("cloud") }
    /// The program is on this Mac, but the thinking is not.
    public var isPassedOn: Bool { isLocal && Self.isPassedOn(model) }
    static func isLocal(_ host: String) -> Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) }

    public var shortModel: String { isPassedOn ? model : isLocal ? "On this Mac" : info.map(ModelWords.name) ?? model }

    /// OpenRouter answers nothing without a key; another server may.
    var needsKey: Bool { isOpenRouter }
    public var isOpenRouter: Bool { url?.host()?.lowercased() == "openrouter.ai" }

    /// A model on this Mac spends nothing, so there only the day counts, for the hearing.
    public var limitsMakeSense: Bool { usdPerDay > 0 && usdPerDay.isFinite && (isLocal || (usdPerTask > 0 && usdPerDay >= usdPerTask)) }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var brain = BrainChoice()
    public var ears = EarsChoice()
    public var typeKey = HotKey.typeDefault
    public var stopKey = HotKey.stopDefault
    /// Turns the listening on and off.
    public var listenKey = HotKey.listenDefault
    public var place: PillPlace?
    public var setupStep = SetupStep.welcome
    public var setupDone = false
    /// The person started the download of the first model, and it has neither ended nor been cancelled.
    public var fetching = false
    /// Whether it was listening when last used; the next launch does the same.
    public var listening = false
    public init() {}
}

/// Settings live in one JSON value in the app's own defaults.
@MainActor public final class SettingsStore {
    private let defaults: UserDefaults
    private nonisolated static let key = "settings"
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var value: AppSettings {
        get { Self.read(defaults.data(forKey: Self.key)) }
        set {
            guard let d = try? JSONEncoder().encode(newValue) else { return }
            // What could not be read is kept for the person before it is written over.
            if let old = defaults.data(forKey: Self.key), !Self.isReadable(old) { defaults.set(old, forKey: Self.key + ".unreadable") }
            defaults.set(d, forKey: Self.key)
        }
    }

    /// The shortcuts of this app as they are now, for the gate: only the person may press them. Callable from any thread.
    public nonisolated static func shortcuts(in defaults: UserDefaults = .standard) -> [String] {
        let s = read(defaults.data(forKey: key))
        return [s.typeKey, s.stopKey, s.listenKey].map(\.text)
    }

    /// Lays the stored values over the defaults, so a setting added in a later version does not wipe the old ones.
    private nonisolated static func merged(_ old: Any) -> AppSettings? {
        func over(_ base: Any, _ top: Any?) -> Any {
            guard let base = base as? [String: Any], let top = top as? [String: Any] else { return top ?? base }
            return top.merging(base) { mine, usual in over(usual, mine) }
        }
        guard let usual = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())),
              let data = try? JSONSerialization.data(withJSONObject: over(usual, old)) else { return nil }
        return try? JSONDecoder().decode(AppSettings.self, from: data)
    }
    private nonisolated static func isReadable(_ stored: Data) -> Bool { (try? JSONSerialization.jsonObject(with: stored)).flatMap(merged) != nil }

    /// A value that cannot be read takes only its own setting back to the default.
    nonisolated static func read(_ stored: Data?) -> AppSettings {
        guard let stored, let old = try? JSONSerialization.jsonObject(with: stored) as? [String: Any] else { return AppSettings() }
        return merged(old) ?? merged(old.filter { merged([$0.key: $0.value]) != nil }) ?? AppSettings()
    }
}
