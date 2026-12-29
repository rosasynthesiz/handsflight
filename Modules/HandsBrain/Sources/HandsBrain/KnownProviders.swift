import Foundation
import HandsCore

/// What we know about servers and models, so that the person only has to choose one.
public extension ProviderConfig {
    /// Free, and nothing leaves the computer.
    static let local = ProviderConfig(name: "Local (free)", baseURL: "http://127.0.0.1:11434/v1", model: "gemma4:e4b-it-qat", coordinates: .norm1000,
                                      extraBody: ["reasoning_effort": .string("none")], firstTokenTimeoutMs: 40_000)

    static let openRouter = ProviderConfig(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "deepseek/deepseek-v4.1-flash-1214", coordinates: .norm1000,
                                           // A guess on the high side, for replies that do not say what they cost. Most providers ask less.
                                           prices: .init(input: 0.15, output: 0.60), requirePrices: true,
                                           extraBody: ["reasoning": .object(["enabled": .bool(false)]), "provider": privateProviders],
                                           taskLimitUSD: 0.05, dailyLimitUSD: 0.50)

    /// OpenRouter passes a request on to one of many providers. `zdr` leaves only those that keep nothing;
    /// `data_collection` also leaves out those that may train on it, which keeping for abuse checks does not rule out.
    private static let privateProviders = JSONValue.object(["zdr": .bool(true), "data_collection": .string("deny")])

    /// Adds what we know about a server and a model to what the person chose.
    static func known(name: String, address: String, model: String, key: KeySource?, usdPerTask: Double, usdPerDay: Double,
                      info: ModelInfo? = nil, privateOnly: Bool = true, live: String? = nil) -> ProviderConfig {
        let host = URL(string: address)?.host() ?? ""
        let mine = ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
        let known = [local, openRouter].first { URL(string: $0.baseURL)?.host() == (mine ? "127.0.0.1" : host) }
        var p = known ?? ProviderConfig(name: name, baseURL: address, model: model, coordinates: .norm1000)
        if p.model != model { p.prices = nil; p.requirePrices = false }
        p.name = name; p.baseURL = address; p.model = model; p.key = key
        p.taskLimitUSD = mine ? nil : usdPerTask
        p.dailyLimitUSD = mine ? nil : usdPerDay
        if !mine, let info, info.id == model { fit(&p, to: info) }
        p.extraBody["provider"] = privateOnly && host.lowercased() == "openrouter.ai" ? privateProviders : nil
        p.live = live.flatMap { LiveModel.chosen($0, at: address) }
        if mine { p.live?.prices = .free }
        // A model that sees no pictures cannot watch.
        if p.live?.way == .steps, p.pictureMaxSide == 0 { p.live = nil }
        return p
    }

    private static func fit(_ p: inout ProviderConfig, to info: ModelInfo) {
        p.prices = info.usdIn.flatMap { i in info.usdOut.map { .init(input: i, output: $0, cachedInput: info.usdCachedIn) } }
        p.requirePrices = false
        // Claude and GPT count in pixels of the picture; the others in thousandths of it.
        let maker = info.id.drop { $0 == "~" }.prefix { $0 != "/" }
        p.coordinates = !info.seesPictures ? .controlsOnly : ["anthropic", "openai"].contains(maker) ? .pixels : .norm1000
        if !info.seesPictures { p.pictureMaxSide = 0 }
        p.extraBody["reasoning"] = nil
        switch info.thinking {
        case .never: break
        case .canBeOff: p.extraBody["reasoning"] = .object(["enabled": .bool(false)])
        case .always:
            // It refuses to be turned off. The thinking counts as output, so there has to be room for it.
            if let e = info.lowestEffort { p.extraBody["reasoning"] = .object(["effort": .string(e)]) }
            p.extraBody["max_tokens"] = .number(2000)
            p.firstTokenTimeoutMs = 25_000
        }
    }
}
