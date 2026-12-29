// A speech program of the person's own is only for a Mac so far.
#if !os(Windows)
import Foundation
import HandsCore
import Testing
@testable import HandsEars

@Suite struct ProcessTests {
    /// A stand-in for a person's own program, with the format of docs/EARS.md.
    private func fake(_ body: String) -> ProcessTranscriber {
        let script = """
        import sys, json, time
        print('{"type":"ready"}', flush=True)
        while True:
            line = sys.stdin.buffer.readline()
            if not line: break
            r = json.loads(line)
            data = sys.stdin.buffer.read(r['bytes'])
        \(body.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n"))
        """
        return ProcessTranscriber(executable: URL(filePath: "/usr/bin/python3"), arguments: ["-c", script])
    }

    private func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

    @Test func sendsAudioAndStopLeavesNothing() async throws {
        let t = fake("print(json.dumps({'type':'result','id':r['id'],'text':str(len(data))}), flush=True)")
        try await t.start()
        let pid = try #require(t.pid)
        #expect(try await t.transcribe([Float](repeating: 0, count: 100_000), segment: 1, isLast: true) == "200000")
        t.stop()
        #expect(await allGone([pid]))
    }

    @Test func deathIsAnErrorAndStartWorksAgain() async throws {
        let t = fake("sys.exit(1)")
        try await t.start()
        await #expect(throws: EarsError.self) { try await t.transcribe([0, 0], segment: 1, isLast: true) }
        try await t.start()
        t.stop()
    }

    @Test func cancelEndsAWaitingCallAtOnce() async throws {
        let t = fake("time.sleep(30)")
        try await t.start()
        let pid = try #require(t.pid)
        let task = Task { try await t.transcribe([0, 0], segment: 1, isLast: true) }
        try await Task.sleep(for: .milliseconds(50))
        let began = Mono.now
        task.cancel()
        _ = await task.result
        #expect(Mono.ms(since: began) < 500 * slower)
        #expect(await allGone([pid]))
    }

    /// Its own group is how a program and its helpers are ended. This one has left it. Stop also must not wait for it.
    @Test func aProgramThatLeftItsGroupEndsToo() async throws {
        let t = ProcessTranscriber(executable: URL(filePath: "/usr/bin/python3"), arguments: ["-c", """
        import os, sys, time
        os.setpgid(0, os.getpgid(os.getppid()))
        print('{"type":"ready"}', flush=True)
        time.sleep(30)
        """])
        try await t.start()
        let pid = try #require(t.pid), isBack = Locked(false)
        Thread.detachNewThread {
            t.stop()
            isBack.withLock { $0 = true }
        }
        #expect(await until { isBack.withLock { $0 } })
        #expect(await allGone([pid]))
    }

