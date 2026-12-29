import Foundation
import HandsCore

/// Where a speech server is, and what may be sent there.
struct ServiceAddress {
    enum Place { case thisMac, home, internet }

    let url: URL
    let place: Place
    /// Host and port, for messages. Never the whole address: a key can be in it.
    let name: String
    let isOpenRouter: Bool

    init(_ base: URL) throws {
        guard let host = base.host(percentEncoded: false)?.lowercased(), let scheme = base.scheme?.lowercased() else {
            throw EarsError.incompleteAddress
        }
        place = Self.place(of: host)
        guard scheme == "https" || scheme == "http" && place != .internet else {
            throw EarsError("The address must begin with https://. Only a server on this \(OS.here.computerName) or in your home network can use http://.")
        }
        name = host + (base.port.map { ":\($0)" } ?? "")
        isOpenRouter = host == "openrouter.ai" || host.hasSuffix(".openrouter.ai")
        // Some people paste the whole address.
        url = base.path().hasSuffix("/audio/transcriptions") ? base : base.appending(path: "audio/transcriptions")
    }

    /// Over http anybody in the same network can read a key.
    func check(key: String?) throws {
        if url.scheme?.lowercased() == "http", place != .thisMac, key != nil || url.user() != nil || url.password() != nil {
            throw EarsError("A key is sent only over a safe connection. Use an https:// address, or remove the key in Setup.")
        }
    }

    private static func place(of host: String) -> Place {
        if host == "localhost" || host == "::1" { return .thisMac }
        if host.hasSuffix(".local") { return .home }
        // Exactly four plain numbers. macOS reads 010.0.0.1 as 8.0.0.1, and 10.example.com is a name.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in UInt8(part).flatMap { String($0) == part ? $0 : nil } }
        guard parts.count == 4, numbers.count == 4 else { return .internet }
        switch (numbers[0], numbers[1]) {
        case (127, _): return .thisMac
        case (10, _), (192, 168), (172, 16...31): return .home
        default: return .internet
        }
    }
}
