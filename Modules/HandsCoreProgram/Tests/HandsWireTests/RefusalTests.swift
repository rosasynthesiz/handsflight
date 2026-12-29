import Foundation
import HandsCore
import HandsMotor
import PretendShell
import Testing
@testable import HandsWire

/// A shell that answers `mayType` with these, one after the other, and then with the last one again.
private func shell(_ answers: [[String: Any]]) -> (poster: WirePoster, asked: Box<Int>, close: () -> Void) {
    let (core, other, toCore, toShell) = pair(), asked = Box(0)
    other.start({ p in
        let n = asked.value
        asked.change { $0 += 1 }
        other.reply(p, answers[min(n, answers.count - 1)])
    }, end: { _ in })
    core.start({ _ in }, end: { _ in })
    return (WirePoster(wire: core), asked, { toCore.close(); toShell.close() })
}

private let slow = "The program in front is not answering. Try again in a moment."

@Test func aBusyMomentIsAskedAboutOnceMore() async {
    let s = shell([["error": slow], [:]])
    defer { s.close() }
    #expect(await s.poster.typingRefused() == nil)
    #expect(s.asked.value == 2)
}

@Test func aProgramThatStaysSilentIsSaidInTheShellsWords() async {
    let s = shell([["error": slow]])
    defer { s.close() }
    #expect(await s.poster.typingRefused() == slow)
    #expect(await s.poster.pressingRefused() == slow)
    #expect(await s.poster.secureInputActive())
    #expect(s.asked.value == 6, "twice for each question, and no more")
}

@Test func aListOfPrivateAppsOfTheWrongKindIsAProblem() {
    for wrong in ["diary.exe" as Any, ["diary.exe", 7] as [Any], ["a": "b"], NSNull(), 3] {
        #expect(Settings(Fields(["privateApps": wrong])).problem?.contains("settings.json") == true, "\(wrong)")
    }
    for right in [Fields(), Fields(["privateApps": [String]()]), Fields(["privateApps": ["diary.exe"]])] {
        #expect(Settings(right).problem == nil)
    }
}

extension ProgramTests {
    @Test func aWrongListOfPrivateAppsStopsTheSession() async throws {
        let s = try BareShell()
        _ = await s.next("hello")
        func seen() async throws -> Bool { try await s.wire.ask("mayLook", ["program": "notepad.exe", "title": "a"], within: 5).fields.isOn("ok") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handsflight-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        s.wire.send("settings", ["folder": folder.path, "privateApps": "diary.exe"])
        func problem() async -> String? { await s.next("state", where: { $0.string("phase") == "failed" })?.fields.string("problem") }
        #expect(await problem()?.contains("private apps") == true, "said at once")
        #expect(try await !seen(), "and nothing is looked at")
        s.wire.send("session", ["on": true])
        #expect(await problem()?.contains("private apps") == true, "no session starts")
        #expect(await s.close() == 0)
    }
}
