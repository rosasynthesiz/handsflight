import Foundation
import HandsBrain
import HandsCore
import HandsEars
import Testing
@testable import HandsJoin

private func temp(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appending(path: "hands-\(UUID().uuidString)/\(name)")
}

private func service(_ address: String = "https://speech.example.com/v1", usdPerMinute: Double? = 0.6, daily: Double? = 1,
                     key: String = "", spend: SpendGuard) throws -> EarsService {
    var c = EarsChoice()
    c.kind = .service; c.address = address; c.model = "m"; c.usdPerMinute = usdPerMinute
    if !key.isEmpty { c.keyFile = key; c.keyName = "K" }
    guard case .service(let s)? = earsEngine(c, dailyUSD: daily, spend: spend) else { throw EarsError("no service") }
    return s
}

@Test func theSpeechKeyIsReadBeforeEachRequest() throws {
    let file = temp("keys.env"), spend = SpendGuard(file: temp("spend.json"))
    let s = try service(key: file.path, spend: spend)
    #expect { try s.key() } throws: { $0.localizedDescription == "Add your key in Setup first." }
    try KeyFile.save("one", name: "K", to: file)
    #expect(try s.key() == "one")
    try KeyFile.save("two", name: "K", to: file)
    #expect(try s.key() == "two")
    #expect(try service(spend: spend).key() == nil)
}

@Test func speechCountsTowardTheDayAndStopsAtTheLimit() throws {
    let spend = SpendGuard(file: temp("spend.json"))
    let s = try service(spend: spend)
    // 0.6 a minute: 30 seconds are estimated at 0.30, and counted before anything comes back.
    try s.allow(30)
    #expect(try spend.today().usd == 0.3)
    s.spent(30, nil)
    #expect(try spend.today().usd == 0.3, "no cost told: the estimate stays")
    try s.allow(30)
    s.spent(30, 0.1)
    #expect(abs(try spend.today().usd - 0.4) < 1e-9, "the told cost takes the place of the estimate")
    spend.addSpeech(usd: 0.5)   // thinking
    #expect { try s.allow(30) } throws: { $0 is EarsError && $0.localizedDescription == "Today's limit of $1.00 is reached. You can change it in Setup." }
    #expect(abs(try spend.today().usd - 0.9) < 1e-9)
}

@Test func aServiceWithoutAPriceIsGuessedHigh() throws {
    let spend = SpendGuard(file: temp("spend.json"))
    try service(usdPerMinute: nil, spend: spend).allow(60)
    #expect(try spend.today().usd == guessedSpeechUSDPerMinute)
}

@Test func thisMacAndTheHomeNetworkCostNothing() throws {
    let spend = SpendGuard(file: temp("spend.json"))
    spend.addSpeech(usd: 2)
    for address in ["http://127.0.0.1:8000/v1", "http://localhost/v1", "http://[::1]:80/v1", "http://192.168.1.20/v1", "http://10.0.0.5/v1",
                    "http://172.20.1.1/v1", "http://studio.local:9000/v1"] {
        try service(address, usdPerMinute: nil, spend: spend).allow(600)   // no throw, although the limit is passed
    }
    #expect(try spend.today().usd == 2)
    for host in ["example.com", "10.example.com", "172.32.0.1", "8.8.8.8", "010.0.0.1", "local.example.com", "fd.example.com"] {
        #expect(throws: EarsError.self, "\(host)") { try service("https://\(host)/v1", usdPerMinute: nil, spend: spend).allow(600) }
    }
}

@Test func openRouterIsAskedToKeepNothing() throws {
    let want = JSONValue.object(["zdr": .bool(true), "data_collection": .string("deny")])
    func made(_ address: String, _ privateOnly: Bool) -> ProviderConfig {
        HandsConfig.provider(name: "x", address: address, model: "a/b", key: nil, usdPerTask: 1, usdPerDay: 1, privateOnly: privateOnly)
    }
    #expect(made("https://openrouter.ai/api/v1", true).extraBody["provider"] == want)
    #expect(made("https://openrouter.ai/api/v1", false).extraBody["provider"] == nil)
    #expect(made("https://api.example.com/v1", true).extraBody["provider"] == nil, "others do not know the field")
    #expect(HandsConfig.starter.brains[1].extraBody["provider"] == want)
}

@Test func theStarterKeyIsWhereTheAppPutsKeys() throws {
    #expect(HandsConfig.starter.brains[1].key == HandsConfig.ownKey(for: "openrouter.ai"))
    // Settings saved earlier with another place keep it.
    let folder = temp("x").deletingLastPathComponent()
    var old = HandsConfig.starter
    old.brains[1].key = .init(file: "~/somewhere/keys.env", name: "OPENROUTER_API_KEY")
    try old.save(to: folder)
    #expect(try HandsConfig.load(from: folder).brains[1].key == old.brains[1].key)
}

@Test func aFileWithOnlyAPrivateListCounts() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data(#"{ "privateApps": ["com.example.diary"] }"#.utf8).write(to: folder.appending(path: "config.json"))
    let c = try HandsConfig.load(from: folder)
    #expect(c.privateApps == ["com.example.diary"] && c.active == HandsConfig.starter.active && c.brains == HandsConfig.starter.brains)
}
