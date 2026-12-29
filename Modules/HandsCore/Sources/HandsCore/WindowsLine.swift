#if os(Windows)
import Foundation
import FoundationNetworking
import WinSDK

/// A WebSocket through WinHTTP, which does the framing, the pings and the proxy of a company network.
/// Like `WindowsRequest`, each step runs on `queue`, one after the other, so that nobody uses a handle that is already closed.
final class WindowsLine: TextLine, @unchecked Sendable {
    private typealias HINTERNET = WindowsRequest.HINTERNET
    /// One message on its way out. Its bytes stay where they are until Windows is done with them.
    private struct Message {
        let bytes: UnsafeMutableRawBufferPointer, count: Int
        var done: CheckedContinuation<Void, Error>?
    }

    let incoming: AsyncThrowingStream<String, Error>
    private let out: AsyncThrowingStream<String, Error>.Continuation
    private let opening = Opening(), request: URLRequest
    private let queue = DispatchQueue(label: "hands.line", qos: .userInteractive)
    private let room = UnsafeMutableRawBufferPointer.allocate(byteCount: 64 << 10, alignment: 8)
    // Only touched on `queue`.
    private var server: HINTERNET?, call: HINTERNET?, socket: HINTERNET?
    /// `isClosed`: nothing more is taken to send, and `incoming` has ended. `isGone`: the handles are closed.
    private var isClosed = false, isGone = false
    /// Windows takes one thing to send at a time, so the others wait here. The first one is on its way while `isSending`.
    private var messages: [Message] = [], isSending = false
    private var saidGoodbye = false, wasAnswered = false, heardGoodbye = false
    /// The pieces of the message that is coming in.
    private var whole = Data()

    init(_ request: URLRequest) {
        self.request = request
        (incoming, out) = AsyncThrowingStream<String, Error>.makeStream()
    }

    deinit {
        room.deallocate()
        for m in messages { m.bytes.deallocate() }
    }

    func open() async throws {
        queue.async { [self] in if !isClosed { connect() } }
        try await opening.wait()
    }

    func giveUp() { if opening.tell(.failure(URLError(.timedOut))) { close() } }

    func close() {
        opening.tell(.failure(CancellationError()))
        // At once, so that nothing that happens afterwards turns this end into an error.
        out.finish()
        queue.async { [self] in hangUp() }
    }

