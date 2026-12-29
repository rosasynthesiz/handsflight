import Foundation
import HandsBrain
import HandsCore
import HandsEars
import HandsPretendServer
import HandsPretendVoice
import HandsSim
import PretendShell
import Testing
@testable import HandsWire

/// A speech service of our own. It says the next of its answers to each sound that is longer than half a second, or the last one again.
private func speech(_ answers: String..., status: Int = 200) -> Server {
    let left = Box(answers)
    return Server { r, c, _ in
        var text = ""
        left.change { text = $0.first ?? ""; if $0.count > 1 { $0.removeFirst() } }
        let body = try! JSONSerialization.data(withJSONObject: ["text": text])
        c.head(status, ["Content-Type": "application/json", "Content-Length": "\(body.count)"])
        c.write(body); c.finish()
    }
}

/// Seconds from the first to the last loud sample of the sound in a request. More of the form comes behind the sound.
private func voiced(_ body: Data) -> Double {
    guard let start = body.range(of: Data("WAVE".utf8)).flatMap({ body.range(of: Data("data".utf8), in: $0.upperBound..<body.endIndex) })?.upperBound else { return 0 }
    let rest = [UInt8](body[start...]), size = (0..<4).reduce(0) { $0 + Int(rest[$1]) << (8 * $1) }, bytes = rest.dropFirst(4).prefix(size).map { $0 }
    let loud = stride(from: 0, to: bytes.count - 1, by: 2).filter { abs(Int(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8))) > 600 }
    return Double((loud.last ?? 0) - (loud.first ?? 0)) / 32_000
}

