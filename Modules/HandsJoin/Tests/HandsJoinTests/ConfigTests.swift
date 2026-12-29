import Foundation
import HandsBrain
import HandsCore
import Testing
@testable import HandsJoin

@Test func firstRunIsFreeAndSettingsSurvive() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "hands-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    var c = try HandsConfig.load(from: folder)
    #expect(c.brain?.key == nil && c.brain?.baseURL.hasPrefix("http://127.0.0.1") == true)
    for b in c.brains where b.key != nil { #expect(b.requirePrices && b.taskLimitUSD != nil && b.dailyLimitUSD != nil) }
    c.active = "OpenRouter"; c.privateApps = ["diary"]
    try c.save(to: folder)
    #expect(try HandsConfig.load(from: folder) == c)
}

@Test func whatIsKnownAboutAServerIsAddedToTheChoice() {
    let local = HandsConfig.provider(name: "This Mac", address: "http://localhost:11434/v1", model: "other", key: nil, usdPerTask: 1, usdPerDay: 2)
    #expect(local.firstTokenTimeoutMs == 40_000 && local.extraBody == HandsConfig.starter.brains[0].extraBody && local.taskLimitUSD == nil && local.model == "other")
    let key = ProviderConfig.KeySource(file: "~/k", name: "K"), known = HandsConfig.starter.brains[1]
    let same = HandsConfig.provider(name: "OpenRouter", address: known.baseURL, model: known.model, key: key, usdPerTask: 0.1, usdPerDay: 1)
    #expect(same.prices == known.prices && same.key == key && same.taskLimitUSD == 0.1 && same.dailyLimitUSD == 1)
    // Another model has other prices, so the known ones must not be used for it.
    let another = HandsConfig.provider(name: "OpenRouter", address: known.baseURL, model: "a/b", key: key, usdPerTask: 0.1, usdPerDay: 1)
    #expect(another.prices == nil && !another.requirePrices && another.taskLimitUSD == 0.1)
    // A service that only looks like a known one gets nothing of it.
    let odd = HandsConfig.provider(name: "x", address: "https://openrouter.ai.example.com/v1", model: "m", key: nil, usdPerTask: 0.1, usdPerDay: 1)
    #expect(odd.extraBody.isEmpty && odd.dailyLimitUSD == 1)
}

@Test func aModelIsAskedInTheWayItAccepts() {
    let key = ProviderConfig.KeySource(file: "~/k", name: "K")
    func fitted(_ i: ModelInfo, _ address: String = "https://openrouter.ai/api/v1") -> ProviderConfig {
        HandsConfig.provider(name: "OpenRouter", address: address, model: i.id, key: key, usdPerTask: 0.1, usdPerDay: 1, info: i)
    }
    let off = fitted(.init(id: "a/off", thinking: .canBeOff, usdIn: 1, usdOut: 2, usdCachedIn: 0.1))
    #expect(off.extraBody["reasoning"] == .object(["enabled": .bool(false)]) && off.coordinates == .norm1000)
    #expect(off.prices == .init(input: 1, output: 2, cachedInput: 0.1) && off.taskLimitUSD == 0.1 && off.dailyLimitUSD == 1)
    let always = fitted(.init(id: "anthropic/x", thinking: .always, lowestEffort: "low"))
    #expect(always.extraBody["reasoning"] == .object(["effort": .string("low")]) && always.extraBody["max_tokens"] == .number(2000))
    #expect(always.coordinates == .pixels && always.prices == nil && !always.requirePrices && always.firstTokenTimeoutMs > 20_000)
    #expect(Set(fitted(.init(id: "b/x", thinking: .always)).extraBody.keys) == ["max_tokens", "provider"])
    let blind = fitted(.init(id: "openai/words", seesPictures: false))
    #expect(blind.pictureMaxSide == 0 && blind.coordinates == .controlsOnly && blind.extraBody.keys.map { $0 } == ["provider"])
    // Facts about another model, or for a model on this Mac, change nothing.
    let wrong = HandsConfig.provider(name: "OpenRouter", address: "https://openrouter.ai/api/v1", model: "a/b", key: key, usdPerTask: 0.1, usdPerDay: 1,
                                     info: .init(id: "other", seesPictures: false))
    #expect(wrong.pictureMaxSide > 0)
    #expect(fitted(.init(id: "m", seesPictures: false), "http://localhost:11434/v1").pictureMaxSide > 0)
}

@Test func eachServiceHasItsOwnKeyName() {
    #expect(HandsConfig.ownKey(for: "openrouter.ai").name == "OPENROUTER_API_KEY")
    #expect(HandsConfig.ownKey(for: "api.example-one.com").name == "API_EXAMPLE_dash_ONE_COM_API_KEY")
    // Two addresses never share a place, or one of them would get the key of the other.
    let hosts = ["api.example.com", "api-example.com", "api.example-com", "api_example.com", "api.dash.example.com", "api--example.com", "[::1]", "a:b"]
    #expect(Set(hosts.map { HandsConfig.ownKey(for: $0).name }).count == hosts.count)
}
