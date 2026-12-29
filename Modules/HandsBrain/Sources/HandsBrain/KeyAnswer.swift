/// What a service says about a key, asked with a question that costs nothing.
public enum KeyAnswer: Equatable, Sendable {
    /// The service accepts it. With the US dollars left on it, when the service says so.
    case good(left: Double?)
    case refused
    /// The service answers everybody the same, so only the first request can show it.
    case untold
}

extension ChatBrain {
    /// Throws when nobody could say, for example without a network.
    public func judgeKey() async throws -> KeyAnswer {
        do {
            let left = try await credit()
            // Many services show their list to everybody. Then a good answer says nothing about the key.
            if !isOpenRouter, try await answersWithoutKey() == 200 { return .untold }
            return .good(left: left)
        } catch BrainError.keyRefused {
            return .refused
        } catch BrainError.http(400, let why) {
            // Some services answer so to a wrong key. The question itself is always the same, so only the key can be at fault.
            if ["key", "credential", "authenti", "authoriz"].contains(where: why.lowercased().contains) { return .refused }
            return try await answersWithoutKey() == 400 ? .untold : .refused
        }
    }

    /// What the same free question gets without the key. Throws when there was no answer.
    private func answersWithoutKey() async throws -> Int {
        do { _ = try await withoutKey().credit() }
        catch BrainError.keyRefused { return 401 }
        catch BrainError.http(let code, _) where (400..<500).contains(code) && ![408, 429].contains(code) { return code }
        return 200
    }
}
