import Foundation
#if os(Windows)
import WinSDK
typealias Socket = SOCKET
#else
typealias Socket = Int32
#endif

/// The few socket calls of the test server, for both systems.
enum Net {
    #if os(Windows)
    private static let ready: Void = { var d = WSADATA(); _ = WSAStartup(0x0202, &d) }()
    private static let failed = INVALID_SOCKET
    #else
    private static let ready: Void = ()
    private static let failed: Socket = -1
    #endif

    /// An address on this computer. Port 0: the system picks one.
    private static func here(_ port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_port = port.bigEndian
        #if os(Windows)
        a.sin_family = ADDRESS_FAMILY(AF_INET)
        a.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian
        #else
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        #endif
        return a
    }

    /// Calls and says nothing, so that whoever waits for a caller wakes up.
    static func knock(_ port: UInt16) {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        var a = here(port)
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, .init(MemoryLayout<sockaddr_in>.size)) } }
        close(s)
    }

    /// Only this computer can reach it. The system picks the port.
    static func listen() -> (Socket, UInt16) {
        _ = ready
        let s = socket(AF_INET, SOCK_STREAM, 0)
        var a = here(0)
        #if os(Windows)
        var len = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, len) } }
        #if os(Windows)
        _ = WinSDK.listen(s, 16)
        #else
        _ = Darwin.listen(s, 16)
        #endif
        _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) } }
        return (s, UInt16(bigEndian: a.sin_port))
    }

    static func accept(_ s: Socket) -> Socket? {
        #if os(Windows)
        let c = WinSDK.accept(s, nil, nil)
        #else
        let c = Darwin.accept(s, nil, nil)
        var one: Int32 = 1
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
        #endif
        return c == failed ? nil : c
    }

    static func endSending(_ s: Socket) {
        #if os(Windows)
        _ = shutdown(s, SD_SEND)
        #else
        _ = shutdown(s, SHUT_WR)
        #endif
    }

    static func send(_ s: Socket, _ p: UnsafeRawPointer, _ n: Int) -> Int {
        #if os(Windows)
        Int(WinSDK.send(s, p.assumingMemoryBound(to: CChar.self), Int32(n), 0))
        #else
        Darwin.send(s, p, n, 0)
        #endif
    }

    static func receive(_ s: Socket, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int {
        #if os(Windows)
        Int(recv(s, p.assumingMemoryBound(to: CChar.self), Int32(n), 0))
        #else
        recv(s, p, n, 0)
        #endif
    }

    static func limit(_ s: Socket, seconds: Int) {
        #if os(Windows)
        var ms = DWORD(seconds * 1000)
        _ = withUnsafeBytes(of: &ms) { setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, $0.baseAddress!.assumingMemoryBound(to: CChar.self), Int32($0.count)) }
        #else
        var t = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
        #endif
    }

    static func close(_ s: Socket) {
        #if os(Windows)
        closesocket(s)
        #else
        Darwin.close(s)
        #endif
    }
}
