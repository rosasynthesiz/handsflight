#if os(Windows)
import Foundation
import FoundationNetworking
import WinSDK

/// One request through WinHTTP, which every Windows has. Foundation there gets stuck in uploads of more than 64 KB, and it does not know
/// the proxy of a company network.
/// Each step runs on `queue`, one after the other, so that nobody uses a handle that is already closed.
final class WindowsRequest: HTTPTask, @unchecked Sendable {
    typealias Out = AsyncThrowingStream<HTTPPart, Error>.Continuation

    private let request: URLRequest, longest: Double, out: Out
    private let queue = DispatchQueue(label: "hands.http", qos: .userInteractive)
    // Only touched on `queue`.
    private var server: HINTERNET?, call: HINTERNET?
    private var isOver = false
    /// The server was heard of, or will not be heard of before that.
    private var alive = Mono.now
    /// Both stay where they are until Windows is done with them.
    private let body: UnsafeMutableRawBufferPointer, room = UnsafeMutableRawBufferPointer.allocate(byteCount: 64 << 10, alignment: 8)

    /// `longest`: seconds for all of it. The request itself says how long the server may be silent.
    init(_ request: URLRequest, longest: Double, _ out: Out) {
        (self.request, self.longest, self.out) = (request, longest, out)
        let bytes = request.httpBody ?? Data()
        body = .allocate(byteCount: max(bytes.count, 1), alignment: 1)
        bytes.copyBytes(to: body)
    }

    deinit { body.deallocate(); room.deallocate() }

    func start() {
        queue.async { [self] in if !isOver { open() } }
        queue.asyncAfter(deadline: .now() + min(longest, 7 * 86_400)) { [weak self] in self?.finish(.timedOut) }
        // Nobody tells how much of an upload is through, so it gets the time that a slow line needs.
        alive += Double(body.count) / 50_000
        watch()
    }

    /// Windows has limits of its own, but takes them seconds late.
    private func watch() {
        let left = alive + request.timeoutInterval - Mono.now
        if left <= 0 { return finish(.timedOut) }
        queue.asyncAfter(deadline: .now() + left) { [weak self] in if let self, !isOver { watch() } }
    }

    func cancel() { queue.async { [self] in finish(.cancelled) } }

    private func finish(_ problem: URLError.Code? = nil) {
        guard !isOver else { return }
        isOver = true
        if let problem { out.finish(throwing: URLError(problem)) } else { out.finish() }
        if let call { _ = Self.http.close(call) }
        if let server { _ = Self.http.close(server) }
        (call, server) = (nil, nil)
    }

    /// The next step has begun, or the request ends here with the reason.
    private func check(_ began: Int32) { if began == 0 { finish(Self.reason(GetLastError())) } }

    // MARK: the steps

