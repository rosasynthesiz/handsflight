/// What a service says about one of its models.
public struct ModelInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Thinking: String, Codable, Sendable {
        case never, canBeOff
        /// Thinks before every answer, so it is slower.
        case always
    }

    /// The name the service wants in a request, for example `google/gemma-4-31b-it`.
    public var id: String
    public var name: String
    public var seesPictures: Bool
    public var thinking: Thinking
    /// The least thinking a model that always thinks accepts.
    public var lowestEffort: String?
    /// US dollars per million tokens. Nil when the service gives no fixed price.
    public var usdIn: Double?
    public var usdOut: Double?
    public var usdCachedIn: Double?

    public init(id: String, name: String? = nil, seesPictures: Bool = true, thinking: Thinking = .never, lowestEffort: String? = nil,
                usdIn: Double? = nil, usdOut: Double? = nil, usdCachedIn: Double? = nil) {
        self.id = id; self.name = name ?? id; self.seesPictures = seesPictures; self.thinking = thinking
        self.lowestEffort = lowestEffort; self.usdIn = usdIn; self.usdOut = usdOut; self.usdCachedIn = usdCachedIn
    }

    public var isFree: Bool { usdIn == 0 && usdOut == 0 }

    /// A step sends about 3500 tokens (rules, buttons, a picture) and gets about 40 back, more when the model thinks first.
    public var usdPer100Steps: Double? {
        guard let usdIn, let usdOut else { return nil }
        return 100 * (3500 * usdIn + (thinking == .always ? 540 : 40) * usdOut) / 1_000_000
    }
}

/// A model that turns speech into words, as a service lists it.
public struct SpeechModelInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Nil when the service gives no price per minute.
    public var usdPerMinute: Double?
    public init(id: String, name: String? = nil, usdPerMinute: Double? = nil) { self.id = id; self.name = name ?? id; self.usdPerMinute = usdPerMinute }
}
