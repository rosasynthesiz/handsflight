import Foundation
import HandsCore

/// A very small HTTP server on 127.0.0.1 with an automatic port. One thread per connection.
public final class Server: @unchecked Sendable {
    public struct Request {
        public var method: String
        public var path: String
        public var headers: [String: String]
        public var body: Data
        public var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:] }
    }

    public struct Connection: Sendable {
        let fd: Socket

        public func write(_ bytes: some Sequence<UInt8>) {
            let a = Array(bytes)
            var sent = 0
            while sent < a.count {
                let n = a.withUnsafeBytes { Net.send(fd, $0.baseAddress! + sent, a.count - sent) }
                if n <= 0 { return }
                sent += n
            }
        }
        public func head(_ status: Int, _ headers: [String: String] = [:]) {
            var s = "HTTP/1.1 \(status) X\r\nConnection: close\r\n"
            for (k, v) in headers { s += "\(k): \(v)\r\n" }
            write((s + "\r\n").utf8)
        }
        public func sse() { head(200, ["Content-Type": "text/event-stream"]) }
        public func event(_ data: String) { write("data: \(data)\n\n".utf8) }
        public func text(_ content: String) {
            let d = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": content]]]])
            event(String(decoding: d, as: UTF8.self))
        }
        public func end(_ reason: String = "stop", usage: String? = nil) {
            event(#"{"choices":[{"delta":{},"finish_reason":"\#(reason)"}]}"#)
            if let usage { event(#"{"choices":[],"usage":\#(usage)}"#) }
            event("[DONE]")
        }
        /// Nothing more will be written. Windows throws away what is still on its way when a socket is closed while somebody reads from it.
        public func finish() { Net.endSending(fd) }
        /// Blocks until the other side closes; returns when that was seen.
        public func waitForClose(seconds: Int = 5) -> Double? {
            Net.limit(fd, seconds: seconds)
            var b: UInt8 = 0
            let began = Mono.now, n = Net.receive(fd, &b, 1)
            // Zero is a polite close. Windows ends a request that is given up at once, and that is an error, but one that comes before the time is up.
            return n == 0 || n < 0 && Mono.now - began < Double(seconds) * 0.9 ? Mono.now : nil
        }
    }

    private let lock = NSLock()
    private var seen: [Request] = []
    /// `isOver`: nobody needs this server any more. `closed`: nobody waits for callers any more.
    private let isOver: Flag, closed = DispatchSemaphore(value: 0)
    public let port: UInt16

    public var requests: [Request] { lock.withLock { seen } }
    public var url: String { "http://127.0.0.1:\(port)/v1" }

    public init(_ handler: @escaping @Sendable (Request, Connection, Int) -> Void) {
        let s: Socket
        (s, port) = Net.listen()
        let over = Flag()
        isOver = over
        Thread.detachNewThread { [weak self, closed] in
            defer { Net.close(s); closed.signal() }
            while let fd = Net.accept(s) {
                if over.isUp { return Net.close(fd) }
                Thread.detachNewThread {
                    defer { Net.close(fd) }
                    guard let request = Self.read(fd), let self else { return }
                    let index = self.lock.withLock { self.seen.append(request); return self.seen.count - 1 }
                    handler(request, Connection(fd: fd), index)
                }
            }
        }
    }

    /// The waiting thread closes the socket itself. Closed from here, its number could belong to the next server while that thread still waits on it.
    deinit {
        isOver.raise()
        Net.knock(port)
        _ = closed.wait(timeout: .now() + 2)
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var up = false
        var isUp: Bool { lock.withLock { up } }
        func raise() { lock.withLock { up = true } }
    }

    private static func read(_ fd: Socket) -> Request? {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 65536)
        while true {
            if let r = data.range(of: Data("\r\n\r\n".utf8)) {
                let lines = String(decoding: data[..<r.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for l in lines.dropFirst() {
                    let p = l.split(separator: ":", maxSplits: 1)
                    if p.count == 2 { headers[p[0].lowercased()] = p[1].trimmingCharacters(in: .whitespaces) }
                }
                let want = Int(headers["content-length"] ?? "") ?? 0
                let body = data[r.upperBound...]
                if body.count >= want {
                    let first = lines[0].split(separator: " ").map(String.init)
                    return Request(method: first[0], path: first[1], headers: headers, body: Data(body))
                }
            }
            let n = Net.receive(fd, &buf, buf.count)
            if n <= 0 { return nil }
            data.append(contentsOf: buf[0..<n])
        }
    }
}
