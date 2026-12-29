import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsCore
import HandsPretendServer
import Testing

private func request(_ s: Server) -> URLRequest {
    var r = URLRequest(url: URL(string: "ws://127.0.0.1:\(s.port)/v1/realtime?model=a%2Fb")!)
    r.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
    return r
}

private func echo() -> Server {
    Server { r, c, _ in
        let t = c.talk(r)
        while let s = t.hear() { t.say(s) }
    }
}

@Suite struct LineTests {
    @Test func bothSidesTalk() async throws {
        let server = echo(), line = try await Line.open(request(server))
        var said = line.incoming.makeAsyncIterator()
        for text in ["one", "இரண்டு 🙂", ""] {
            try await line.send(text)
            #expect(try await said.next() == text)
        }
        line.close()
        #expect(try await said.next() == nil)
        #expect(server.requests.first?.path == "/v1/realtime?model=a%2Fb")
        #expect(server.requests.first?.headers["authorization"] == "Bearer secret")
    }

    /// A picture of the screen, there and back.
    @Test func aLongMessageArrivesWhole() async throws {
        let server = echo(), line = try await Line.open(request(server))
        let long = String(repeating: "0123456789abcdef", count: 60_000)
        try await line.send(long)
        var said = line.incoming.makeAsyncIterator()
        #expect(try await said.next() == long)
        line.close()
    }

    @Test func manyMessagesKeepTheirOrder() async throws {
        let server = echo(), line = try await Line.open(request(server))
        for i in 0..<200 { try await line.send("\(i)") }
        var said = line.incoming.makeAsyncIterator(), all: [String?] = []
        for _ in 0..<200 { all.append(try await said.next()) }
        #expect(all == (0..<200).map { "\($0)" })
        line.close()
    }

    @Test func aMessageInPiecesIsOne() async throws {
        let server = Server { r, c, _ in let t = c.talk(r); t.say(inPieces: "half and half"); _ = t.hear() }
        let line = try await Line.open(request(server))
        var said = line.incoming.makeAsyncIterator()
        #expect(try await said.next() == "half and half")
        line.close()
    }

    @Test func theServerHangsUp() async throws {
        let server = Server { r, c, _ in let t = c.talk(r); t.say("bye"); t.close(); _ = t.hear() }
        let line = try await Line.open(request(server))
        var said = line.incoming.makeAsyncIterator()
        #expect(try await said.next() == "bye")
        #expect(try await said.next() == nil)
        await #expect(throws: (any Error).self) { try await line.send("anybody?") }
    }

    /// Some servers open every line and say afterwards what is wrong, for example with the key.
    @Test func theServerSaysWhyItHangsUp() async throws {
        let server = Server { r, c, _ in let t = c.talk(r); t.close(1007, "API key not valid."); _ = t.hear() }
        let line = try await Line.open(request(server))
        var said = line.incoming.makeAsyncIterator()
        await #expect(throws: LineError.ended(1007, "API key not valid.")) { while try await said.next() != nil {} }
    }

    /// No goodbye: the line is lost, and that is an error.
    @Test func theLineIsCut() async throws {
        let server = Server { r, c, _ in c.talk(r).say("still here") }
        let line = try await Line.open(request(server))
        var said = line.incoming.makeAsyncIterator()
        #expect(try await said.next() == "still here")
        await #expect(throws: (any Error).self) { while try await said.next() != nil {} ; throw CancellationError() }
    }

    @Test(arguments: [401, 403, 404, 500]) func aRefusalSaysItsStatus(_ status: Int) async throws {
        let server = Server { _, c, _ in c.head(status); c.finish() }
        await #expect(throws: LineError.refused(status)) { try await Line.open(request(server)) }
    }

    /// The key must not go to another address.
    @Test func aRedirectIsNotFollowed() async throws {
        let other = echo()
        let server = Server { [port = other.port] _, c, _ in c.head(302, ["Location": "ws://127.0.0.1:\(port)/"]); c.finish() }
        await #expect(throws: (any Error).self) { try await Line.open(request(server)) }
        #expect(other.requests.isEmpty)
    }

    @Test func nobodyAnswers() async throws {
        let server = Server { _, c, _ in _ = c.waitForClose(seconds: 30) }
        let began = Mono.now
        await #expect(throws: (any Error).self) { try await Line.open(request(server), within: 0.3) }
        #expect(Mono.now - began < 8)
    }

    @Test func aCancelledCallEndsAtOnce() async throws {
        let server = Server { _, c, _ in _ = c.waitForClose(seconds: 30) }
        let began = Mono.now
        let call = Task { try await Line.open(request(server)) }
        try await Task.sleep(for: .milliseconds(100))
        call.cancel()
        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(Mono.now - began < 8)
    }

    @Test func nobodyIsThere() async throws {
        let port = { () -> UInt16 in let s = echo(); return s.port }()
        await #expect(throws: URLError.self) { try await Line.open(URLRequest(url: URL(string: "ws://127.0.0.1:\(port)/")!)) }
    }
}
