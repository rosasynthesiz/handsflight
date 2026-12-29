import HandsCore
import Testing

@Test(arguments: [(0.04, 0.0, "0.1 s"), (4.23, 0.000218, "4.2 s · $0.0002"), (9.96, 0.0034, "10 s · $0.003"), (59.4, 0.012, "59 s · $0.01"), (60, 1.5, "1 min · $1.50"),
                  (72.4, 0.00001, "1 min 12 s · under $0.0001"), (3, .nan, "3.0 s"), (-1, 0.1, ""), (2, 0.00096, "2.0 s · $0.001"), (2, 0.0096, "2.0 s · $0.01")])
func whatATaskTook(_ seconds: Double, _ usd: Double, _ words: String) { #expect(Receipt.words(seconds: seconds, usd: usd) == words) }

@Test func aRememberedTaskSaysSo() {
    #expect(Receipt.words(seconds: 0.42, usd: 0, fromMemory: true) == "0.4 s · from memory")
    #expect(Receipt.words(seconds: 0.42, usd: 0.0002, fromMemory: true) == "0.4 s · $0.0002", "what was paid is always said")
}
