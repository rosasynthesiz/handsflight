import Foundation
import HandsCore

/// What the app needs to know about the chosen ears.
extension EarsChoice {
    public static func start(_ kind: Kind) -> EarsChoice {
        var c = EarsChoice()
        c.kind = kind
        if kind == .service { c.address = BrainChoice.cloud.address }
        return c
    }

    /// Nil when the sound must not go there: http is only for this Mac and the home network.
    public var url: URL? {
        guard let u = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)), let host = u.host(), !host.isEmpty else { return nil }
        let scheme = u.scheme?.lowercased()
        return scheme == "https" || (scheme == "http" && kind == .own && Self.isAtHome(host)) ? u : nil
    }

    /// False when these ears cannot work as they are. An empty language is not decided yet.
    public var isComplete: Bool {
        switch kind {
        case .off: true
        case .builtIn: !language.isEmpty
        case .own: program.isEmpty ? url != nil && hasItsKey : FileManager.default.isExecutableFile(atPath: programPath)
        case .service: url != nil && !model.isEmpty && hasItsKey
        }
    }
    private var hasItsKey: Bool { !service.needsKey || !keyFile.isEmpty }
    var programPath: String { (program as NSString).expandingTildeInPath }

    /// Only what is on the internet sends a bill. Without a price the ears count a guess, so the limit matters there too.
    public var costs: Bool {
        guard usdPerMinute != 0 else { return false }
        return switch kind {
        case .service: true
        case .own: program.isEmpty && url?.host().map { !Self.isAtHome($0) } ?? false
        case .builtIn, .off: false
        }
    }

    /// Where the sound goes, when it goes anywhere.
    public var host: String { url?.host() ?? address }
    /// Nothing leaves the Mac to become words.
    public var isOnThisMac: Bool {
        switch kind {
        case .builtIn, .off: true
        case .own: !program.isEmpty || BrainChoice.isLocal(host)
        case .service: false
        }
    }

    /// The same service, as keys and lists know it.
    public var service: BrainChoice {
        var b = BrainChoice.cloud
        b.address = address; b.keyFile = keyFile; b.keyName = keyName
        b.named()
        if b.isLocal { b.name = "Your server" }
        return b
    }

    /// For the menu.
    public var shortName: String {
        switch kind {
        case .builtIn: "This Mac" + (language.isEmpty ? "" : ", " + Self.name(ofLanguage: language))
        case .own: "Your own model"
        case .service: model.isEmpty ? "A service" : String(model.split(separator: "/").last ?? "")
        case .off: "Only typing"
        }
    }

    /// Languages that speech models know, without a country. A person's own language is added to them.
    static let spoken = ["am", "ar", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "es", "et", "fa", "fi", "fil", "fr", "gu", "ha", "he", "hi", "hr", "hu",
                         "id", "it", "ja", "kk", "kn", "ko", "lt", "lv", "ml", "mr", "ms", "my", "nb", "ne", "nl", "pa", "pl", "pt", "ro", "ru", "si", "sk",
                         "sl", "sr", "sv", "sw", "ta", "te", "th", "tr", "uk", "ur", "vi", "yo", "yue", "zh"]

    static func name(ofLanguage id: String) -> String { Locale.current.localizedString(forIdentifier: id) ?? id }

    /// The same rule as `ServiceAddress` in HandsEars, so that the page allows only what will work.
    static func isAtHome(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: ["[", "]"])
        if h == "localhost" || h == "::1" || h.hasSuffix(".local") { return true }
        // Exactly four plain numbers: macOS reads 010.0.0.1 as 8.0.0.1.
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        let n = parts.compactMap { part in UInt8(part).flatMap { String($0) == part ? $0 : nil } }
        guard parts.count == 4, n.count == 4 else { return false }
        return switch (n[0], n[1]) {
        case (10, _), (127, _), (192, 168), (172, 16...31): true
        default: false
        }
    }
}
