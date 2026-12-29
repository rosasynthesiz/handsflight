import Foundation

/// How the person's voice becomes words. Chosen in Setup and saved with the settings; no key is in it, only where the key is.
public struct EarsChoice: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// The speech recognition of macOS.
        case builtIn
        /// A speech server or program of the person's own.
        case own
        /// A paid or free service on the internet.
        case service
        /// Typing only.
        case off
    }
    public var kind = Kind.builtIn
    /// BCP 47, for example "en-IN". For `own` and `service` it may be empty: then the model finds out.
    public var language = ""
    /// `own` and `service`: everything before `/audio/transcriptions`.
    public var address = ""
    public var model = ""
    /// `own`: a program that is started instead of asking a server. Empty when a server is used.
    public var program = ""
    public var keyFile = ""
    public var keyName = ""
    /// What the service says a minute costs. Nil when it does not say.
    public var usdPerMinute: Double?
    public init() {}
}
