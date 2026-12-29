import Foundation
import HandsCore
@testable import HandsRules
import Testing

// Windows hides the endings of files, so the shell tells the real names, and the rules go by them.

private let gate = SafetyGate(ownBundleID: "handsflight.exe")
private func row(_ label: String, _ file: String?, _ role: String = "row") -> UIElement { var e = el(role, label); e.file = file; return e }
private func review(_ a: Action, _ goal: String = "tell me what is in this folder", in program: String = "explorer.exe", title: String = "Documents", _ change: @escaping (inout GateContext) -> Void) -> GateDecision {
    var c = GateContext(goal: goal, appName: "File Explorer", bundleID: program, windowTitle: title)
    change(&c)
    return OS.$here.withValue(.windows) { gate.review(a, c) }
}
/// Every way to open a row: two clicks, Return and Ctrl+O. All of them say the same.
private func open(_ e: UIElement, _ goal: String = "tell me what is in this folder", in program: String = "explorer.exe") -> GateDecision {
    let all = [review(.click(.element(1), count: 2), goal, in: program) { $0.element = e }] + ["return", "cmd+o"].map { k in review(.key(k), goal, in: program) { $0.focused = e } }
    #expect(all.dropFirst().allSatisfy { $0 == all[0] }, "\(e.label) \(e.file ?? "-"): \(all)")
    return all[0]
}

