import AppKit
import HandsBrain
import HandsCore
import HandsUI
import Testing
@testable import HandsFlight

/// A server on 127.0.0.1. `talk` gets each connection and what was asked, and closes when it returns.
private final class Service: @unchecked Sendable {
    private let listener = socket(AF_INET, SOCK_STREAM, 0), leaves: Bool
    let port: UInt16

    /// One that `leaves` takes nobody else after the first.
    init(leaves: Bool = false, talk: @escaping @Sendable (_ connection: Int32, _ asked: String) -> Void) {
        var a = sockaddr_in(), len = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let s = listener
        self.leaves = leaves
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, len) } }
        listen(s, 8)
        _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) } }
        port = UInt16(bigEndian: a.sin_port)
        Thread.detachNewThread {
            while case let c = accept(s, nil, nil), c >= 0 {
                var one: Int32 = 1, got = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
                while !Self.isWhole(got), case let n = recv(c, &buffer, buffer.count, 0), n > 0 { got.append(contentsOf: buffer[..<n]) }
                if leaves { close(s) }
                talk(c, String(decoding: got, as: UTF8.self))
                close(c)
                if leaves { return }
            }
        }
    }
    /// Answers every question with the code and the text that fit the key.
    convenience init(_ answer: @escaping @Sendable (_ key: String?) -> (code: Int, body: String)) {
        self.init { c, asked in
            let key = asked.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("authorization: bearer ") }.map { String($0.dropFirst(22)) }
            let r = answer(key)
            Self.say("HTTP/1.1 \(r.code) X\r\nConnection: close\r\nContent-Length: \(r.body.utf8.count)\r\n\r\n\(r.body)", c)
        }
    }
    private static func isWhole(_ d: Data) -> Bool {
        guard let end = d.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(decoding: d[..<end.lowerBound], as: UTF8.self).lowercased()
        let length = head.components(separatedBy: "\r\n").first { $0.hasPrefix("content-length: ") }.flatMap { Int($0.dropFirst(16)) } ?? 0
        return d.count - end.upperBound >= length
    }
    static func say(_ text: String, _ c: Int32) { let out = Array(text.utf8); _ = send(c, out, out.count, 0) }
    deinit { if !leaves { shutdown(listener, SHUT_RDWR); close(listener) } }
}

private let list = #"{"data":[{"id":"a"}]}"#

