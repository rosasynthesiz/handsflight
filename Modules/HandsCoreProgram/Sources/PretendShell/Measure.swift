import Foundation
import HandsCore
import HandsWire

/// How long the pipe itself takes, without any task.
public enum Measure {
    private static func say(_ name: String, _ ms: [Double]) {
        let v = ms.sorted()
        guard !v.isEmpty else { return print("MEASURE \(name): nothing came") }
        print("MEASURE \(name): median " + String(format: "%.2f ms, p90 %.2f ms (n=%d)", v[v.count / 2], v[min(v.count - 1, v.count * 9 / 10)], v.count))
    }

    public static func run() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var hello: [Double] = [], awake: [Double] = []
        for _ in 0..<10 {
            let start = Mono.now, s = try BareShell()
            guard await s.next("hello") != nil else { continue }
            hello.append(Mono.ms(since: start))
            s.wire.send("settings", settings(folder)); s.wire.send("session", ["on": true, "deaf": true])
            if await s.next("state", where: { $0.string("phase") == "idle" }) != nil { awake.append(Mono.ms(since: start)) }
            _ = await s.close()
        }
        say("start until hello", hello); say("start until it takes a request", awake)

        let s = try BareShell()
        s.wire.send("settings", settings(folder)); s.wire.send("session", ["on": true, "deaf": true])
        _ = await s.next("state", where: { $0.string("phase") == "idle" })
        var questions: [Double] = []
        for _ in 0..<200 {
            let start = Mono.now
            if (try? await s.wire.ask("mayLook", ["program": "notepad.exe", "title": "Untitled"], within: 2)) != nil { questions.append(Mono.ms(since: start)) }
        }
        say("a question and its answer", questions)
        var pixels = [UInt8](repeating: 200, count: 1280 * 800 * 4), pictures: [Double] = []
        for i in 1...60 {
            for at in stride(from: i % 7 * 4, to: pixels.count, by: 28) { pixels[at] = UInt8(truncatingIfNeeded: i) }
            let start = Mono.now
            s.wire.send("frame", ["seq": i, "time": start, "size": [1280, 800], "area": [0, 0, 1280, 800]], bytes: pixels)
            if await s.next("seen", where: { $0.int("seq") == i }) != nil { pictures.append(Mono.ms(since: start)) }
        }
        say("a picture of 1280x800, all of it changed, until the core has taken it", pictures)
        _ = await s.close()
    }

    private static func settings(_ folder: URL) -> [String: Any] {
        ["folder": folder.path, "provider": ["baseURL": "http://127.0.0.1:9/v1", "model": "none"]]
    }
}
