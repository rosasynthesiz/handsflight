import Foundation
import HandsCore
import Testing
@testable import HandsBrain
import HandsPretendServer

@Test func thePromptSpeaksOfTheComputerItRunsOn() {
    let mac = OS.$here.withValue(.mac) { Prompt.system(.pixels) + Prompt.meantSystem }
    let windows = OS.$here.withValue(.windows) { Prompt.system(.pixels) + Prompt.meantSystem }
    #expect(mac.contains("You operate a Mac.") && mac.contains("key cmd+s   (also return, esc, tab, down)") && mac.contains("An assistant on a Mac acts"))
    #expect(windows.contains("You operate a Windows computer.") && windows.contains("key ctrl+s"))
    #expect(!windows.contains("Mac") && !windows.contains("cmd"))
}

/// Inside there is one name for each shortcut. What the model did comes back to it in the names it knows.
@Test func shortcutsOfWindowsAreReadAndShown() {
    func read(_ line: String) -> [Action] {
        var p = LineParser(frame: picture(), map: twelve, coordinates: .pixels)
        return p.feed(line + "\n").compactMap { if case .action(let a) = $0 { a } else { nil } }
    }
    OS.$here.withValue(.windows) {
        for (line, key) in [("key ctrl+s", "cmd+s"), ("key Ctrl+Shift+S", "cmd+shift+s"), ("key ctrl+tab", "ctrl+tab"), ("key alt+f4", "alt+f4"), ("key win+e", "win+e"), ("key win", "win"),
                            ("key windows", "win"), ("key ctrl++", "cmd+plus"), ("key return", "return"), ("key ctrl + s", "cmd+s"), ("press ctrl+c", "cmd+c"), ("key ctrl s", "cmd+s")] {
            #expect(read(line) == [.key(key)], "\(line)")
        }
        #expect(read("key hyper+s").isEmpty)
        let r = BrainRequest(goal: "press cmd+s", history: [Turn(.hands, "key cmd+s"), Turn(.hands, "type \"cmd+s\""), Turn(.note, "Press cmd+n first. key alt+f4 failed."), Turn(.user, "cmd+z")], frame: nil, map: nil)
        #expect(Prompt.history(r) == "Task: press cmd+s\ndid: key ctrl+s\ndid: type \"cmd+s\"\nnote: Press ctrl+n first. key alt+f4 failed.\nuser: cmd+z")
    }
    OS.$here.withValue(.mac) {
        #expect(read("key ctrl+s") == [.key("ctrl+s")] && read("key win+e").isEmpty && read("key win").isEmpty)
        #expect(Prompt.history(BrainRequest(goal: "x", history: [Turn(.hands, "key cmd+s")], frame: nil, map: nil)) == "Task: x\ndid: key cmd+s")
    }
}

/// The loop asks from a task that has left the caller's own values behind.
@Test func theRequestKeepsTheSystemOfTheOneWhoAsks() async {
    let server = Server { _, c, _ in c.sse(); c.text("key ctrl+s\n"); c.end() }
    let o = await OS.$here.withValue(.windows) { await run(brain(server)) }
    #expect(o.actions == [.key("cmd+s")])
    #expect(server.requests.first.map { String(decoding: $0.body, as: UTF8.self).contains("Windows computer") } == true)
}

@Test func aKeyCanBeAskedForAndIsNeverKept() async {
    let server = Server { _, c, _ in c.sse(); c.text("done\n"); c.end() }
    final class Asked: @unchecked Sendable { let lock = NSLock(); var names: [String] = []; var answer: String? = "k-1" }
    let asked = Asked()
    var config = ProviderConfig(name: "test", baseURL: server.url, model: "m")
    config.key = .init(file: "", name: "SOME_KEY")
    let b = ChatBrain(config: config, spend: SpendGuard(file: temp("spend.json")), trace: Trace()) { name in asked.lock.withLock { asked.names.append(name); return asked.answer } }
    #expect(await run(b).error == nil)
    asked.lock.withLock { asked.answer = "k-2\n" }
    #expect(await run(b).error == nil)
    #expect(asked.names == ["SOME_KEY", "SOME_KEY"], "asked before each request")
    #expect(server.requests.map { $0.headers["authorization"] } == ["Bearer k-1", "Bearer k-2"])
    for bad in [nil, "", "a\r\nX-Other: b"] as [String?] {
        asked.lock.withLock { asked.answer = bad }
        #expect(await run(b).error == .noKey(name: "SOME_KEY", file: ""))
    }
    #expect(server.requests.count == 2, "nothing is sent without a key")
}