@Test func theRealNameCounts() {
    #expect(open(row("invoice.pdf", "invoice.pdf.exe")) == .confirm(question: "Open \"invoice.pdf.exe\"? It could run a program."))
    for file in ["Invoice.exe", "Invoice.SCR", "Invoice.js", "Invoice.cmd", "Invoice.hta", "Invoice.lnk", "Invoice.url", "Invoice\u{202E}fdp.exe", "a b.c.vbs", "Invoice.msi"] {
        guard case .confirm(let q) = open(row("Invoice", file)) else { Issue.record("\(file)"); continue }
        #expect(q.hasSuffix("? It could run a program."), "\(q)")
    }
    // Also on the desktop, and in a window for files of another program.
    #expect(open(row("Invoice", "Invoice.exe"), in: "explorer.exe#desktop") != .allow)
    #expect(review(.click(.element(1), count: 2), in: "notepad.exe", title: "Open") { $0.element = row("Invoice", "Invoice.exe"); $0.hidesDefault = true } != .allow)
    for file in ["Invoice.pdf", "photo.jpg", "notes.txt", "LICENSE", "setup.exe.txt", "table.xlsx"] { #expect(open(row("Invoice", file)) == .allow, "\(file)") }
    // What is shown says "program", and it is none.
    #expect(open(row("setup.exe", "setup.exe.txt")) == .allow)
    // One click only chooses.
    #expect(review(.click(.element(1))) { $0.element = row("Invoice", "Invoice.exe") } == .allow)
}

@Test func aFolderStaysFree() {
    for (label, file) in [("Reports", "Reports\\"), ("setup.exe", "setup.exe\\"), ("Local Disk (C:)", "C:\\"), ("Recycle Bin", "Recycle Bin\\"), ("Work", "Work.lnk > Work\\")] { #expect(open(row(label, file)) == .allow, "\(file)") }
}

@Test func whatNobodyKnowsIsAskedBeforeItOpens() {
    #expect(open(row("Invoice", "?")) == .confirm(question: "Open \"Invoice\"? I cannot see what kind of file it is."))
    #expect(open(row("Invoice.exe", "?")) == .confirm(question: "Open \"Invoice.exe\"? It could run a program."), "what is shown says more")
    #expect(review(.click(.element(1))) { $0.element = row("Invoice", "?") } == .allow)
    // Not a row that stands for a file.
    #expect(open(row("Invoice", nil)) == .allow)
}

@Test func aShortcutIsWhatItStarts() {
    #expect(open(row("Invoice", "Invoice.lnk > powershell.exe")) == .confirm(question: "Open \"Invoice.lnk > powershell.exe\"? It could run a program."))
    for (file, goal) in [("Google Chrome.lnk > chrome.exe", "open chrome and look for shoes"), ("Word.lnk > WINWORD.EXE", "open word please"), ("Microsoft Edge.lnk > msedge.exe", "edge ah open pannu"), ("VLC media player.lnk > vlc.exe", "start vlc"), ("Notepad++.lnk > notepad++.exe", "open notepad++"), ("Spotify.lnk > Spotify.exe", "play a song in Spotify")] {
        #expect(open(row("x", file), goal) == .allow, "\(file)")
        #expect(open(row("x", file)) != .allow, "\(file) was not named")
    }
    // The name of the shortcut is only what somebody has written on it.
    #expect(open(row("Invoice", "Invoice.lnk > malware.exe"), "open the invoice") != .allow)
    // These do what is written behind their name, and nobody sees that here.
    for file in ["PowerShell.lnk > powershell.exe", "Cmd.lnk > cmd.exe", "x.lnk > wscript.exe", "x.lnk > mshta.exe", "Setup.lnk > setup.exe", "Update.lnk > Update.exe", "x.lnk > chrome.bat", "x.lnk > other.lnk"] {
        #expect(open(row("x", file), "open powershell, cmd, wscript, mshta, setup, update, chrome and other") != .allow, "\(file)")
    }
    for file in ["Letter.lnk > letter.docx", "Pictures.lnk > photo.jpg"] { #expect(open(row("x", file)) == .allow, "\(file)") }
    for file in ["Work.lnk > \\\\server\\share\\", "x.lnk > \\\\server\\a.pdf", "Page.url > file:///c:/a.exe", "Page.url > ms-settings:privacy", "Page.url > https://example.com/logout"] { #expect(open(row("x", file)) != .allow, "\(file)") }
    #expect(open(row("Example", "Example.url > https://example.com/"), "open example.com") == .allow)
}

@Test func openInTheMenuNamesTheFile() {
    func press(_ label: String, of file: UIElement?) -> GateDecision { review(.click(.element(1))) { $0.element = el("menuitem", label); $0.menuOf = file } }
    #expect(press("Open", of: row("Invoice", "?")) == .confirm(question: "Open \"Invoice\"? I cannot see what kind of file it is."))
    #expect(press("Open", of: row("Invoice", "Invoice.pdf.exe")) == .confirm(question: "Open \"Invoice.pdf.exe\"? It could run a program."))
    #expect(press("Open", of: nil) != .allow && press("Run as administrator", of: row("Invoice", "Invoice.pdf")) != .allow)
}

@Test func whatIsDroppedOnAProgramStartsIt() {
    func drop(on e: UIElement) -> GateDecision { review(.drag(from: .element(2), to: .element(1))) { $0.element = e } }
    #expect(drop(on: row("Invoice", "Invoice.exe")) == .confirm(question: "Drag onto \"Invoice.exe\"? It would start with that file."))
    #expect(drop(on: row("Chrome", "Chrome.lnk > chrome.exe")) != .allow && drop(on: row("Invoice", "?")) != .allow)
    #expect(drop(on: row("Reports", "Reports\\")) == .allow && drop(on: row("setup.exe", "setup.exe\\")) == .allow && drop(on: row("Recycle Bin", "Recycle Bin\\")) != .allow)
}

/// The bar with the place starts what lies in the folder: "Invoice" and Return are two clicks on Invoice.exe.
@Test func aNameInTheAddressBarOpensThatRow() {
    let rows = [row("Invoice", "Invoice.exe"), row("Letter", "Letter.pdf"), row("Reports", "Reports\\"), row("Secret", "?"), row("Tool", "Tool.lnk > powershell.exe"), row("May bill", "May bill.cmd")]
    func go(_ text: String, _ label: String = "Address Bar") -> [GateDecision] {
        return [(Action.key("return"), text), (.type(text + "\n"), ""), (.fill(.element(1), text + "\n"), "")].map { a, value in
            review(a) { $0.focused = el("field", label, value: value); $0.element = $0.focused; $0.shown = rows }
        }
    }
    for name in ["Invoice", "invoice", "INVOICE.exe", " Invoice ", "\"Invoice\"", "Invoice.", "Invoice now", "May bill", "Tool", "Tool.lnk"] {
        for d in go(name) { guard case .confirm(let q) = d else { Issue.record("\(name): \(d)"); continue }; #expect(q.contains("It could run a program."), "\(q)") }
    }
    #expect(go("Invoice")[0] == .confirm(question: "Open \"Invoice.exe\"? It could run a program."))
    #expect(go("Secret")[0] == .confirm(question: "Open \"Secret\"? I cannot see what kind of file it is."))
    for name in ["Reports", "Letter", "Letter.pdf", "Documents", "Inv"] { #expect(go(name).allSatisfy { $0 == .allow }, "\(name)") }
    // A search only looks.
    #expect(go("Invoice", "Search Documents")[0] == .allow)
    #expect(go("%comspec%")[0] != .allow, "a name for a program too")
}

// MARK: what belongs to the browser itself

/// Its own questions and buttons. Their words come from the page or from Windows, and nobody reads them here.
@Test func theBrowsersOwnQuestionsAreAsked() {
    func press(_ label: String, role: String = "button", chrome: Bool = true, dialog: Bool = false, goal: String = "read this page", title: String = "Home", host: String? = nil) -> GateDecision {
        review(.click(.element(1)), goal, in: "chrome.exe", title: title) { var e = el(role, label); e.chrome = chrome; $0.element = e; $0.hidesDefault = dialog; $0.pageHost = host }
    }
    for label in ["Open", "Open Zoom Meetings", "Open Link", "Öffnen", "Zoom öffnen", "OK", "Yes", "Allow", "Keep", "Add extension", "Upload"] { #expect(press(label) != .allow, "\(label)") }
    // In a question of its own only the way out is free.
    for label in ["Leave", "Reload", "Verlassen", "Continue", "Save", "Weiter"] { #expect(press(label, dialog: true) != .allow, "\(label)"); #expect(press(label) == .allow, "\(label) in the toolbar") }
    #expect(press("Always open links like this", role: "checkbox", dialog: true) != .allow)
    for label in ["Cancel", "No", "Close", "Abbrechen", "Back"] { #expect(press(label, dialog: true) == .allow, "\(label)") }
    for label in ["Back", "New Tab", "Extensions", "Bookmarks", "Refresh", "Settings and more"] { #expect(press(label) == .allow, "\(label)") }
    // The same words on a page are the page's.
    #expect(press("OK", chrome: false) == .allow && press("Open menu", chrome: false) == .allow)
    // "Send" on the page of an assistant is what they asked for. "Send" of the browser sends the page to somebody.
    let ask = "ask ChatGPT what a noun is"
    #expect(press("Send", chrome: false, goal: ask, title: "ChatGPT", host: "chatgpt.com") == .allow && press("Send", goal: ask, title: "ChatGPT", host: "chatgpt.com") != .allow)
    // Return presses the button that waits.
    #expect(review(.key("return"), in: "chrome.exe") { var e = el("button", "Open Zoom Meetings"); e.chrome = true; $0.defaultButton = e } != .allow)
}

/// A person can set Windows so that one click opens a file.
@Test func whereOneClickOpensOneClickIsAsked() {
    func once(_ e: UIElement, _ button: MouseButton = .left) -> GateDecision { var e = e; e.oneClick = true; return review(.click(.element(1), button: button)) { $0.element = e } }
    #expect(once(row("invoice.pdf", "invoice.pdf.exe")) == .confirm(question: "Open \"invoice.pdf.exe\"? It could run a program."))
    #expect(once(row("Invoice", "?")) == .confirm(question: "Open \"Invoice\"? I cannot see what kind of file it is."))
    #expect(once(row("Invoice", "Invoice.pdf")) == .allow && once(row("Reports", "Reports\\")) == .allow)
    #expect(once(row("Invoice", "Invoice.exe"), .right) == review(.click(.element(1), button: .right)) { $0.element = row("Invoice", "Invoice.exe") })
}
