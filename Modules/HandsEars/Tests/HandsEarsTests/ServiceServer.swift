import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsPretendServer

/// The pretend server as a speech service.
final class ServiceServer: @unchecked Sendable {
    struct Request {
        var path: String
        var headers: [String: String]
        var body: Data

        /// The parts of a file upload by name.
        var parts: [String: Data] {
            guard let type = headers["content-type"], type.hasPrefix("multipart/form-data; boundary=") else { return [:] }
            let mark = Data("--\(type.dropFirst("multipart/form-data; boundary=".count))".utf8)
            var found: [String: Data] = [:], at = body.startIndex
            while let start = body.range(of: mark, in: at..<body.endIndex),
                  let end = body.range(of: Data("\r\n".utf8) + mark, in: start.upperBound..<body.endIndex) {
                let part = body[start.upperBound + 2..<end.lowerBound]
                if let gap = part.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: part[..<gap.lowerBound], as: UTF8.self)
                    if let name = head.firstMatch(of: #/name="([^"]*)"/#)?.1 { found[String(name)] = Data(part[gap.upperBound...]) }
                }
                at = end.lowerBound + 2
            }
            return found
        }
        func field(_ name: String) -> String? { parts[name].map { String(decoding: $0, as: UTF8.self) } }
    }

    struct Reply {
        var status = 200
        var body = #"{"text":"open notes"}"#
        var headers: [String: String] = [:]
        var delay = 0.0
        /// Closes the connection without a word.
        var hangsUp = false
    }

    private let server: Server
    var requests: [Request] { server.requests.map(Self.request) }
    var url: URL { URL(string: server.url)! }

    /// A port where nobody answers.
    static func freePort() -> UInt16 { Server { _, _, _ in }.port }

    /// The handler gets the request and how many came before it.
    init(_ handler: @escaping @Sendable (Request, Int) -> Reply) {
        server = Server { request, connection, before in
            let reply = handler(Self.request(request), before)
            if reply.delay > 0 { Thread.sleep(forTimeInterval: reply.delay) }
            if reply.hangsUp { return }
            connection.head(reply.status, reply.headers.merging(["Content-Length": "\(reply.body.utf8.count)"]) { $1 })
            connection.write(reply.body.utf8)
            connection.finish()
        }
    }

    private static func request(_ r: Server.Request) -> Request { Request(path: r.path, headers: r.headers, body: r.body) }
}

/// Stands in for services on the internet: nothing leaves this Mac.
final class ServiceFake: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (ServiceServer.Request, URL) -> ServiceServer.Reply
    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: Handler] = [:]

    /// `host` keeps tests that run at the same time apart.
    static func configuration(for host: String, _ handler: @escaping Handler) -> URLSessionConfiguration {
        lock.withLock { handlers[host] = handler }
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [ServiceFake.self]
        return c
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let handler = Self.lock.withLock({ Self.handlers[url.host() ?? ""] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        // A Mac hands the body on as a stream, Windows as it is.
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { body.append(contentsOf: buffer[0..<n]) }
            stream.close()
        }
        let headers = Dictionary(uniqueKeysWithValues: (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) })
        let reply = handler(.init(path: url.path(), headers: headers, body: body), url)
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
