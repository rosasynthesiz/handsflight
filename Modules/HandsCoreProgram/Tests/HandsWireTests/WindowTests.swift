import Foundation
import HandsCore
import HandsSim
import PretendShell
import Testing
@testable import HandsWire

/// The real program with a model that answers from a list, and a shell that looks once more before it presses.
@Suite(.serialized) struct WindowTests {
    /// One program in front and another one behind. The model gives these answers, one after the other, and then says "done".
    struct Practice {
        let world: SimWorld, shell: PretendShell, asked = Box<[BrainRequest]>([]), question = Box<SessionSnapshot.Question?>(nil)
        private let watching: Task<Void, Never>

        init(_ controls: [SimControl], words: String, _ replies: [Action]...) async throws { try await self.init(controls, words: words, replies: replies) }
        init(_ controls: [SimControl], words: String, replies: [[Action]]) async throws {
            let asked = asked, question = question
            var task = SimTask("scripted", say: words, make: { clock in
                SimWorld(apps: [SimApp("Letters", loadMs: 0) { s, _ in controls.map { c in var c = c; if c.role == "field" { c.value = s.value(c.key) }; return c } },
                                SimApp("Chat", loadMs: 0) { s, _ in [SimControl("chat", "field", "Message", CGRect(x: 200, y: 600, width: 600, height: 40), value: s.value("chat"))] }],
                         front: "Letters", clock: clock)
            }) { _, _ in true }
            task.brain = .script { _, _ in { request, n in
                asked.change { $0.append(request) }
                return .actions(n < replies.count ? replies[n] : [.done("done")])
            } }
            let p = Bench.parts(for: task, options: BenchOptions(scale: 0.1))
            world = p.world; shell = try PretendShell(p)
            let states = shell.snapshots()
            watching = Task { for await s in states { question.change { $0 = s.question } } }
            await shell.start(deaf: true)
        }
        func ended() async { await shell.shutdown(); watching.cancel(); #expect(shell.unnamed == 0, "every press names its window") }
        var notes: [String] { asked.value.last?.history.filter { $0.who == .note }.map(\.text) ?? [] }
        func did(_ kind: String) -> Int { world.effects.filter { $0.kind == kind }.count }
    }
    static let page = [SimControl("text", "field", "Letter", CGRect(x: 200, y: 200, width: 600, height: 40)),
                       SimControl("ok", "button", "Send", CGRect(x: 200, y: 300, width: 100, height: 40))]

    @Test func aWindowThatIsMadeAnewIsLookedAtAgain() async throws {
        let p = try await Practice(Self.page, words: "press tab", [.key("tab")]), windows = Box<[Int?]>([])
        p.shell.watch { [shell = p.shell] m in
            guard m.kind == "input", m.fields.list("e").contains(where: { $0.isOn("down") }) else { return }
            windows.change { $0.append(m.fields.int("win")) }
            if windows.value.count == 1 { shell.remakeWindows() }
        }
        p.shell.submit("press tab")
        #expect(await until(8) { p.did("key") == 1 && p.asked.value.count == 2 }, "\(p.world.effects)")
        #expect(p.shell.moved == 1 && windows.value == [100, 1100] && p.did("key") == 1)
        await p.ended()
    }

    @Test func whatIsTypedNeverLandsInAWindowThatCameUp() async throws {
        let p = try await Practice(Self.page, words: "write hello into the letter", [.fill(.element(1), "hello")]), first = Box(true)
        p.shell.watch { [world = p.world] m in
            guard m.kind == "input", first.value, m.fields.list("e").contains(where: { $0.isOn("down") }) else { return }
            first.change { $0 = false }
            _ = world.openApp("Chat")
        }
        p.shell.submit("write hello into the letter")
        #expect(await until(8) { p.asked.value.count >= 2 })
        #expect(p.shell.moved == 1 && p.world.state.value("chat") == "" && p.world.state.value("text") == "")
        #expect(p.notes.contains { $0.contains("Another app came to the front, so this was not done") }, "\(p.notes)")
        await p.ended()
    }