    func send(_ text: String) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                guard !isClosed, socket != nil else { return done.resume(throwing: URLError(.networkConnectionLost)) }
                let count = text.utf8.count, bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: max(count, 1), alignment: 1)
                bytes.copyBytes(from: text.utf8)
                messages.append(Message(bytes: bytes, count: count, done: done))
                sendNext()
            }
        }
    }

    // MARK: the end

    /// No more messages either way. The one that is on its way stays, because Windows still reads it.
    private func end(_ error: Error?) {
        guard !isClosed else { return }
        isClosed = true
        if let error { out.finish(throwing: error) } else { out.finish() }
        while messages.count > (isSending ? 1 : 0) {
            let m = messages.removeLast()
            m.done?.resume(throwing: URLError(.networkConnectionLost))
            m.bytes.deallocate()
        }
    }

    /// The end of the line, from our side or after the goodbye of the server. An open one says goodbye first, and the server gets a short time to say it too.
    private func hangUp(_ why: Error? = nil) {
        guard !isClosed else { return }
        end(why)
        if socket == nil { return drop() }
        sendNext()
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.drop() }
    }

    private func lose(_ error: Error) {
        opening.tell(.failure(error))
        end(error)
        drop()
    }

    private func drop() {
        guard !isGone else { return }
        isGone = true
        end(nil)
        if !messages.isEmpty {
            messages[0].done?.resume(throwing: URLError(.networkConnectionLost))
            messages[0].done = nil
        }
        for handle in [socket, call, server].compactMap({ $0 }) { _ = WindowsRequest.http.close(handle) }
        (socket, call, server) = (nil, nil, nil)
    }

    /// The next step has begun, or the line ends here with the reason.
    private func check(began: Int32) { if began == 0 { fail(GetLastError()) } }

    /// The WebSocket functions give the reason back themselves, and zero is none.
    private func check(error: DWORD) { if error != 0 { fail(error) } }

    private func fail(_ error: DWORD) { lose(URLError(WindowsRequest.reason(error))) }

    // MARK: the opening

    private func connect() {
        guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), var host = parts.host, let scheme = parts.scheme?.lowercased(),
              ["ws", "wss", "http", "https"].contains(scheme) else { return lose(URLError(.unsupportedURL)) }
        let isSafe = scheme == "wss" || scheme == "https", port = UInt16(clamping: url.port ?? (isSafe ? 443 : 80)), isHere = WindowsRequest.isHere(host)
        if isHere {
            guard let found = LocalPort.address(of: host, port) else { return lose(URLError(.cannotConnectToHost)) }
            host = found
        }
        guard let session = isHere ? WindowsRequest.direct : WindowsRequest.outside else { return lose(URLError(.cannotConnectToHost)) }
        let http = WindowsRequest.http
        server = WindowsRequest.wide(host) { http.connect(session, $0, port, 0) }
        guard let server else { return fail(GetLastError()) }
        let path = (parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath) + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
        call = WindowsRequest.wide("GET") { method in
            WindowsRequest.wide(path) { http.openRequest(server, method, $0, nil, nil, nil, (isSafe ? 0x0080_0000 : 0) | 0x40 | 0x80) }
        }
        guard let call else { return fail(GetLastError()) }
        // The session tells an ordinary request. This one tells a line.
        _ = http.setCallback(call, Self.told, Self.wanted, 0)
        // Given back when Windows says that it is done with this handle.
        var me = UInt(bitPattern: Unmanaged.passRetained(self).toOpaque())
        _ = http.setOption(call, 45, &me, DWORD(MemoryLayout<UInt>.size))
        // As for an ordinary request: no cookies, no redirects, and the name and password of Windows for the proxy only.
        WindowsRequest.set(call, 63, 0x1 | 0x2)
        WindowsRequest.set(call, 77, 3)
        // `Line.open` has the limit for the opening, and after that nobody may say anything for a long time.
        _ = http.setTimeouts(call, 0, 0, 0, 0)
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            _ = WindowsRequest.wide("\(name): \(value)") { http.addHeaders(call, $0, DWORD.max, 0x2000_0000 | 0x8000_0000) }
        }
        // This asks for a WebSocket.
        check(began: http.setOption(call, 114, nil, 0))
        sendRequest()
    }

    private func sendRequest() {
        guard !isGone, let call else { return }
        check(began: WindowsRequest.http.send(call, nil, 0, nil, 0, 0, UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())))
    }

    private func sentRequest() { if !isGone, let call { check(began: WindowsRequest.http.receive(call, nil)) } }

    private func answered() {
        guard !isGone, let call else { return }
        let http = WindowsRequest.http
        var status: DWORD = 0, size = DWORD(MemoryLayout<DWORD>.size)
        guard http.query(call, 19 | 0x2000_0000, nil, &status, &size, nil) != 0 else { return lose(URLError(.networkConnectionLost)) }
        guard status == 101 else { return lose(LineError.refused(Int(status))) }
        // The socket is a handle of its own, with its own hold on this object.
        let me = Unmanaged.passRetained(self)
        guard let made = http.upgrade(call, UInt(bitPattern: me.toOpaque())) else {
            let why = GetLastError()
            me.release()
            return fail(why)
        }
        socket = made
        _ = http.setCallback(made, Self.told, Self.wanted, 0)
        _ = http.close(call)
        self.call = nil
        opening.tell(.success(()))
        listen()
    }

    // MARK: the open line

    private func listen() {
        guard !isGone, let socket else { return }
        check(error: WindowsRequest.http.receiveMessage(socket, room.baseAddress, DWORD(room.count), nil, nil))
    }

    /// `kind`: 0 and 1 are bytes, 2 and 3 text, the odd ones with more to come. 4 is the server's goodbye.
    private func came(_ count: Int, _ kind: DWORD) {
        guard !isGone else { return }
        if kind == 4 {
            heardGoodbye = true
            hangUp(goodbye())
            if wasAnswered { drop() }
            return
        }
        // After our goodbye what still comes is read and thrown away, up to the goodbye of the server.
        if !isClosed {
            guard whole.count + count <= Line.largest else { return lose(URLError(.dataLengthExceedsMaximum)) }
            whole.append(contentsOf: room.prefix(count))
            if kind == 0 || kind == 2 {
                out.yield(String(decoding: whole, as: UTF8.self))
                whole = Data()
            }
        }
        listen()
    }

    /// Why the server ended the line, when it was no ordinary goodbye.
    private func goodbye() -> LineError? {
        guard !isClosed else { return nil }
        var code: UInt16 = 0, count: DWORD = 0
        // A goodbye has room for 123 bytes of words.
        var words = [UInt8](repeating: 0, count: 123)
        guard WindowsRequest.http.closeStatus(socket, &code, &words, DWORD(words.count), &count) == 0 else { return nil }
        return LineError(code: Int(code), String(decoding: words.prefix(Int(count)), as: UTF8.self))
    }

    /// One after the other, and the goodbye comes last.
    private func sendNext() {
        guard !isGone, !isSending, let socket else { return }
        let http = WindowsRequest.http
        if let m = messages.first {
            isSending = true
            // An empty message has no bytes at all: Windows takes no address with a length of zero.
            check(error: http.sendMessage(socket, 2, m.count == 0 ? nil : m.bytes.baseAddress, DWORD(m.count)))
        } else if isClosed, !saidGoodbye {
            saidGoodbye = true
            check(error: http.shutdown(socket, 1000, nil, 0))
        }
    }

    private func written() {
        guard !isGone, isSending else { return }
        isSending = false
        let m = messages.removeFirst()
        m.done?.resume()
        m.bytes.deallocate()
        sendNext()
    }

    private func shutDown() {
        wasAnswered = true
        if heardGoodbye { drop() }
    }

    // MARK: what Windows tells

    /// The ends of a handle, and everything that a step can end with.
    private static let wanted: DWORD = 0x0000_0C00 | 0x07FE_0000

    /// Runs on any thread, also inside of a call of ours. So it only hands on.
    private static let told: WindowsRequest.Told = { _, context, what, info, _ in
        guard let context = UnsafeRawPointer(bitPattern: UInt(context)) else { return }
        let owner = Unmanaged<WindowsLine>.fromOpaque(context)
        // The last message there is about one handle.
        if what == 0x800 { return owner.release() }
        let me = owner.takeUnretainedValue()
        switch what {
        case 0x0040_0000: me.queue.async { me.sentRequest() }
        case 0x0002_0000: me.queue.async { me.answered() }
        case 0x0008_0000:
            // How many bytes, and then of what kind.
            let count = info?.load(as: DWORD.self) ?? 0, kind = info?.load(fromByteOffset: 4, as: DWORD.self) ?? 4
            me.queue.async { me.came(Int(count), kind) }
        case 0x0010_0000: me.queue.async { me.written() }
        case 0x0400_0000: me.queue.async { me.shutDown() }
        case 0x0020_0000:
            // The number of the call, and then the reason.
            let why = info?.load(fromByteOffset: MemoryLayout<UInt>.size, as: DWORD.self) ?? 0
            // The proxy wanted to know who asks, and now it does.
            me.queue.async { if why == 12032, me.socket == nil { me.sendRequest() } else if !me.isGone { me.fail(why) } }
        default: break
        }
    }
}
#endif
