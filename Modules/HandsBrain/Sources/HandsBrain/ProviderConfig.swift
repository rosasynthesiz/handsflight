import Foundation
import HandsCore

public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let v): return v
        case .number(let v): return Int(exactly: v).map { $0 as Any } ?? v
        case .string(let v): return v
        case .array(let v): return v.map(\.any)
        case .object(let v): return v.mapValues(\.any)
        }
    }
}

public struct ProviderConfig: Codable, Equatable, Sendable {
    public enum Coordinates: String, Codable, Sendable { case pixels, norm1000, controlsOnly }

    /// A `NAME=value` line in a file. The value is read at request time and never stored.
    public struct KeySource: Codable, Equatable, Sendable {
        public var file: String
        public var name: String
        public init(file: String, name: String) { self.file = file; self.name = name }

        /// The key, read from the file now.
        public func read() throws -> String {
            try ProviderConfig(name: "", baseURL: "", model: "", key: self).readKey()!
        }

        /// The last four letters, to tell keys apart. Empty for a short key, of which they would show too much. Nil without a key.
        public var ending: String? {
            (try? read()).map { $0.count < 16 ? "" : String($0.suffix(4)) }
        }
    }

    /// US dollars per million tokens.
    public struct Prices: Codable, Equatable, Sendable {
        public var input: Double
        public var output: Double
        public var cachedInput: Double?
        public init(input: Double, output: Double, cachedInput: Double? = nil) {
            self.input = input; self.output = output; self.cachedInput = cachedInput
        }
        func usd(input i: Int, cached c: Int, output o: Int) -> Double {
            (Double(max(0, i - c)) * input + Double(c) * (cachedInput ?? input) + Double(o) * output) / 1_000_000
        }
    }

    public var name: String
    /// Up to and including the version part, for example `https://openrouter.ai/api/v1`.
    public var baseURL: String
    public var model: String
    public var key: KeySource?
    public var coordinates: Coordinates
    /// Longest side of the picture sent. 0 sends no picture.
    public var pictureMaxSide: Int
    public var jpegQuality: Double
    public var prices: Prices?
    public var requirePrices: Bool
    /// Merged into every chat body; this is where thinking is turned off, for example
    /// `{"reasoning":{"enabled":false}}` (OpenRouter) or `{"reasoning_effort":"none"}` (Ollama).
    /// A null value removes a field that is sent by default.
    public var extraBody: [String: JSONValue]
    public var taskLimitUSD: Double?
    public var dailyLimitUSD: Double?
    public var maxOutputTokens: Int
    public var firstTokenTimeoutMs: Int
    /// Watches the screen while a task runs. Nil: the model above gets one picture for each step.
    public var live: LiveModel?

    public init(name: String, baseURL: String, model: String, key: KeySource? = nil, coordinates: Coordinates = .pixels,
                pictureMaxSide: Int = 1280, jpegQuality: Double = 0.6, prices: Prices? = nil, requirePrices: Bool = false,
                extraBody: [String: JSONValue] = [:], taskLimitUSD: Double? = nil, dailyLimitUSD: Double? = nil,
                maxOutputTokens: Int = 300, firstTokenTimeoutMs: Int = 10_000) {
        self.name = name; self.baseURL = baseURL; self.model = model; self.key = key; self.coordinates = coordinates
        self.pictureMaxSide = pictureMaxSide; self.jpegQuality = jpegQuality; self.prices = prices
        self.requirePrices = requirePrices; self.extraBody = extraBody; self.taskLimitUSD = taskLimitUSD
        self.dailyLimitUSD = dailyLimitUSD; self.maxOutputTokens = maxOutputTokens
        self.firstTokenTimeoutMs = firstTokenTimeoutMs
    }

    /// Without prices a money limit still has to hold for a server that may charge: a high guess, in place of nothing.
    var assumedPrices: Prices? {
        guard prices == nil, taskLimitUSD != nil || dailyLimitUSD != nil, !isOnThisMac else { return nil }
        return Prices(input: 3, output: 15)
    }

