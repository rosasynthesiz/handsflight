import Foundation
import HandsCore
import Observation

/// Keeps the keys of paid services. The page sees only the last letters.
public protocol KeyKeeper: Sendable {
    /// Saves a pasted key and returns the choice with its place filled in.
    func save(_ key: String, for brain: BrainChoice) throws -> BrainChoice
    /// The choice with the place of the key that was pasted for its service, if there is one.
    func placed(_ brain: BrainChoice) -> BrainChoice
    /// The last letters of the key, and "" when it is too short to show any. Nil without a key.
    func ending(for brain: BrainChoice) -> String?
    /// US dollars left on the key; nil when the service accepts it but does not say. Throws `KeyRefused` when it does not accept
    /// the key, `KeyUntold` when it answers the same to everybody, and any other error when nobody could say, for example without a network.
    func credit(for brain: BrainChoice) async throws -> Double?
}

public struct KeyRefused: Error { public init() {} }
public struct KeyUntold: Error { public init() {} }

public enum KeyState: Equatable, Sendable {
    case none
    case checking(String)
    case good(String)
    /// The service could not be asked, or does not tell. That says nothing about the key.
    case unsure(String)
    case bad(String)

    public var line: String {
        switch self {
        case .none: ""
        case .checking(let s), .good(let s), .unsure(let s), .bad(let s): s
        }
    }
    public var isBad: Bool { if case .bad = self { true } else { false } }
}

/// One key on a page: pasted, saved and checked. A key belongs to a service, so the brain and the ears share it.
@MainActor @Observable public final class KeyDesk {
    public private(set) var state = KeyState.none
    /// The service the state is about.
    @ObservationIgnored private var about: BrainChoice?
    @ObservationIgnored private let keys: KeyKeeper

    init(_ keys: KeyKeeper) { self.keys = keys }

    func forget() { state = .none; about = nil }

    /// Without a key only a service that needs none may go on; with one, the service must have been asked.
    func allows(_ b: BrainChoice) -> Bool {
        // Read first, so that a button that asks is always told when the state changes.
        let state = state
        guard keys.ending(for: b) != nil else { return !b.needsKey && !state.isBad }
        guard isAbout(b) else { return false }
        return switch state {
        case .good, .unsure: true
        case .none, .checking, .bad: false
        }
    }

    /// Nil when the text is no key or could not be saved.
    func save(_ text: String?, for b: BrainChoice, atLeast shortest: Int = 16) -> BrainChoice? {
        about = b
        let key = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard (shortest...400).contains(key.count), key.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != "\"" && $0 != "'" }),
              !b.needsKey || key.hasPrefix("sk-or-") else {
            state = .bad(b.needsKey ? "That is not an OpenRouter key. It starts with sk-or-." : "That does not look like a key.")
            return nil
        }
        do { return try keys.save(key, for: b) } catch {
            state = .bad((error as? LocalizedError)?.errorDescription ?? "The key could not be saved. Try again.")
            return nil
        }
    }

    /// Free: it asks only what is left on the key.
    func check(_ b: BrainChoice) async {
        about = b
        guard let end = keys.ending(for: b) else {
            state = b.keyFile.isEmpty ? .none : .bad("The saved key is gone. Copy it again, then press Paste.")
            return
        }
        let saved = end.isEmpty ? "A key is saved" : "Ends in \(end)"
        state = .checking("\(saved). Checking it.")
        let result: KeyState
        do {
            let left = try await keys.credit(for: b)
            result = .good(saved + (left.map { ", $\(String(format: "%.2f", $0)) left" } ?? ""))
        } catch is KeyRefused {
            result = .bad("\(b.name) did not accept this key. Copy it again, then press Paste.")
        } catch is KeyUntold {
            result = .unsure("\(saved). This service does not say whether a key is right. You will see it at the first request.")
        } catch {
            let why = (error as? RetryHint)?.worthRetry == true ? (error as? LocalizedError)?.errorDescription : nil
            result = .unsure("\(saved). " + (why ?? "It could not be checked right now."))
        }
        // Another key or another service came in between.
        guard !Task.isCancelled, isAbout(b), keys.ending(for: b) == end else { return }
        state = result
    }

    private func isAbout(_ b: BrainChoice) -> Bool { about?.address == b.address && about?.keyFile == b.keyFile && about?.keyName == b.keyName }
}
