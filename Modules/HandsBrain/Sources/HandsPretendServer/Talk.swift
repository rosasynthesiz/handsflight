import Foundation

/// The server's end of a line that stays open (RFC 6455). One thread hears, any thread says.
public final class Talk: @unchecked Sendable {
    private let fd: Socket, lock = NSLock()

    /// Answers the call, so that the line is open.
    init(_ connection: Server.Connection, _ request: Server.Request) {
        fd = connection.fd
        let key = (request.headers["sec-websocket-key"] ?? "") + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        connection.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "
            + Data(SHA1.of(Array(key.utf8))).base64EncodedString() + "\r\n\r\n").utf8)
    }

    public func say(_ text: String) { write(1, Array(text.utf8)) }
    /// In pieces, as a server may do with a long message.
    public func say(inPieces text: String) {
        let all = Array(text.utf8), half = all.count / 2
        write(1, Array(all[..<half]), isLast: false)
        write(0, Array(all[half...]))
    }
    public func say(_ json: [String: Any]) { say(String(decoding: try! JSONSerialization.data(withJSONObject: json), as: UTF8.self)) }
    public func close(_ code: Int = 1000, _ why: String = "") { write(8, [UInt8(code >> 8), UInt8(code & 255)] + Array(why.utf8)) }

    private func write(_ kind: UInt8, _ bytes: [UInt8], isLast: Bool = true) {
        var head: [UInt8] = [(isLast ? 0x80 : 0) | kind]
        switch bytes.count {
        case ..<126: head.append(UInt8(bytes.count))
        case ..<65536: head += [126, UInt8(bytes.count >> 8), UInt8(bytes.count & 255)]
        default: head += [127] + (0..<8).map { UInt8((bytes.count >> (56 - 8 * $0)) & 255) }
        }
        lock.withLock { Server.Connection(fd: fd).write(head + bytes) }
    }

    /// The next whole message. Nil when the other side has gone.
    public func hear() -> String? {
        var whole: [UInt8] = []
        while let head = read(2) {
            var count = Int(head[1] & 127)
            if count > 125 {
                guard let more = read(count == 126 ? 2 : 8) else { return nil }
                count = more.reduce(0) { $0 << 8 | Int($1) }
            }
            // A caller always hides its bytes with four others.
            guard head[1] & 128 != 0, let mask = read(4), let body = read(count) else { return nil }
            let bytes = body.enumerated().map { $1 ^ mask[$0 & 3] }
            switch head[0] & 15 {
            case 8: write(8, bytes); return nil
            case 9: write(10, bytes)
            case 10: break
            default:
                whole += bytes
                if head[0] & 128 != 0 { return String(decoding: whole, as: UTF8.self) }
            }
        }
        return nil
    }
    public func hearJSON() -> [String: Any]? {
        hear().map { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) ?? [:] }
    }

    private func read(_ count: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: count), have = 0
        while have < count {
            let n = out.withUnsafeMutableBytes { Net.receive(fd, $0.baseAddress! + have, count - have) }
            if n <= 0 { return nil }
            have += n
        }
        return out
    }
}

public extension Server.Connection {
    func talk(_ request: Server.Request) -> Talk { Talk(self, request) }
}

/// Only for the handshake above. There is no other use for it.
private enum SHA1 {
    static func of(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
        var m = message + [0x80]
        while m.count % 64 != 56 { m.append(0) }
        m += (0..<8).map { UInt8(((message.count * 8) >> (56 - 8 * $0)) & 255) }
        func roll(_ x: UInt32, _ n: UInt32) -> UInt32 { x << n | x >> (32 - n) }
        for block in stride(from: 0, to: m.count, by: 64) {
            var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(m[block + i * 4 + $1]) } }
            for i in 16..<80 { w.append(roll(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)) }
            var (a, b, c, d, e) = (h[0], h[1], h[2], h[3], h[4])
            for i in 0..<80 {
                let (f, k): (UInt32, UInt32) = switch i {
                case ..<20: (b & c | ~b & d, 0x5A827999)
                case ..<40: (b ^ c ^ d, 0x6ED9EBA1)
                case ..<60: (b & c | b & d | c & d, 0x8F1BBCDC)
                default: (b ^ c ^ d, 0xCA62C1D6)
                }
                (a, b, c, d, e) = (roll(a, 5) &+ f &+ e &+ k &+ w[i], a, roll(b, 30), c, d)
            }
            for (i, x) in [a, b, c, d, e].enumerated() { h[i] = h[i] &+ x }
        }
        return h.flatMap { x in (0..<4).map { UInt8(x >> UInt32(24 - 8 * $0) & 255) } }
    }
}