    /// Nothing that is sent to it leaves this Mac.
    public var isOnThisMac: Bool { Self.isThisMac(URL(string: baseURL)?.host()) }

    static func isThisMac(_ host: String?) -> Bool {
        host.map { ["127.0.0.1", "localhost", "::1", "[::1]"].contains($0.lowercased()) } ?? false
    }

    /// https anywhere, http only on this machine.
    func endpoint(_ path: String) throws -> URL {
        guard let base = URL(string: baseURL), let scheme = base.scheme?.lowercased(), let host = base.host(),
              base.user() == nil, base.password() == nil,
              scheme == "https" || (scheme == "http" && Self.isThisMac(host))
        else { throw BrainError.badBaseURL }
        return base.appending(path: path)
    }

    /// The file is read as data; nothing in it is ever run.
    func readKey() throws -> String? {
        guard let key else { return nil }
        let path = (key.file as NSString).expandingTildeInPath
        if let text = try? String(contentsOfFile: path, encoding: .utf8) {
            for raw in text.split(whereSeparator: \.isNewline) {
                var line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("export ") { line = String(line.dropFirst(7)) }
                guard line.hasPrefix(key.name + "=") else { continue }
                var v = line.dropFirst(key.name.count + 1).trimmingCharacters(in: .whitespaces)
                if v.count >= 2, let q = v.first, q == "\"" || q == "'", v.last == q { v = String(v.dropFirst().dropLast()) }
                if !v.isEmpty { return v }
            }
        }
        throw BrainError.noKey(name: key.name, file: key.file)
    }
}

/// The texts are shown to the person, so they never carry a path or the server's own words, which could repeat a key or what was said.
/// The attached values are for tests and the code.
public enum BrainError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    case badBaseURL
    case noKey(name: String, file: String)
    case keyRefused(service: String)
    case priceRequired
    case dailyLimit(spent: Double, limit: Double)
    case taskLimit(spent: Double, limit: Double)
    case spendFileUnreadable(String)
    case noPrivateService
    case http(Int, String)
    case provider(String)
    case offline
    /// Nobody knows the address of this service. Windows says the same when there is no internet.
    case notFound
    case unreachable(ollama: Bool)
    case connection(String)
    case timeout

    public var description: String {
        switch self {
        case .badBaseURL: return "This server address cannot be used. In Setup, use an https address, or http for a server on this \(OS.here == .windows ? "computer" : "Mac")."
        case .noKey: return "Add your key in Setup first."
        case .keyRefused(let service): return "\(service) did not accept the key. Open Setup and paste it again."
        case .priceRequired: return "This model has no known price, so the money limit cannot be checked. Choose another model in Setup."
        case .dailyLimit(_, let l): return "Today's limit of \(Self.money(l)) is reached. You can change it in Setup."
        case .taskLimit(_, let l): return "This task reached its limit of \(Self.money(l)). You can change it in Setup."
        case .spendFileUnreadable: return "Today's spending record cannot be read, so nothing was sent. Delete spend.json in the app's folder, then try again."
        case .noPrivateService: return "No service for this model promises to keep nothing. Choose another model, or turn that off in Setup."
        case .http(402, _): return "There is no money left on this key. Add some at the service, or choose a free model in Setup."
        case .http(404, _): return "This model was not found. Choose another model in Setup."
        case .http(429, _): return "Too many requests right now. Try again in a minute."
        case .http(500..., _), .provider: return "The model service has a problem right now. Try again in a minute."
        case .http(300..<400, _): return "This server address points somewhere else. Check it in Setup."
        case .http: return "The model server could not do this. Choose another model in Setup."
        case .offline: return "There is no internet connection. Connect and try again."
        case .notFound: return "This service cannot be found. Check the internet connection, then the address in Setup."
        case .unreachable(true): return "Ollama is not running. Open Ollama and try again."
        case .unreachable(false): return "Nothing answers at this address. Start your model server and try again."
        case .connection: return "The connection to the model was lost. Try again."
        case .timeout: return "The model took too long to answer. Try again."
        }
    }
    public var errorDescription: String? { description }

    private static func money(_ usd: Double) -> String { String(format: "$%.2f", usd) }
}
