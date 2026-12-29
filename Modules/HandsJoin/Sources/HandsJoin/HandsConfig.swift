import Foundation
import HandsBrain
import HandsCore

/// Settings the person can change. Holds where a key lives, never the key.
public struct HandsConfig: Codable, Equatable, Sendable {
    public var brains: [ProviderConfig]
    /// Name of the brain in use.
    public var active: String
    /// Ask the brain while the person is still speaking. Costs a little more on a paid brain.
    public var headStart = true
    /// More apps never to look at, by bundle id.
    public var privateApps: [String] = []
    public var confirmSeconds = 20.0

    public init(brains: [ProviderConfig], active: String) { self.brains = brains; self.active = active }

    public var brain: ProviderConfig? { brains.first { $0.name == active } }

    /// First run: a free local model is active. The cloud brain is ready to pick, with a money cap, but off.
    public static var starter: HandsConfig {
        var cloud = ProviderConfig.openRouter
        cloud.key = ownKey(for: "openrouter.ai")
        return HandsConfig(brains: [.local, cloud], active: ProviderConfig.local.name)
    }

    /// Adds what we know about a server and a model to what the person chose.
    public static func provider(name: String, address: String, model: String, key: ProviderConfig.KeySource?, usdPerTask: Double, usdPerDay: Double,
                                info: ModelInfo? = nil, privateOnly: Bool = true, live: String? = nil) -> ProviderConfig {
        .known(name: name, address: address, model: model, key: key, usdPerTask: usdPerTask, usdPerDay: usdPerDay, info: info, privateOnly: privateOnly, live: live)
    }

    /// Where the app keeps keys that were pasted into it.
    public static func ownKey(for host: String, in folder: URL = folder) -> ProviderConfig.KeySource {
        // Small letters stand for the other signs, so "api-example.com" never gets the key of "api.example.com".
        let name = host.lowercased() == "openrouter.ai" ? "OPENROUTER" : host.uppercased().unicodeScalars.map { c in
            c.isASCII && c.properties.isAlphabetic || ("0"..."9").contains(c) ? String(c) : c == "." ? "_" : c == "-" ? "_dash_" : "_x\(String(c.value, radix: 16))_"
        }.joined()
        return .init(file: folder.appending(path: "keys.env").path, name: name + "_API_KEY")
    }

    public static var folder: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support/HandsFlight", directoryHint: .isDirectory)
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case brains, active, headStart, privateApps, confirmSeconds }
    private struct AnyName: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// Whoever writes the file by hand may leave out what stays as it is. A misspelled name is a mistake: "privateApp" would protect nothing without a word.
    public init(from decoder: Decoder) throws {
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        if let odd = try decoder.container(keyedBy: AnyName.self).allKeys.first(where: { !known.contains($0.stringValue) }) {
            throw DecodingError.dataCorrupted(.init(codingPath: [odd], debugDescription: "This name is not known."))
        }
        let c = try decoder.container(keyedBy: CodingKeys.self), usual = Self.starter
        brains = try c.decodeIfPresent([ProviderConfig].self, forKey: .brains) ?? usual.brains
        active = try c.decodeIfPresent(String.self, forKey: .active) ?? usual.active
        headStart = try c.decodeIfPresent(Bool.self, forKey: .headStart) ?? usual.headStart
        privateApps = try c.decodeIfPresent([String].self, forKey: .privateApps) ?? []
        confirmSeconds = try c.decodeIfPresent(Double.self, forKey: .confirmSeconds) ?? usual.confirmSeconds
    }

    public static func load(from folder: URL = folder) throws -> HandsConfig {
        let file = folder.appending(path: "config.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return .starter }
        return try JSONDecoder().decode(HandsConfig.self, from: Data(contentsOf: file))
    }

    public func save(to folder: URL = folder) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(self).write(to: folder.appending(path: "config.json"), options: .atomic)
    }
}