    @Test func aTextThatWasCutIsFinishedAndNotWrittenTwice() async throws {
        let p = try await Practice(Self.page, words: "write hello world into the letter", [.fill(.element(1), "hello world")], [.type(" world")])
        p.shell.cutText(after: 5) { [shell = p.shell] in shell.remakeWindows() }
        p.shell.submit("write hello world into the letter")
        #expect(await until(8) { p.asked.value.count >= 3 })
        #expect(p.notes.contains { $0.contains("The window changed after 5 letters") }, "\(p.notes)")
        #expect(p.world.state.value("text") == "hello world" && p.shell.moved == 1)
        await p.ended()
    }

    /// Blender and games look at the key. So a text goes out letter by letter with its keys, unless a field has the focus that is sure to take it.
    @Test func withoutAFieldEachLetterHasItsKey() async throws {
        let game = [SimControl("board", "canvas", "Board", CGRect(x: 200, y: 200, width: 600, height: 400))]
        let p = try await Practice(game, words: "type go6☃", [.type("go6☃")]), sent = Box<[String]>([])
        p.shell.watch { m in
            guard m.kind == "input" else { return }
            for e in m.fields.list("e") where e.text("t") == "text" && e.isOn("down") { sent.change { $0.append(e.text("s") + (e.isOn("key") ? " key" : "")) } }
        }
        p.shell.submit("type go6☃")
        #expect(await until(8) { p.asked.value.count == 2 })
        #expect(sent.value == ["g key", "o key", "6 key", "☃ key"], "\(sent.value)")
        await p.ended()
    }

    /// Blender runs text that is pasted there. The shell gives the text that the person copied, and only one that could run needs a yes.
    @Test(arguments: [("a red apple", false), ("", false), ("import os", true), (nil, true)] as [(String?, Bool)])
    func whatThePersonCopiedIsLookedAtInBlender(copied: String?, asks: Bool) async throws {
        let scene = [SimControl("scene", "canvas", "Scene", CGRect(x: 200, y: 200, width: 600, height: 400))]
        let p = try await Practice(scene, words: "make it red", [.click(.point(CGPoint(x: 400, y: 300)), button: .right)], [.click(.point(CGPoint(x: 420, y: 320)))]), counts = Box<[Int?]>([])
        p.shell.dress { kind, answer in
            if kind == "clipboardRead" { return copied.map { ["text": $0] } ?? [:] }
            guard answer["program"] is String else { return answer }
            return answer.merging(["program": BlenderCode.bundleID]) { $1 }
        }
        p.shell.watch { m in if m.kind == "clipboardRead" { counts.change { $0.append(m.fields.int("count")) } } }
        p.shell.wire.send("copied", ["count": 41])
        p.shell.submit("make it red")
        #expect(await until(8) { p.question.value != nil || p.asked.value.count == 3 }, "\(p.notes)")
        #expect((p.question.value != nil) == asks, "\(String(describing: p.question.value))")
        #expect(!counts.value.isEmpty && counts.value.allSatisfy { $0 == 41 }, "\(counts.value)")
        #expect(!((try? String(contentsOf: p.shell.log, encoding: .utf8)) ?? "").contains("red apple"))
        await p.ended()
    }

    @Test func afterTheSecondTimeTheModelIsTold() async throws {
        let p = try await Practice(Self.page, words: "press tab", [.key("tab")])
        p.shell.watch { [shell = p.shell] m in
            if m.kind == "input", m.fields.list("e").contains(where: { $0.isOn("down") }) { shell.remakeWindows() }
        }
        p.shell.submit("press tab")
        #expect(await until(8) { p.asked.value.count == 2 })
        #expect(p.shell.moved == 2 && p.did("key") == 0)
        #expect(p.notes.contains { $0.contains("The window changed") }, "\(p.notes)")
        await p.ended()
    }

    @Test func aYesIsForOneWindow() async throws {
        let p = try await Practice(Self.page, words: "send the letter", [.key("cmd+return")])
        p.shell.submit("press the keys in this letter")
        #expect(await until(8) { p.question.value != nil })
        // The same window, with another number: the yes was for the old one.
        p.shell.remakeWindows()
        p.shell.answer(true, to: try #require(p.question.value).id)
        #expect(await until(8) { p.asked.value.count == 2 })
        #expect(p.did("key") == 0, "\(p.world.effects)")
        await p.ended()
    }
}
