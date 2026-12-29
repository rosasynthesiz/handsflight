import Foundation
import HandsCore
import HandsPretendServer
import HandsSim
import PretendShell
import Testing
@testable import HandsWire

/// All of these start the real program.
@Suite(.serialized) struct ProgramTests {
    private func practice(_ task: String, _ change: (inout PretendShell.Options) -> Void = { _ in }) throws -> (SimParts, PretendShell) {
        var o = PretendShell.Options()
        change(&o)
        let p = Bench.parts(for: try #require(SimTask.named(task)))
        return (p, try PretendShell(p, options: o))
    }

    @Test func anotherVersionIsSaidAndEnds() async throws {
        let s = try BareShell(hello: false)
        #expect(await s.next("hello")?.fields.int("wire") == 1)
        s.wire.send("hello", ["wire": 2, "version": "9.0.0"])
        #expect(await s.next("state")?.fields.string("problem")?.contains("same version") == true)
        #expect(await s.child.exitCode(within: 3) == 2)
    }

    /// A whole task over one open line. The pill says so while the model watches, and not afterwards.
    @Test func aLiveModelDoesTheSteps() async throws {
        let watching = Box<[Bool]>([]), started = Box<PretendShell?>(nil)
        let report = await Bench.run([try #require(SimTask.named("save-then-open"))]) { p in
            var o = PretendShell.Options()
            o.live = true
            let shell = try PretendShell(p, options: o)
            shell.watch { m in if m.kind == "state" { watching.change { $0.append(m.fields.isOn("watching")) } } }
            started.change { $0 = shell }
            return shell
        }
        #expect(report.runs.first?.success == true && report.runs.first?.usd == 0)
        let seen = try #require(started.value).model.seen
        #expect(seen.live > 0 && seen.pictures > 0 && seen.still == 0)
        #expect(watching.value.contains(true) && watching.value.last == false)
    }

    @Test func nonsenseOnThePipeEndsIt() async throws {
        let s = try BareShell()
        _ = await s.next("hello")
        _ = Array("What is this?".utf8).withUnsafeBytes(s.child.write)
        #expect(await s.child.exitCode(within: 3) == 3)
        #expect(s.kinds.last == "release")
    }

    @Test func itAnswersTheShell() async throws {
        let s = try BareShell()
        func ask(_ kind: String, _ f: [String: Any] = [:]) async throws -> Fields { try await s.wire.ask(kind, f, within: 5).fields }
        #expect(try await !ask("mayLook", ["program": "notepad.exe", "title": "a"]).isOn("ok"), "the private apps are not known yet")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        s.wire.send("settings", ["folder": folder.path, "privateApps": ["diary.exe"]])
        #expect(try await ask("mayLook", ["program": "notepad.exe", "title": "a"]).isOn("ok"))
        #expect(try await !ask("mayLook", ["program": "diary.exe", "title": "a"]).isOn("ok"))
        #expect(try await ask("spent").number("today") == 0)
        await #expect(throws: WireError.refused("“dance” is not known here.")) { try await ask("dance") }
        await #expect(throws: WireError.refused("Choose a service and a model first.")) { try await ask("check") }
        // Without a model there is nothing to start.
        s.wire.send("session", ["on": true])
        #expect(await s.next("state", where: { $0.string("phase") == "failed" })?.fields.string("problem") == "Choose a model first. Open Setup.")
        #expect(await s.close() == 0)
    }

    /// Without a session: the list is in the window with the settings.
    @Test func itListsAndRemovesRememberedTasks() async throws {
        let s = try BareShell(), folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func ask(_ kind: String, _ f: [String: Any] = [:]) async throws -> Fields { try await s.wire.ask(kind, f, within: 5).fields }
        for kind in ["jobs", "removeJob", "removeJobs"] {
            await #expect(throws: WireError.refused("The settings have not come yet.")) { try await ask(kind) }
        }
        let store = JobFile(file: folder.appendingPathComponent("jobs.json"), now: { Date(timeIntervalSince1970: 1_900_000_000.4) })
        let made = Date(timeIntervalSince1970: 1_800_000_000)
        let jobs = ["open the door", "set the font to Menlo"].map { Job(words: $0, appName: "Notes", bundleID: "notes.exe", steps: [JobStep(.key, in: "notes.exe", text: "ctrl+b", signs: [.window])], made: made) }
        for j in jobs { try store.add(j) }
        store.ran(jobs[0].id, well: false); store.ran(jobs[0].id, well: false)
        s.wire.send("settings", ["folder": folder.path])
        let all = try await ask("jobs").list("jobs")
        #expect(all.map { $0.text("words") } == ["set the font to Menlo", "open the door"] && all.map { $0.text("app") } == ["Notes", "Notes"])
        #expect(all.map { UUID(uuidString: $0.text("id")) } == [jobs[1].id, jobs[0].id] && all.map { $0.number("made") } == [1_800_000_000, 1_800_000_000])
        #expect(all.map { $0.number("lastRun") } == [nil, 1_900_000_000] && all.map { $0.int("runs") } == [0, 2] && all.map { $0.isOn("off") } == [false, true])
        #expect(all.allSatisfy { $0.all["steps"] == nil })
        _ = try await ask("removeJob", ["job": jobs[1].id.uuidString])
        #expect(try await ask("jobs").list("jobs").map { $0.text("words") } == ["open the door"])
        // It is gone already, which is what was wanted.
        _ = try await ask("removeJob", ["job": jobs[1].id.uuidString])
        for f in [[:], ["job": "nonsense"]] {
            await #expect(throws: WireError.refused("That task could not be found.")) { try await ask("removeJob", f) }
        }
        #expect(try await ask("jobs").list("jobs").count == 1)
        _ = try await ask("removeJobs")
        #expect(try await ask("jobs").list("jobs").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("jobs.json").path))
        #expect(await s.close() == 0)
    }

    @Test func aTaskIsRememberedAndRunsAgainWithoutTheModel() async throws {
        let (p, shell) = try practice("popup"), now = Box(SessionSnapshot()), wasFromMemory = Box(false)
        let watching = Task { for await s in shell.snapshots() { now.change { $0 = s }; if s.fromMemory { wasFromMemory.change { $0 = true } } } }
        defer { watching.cancel() }
        await shell.start(deaf: true)
        shell.submit("set the font to Menlo")
        #expect(await until(10) { now.value.canRemember && now.value.phase == .idle })
        #expect(p.world.state.value("font") == "Menlo" && !wasFromMemory.value)
        shell.remember()
        #expect(await until(5) { now.value.caption == "I will remember that. Say the same words to do it again." && !now.value.canRemember })
        let list = try await shell.wire.ask("jobs", within: 5).fields.list("jobs")
        #expect(list.map { $0.text("words") } == ["set the font to Menlo"])
        let asked = shell.model.seen.still
        #expect(asked > 0)
        p.world.update { $0.values["font"] = "Helvetica" }
        shell.submit("Set the font to Menlo.")
        #expect(await until(10) { p.world.state.value("font") == "Menlo" && now.value.phase == .idle && now.value.fromMemory })
        #expect(shell.model.seen.still == asked, "no model was asked")
        #expect(try await shell.wire.ask("jobs", within: 5).fields.list("jobs").first?.int("runs") == 1)
        let log = try String(contentsOf: shell.log, encoding: .utf8)
        #expect(!log.contains("Menlo") && !log.lowercased().contains("font"))
        await shell.shutdown()
    }

    @Test func itListsAndChecksModelsWithTheKeyOfTheShell() async throws {
        let p = Bench.parts(for: try #require(SimTask.named("open-app")))
        let model = PretendModel(p.brain, scale: 1, maps: { [] }, frame: { nil }), keys = Box(0)
        let s = try BareShell { q in
            if q.kind == "key" { keys.change { $0 += 1 }; return ["key": q.fields.text("name") == "PRACTICE_KEY" ? "practice-key" : ""] }
            return [:]
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        s.wire.send("settings", ["folder": folder.path])
        let provider = ["name": "Practice", "baseURL": model.url, "model": "practice", "keyName": "PRACTICE_KEY"]
        #expect(try await s.wire.ask("models", ["provider": provider], within: 5).fields.list("models").first?.string("id") == "practice")
        var noModel = provider; noModel["model"] = nil
        #expect(try await s.wire.ask("models", ["provider": noModel], within: 5).fields.list("models").count == 1, "the list comes before the choice")
        await #expect(throws: WireError.refused("Choose a service and a model first.")) { try await s.wire.ask("check", ["provider": noModel], within: 5) }
        let check = try await s.wire.ask("check", ["provider": provider], within: 10).fields
        #expect(check.isOn("ok") && check.number("ms")! > 0)
        #expect(keys.value == 3, "asked before each request, and not kept")
        let key = try await s.wire.ask("checkKey", ["provider": noModel], within: 5).fields
        #expect(key.isOn("untold") && !key.isOn("ok"), "this one shows its list to everybody")
        #expect(keys.value == 4, "and the second question goes without the key")
        await #expect(throws: WireError.refused("Choose a live model first.")) { try await s.wire.ask("checkLive", ["provider": provider], within: 5) }
        #expect(await s.close() == 0)
    }

    /// A service that opens a line, and one that does not.
    @Test func itTriesALiveModel() async throws {
        let said = Box<[String]>([]), isOpen = Box(true)
        let server = Server { r, c, _ in
            guard isOpen.value, r.path.hasPrefix("/v1/realtime?model=watcher") else { c.head(404); return c.finish() }
            let t = c.talk(r)
            t.say(["type": "session.created"])
            while let m = t.hearJSON() {
                said.change { $0.append(m["type"] as? String ?? "") }
                t.say(["type": "session.updated"])
            }
        }
        let s = try BareShell { _ in [:] }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        s.wire.send("settings", ["folder": folder.path])
        let provider = ["name": "Practice", "baseURL": server.url, "live": "watcher"]
        #expect(try await s.wire.ask("checkLive", ["provider": provider], within: 10).fields.isOn("ok"))
        #expect(said.value == ["session.update"], "nothing is asked and nothing is shown")
        isOpen.change { $0 = false }
        await #expect(throws: WireError.refused("This live model was not found at Practice.")) { try await s.wire.ask("checkLive", ["provider": provider], within: 10) }
        #expect(await s.close() == 0)
    }

    @Test func aHeldKeyIsLetGoWhenTheShellIsGone() async throws {
        let (_, shell) = try practice("save-then-open"), held = Box<Set<Int>>([]), kinds = Box<[String]>([])
        await shell.start(deaf: true)
        shell.watch { [child = shell.child] p in
            kinds.change { $0.append(p.kind) }
            for e in p.fields.list("e") where e.text("t") == "key" {
                let vk = e.int("vk") ?? 0
                held.change { if e.isOn("down") { $0.insert(vk) } else { $0.remove(vk) } }
                // The shell dies while Ctrl and S are down.
                if vk == 0x53, e.isOn("down") { #expect(held.value == [0x11, 0x53]); child.closeInput() }
            }
        }
        shell.submit("save this and open Mail")
        #expect(await until(8) { kinds.value.contains("input") })
        #expect(await shell.child.exitCode(within: 2) == 0)
        #expect(await until(2) { held.value.isEmpty })
        #expect(kinds.value.last { ["input", "release", "resume"].contains($0) } == "release")
        shell.child.kill()
    }

    @Test func aStopThatCrossesAResumeWins() async throws {
        let (p, shell) = try practice("save-then-open"), resumes = Box<[Int]>([])
        await shell.start(deaf: true)
        shell.watch { [weak shell] m in
            guard m.kind == "resume" else { return }
            resumes.change { $0.append(m.fields.int("stops") ?? -1) }
            // The person presses Esc twice while this message is on its way.
            if resumes.value.count == 1 { shell?.stop("escape") }
        }
        shell.submit("save this and open Mail")
        #expect(await until(8) { !resumes.value.isEmpty })
        try await Task.sleep(for: .seconds(1.5))
        #expect(resumes.value == [0] && p.world.effects.isEmpty)
        shell.submit("save this and open Mail")
        #expect(await until(8) { p.world.effects.map(\.kind) == ["key", "open-app"] })
        #expect(resumes.value.last == 1)
        await shell.shutdown()
        #expect(shell.child.process.terminationStatus == 0)
    }

    @Test func whatWasAskedBeforeAStopIsNotBegun() async throws {
        let (p, shell) = try practice("save-then-open")
        // All three are on the pipe before the session is there.
        shell.wire.send("session", ["on": true, "deaf": true])
        shell.submit("save this and open Mail")
        shell.stopNow()
        try await Task.sleep(for: .seconds(2))
        #expect(p.world.effects.isEmpty)
        await shell.shutdown()
    }

    @Test func nothingIsTypedWhenNobodySaysWhereItGoes() async throws {
        let (p, shell) = try practice("stop-typing") { $0.mute = ["mayType"] }, ended = Box(false)
        let states = shell.snapshots()
        let watching = Task { var worked = false; for await s in states { if s.phase == .acting { worked = true } else if worked, [.idle, .failed, .paused].contains(s.phase) { ended.change { $0 = true } } } }
        await shell.start(deaf: true)
        shell.submit("type the fox sentence ten times")
        #expect(await until(25) { ended.value }, "it has to end, not hang")
        #expect(!p.world.effects.contains { $0.kind == "type" })
        await shell.shutdown(); watching.cancel()
    }

    @Test func aPrivateWindowStaysInTheShell() async throws {
        let (p, shell) = try practice("save-then-open") { $0.privateApps = ["sim.notes"] }, sent = Box<[String]>([]), problem = Box("")
        let states = shell.snapshots()
        let watching = Task { for await s in states { problem.change { $0 = s.problem ?? s.caption } } }
        await shell.start(deaf: true)
        shell.watch { p in sent.change { $0.append(p.kind) } }
        shell.submit("save this and open Mail")
        #expect(await until(8) { problem.value.contains("Private window") }, "\(problem.value)")
        #expect(!sent.value.contains("key") && !sent.value.contains("input"), "no model was asked, and nothing was pressed")
        #expect(p.world.effects.isEmpty)
        await shell.shutdown(); watching.cancel()
    }

    @Test func theLogHoldsNoWords() async throws {
        let (p, shell) = try practice("stop-typing")
        await shell.start(deaf: true)
        shell.submit("type the fox sentence ten times")
        #expect(await until(8) { p.world.effects.count > 30 })
        shell.stopNow()
        let count = p.world.effects.count
        try await Task.sleep(for: .milliseconds(300))
        #expect(p.world.effects.count == count)
        let log = try String(contentsOf: shell.log, encoding: .utf8)
        #expect(log.contains("brain.sent") && log.contains("stopped"))
        for word in ["fox", "sentence", "practice-key", "PRACTICE_KEY"] { #expect(!log.contains(word)) }
        await shell.shutdown()
    }

    @Test func aPictureOfTheWrongSizeIsLeftOut() async throws {
        let s = try BareShell(), folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        s.wire.send("settings", ["folder": folder.path, "provider": ["baseURL": "http://127.0.0.1:9/v1", "model": "none"]])
        s.wire.send("session", ["on": true, "deaf": true])
        #expect(await s.next("eyes")?.fields.int("maxSide") ?? 0 >= 640)
        #expect(await s.next("state", where: { $0.string("phase") == "idle" }) != nil)
        s.wire.send("frame", ["seq": 1, "time": 1, "size": [64, 64], "area": [0, 0, 64, 64]], bytes: [1, 2, 3])
        #expect(await s.next("seen")?.fields.int("seq") == 1, "or no other picture would ever come")
        s.wire.send("frame", ["seq": 2, "time": 2, "size": [64, 64], "area": [0, 0, 64, 64]], bytes: [UInt8](repeating: 9, count: 64 * 64 * 4))
        #expect(await s.next("seen")?.fields.int("seq") == 2)
        #expect(await s.close() == 0)
    }

    /// The shell answers `front` with an `error` as long as the program is busy.
    @Test(arguments: [("save-then-open", "save this and open Mail", "key"), ("click-button", "click Save", "click")])
    func nothingIsPressedWhileTheProgramIsSilent(_ task: String, _ words: String, _ first: String) async throws {
        let (p, shell) = try practice(task), asked = Box(0), sent = Box<[String]>([])
        await shell.start(deaf: true)
        shell.refuse(["front"])
        shell.watch { m in if m.kind == "front" { asked.change { $0 += 1 } } else { sent.change { $0.append(m.kind) } } }
        shell.submit(words)
        #expect(await until(8) { asked.value > 5 }, "it asks again")
        #expect(p.world.effects.isEmpty && !sent.value.contains("input") && !sent.value.contains("press"))
        shell.refuse([])
        #expect(await until(8) { p.world.effects.first?.kind == first }, "\(p.world.effects.map(\.kind))")
        await shell.shutdown()
    }
}