/// What Setup learns about a made-up key that lies in a temporary file.
private func verdict(_ answer: @escaping @Sendable (String?) -> (code: Int, body: String)) async throws -> String {
    let service = Service(answer), file = FileManager.default.temporaryDirectory.appending(path: "handsflight-test-\(UUID().uuidString).env")
    try Data("X_API_KEY=made-up-key-0123456789\n".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    defer { try? FileManager.default.removeItem(at: file) }
    var b = BrainChoice.cloud
    b.address = "http://127.0.0.1:\(service.port)/v1"; b.keyFile = file.path; b.keyName = "X_API_KEY"
    do { return try await OwnKeys().credit(for: b) == nil ? "good" : "money" }
    catch is KeyRefused { return "refused" } catch is KeyUntold { return "untold" } catch { return "nobody knows" }
}

/// A service that answered 400 to a wrong key "could not be checked right now", and one with an open list accepted every key.
@Test func aKeyIsJudgedByWhatItChanges() async throws {
    #expect(try await verdict { $0 == nil ? (401, "{}") : (200, list) } == "good")
    #expect(try await verdict { _ in (200, list) } == "untold")
    for code in [401, 403] { #expect(try await verdict { _ in (code, "{}") } == "refused") }
    #expect(try await verdict { $0 == nil ? (403, "{}") : (400, #"{"error":{"message":"API key not valid."}}"#) } == "refused")
    #expect(try await verdict { _ in (400, #"{"error":{"message":"API key not valid."}}"#) } == "refused")
    #expect(try await verdict { $0 == nil ? (200, list) : (400, "[]") } == "refused", "only the key made the difference")
    #expect(try await verdict { _ in (400, "[]") } == "untold")
    #expect(try await verdict { _ in (503, "{}") } == "nobody knows")
    #expect(try await verdict { $0 == nil ? (503, "{}") : (200, list) } == "nobody knows", "half an answer is none")
}

/// An older Ollama without models answers with null, which was called a problem of the service.
@Test func aListThatCannotBeReadSaysSo() async throws {
    let service = Service { _ in (200, #"{"object":"list","data":null}"#) }
    var b = BrainChoice()
    b.address = "http://127.0.0.1:\(service.port)/v1"
    await #expect { _ = try await LiveModels().models(for: b) } throws: {
        ($0 as? any LocalizedError)?.errorDescription?.hasPrefix("The list of models from your server could not be read. Look for an update") == true
    }
}

@MainActor @Test func aNormalQuitIsInTheLog() {
    let app = AppDelegate()
    app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(Trace.shared.all().filter { $0.name == "app.quit" }.count == 1)
}

// MARK: getting a model from a pretend Ollama

private let go = "HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nConnection: close\r\n\r\n"
private final class Notes: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String] = []
    var all: [String] { lock.withLock { kept } }
    func add(_ s: String) { lock.withLock { kept.append(s) } }
}

/// How a download from a server that says these lines ends, and all progress on the way.
private func pull(_ lines: [String], head: String = go) async -> (seen: [FetchProgress], end: String?, asked: [String]) {
    let notes = Notes()
    let server = Service(talk: { c, asked in
        notes.add(asked)
        Service.say(head, c)
        // One at a time, as a real one does. Only the newest progress is kept for a reader that is slow.
        for l in lines { Service.say(l + "\n", c); usleep(30_000) }
    })
    var b = BrainChoice(), seen: [FetchProgress] = []
    b.address = "http://127.0.0.1:\(server.port)/v1"
    do { for try await p in OllamaPull().fetch("gemma4:e4b-it-qat", from: b) { seen.append(p) } }
    catch { return (seen, (error as? LocalizedError)?.errorDescription ?? "\(error)", notes.all) }
    return (seen, nil, notes.all)
}

@Test func aModelArrivesThroughTheLocalAddress() async throws {
    let r = await pull([#"{"status":"pulling manifest"}"#, #"{"status":"pulling a1","digest":"sha256:a1","total":6000}"#,
                        #"{"status":"pulling a1","digest":"sha256:a1","total":6000,"completed":2500}"#,
                        #"{"status":"pulling a1","digest":"sha256:a1","total":6000,"completed":6000}"#,
                        #"{"status":"pulling b2","digest":"sha256:b2","total":100,"completed":40}"#, "not json",
                        #"{"status":"verifying sha256 digest"}"#, #"{"status":"writing manifest"}"#, #"{"status":"success"}"#])
    #expect(r.end == nil)
    #expect(r.seen.contains(.init(done: 2500, total: 6000)))
    #expect(r.seen.last == .init(done: 6040, total: 6100), "all layers together")
    let asked = try #require(r.asked.first)
    #expect(r.asked.count == 1 && asked.hasPrefix("POST /api/pull HTTP/1.1\r\n"))
    #expect(asked.hasSuffix(#"{"model":"gemma4:e4b-it-qat"}"#))
}

@Test func aFailedDownloadSaysWhatToDo() async {
    let again = "The download stopped. Check the internet connection, then press Download. It goes on where it was."
    #expect(await pull([#"{"status":"pulling a1","digest":"a1","total":60,"completed":20}"#]).end == again, "no word of success")
    #expect(await pull([#"{"error":"max retries exceeded: EOF"}"#]).end == again)
    #expect(await pull([#"{"error":"pull model manifest: 412: this model requires a newer version of Ollama"}"#]).end == "Ollama is too old for this model. Update Ollama, then press Download.")
    #expect(await pull([#"{"error":"write /x: no space left on device"}"#]).end == "There is not enough room on this Mac. Make room for about 6 GB, then press Download.")
    #expect(await pull([#"{"error":"this model requires a newer version"}"#], head: "HTTP/1.1 500 X\r\nConnection: close\r\n\r\n").end?.hasPrefix("Ollama is too old") == true)
    var gone = BrainChoice()
    gone.address = "http://127.0.0.1:1/v1"
    await #expect { for try await _ in OllamaPull().fetch("m", from: gone) {} } throws: { ($0 as? any LocalizedError)?.errorDescription == "Ollama is not running. Open Ollama and try again." }
}

/// Then it goes on by itself when Ollama is opened again.
@Test func anOllamaThatIsClosedInTheMiddleIsNotTheInternet() async {
    let server = Service(leaves: true, talk: { c, _ in Service.say(go + #"{"status":"pulling a1","digest":"a1","total":60,"completed":20}"# + "\n", c); usleep(30_000) })
    var b = BrainChoice()
    b.address = "http://127.0.0.1:\(server.port)/v1"
    var end: (any Error)?
    do { for try await _ in OllamaPull().fetch("m", from: b) {} } catch { end = error }
    #expect(end is NotRunning, "\(String(describing: end))")
}

/// Whoever answers on the local address, nothing else is ever asked.
@Test func theDownloadNeverLeavesThisMac() async {
    let elsewhere = Notes(), other = Service(talk: { c, asked in elsewhere.add(asked); Service.say(go + #"{"status":"success"}"#, c) })
    let r = await pull([], head: "HTTP/1.1 307 X\r\nLocation: http://127.0.0.1:\(other.port)/api/pull\r\nConnection: close\r\n\r\n")
    #expect(r.end != nil && elsewhere.all.isEmpty, "not even by a detour")
    var away = BrainChoice()
    away.address = "https://models.example/v1"
    await #expect(throws: (any Error).self) { for try await _ in OllamaPull().fetch("m", from: away) {} }
}

@Test func aStoppedDownloadHangsUp() async {
    let notes = Notes()
    let server = Service(talk: { c, _ in
        Service.say(go + #"{"status":"pulling a1","digest":"a1","total":60,"completed":20}"# + "\n", c)
        var byte: UInt8 = 0
        notes.add(recv(c, &byte, 1, 0) <= 0 ? "gone" : "still there")
    })
    var b = BrainChoice()
    b.address = "http://127.0.0.1:\(server.port)/v1"
    let started = Notes()
    let work = Task { [b] in for try await _ in OllamaPull().fetch("m", from: b) { started.add("") } }
    while started.all.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
    work.cancel()
    for _ in 0..<1000 where notes.all.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(notes.all == ["gone"])
}

/// A closed Ollama has a page of its own, and a model that is not there has words of its own.
@Test func whatIsMissingOnThisMacIsKnown() {
    var own = BrainChoice()
    own.address = "http://127.0.0.1:9999/v1"
    #expect(LiveModels.plain(BrainError.unreachable(ollama: true), for: BrainChoice()) is NotRunning)
    #expect(!(LiveModels.plain(BrainError.unreachable(ollama: false), for: own) is NotRunning), "a server of their own has no web page that we know")
    #expect(!(LiveModels.plain(BrainError.timeout, for: BrainChoice()) is NotRunning))
}

/// The pill puts its own words in place of these, so they must be what a real request ends with.
@Test func aModelThatIsNotThereYetIsRecognized() async {
    let service = Service { _ in (404, #"{"error":{"message":"model \"gemma4\" not found, try pulling it first","type":"api_error"}}"#) }
    let brain = ChatBrain(config: ProviderConfig(name: "Ollama", baseURL: "http://127.0.0.1:\(service.port)/v1", model: "gemma4"),
                          spend: SpendGuard(file: FileManager.default.temporaryDirectory.appending(path: "handsflight-test-\(UUID().uuidString).json")))
    await #expect { for try await _ in brain.act(BrainRequest(goal: "write a note")) {} } throws: { ($0 as? any LocalizedError)?.errorDescription == modelNotFound }
}

/// The file can name private apps. With a mistake in it nothing may start as if there were none.
@MainActor @Test(arguments: ["{ “privateApps”: [\"medical\"] }", "{ \"privateApps\": [\"medical\",, ] }", "", "{ \"privateApps\": \"medical\" }", "{ \"privateApp\": [\"medical\"] }", "{ \"privateapps\": [\"medical\"] }"])
func aMistakeInTheOptionsStartsNothing(_ text: String) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "hands-options-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try text.write(to: folder.appending(path: "config.json"), atomically: true, encoding: .utf8)
    let session = makeSession(folder: folder)
    #expect(session is UnreadableOptions)
    var seen = session.snapshots().makeAsyncIterator()
    await session.start(deaf: true)
    let s = await seen.next()
    #expect(s?.phase == .failed && s?.problem == UnreadableOptions.why)
    await session.shutdown()
    #expect(await seen.next()?.phase == .off)
}