/// The whole way: made sound over the pipe, the real program, a pretend speech service. No microphone is ever opened.
@Suite(.serialized) struct EarsTests {
    private func practice(_ task: String, _ server: Server) throws -> (SimParts, PretendShell) {
        var o = PretendShell.Options()
        o.speech = server.url
        let p = Bench.parts(for: try #require(SimTask.named(task)))
        return (p, try PretendShell(p, options: o))
    }

    /// Only the pipe, with settings and a session that listens.
    private func bare(_ ears: [String: Any], _ answer: @escaping @Sendable (Packet) -> [String: Any]? = { $0.kind == "mic" ? ["rate": 16000] : [:] }) throws -> BareShell {
        let s = try BareShell(answer), folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        s.wire.send("settings", ["folder": folder.path, "provider": ["baseURL": "http://127.0.0.1:9/v1", "model": "none"], "ears": ears])
        return s
    }

    @Test func aVoiceBecomesWordsAndADeed() async throws {
        // Two answers to made sound come first: they show whether the server is quick.
        let server = speech("", "", "save this and open Mail"), (p, shell) = try practice("save-then-open", server)
        await shell.start()
        #expect(await until(5) { shell.mic.isOpen })
        _ = await shell.mic.say(Sound.silence(0.5) + Sound.voice(1.2))
        #expect(await until(10) { p.world.effects.map(\.kind) == ["key", "open-app"] }, "\(p.world.effects.map(\.kind))")
        let request = try #require(server.requests.last)
        #expect(request.path == "/v1/audio/transcriptions" && request.headers["authorization"] == "Bearer practice-key")
        await shell.shutdown()
        #expect(!shell.mic.isOpen, "nobody listens any more")
        #expect(!((try? String(contentsOf: shell.log, encoding: .utf8)) ?? "").contains("Mail"))
    }

    /// From the end of the word until nothing is pressed any more. The service knows the word only when all of it is in the sound.
    @Test(arguments: ["stop", "hello"]) func onlyAStopWordStopsTheHands(_ word: String) async throws {
        var ms: [Double] = []
        for _ in 0..<(word == "stop" ? 5 : 1) {
            let server = Server { r, c, _ in
                let body = try! JSONSerialization.data(withJSONObject: ["text": voiced(r.body) > 0.37 ? word : ""])
                c.head(200, ["Content-Type": "application/json", "Content-Length": "\(body.count)"])
                c.write(body); c.finish()
            }
            let (p, shell) = try practice("stop-typing", server), released = Box(0.0)
            await shell.start()
            #expect(await until(5) { shell.mic.isOpen })
            shell.submit("type the fox sentence ten times")
            #expect(await until(8) { p.world.effects.count > 5 })
            shell.watch { m in if m.kind == "release" { released.change { if $0 == 0 { $0 = Mono.now } } } }
            let end = await shell.mic.say(Sound.voice(0.4))
            if word == "stop" {
                #expect(await until(5) { released.value > 0 })
                let count = p.world.effects.count
                try await Task.sleep(for: .milliseconds(200))
                #expect(p.world.effects.count == count)
                ms.append((released.value - end) * 1000)
            } else {
                // The hands wait while somebody talks, and then go on.
                let count = p.world.effects.count
                #expect(await until(8) { p.world.effects.count > count + 5 })
                #expect(released.value == 0 && server.requests.contains { voiced($0.body) > 0.37 })
            }
            await shell.shutdown()
        }
        guard word == "stop" else { return }
        print("MEASURE end of a spoken stop until the hands let go:", ms.map { String(format: "%.0f ms", $0) }.joined(separator: ", "))
        #expect(ms.allSatisfy { $0 > 0 }, "not before it was said")
        #expect(ms.min()! < 700)
    }

    @Test func theServiceIsChecked() async throws {
        let good = speech(""), bad = speech("", status: 401), names = Box<[String]>([])
        let s = try bare([:]) { q in
            if q.kind == "key" { names.change { $0.append(q.fields.text("name")) }; return q.fields.text("name") == "SPEECH_KEY" ? ["key": "k"] : [:] }
            return [:]
        }
        func check(_ f: [String: Any]) async throws -> Fields { try await s.wire.ask("checkEars", ["ears": f], within: 10).fields }
        func why(_ f: [String: Any]) async -> String { do { _ = try await check(f); return "" } catch { return (error as? LocalizedError)?.errorDescription ?? "" } }
        let ears: [String: Any] = ["kind": "service", "baseURL": good.url, "model": "speech", "keyName": "SPEECH_KEY", "language": "en"]
        let answer = try await check(ears)
        #expect(answer.isOn("ok") && answer.number("ms")! >= 0)
        #expect(good.requests.count == 1 && names.value == ["SPEECH_KEY"], "one short sound, and the key is asked for right before it")
        #expect(good.requests[0].body.count > 32_000 && good.requests[0].headers["authorization"] == "Bearer k")
        #expect(await why(ears.merging(["baseURL": bad.url]) { $1 }).contains("did not accept the key"))
        #expect(await why(ears.merging(["keyName": "OTHER_KEY"]) { $1 }) == "Add your key in Setup first.")
        #expect(await why(ears.merging(["baseURL": "localhost"]) { $1 }).contains("not a complete address"))
        #expect(await why(ears.merging(["baseURL": "http://speech.example.com/v1"]) { $1 }).contains("must begin with https://"))
        #expect(await why(["kind": "none"]) == "Choose how to listen first. Open Setup from the taskbar.")
        #expect(try await s.wire.ask("spent", within: 5).fields.number("today") == 0, "a server on this computer costs nothing")
        #expect(good.requests.count == 1)
        #expect(await s.close() == 0)
    }

    @Test func aMicrophoneThatChangesIsOpenedAgainAndOneThatFailsIsTold() async throws {
        let server = speech(""), s = try bare(["kind": "service", "baseURL": server.url])
        s.wire.send("session", ["on": true])
        #expect(await s.next("mic")?.fields.isOn("on") == true)
        #expect(await s.next("state", where: { $0.string("phase") == "idle" && !$0.isOn("opening") }) != nil)
        s.wire.send("micChanged")
        #expect(await s.next("mic", where: { !$0.isOn("on") }) != nil)
        #expect(await s.next("mic", where: { $0.isOn("on") }) != nil)
        s.wire.send("micFailed", ["error": "Windows does not allow the microphone."])
        #expect(await s.next("state", where: { $0.text("problem").contains("does not allow the microphone") }) != nil)
        #expect(await s.close() == 0)
    }

    @Test func withoutAGoodAddressOneCanStillType() async throws {
        let s = try bare(["kind": "service", "baseURL": "nowhere"])
        s.wire.send("session", ["on": true, "deaf": true])
        #expect(await s.next("state", where: { $0.string("phase") == "idle" }) != nil)
        s.wire.send("session", ["on": true])
        #expect(await s.next("state", where: { $0.text("problem").contains("not a complete address") }) != nil)
        #expect(!s.kinds.contains("mic"))
        #expect(await s.close() == 0)
    }

    @Test func speechOnTheInternetCountsTowardTheDay() throws {
        let spend = SpendGuard(file: FileManager.default.temporaryDirectory.appendingPathComponent("spend-\(UUID().uuidString).json"))
        func service(_ address: String, _ price: Double? = nil) throws -> EarsService {
            try EarsService(Fields(Fields.filled(["kind": "service", "baseURL": address, "usdPerMinute": price])), dailyUSD: 0.05, spend: spend) { _ in nil }
        }
        let far = try service("https://speech.example.com/v1"), near = try service("http://localhost:8080/v1")
        try far.allow(60)
        #expect(abs(try spend.today().usd - 0.03) < 1e-9, "counted before anything is sent")
        far.spent(60, 0.001)
        #expect(abs(try spend.today().usd - 0.001) < 1e-9, "the real cost takes its place")
        #expect(throws: EarsError.self) { try far.allow(120) }
        try near.allow(3600)
        #expect(abs(try spend.today().usd - 0.001) < 1e-9)
        try service("https://speech.example.com/v1", 0.006).allow(60)
        #expect(abs(try spend.today().usd - 0.007) < 1e-9)
    }

    @Test func samplesAreReadAsTheyAre() {
        let sound: [Float] = [0, 0.5, -1, 1e-9]
        #expect(WireMic.samples(sound.withUnsafeBytes { Array($0) } + [7]) == sound && WireMic.samples([]).isEmpty)
    }
}
