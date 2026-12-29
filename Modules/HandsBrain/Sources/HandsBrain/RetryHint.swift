import HandsCore

extension BrainError: RetryHint {
    public var kind: String {
        switch self {
        case .badBaseURL: "address"
        case .noKey: "no key"
        case .keyRefused: "key refused"
        case .priceRequired: "no price"
        case .dailyLimit: "daily money limit"
        case .taskLimit: "task money limit"
        case .spendFileUnreadable: "spend file"
        case .http(let code, _): "http \(code)"
        case .noPrivateService: "no private service"
        case .provider: "server"
        case .offline, .notFound: "offline"
        case .unreachable: "no server"
        case .connection: "connection"
        case .timeout: "timeout"
        }
    }
    public var worthRetry: Bool {
        switch self {
        case .offline, .notFound, .unreachable, .connection, .timeout: return true
        case .http(let code, _): return code == 429 || code >= 500
        default: return false
        }
    }
}