    private func open() {
        guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), var host = parts.host, let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { return finish(.unsupportedURL) }
        let isSafe = scheme == "https", port = UInt16(clamping: url.port ?? (isSafe ? 443 : 80)), isHere = Self.isHere(host)
        if isHere {
            // Windows tries for two seconds when no program listens at an address on this computer. One that listens is known within a few ms.
            guard let found = LocalPort.address(of: host, port) else { return finish(.cannotConnectToHost) }
            host = found
        }
        guard let session = isHere ? Self.direct : Self.outside else { return finish(.cannotConnectToHost) }
        server = Self.wide(host) { Self.http.connect(session, $0, port, 0) }
        guard let server else { return finish(Self.reason(GetLastError())) }
        let path = (parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath) + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
        call = Self.wide(request.httpMethod ?? "GET") { method in
            Self.wide(path) { Self.http.openRequest(server, method, $0, nil, nil, nil, (isSafe ? 0x0080_0000 : 0) | 0x40 | 0x80) }
        }
        guard let call else { return finish(Self.reason(GetLastError())) }
        // Given back when Windows says that it is done with this request.
        var me = UInt(bitPattern: Unmanaged.passRetained(self).toOpaque())
        _ = Self.http.setOption(call, 45, &me, DWORD(MemoryLayout<UInt>.size))
        // No cookies, and no redirects: the key stays with the address that the person has chosen.
        Self.set(call, 63, 0x1 | 0x2)
        // The name and password of Windows are for the proxy only, never for a server.
        Self.set(call, 77, 3)
        // Several requests through one connection. The next one after a request that was broken off does not wait for a new one.
        Self.set(call, 133, 1)
        Self.set(call, 140, 1)
        // `watch` has the limits.
        _ = Self.http.setTimeouts(call, 0, 0, 0, 0)
        Self.set(call, 7, DWORD.max)
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            _ = Self.wide("\(name): \(value)") { Self.http.addHeaders(call, $0, DWORD.max, 0x2000_0000 | 0x8000_0000) }
        }
        send()
    }

    private func send() {
        guard let call else { return }
        let count = DWORD(request.httpBody?.count ?? 0)
        check(Self.http.send(call, nil, 0, count == 0 ? nil : body.baseAddress, count, count, UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())))
    }

    private func sent() { if let call { check(Self.http.receive(call, nil)) } }

    private func answered() {
        guard let call, let url = request.url else { return }
        alive = Mono.now
        var status: DWORD = 0, size = DWORD(MemoryLayout<DWORD>.size)
        guard Self.http.query(call, 19 | 0x2000_0000, nil, &status, &size, nil) != 0 else { return finish(.networkConnectionLost) }
        size = 0
        _ = Self.http.query(call, 22, nil, nil, &size, nil)
        var text = [UInt16](repeating: 0, count: Int(size) / 2 + 1), fields: [String: String] = [:]
        if Self.http.query(call, 22, nil, &text, &size, nil) != 0 {
            for line in String(decoding: text.prefix(Int(size) / 2), as: UTF16.self).components(separatedBy: "\r\n").dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let name = String(line[..<colon]), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                fields[name] = fields[name].map { $0 + ", " + value } ?? value
            }
        }
        if let response = HTTPURLResponse(url: url, statusCode: Int(status), httpVersion: nil, headerFields: fields) { out.yield(.response(response)) }
        ask()
    }

    private func ask() { if let call { check(Self.http.available(call, nil)) } }

    private func fetch(_ count: Int) {
        guard let call else { return }
        if count == 0 { finish() } else { check(Self.http.read(call, room.baseAddress, DWORD(min(count, room.count)), nil)) }
    }

    private func came(_ count: Int) {
        guard !isOver else { return }
        if count == 0 { return finish() }
        alive = Mono.now
        out.yield(.data(Data(room.prefix(count))))
        ask()
    }

    /// Runs on any thread, also inside of a call of ours. So it only hands on.
    private static let told: Told = { _, context, what, info, size in
        guard let context = UnsafeRawPointer(bitPattern: UInt(context)) else { return }
        let owner = Unmanaged<WindowsRequest>.fromOpaque(context)
        // The last message there is about this request.
        if what == 0x800 { return owner.release() }
        let me = owner.takeUnretainedValue()
        switch what {
        case 0x0040_0000: me.queue.async { me.sent() }
        case 0x0002_0000: me.queue.async { me.answered() }
        case 0x0004_0000:
            let count = info?.load(as: DWORD.self) ?? 0
            me.queue.async { me.fetch(Int(count)) }
        case 0x0008_0000: me.queue.async { me.came(Int(size)) }
        case 0x0020_0000:
            // The number of the call, and then the reason.
            let why = info?.load(fromByteOffset: MemoryLayout<UInt>.size, as: DWORD.self) ?? 0
            // The proxy wanted to know who asks, and now it does.
            me.queue.async { if why == 12032 { me.send() } else { me.finish(reason(why)) } }
        default: break
        }
    }

    static func reason(_ error: DWORD) -> URLError.Code {
        switch error {
        case 12002: .timedOut
        case 12005, 12006: .unsupportedURL
        case 12007: .cannotFindHost
        case 12017: .cancelled
        case 12029, 12166, 12167, 12176, 12177, 12178, 12180: .cannotConnectToHost
        case 12037: .serverCertificateHasBadDate
        case 12044, 12185, 12186: .clientCertificateRequired
        case 12038, 12045, 12169, 12170, 12179: .serverCertificateUntrusted
        case 12157, 12175, 12188: .secureConnectionFailed
        // A connection that was dropped, or an answer that is none.
        default: .networkConnectionLost
        }
    }

    // MARK: Windows

    static let outside = session(4), direct = session(1)

    /// `access`: 4 takes the proxy that is set in Windows, 1 takes none.
    private static func session(_ access: DWORD) -> HINTERNET? {
        guard let s = wide("HandsFlight", { http.open($0, access, nil, nil, 0x1000_0000) }) else { return nil }
        _ = http.setCallback(s, told, 0x0000_0C00 | 0x01FE_0000, 0)
        return s
    }

    static func isHere(_ host: String) -> Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host.lowercased()) }

    static func set(_ handle: HINTERNET, _ option: DWORD, _ value: DWORD) {
        var value = value
        _ = http.setOption(handle, option, &value, DWORD(MemoryLayout<DWORD>.size))
    }

    static func wide<T>(_ s: String, _ body: (UnsafePointer<UInt16>) -> T) -> T { (Array(s.utf16) + [0]).withUnsafeBufferPointer { body($0.baseAddress!) } }

    typealias HINTERNET = UnsafeMutableRawPointer
    typealias Text = UnsafePointer<UInt16>
    typealias Told = @convention(c) (HINTERNET?, UInt64, DWORD, UnsafeMutableRawPointer?, DWORD) -> Void

    static let http = WinHTTP()

    /// Swift brings no header for this part of Windows, so the functions are asked for by their names.
    struct WinHTTP {
        let open: @convention(c) (Text?, DWORD, Text?, Text?, DWORD) -> HINTERNET?
        let setCallback: @convention(c) (HINTERNET?, Told?, DWORD, UInt64) -> UnsafeMutableRawPointer?
        let connect: @convention(c) (HINTERNET?, Text?, UInt16, DWORD) -> HINTERNET?
        let openRequest: @convention(c) (HINTERNET?, Text?, Text?, Text?, Text?, UnsafeRawPointer?, DWORD) -> HINTERNET?
        let setOption: @convention(c) (HINTERNET?, DWORD, UnsafeMutableRawPointer?, DWORD) -> Int32
        let setTimeouts: @convention(c) (HINTERNET?, Int32, Int32, Int32, Int32) -> Int32
        let addHeaders: @convention(c) (HINTERNET?, Text?, DWORD, DWORD) -> Int32
        let send: @convention(c) (HINTERNET?, Text?, DWORD, UnsafeMutableRawPointer?, DWORD, DWORD, UInt) -> Int32
        let receive: @convention(c) (HINTERNET?, UnsafeMutableRawPointer?) -> Int32
        let query: @convention(c) (HINTERNET?, DWORD, Text?, UnsafeMutableRawPointer?, UnsafeMutablePointer<DWORD>?, UnsafeMutablePointer<DWORD>?) -> Int32
        let available: @convention(c) (HINTERNET?, UnsafeMutablePointer<DWORD>?) -> Int32
        let read: @convention(c) (HINTERNET?, UnsafeMutableRawPointer?, DWORD, UnsafeMutablePointer<DWORD>?) -> Int32
        let close: @convention(c) (HINTERNET?) -> Int32
        // For `WindowsLine`.
        let upgrade: @convention(c) (HINTERNET?, UInt) -> HINTERNET?
        let sendMessage: @convention(c) (HINTERNET?, DWORD, UnsafeMutableRawPointer?, DWORD) -> DWORD
        let receiveMessage: @convention(c) (HINTERNET?, UnsafeMutableRawPointer?, DWORD, UnsafeMutablePointer<DWORD>?, UnsafeMutablePointer<DWORD>?) -> DWORD
        let shutdown: @convention(c) (HINTERNET?, UInt16, UnsafeMutableRawPointer?, DWORD) -> DWORD
        let closeStatus: @convention(c) (HINTERNET?, UnsafeMutablePointer<UInt16>?, UnsafeMutableRawPointer?, DWORD, UnsafeMutablePointer<DWORD>?) -> DWORD

        init() {
            // Only from the folder of Windows. All of them are there since Windows 8.1.
            guard let library = wide("winhttp.dll", { LoadLibraryExW($0, nil, 0x800) }) else { fatalError("Windows has no WinHTTP") }
            func named<T>(_ name: String, _: T.Type = T.self) -> T {
                guard let f = GetProcAddress(library, "WinHttp" + name) else { fatalError("Windows has no WinHttp\(name)") }
                return unsafeBitCast(f, to: T.self)
            }
            open = named("Open"); setCallback = named("SetStatusCallback"); connect = named("Connect"); openRequest = named("OpenRequest")
            setOption = named("SetOption"); setTimeouts = named("SetTimeouts"); addHeaders = named("AddRequestHeaders"); send = named("SendRequest")
            receive = named("ReceiveResponse"); query = named("QueryHeaders"); available = named("QueryDataAvailable"); read = named("ReadData")
            close = named("CloseHandle"); upgrade = named("WebSocketCompleteUpgrade"); sendMessage = named("WebSocketSend")
            receiveMessage = named("WebSocketReceive"); shutdown = named("WebSocketShutdown")
            closeStatus = named("WebSocketQueryCloseStatus")
        }
    }
}

