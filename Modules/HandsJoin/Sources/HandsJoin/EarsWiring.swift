import Foundation
import HandsBrain
import HandsCore
import HandsEars

/// One money guard for everything that costs: thinking and hearing count toward the same day.
public let sharedSpend = SpendGuard(file: HandsConfig.folder.appending(path: "spend.json"))

/// Used for speech when the brain has no daily limit of its own, as one on this Mac.
let speechDailyUSD = 0.50

/// For a service that may charge and names no price: about twice the dearest speech model listed by OpenRouter.
let guessedSpeechUSDPerMinute = 0.03

/// Nil when the choice is `off` or not complete.
/// - Parameter dailyUSD: the limit for the day, shared with the brain.
public func earsEngine(_ c: EarsChoice, dailyUSD: Double?, spend: SpendGuard = sharedSpend) -> EarsEngine? {
    switch c.kind {
    case .off: return nil
    case .builtIn: return .builtIn(language: c.language.isEmpty ? Locale.current.identifier(.bcp47) : c.language)
    case .own where !c.program.isEmpty: return .program(URL(filePath: (c.program as NSString).expandingTildeInPath))
    case .own, .service:
        guard let base = URL(string: c.address.trimmingCharacters(in: .whitespacesAndNewlines)), base.host() != nil else { return nil }
        let source = c.keyFile.isEmpty || c.keyName.isEmpty ? nil : ProviderConfig.KeySource(file: c.keyFile, name: c.keyName)
        var service = EarsService(base: base, model: c.model, language: c.language.isEmpty ? nil : c.language)
        let perMinute = service.isOnTheInternet ? c.usdPerMinute ?? guessedSpeechUSDPerMinute : 0
        let estimate = { @Sendable (seconds: Double) in seconds / 60 * perMinute }
        service.key = { try forEars { try source?.read() } }
        // What costs nothing is not held back by a limit that thinking has reached.
        service.allow = { seconds in
            guard estimate(seconds) > 0 else { return }
            try forEars { try spend.allowSpeech(usd: estimate(seconds), daily: dailyUSD) }
        }
        // The estimate is counted already; a real cost takes its place.
        service.spent = { seconds, cost in
            if let cost { spend.addSpeech(usd: cost - estimate(seconds)) }
        }
        return .service(service)
    }
}

/// The ears show their own kind of error to the person.
private func forEars<T>(_ work: () throws -> T) throws -> T {
    do { return try work() } catch { throw EarsError(error.localizedDescription) }
}

/// Typing only: the microphone is never opened.
final class NoEars: Ears {
    func start() async throws { throw EarsError("Choose how to listen first. Open Setup from the menu bar.") }
    func stop() async {}
    func events() -> AsyncStream<EarEvent> { AsyncStream { $0.finish() } }
}
