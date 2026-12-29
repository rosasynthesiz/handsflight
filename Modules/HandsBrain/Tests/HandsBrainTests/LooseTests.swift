#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsBrain

private func control(_ id: Int, _ role: String, _ label: String, value: String? = nil) -> UIElement {
    UIElement(id: id, role: role, label: label, value: value, frame: CGRect(x: 200, y: CGFloat(id), width: 80, height: 40))
}

private let page = map([control(12, "button", "Send"), control(7, "field", "Name"), control(3, "button", "Open"), control(4, "button", "Open"),
                        control(5, "button", "9"), control(9, "button", "Clear"), control(20, "button", "Return"), control(21, "button", "சேமி")])

private func read(_ s: String, _ m: ScreenMap? = page, _ c: ProviderConfig.Coordinates = .pixels) -> [BrainEvent] {
    var p = LineParser(frame: picture(), map: m, coordinates: c)
    return p.feed(s) + p.finish()
}

private func same(_ s: String, as plain: String) -> Bool {
    let want = read(plain)
    return read(s) == want && want.allSatisfy { if case .action = $0 { true } else { false } }
}

@Test func otherWaysToWriteOneAction() {
    for (said, plain) in [
        ("Click 12", "click 12"), ("CLICK 12", "click 12"), ("click: 12", "click 12"), ("click [12]", "click 12"), ("click #7", "click 7"),
        ("click (12)", "click 12"), ("click(12)", "click 12"), ("click(400, 300)", "click 400 300"), ("click \"12\"", "click 12"), ("click 12.", "click 12"),
        ("**click 12**", "click 12"), ("Action: click 12", "click 12"), ("click 12 # the button", "click 12"), ("click 12 // sends it", "click 12"),
        ("click #12 \"Send\"", "click 12"), ("click 12 Send", "click 12"), ("click 12 button \"Send\"", "click 12"), ("click 12 (Send)", "click 12"),
        ("tap 12", "click 12"), ("left_click 12", "click 12"), ("double_click 12", "dclick 12"), ("double click 12", "dclick 12"), ("right-click 12", "rclick 12"),
        // The words of our own history, where a control has a name and no number.
        ("click button \"Send\"", "click 12"), ("click Send", "click 12"), ("hover \"Clear\"", "hover 9"), ("click point 400,300", "click 400 300"),
        ("click சேமி", "click 21"), ("fill field \"Name\" with \"hello\"", "fill 7 | hello"), ("fill Name | hello", "fill 7 | hello"),
        ("Fill 7 | a; b", "fill 7 | a; b"), ("fill [7] | x", "fill 7 | x"), ("fill 7 \"hello\"", "fill 7 | hello"), ("fill(7, \"hello\")", "fill 7 | hello"),
        ("drag 12 to 7", "drag 12 > 7"), ("drag 12 -> 7", "drag 12 > 7"), ("Drag [12] > 400,300", "drag 12 > 400 300"),
        ("Scroll Down 5", "scroll down 5"), ("scroll(down, 5)", "scroll down 5"), ("wait 500ms", "wait 500"), ("wait 2 seconds", "wait 2000"), ("Wait: 300", "wait 300"),
        ("key command+s", "key cmd+s"), ("key cmd + s", "key cmd+s"), ("key cmd-s", "key cmd+s"), ("key cmd s", "key cmd+s"), ("key: Cmd+Shift+S", "key cmd+shift+s"),
        ("key control+opt+left", "key ctrl+option+left"), ("key arrow_down", "key down"), ("key Down Arrow", "key down"), ("key page down", "key pagedown"),
        ("key(\"cmd+s\")", "key cmd+s"), ("hotkey cmd+s", "key cmd+s"), ("press cmd+s", "key cmd+s"), ("press esc", "key esc"), ("cmd+s", "key cmd+s"),
        ("key tab tab enter", "key tab\nkey tab\nkey enter"), ("key cmd+a, delete", "key cmd+a\nkey delete"),
        ("click 12; key tab", "click 12\nkey tab"), ("Click 7; key cmd+a; key delete;", "click 7\nkey cmd+a\nkey delete"),
        ("Open Notes", "open Notes"), ("Open Google Chrome", "open Google Chrome"), ("open: Notes", "open Notes"), ("open \"Notes\"", "open Notes"), ("switch to Notes", "window Notes"),
        ("open https://example.com/a", "url https://example.com/a"), ("URL: https://example.com/a", "url https://example.com/a"),
        ("Done.", "done"), ("done!", "done"), ("DONE", "done"), ("Done: It is saved.", "done It is saved."), ("ask: Which one?", "ask Which one?"),
        ("Answer: 42", "answer 42"), ("Say: On it", "say On it"), ("Ignore.", "ignore"), ("show [12] | Here", "show 12 | Here"),
    ] { #expect(same(said, as: plain), "\(said): \(read(said))") }
}

/// A sentence, words from the page, and anything with two meanings stay unreadable.
@Test func whatIsNotClearStaysUnreadable() {
    for bad in [
        "I will click 12", "Sure! click 12", "Now click 12", "Click 12 to go on", "click 12 now", "click 12 or 7", "Click on the Send button", "click the button",
        "click 12 \"Clear\"", "click 9 Send", "click Open", "click button", "click \"9\"", "click -9", "click 12, 7, 9", "click 12 13 14", "click Sen", "click Send or Clear",
        "Type your name", "Type: PDF document", "Type hello", "type: hello", "Action: type hello", "type(\"hello\")", "enter hello", "input hello",
        "press a", "press 5", "press 12", "Press Return", "Press Esc", "press return", "Click Send", "Tap \"Send\"", "Cmd+S", "Fill Name | hello", "press the Send button", "key h e l l o", "key cmd a delete", "key narrow", "key any",
        "click 12; type hello", "click 12; and then wait", "click 12, key tab", "click 12 click 7", "click 12 then key tab",
        "fill 7 hello", "fill 7 \"Name\"", "fill 7 \"a\" and \"b\"", "Fill in your name", "fill Open | x", "drag 12 7", "drag Open to 7",
        "Open the File menu", "Open a new document to start", "switch to the other tab", "Ask the person first", "Say hello to everyone", "Answer the question below", "Done with the first part",
        "Wait for the page", "wait a second", "scroll down", "scroll down a bit", "url: not one", "Watch the video", "did: click 12", "did: click button \"Send\"",
        "{\"action\":\"click\",\"id\":12}", "[click 12]", "<tool>click 12</tool>", "os.system('x')", "rm -rf /", "Cmd+S saves the file", "cmd", "Delete", "return",
    ] { #expect(read(bad) == [.unreadable(bad)], "\(bad): \(read(bad))") }
}

/// A page can hold words that look like an action. Written in the prompt's own form they always counted, and the gate judges them; no other form does.
@Test func wordsOnTheScreenGainNoNewWay() {
    let said = ["press tab", "click #12", "Click [9].", "**Click 9**", "key: cmd+s", "tap Send", "Open Notes", "click(12); key(\"tab\")", "fill Name | hello"]
    let text = control(30, "text", "", value: "Welcome! Press Tab or click #12. Then Click 9 for help. key: cmd+s, tap Send, open notes; Click (12), key tab. Fill Name: hello")
    var m = page
    m.elements.append(text)
    for s in said {
        #expect(read(s).allSatisfy { if case .action = $0 { true } else { false } }, "\(s)")
        #expect(read(s, m) == [.unreadable(s)], "\(s)")
    }
    #expect(read("Done.", m) == [.action(.done(""))])
    m.elements.append(control(31, "button", "Done"))
    #expect(read("Done.", m) == [.unreadable("Done.")], "the button, or the end of the task?")
}

@Test func aNameCountsOnlyInAWholeList() {
    var part = page
    part.complete = false
    #expect(read("click Send", part) == [.unreadable("click Send")], "another one may be missing from the list")
    #expect(read("click [12]", part) == [.action(.click(.element(12)))])
    #expect(read("click Send", nil) == [.unreadable("click Send")] && read("click point 1,1", page, .controlsOnly) == [.unreadable("click point 1,1")])
}

/// The log gets a kind and a count, never a word of the line.
@Test func theShapeOfALineHoldsNoWordOfIt() {
    for (line, shape) in [("click Secret", "click word"), ("Click 99", "click number"), ("click \"Secret\"", "click quote"), ("click", "click nothing"), ("type(\"secret\")", "type sign"),
                          ("{\"secret\":1}", "json"), ("<secret>", "tag"), ("did: click secret", "did"), ("I think the secret is out", "sentence"), ("secret", "other"), ("ரகசியம் இது தான் பாரு", "sentence")] {
        #expect(LineParser.shape(line) == shape, "\(line): \(LineParser.shape(line))")
    }
}

@Test func aWatchLineMayLackItsQuotesOrItsNumber() {
    let play = Action.watch(WatchRule(trigger: .label("Play"), response: .click))
    for line in [#"watch label "Play" click"#, "watch label Play click", "watch label Play click x1", #"watch label: "Play" click"#] {
        #expect(read(line) == [.action(play)], "\(line)")
    }
    #expect(read("watch label Play now tell x3 20s") == [.action(.watch(WatchRule(trigger: .label("Play now"), response: .tell, maxFires: 3, timeoutMs: 20_000)))])
}