/// Whether a program listens on this computer.
enum LocalPort {
    private static let ready: Void = { var d = WSADATA(); _ = WSAStartup(0x0202, &d) }()

    /// Nil when nobody listens. A server often listens at only one of the two addresses that "localhost" has.
    static func address(of host: String, _ port: UInt16) -> String? {
        _ = ready
        let four = "127.0.0.1", six = "[::1]"
        let names = switch host.lowercased() { case "localhost": [four, six]; case four: [four]; default: [six] }
        var tries = names.map { WSAPOLLFD(fd: knock(port, six: $0 == six), events: SHORT(POLLOUT), revents: 0) }
        defer { for t in tries where t.fd != INVALID_SOCKET { closesocket(t.fd) } }
        let end = Mono.now + 0.7
        while Mono.now < end, WSAPoll(&tries, ULONG(tries.count), INT(max(1, (end - Mono.now) * 1000))) > 0 {
            for i in tries.indices where tries[i].revents != 0 {
                if tries[i].revents & SHORT(POLLERR | POLLHUP | POLLNVAL) == 0 { return names[i] }
                closesocket(tries[i].fd)
                tries[i].fd = INVALID_SOCKET
            }
            if tries.allSatisfy({ $0.fd == INVALID_SOCKET }) { break }
        }
        return nil
    }

    private static func knock(_ port: UInt16, six: Bool) -> SOCKET {
        let s = socket(six ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
        guard s != INVALID_SOCKET else { return s }
        var on: u_long = 1
        ioctlsocket(s, Int32(bitPattern: 0x8004_667E), &on)
        if six {
            var a = sockaddr_in6()
            a.sin6_family = ADDRESS_FAMILY(AF_INET6); a.sin6_port = port.bigEndian; a.sin6_addr.u.Byte.15 = 1
            _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, Int32(MemoryLayout<sockaddr_in6>.size)) } }
        } else {
            var a = sockaddr_in()
            a.sin_family = ADDRESS_FAMILY(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian
            _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, Int32(MemoryLayout<sockaddr_in>.size)) } }
        }
        return s
    }
}
#endif
