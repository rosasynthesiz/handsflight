import Testing
@testable import HandsRules

/// The ears ask this about words that come after half a sentence: "Send a message to ... stop".
@Test func onlyShortCommandsStandAlone() {
    let r = CommandReflex(apps: ["Notes"])
    for w in ["Stop.", "stop", "No.", "Cancel.", "Stop listening.", "niruthu", "நிறுத்து", "vendaam"] { #expect(r.standsAlone(w), "\(w)") }
    for w in ["Priya.", "yes", "forget it", "leave it alone", "Kumar and Priya", "the bus stop", "no smoking sign", "Notes", "", "the shop", "nobody"] { #expect(!r.standsAlone(w), "\(w)") }
}
