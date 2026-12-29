import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import HandsCore

private func map(_ e: [UIElement], app: String = "Chat", title: String = "Priya", complete: Bool = true) -> ScreenMap {
    ScreenMap(seq: 1, time: 0, appName: app, bundleID: app, pid: 1, windowTitle: title, windowFrame: .zero, elements: e, complete: complete, ms: 0)
}
private func el(_ role: String, _ label: String, _ value: String? = nil, enabled: Bool = true, secure: Bool = false) -> UIElement {
    UIElement(id: 0, role: role, label: label, value: value, frame: .zero, enabled: enabled, secure: secure)
}

@Test func changesSayWhatAnActionDid() {
    let before = map([el("field", "Reply", "hi"), el("button", "Send")])
    #expect(before.changes(since: before) == "nothing in the list of controls changed")
    #expect(map([el("field", "Reply", ""), el("button", "Send", enabled: false), el("text", "hi")]).changes(since: before)
            == "\"Reply\" is now empty; \"Send\" can no longer be used; new: \"hi\"")
    #expect(map([el("field", "Reply", "hi")]).changes(since: before) == "gone: \"Send\"")
    #expect(map([], app: "Mail").changes(since: before) == "now in \"Mail\"")
    #expect(map([el("tab", "Privacy", "1")]).changes(since: map([el("tab", "Privacy", "0")])) == "\"Privacy\" is now on")
}

@Test func changesNeverTellSecretsOrGuessFromAHalfReadScreen() {
    let secret = map([el("field", "Password", "a", secure: true)])
    #expect(!map([el("field", "Password", "hunter2", secure: true)]).changes(since: secret).contains("hunter2"))
    let full = map([el("button", "A"), el("button", "B")])
    #expect(map([el("button", "A")], complete: false).changes(since: full) == "nothing in the list of controls changed")
    let rows = map((0..<30).map { el("row", "Row \($0)\n\"x\"") })
    let s = rows.changes(since: map([]))
    #expect(s.hasPrefix("new: \"Row 0 'x'\"") && s.hasSuffix("and 26 more") && s.count < 120)
}