    /// Old ears bring the program back while new ears load it.
    @Test func ofTwoStartsAtTheSameTimeOneProgramStays() async throws {
        let list = FileManager.default.temporaryDirectory.appending(path: "ears-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: list) }
        let t = ProcessTranscriber(executable: URL(filePath: "/bin/sh"), arguments: ["-c", "echo $$ >> '\(list.path)'; echo '{\"type\":\"ready\"}'; exec cat"])
        for _ in 0..<20 {
            async let one: Void = t.start(), two: Void = t.start()
            _ = try? await one
            _ = try? await two
            #expect(t.pid != nil)
        }
        t.stop()
        #expect(t.pid == nil)
        let pids = try String(contentsOf: list, encoding: .utf8).split(separator: "\n").compactMap { Int32($0) }
        #expect(pids.count >= 20)
        #expect(await allGone(pids))
    }

    @Test func loadErrorIsThrown() async {
        let t = ProcessTranscriber(executable: URL(filePath: "/usr/bin/python3"),
                                   arguments: ["-c", "print('{\"type\":\"error\",\"message\":\"no memory\"}')"])
        await #expect(throws: EarsError("no memory")) { try await t.start() }
        t.stop()
    }

    @Test func theProgramIsToldWhatIsLastAndMaySayMore() async throws {
        let t = fake("print(json.dumps({'type':'result','id':r['id'],'text':str(r['last'])+str(r['segment']),'voice':[1,2],'ms':3}), flush=True)")
        try await t.start()
        #expect(try await t.transcribe([0, 0], segment: 7, isLast: false) == "False7")
        #expect(try await t.transcribe([0, 0], segment: 7, isLast: true) == "True7")
        t.stop()
    }

    @Test func whatAProgramSaysAboutTheWordsIsNotShown() async throws {
        let t = fake("print(json.dumps({'type':'error','id':r['id'],'message':'open the bank page'}), flush=True)")
        try await t.start()
        let error = await #expect(throws: EarsError.self) { try await t.transcribe([0, 0], segment: 1, isLast: true) }
        #expect(error?.description.contains("bank") == false && error?.mayPass == true)
        t.stop()
    }

    @Test func whatAModelWritesAboutSilenceIsNoRequest() async throws {
        let t = fake("print(json.dumps({'type':'result','id':r['id'],'text':'[BLANK_AUDIO]' if r['last'] else 'yes (please)'}), flush=True)")
        try await t.start()
        #expect(try await t.transcribe([0, 0], segment: 1, isLast: true) == "")
        #expect(try await t.transcribe([0, 0], segment: 1, isLast: false) == "yes (please)")
        t.stop()
    }

    @Test func aFileThatCannotBeStartedSaysWhatToDo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "ears.py")
        for says in ["choose it again", "chmod +x"] {
            let error = await #expect(throws: EarsError.self) { try await EarsEngine.program(file).test() }
            #expect(error?.description.contains("ears.py") == true && error?.description.contains(says) == true && error?.mayPass == false)
            try Data("#!/bin/sh".utf8).write(to: file)
        }
        await #expect(throws: EarsError.self) { try await EarsEngine.program(folder).test() }
    }

    /// A program that starts a helper, which does not care whether its pipes are open.
    private func withHelper(_ end: String) throws -> (program: URL, pids: () -> [Int32], cleanUp: () -> Void) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "ears.sh"), list = folder.appending(path: "pids")
        try Data("""
        #!/bin/sh
        sleep 60 < /dev/null > /dev/null 2>&1 &
        echo $$ $! > \(list.path).new; mv \(list.path).new \(list.path)
        echo '{"type":"ready"}'
        \(end)
        """.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return (file, { ((try? String(contentsOf: list, encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace).compactMap { Int32($0) } },
                { try? FileManager.default.removeItem(at: folder) })
    }

    private func allGone(_ pids: [Int32]) async -> Bool {
        await until { !pids.contains(where: alive) }
    }

    @Test func whatTheProgramStartedGoesWithIt() async throws {
        for end in ["cat > /dev/null", "sleep 0.1"] {   // one that is stopped, one that ends by itself
            let own = try withHelper(end)
            defer { own.cleanUp() }
            let t = ProcessTranscriber(executable: own.program, arguments: [])
            try await t.start()
            let pids = own.pids()
            #expect(pids.count == 2)
            if end.hasPrefix("cat") { t.stop() }
            #expect(await allGone(pids))
        }
    }

    /// The app is played by ears-bench, which is killed in the middle of its work.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: ProcessTests.bench.path)))
    func aCrashOfTheAppLeavesNothing() async throws {
        let own = try withHelper("sleep 60")   // never looks at its pipes
        defer { own.cleanUp() }
        let sound = own.program.deletingLastPathComponent().appending(path: "quiet.wav"), list = sound.appendingPathExtension("tsv")
        try ServiceFormat.wav([Float](repeating: 0, count: 60 * EarsAudio.rate)).write(to: sound)
        try Data("quiet\t\(sound.path)\tx".utf8).write(to: list)
        let app = Process()
        app.executableURL = Self.bench
        app.arguments = [list.path, "--program", own.program.path]
        app.standardOutput = FileHandle.nullDevice
        try app.run()
        for _ in 0..<200 where own.pids().isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let pids = own.pids()
        #expect(pids.count == 2 && pids.allSatisfy(alive))
        kill(app.processIdentifier, SIGKILL)
        app.waitUntilExit()
        #expect(await allGone(pids))
    }

    /// Built next to the tests.
    private static let bench: URL = {
        var place = Bundle(for: Marker.self).bundleURL
        if place.pathExtension != "xctest" { place = URL(filePath: CommandLine.arguments[0]) }
        return place.deletingLastPathComponent().appending(path: "ears-bench")
    }()
    private final class Marker {}
}
#endif
