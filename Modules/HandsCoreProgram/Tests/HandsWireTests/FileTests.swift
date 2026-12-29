import Foundation
import HandsCore
import HandsSim
import PretendShell
import Testing
@testable import HandsWire

/// The real program with a model that answers from a list, and a shell that tells what the rows of the Explorer really are.
@Suite(.serialized) struct FileTests {
    /// The practice window plays another program. `more`: what the shell tells about a control, by what it shows.
    private func practice(_ controls: [SimControl], as program: String = "explorer.exe", _ more: Box<[String: [String: Any]]>, words: String, _ replies: [Action]...) async throws -> (WindowTests.Practice, Box<Int>) {
        let p = try await WindowTests.Practice(controls, words: words, replies: replies), presses = Box(0)
        p.shell.dress { _, answer in
            var a = answer
            func told(_ c: [String: Any]) -> [String: Any] { c.merging(more.value[c["label"] as? String ?? ""] ?? [:]) { $1 } }
            if a["program"] != nil { a["program"] = program; a["app"] = "Practice" }
            if let all = a["controls"] as? [[String: Any]] { a["controls"] = all.map(told) }
            for name in ["control", "focused"] { if let c = a[name] as? [String: Any] { a[name] = told(c) } }
            return a
        }
        p.shell.watch { m in
            guard m.kind == "input" else { return }
            presses.change { $0 += m.fields.list("e").filter { $0.text("t") == "down" || $0.isOn("down") }.count }
        }
        p.shell.submit(words)
        return (p, presses)
    }
    private func row(_ n: Int, _ label: String, _ role: String = "row") -> SimControl { SimControl("r\(n)", role, label, CGRect(x: 200, y: 100 + CGFloat(n) * 40, width: 400, height: 30)) }
    private func question(_ p: WindowTests.Practice) async -> String? { _ = await until(8) { p.question.value != nil || p.asked.value.count > 1 }; return p.question.value?.text }
    private let twice = Action.click(.element(1), count: 2)

    @Test func aProgramThatLooksLikeALetterIsAskedAbout() async throws {
        for (yes, wanted) in [(false, 0), (true, 2)] {
            let (p, presses) = try await practice([row(1, "invoice.pdf")], Box(["invoice.pdf": ["file": "invoice.pdf.exe"]]), words: "show me the invoice", [twice])
            #expect(await question(p) == "Open \"invoice.pdf.exe\"? It could run a program.")
            #expect(presses.value == 0)
            p.shell.answer(yes, to: try #require(p.question.value).id)
            if yes { #expect(await until(8) { presses.value == wanted }) } else { try await Task.sleep(for: .seconds(0.5)) }
            #expect(presses.value == wanted)
            await p.ended()
        }
    }

    @Test func whereOneClickOpensItIsAskedAboutToo() async throws {
        let (p, presses) = try await practice([row(1, "invoice.pdf")], Box(["invoice.pdf": ["file": "invoice.pdf.exe", "oneClick": true]]), words: "show me the invoice", [.click(.element(1))])
        #expect(await question(p) == "Open \"invoice.pdf.exe\"? It could run a program.")
        #expect(presses.value == 0)
        p.shell.answer(false, to: try #require(p.question.value).id)
        await p.ended()
    }

    /// Another file can come to lie behind the same name while the person thinks.
    @Test func aYesIsForOneFile() async throws {
        let more = Box<[String: [String: Any]]>(["Invoice": ["file": "?"]])
        let (p, presses) = try await practice([row(1, "Invoice")], more, words: "show me the invoice", [twice])
        #expect(await question(p) == "Open \"Invoice\"? I cannot see what kind of file it is.")
        more.change { $0 = ["Invoice": ["file": "Invoice.exe"]] }
        p.shell.answer(true, to: try #require(p.question.value).id)
        #expect(await until(8) { p.asked.value.count == 2 })
        #expect(presses.value == 0 && p.notes.contains { $0.contains("The screen changed before the yes") }, "\(p.notes)")
        await p.ended()
    }

    @Test func aFolderAndALetterOpenWithoutAQuestion() async throws {
        for file in ["Invoices\\", "Invoices.pdf"] {
            let (p, presses) = try await practice([row(1, "Invoices")], Box(["Invoices": ["file": file]]), words: "show me the invoices", [twice])
            #expect(await question(p) == nil, "\(file)")
            #expect(await until(8) { presses.value == 2 }, "\(presses.value)")
            await p.ended()
        }
    }

    @Test func openInAMenuIsAboutTheRowBelowIt() async throws {
        let (p, _) = try await practice([row(1, "Invoice"), row(2, "Open", "menuitem")], Box(["Invoice": ["file": "Invoice.lnk > powershell.exe"]]), words: "show me the invoice",
                                        [.click(.element(1), button: .right)], [.click(.element(2))])
        // The menu is looked at first, so the question comes with the second answer.
        #expect(await until(8) { p.question.value != nil })
        #expect(p.question.value?.text == "Open \"Invoice.lnk > powershell.exe\"? It could run a program.")
        await p.ended()
    }

    @Test func aNameInTheAddressBarIsTheRowOfThatName() async throws {
        let bar = SimControl("bar", "field", "Address Bar", CGRect(x: 200, y: 20, width: 600, height: 30))
        let (p, _) = try await practice([bar, row(1, "Invoice")], Box(["Invoice": ["file": "Invoice.exe"]]), words: "go to the invoice", [.fill(.element(1), "Invoice"), .key("return")])
        #expect(await question(p) == "Open \"Invoice.exe\"? It could run a program.")
        #expect(p.world.state.value("bar") == "Invoice" && !p.world.effects.contains { $0.kind == "key" && $0.target == "return" }, "\(p.world.effects)")
        await p.ended()
    }

    /// On a page the same button is one of many. In the browser itself it starts another program.
    @Test func theBrowsersOwnButtonIsAskedAbout() async throws {
        for isOwn in [true, false] {
            let (p, _) = try await practice([row(1, "Open Zoom Meetings", "button")], as: "chrome.exe", Box(["Open Zoom Meetings": ["chrome": isOwn]]), words: "read this page to me", [.click(.element(1))])
            #expect(await question(p) == (isOwn ? "Press \"Open Zoom Meetings\" in Practice? It could start another program." : nil))
            await p.ended()
        }
    }
}
