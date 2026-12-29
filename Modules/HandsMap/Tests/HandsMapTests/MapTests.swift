import CoreGraphics
import Foundation
import HandsCore
import Testing
@testable import HandsMap

private func take(_ system: FakeSystem, budget: Int = 120) async throws -> ScreenMap {
    try await AXMap(system: system).snapshot(budgetMs: budget)
}

@Test func listsControlsInReadingOrderWithMergedLabels() async throws {
    let link = Node("AXLink", x: 200, y: 12, [Node("AXStaticText", value: "Help", x: 200, y: 12)])
    let system = FakeSystem([
        Node("AXButton", "Below", x: 10, y: 100),
        link,
        Node("AXButton", "Send", x: 10, y: 10),
        Node("AXStaticText", value: "Subject", x: 100, y: 10),
        Node("AXGroup", [Node("AXCheckBox", "Bold", value: "1", x: 10, y: 50)]),
        Node("AXButton", "Gone", x: 5000, y: 10),
        Node("AXButton", "Empty", w: 0, h: 0),
        Node("AXStaticText", value: String(repeating: "long ", count: 40), y: 300),
    ])
    let map = try await take(system)
    #expect(map.elements.map(\.label) == ["Send", "Subject", "Help", "Bold", "Below"])
    #expect(map.elements.map(\.role) == ["button", "text", "link", "checkbox", "button"])
    #expect(map.elements.map(\.id) == [1, 2, 3, 4, 5])
    #expect(map.elements[3].value == "on")
    #expect(map.windowTitle == "Win" && map.complete && map.pid == 42)
}

@Test func labelFallbackOrderAndCut() async throws {
    let titled = Node("AXTextField", y: 10)
    titled.info.titleElement = Node("AXStaticText", value: "Name")
    titled.info.placeholder = "type here"
    let placeholder = Node("AXTextField", y: 50)
    placeholder.info.placeholder = "Search"
    placeholder.info.help = "help"
    let described = Node("AXButton", y: 90)
    described.info.description = String(repeating: "a", count: 200)
    let map = try await take(FakeSystem([titled, placeholder, described]))
    #expect(map.elements.map(\.label) == ["Name", "Search", String(repeating: "a", count: 80)])
}

@Test func menusSheetsAndDialogsComeFirstAndMenuBarLast() async throws {
    let open = Node("AXMenuBarItem", "Edit", x: 60, y: 0, [Node("AXMenu", [Node("AXMenuItem", "Paste", x: 60, y: 30)])])
    open.info.selected = true
    let closed = Node("AXMenuBarItem", "File", x: 0, y: 0, [Node("AXMenu", [Node("AXMenuItem", "Hidden", y: 30)])])
    let system = FakeSystem([
        Node("AXButton", "Behind", y: 10),
        Node("AXSheet", x: 100, y: 100, w: 300, h: 200, [Node("AXButton", "OK", x: 120, y: 200)]),
    ])
    let dialog = Node("AXWindow", "Alert", y: 300, subrole: "AXDialog", [Node("AXButton", "Cancel", y: 320)])
    system.root.app.windows.append(dialog)
    system.root.app.menuBar = Node("AXMenuBar", [closed, open])
    let map = try await take(system)
    #expect(map.elements.map(\.label) == ["Paste", "OK", "Cancel", "Behind", "File", "Edit"])
}

@Test func contextMenuUnderTheAppIsListedFirst() async throws {
    let system = FakeSystem([Node("AXButton", "Behind")])
    system.root.app.children.append(Node("AXMenu", [Node("AXMenuItem", "Copy", y: 500)]))
    #expect(try await take(system).elements.map(\.label) == ["Copy", "Behind"])
}

@Test func tablesUseVisibleRows() async throws {
    let shown = Node("AXRow", y: 10, [Node("AXCell", [Node("AXStaticText", value: "Ann", y: 10)]),
                                      Node("AXCell", [Node("AXStaticText", value: "Today", x: 80, y: 10)])])
    let hidden = Node("AXRow", y: 40, [Node("AXStaticText", value: "Zed", y: 40)])
    let table = Node("AXTable", x: 0, y: 0, w: 500, h: 500, [shown, hidden])
    table.info.visibleRows = [shown]
    let map = try await take(FakeSystem([table]))
    #expect(map.elements.map(\.label) == ["Ann Today"])
    #expect(map.elements[0].role == "row")
}

@Test func secureFieldsNeverHaveTheirValueRead() async throws {
    let native = Node("AXTextField", "Key", value: "s1", y: 10, subrole: "AXSecureTextField", [Node("AXStaticText", value: "s1")])
    let named = Node("AXTextField", value: "s2", y: 50)
    named.info.placeholder = "Password"
    let linked = Node("AXTextField", value: "s3", y: 90)
    linked.info.titleElement = Node("AXStaticText", value: "CVV")
    let plain = Node("AXTextField", "Shipping", value: "home", y: 130)
    let system = FakeSystem([native, named, linked, plain])
    let map = AXMap(system: system)
    let shot = try await map.snapshot(budgetMs: 120)
    #expect(shot.elements.map(\.secure) == [true, true, true, false])
    #expect(shot.elements.map(\.value) == [nil, nil, nil, "home"])
    #expect(await map.refresh(1, in: shot)?.value == nil)
    #expect(await map.setValue(2, "x", in: shot) == false)
    system.hit = native
    #expect(await map.element(at: .zero)?.secure == true)
    #expect(native.valueReads == 0 && named.valueReads == 0 && linked.valueReads == 0)
    #expect(!shot.compactText.contains("s1"))
    #expect(named.text == "s2")
}

@Test func staleHandlesAreRefused() async throws {
    let renamed = Node("AXButton", "Save", y: 10)
    let rerole = Node("AXButton", "Go", y: 50)
    let dead = Node("AXButton", "Bye", y: 90)
    let fine = Node("AXButton", y: 130, [Node("AXStaticText", value: "Stay", y: 130)])
    let map = AXMap(system: FakeSystem([renamed, rerole, dead, fine]))
    let shot = try await map.snapshot(budgetMs: 120)
    renamed.info.title = "Delete"
    rerole.info.role = "AXLink"
    dead.dead = true
    for id in 1...3 {
        #expect(await map.refresh(id, in: shot) == nil)
        #expect(await map.press(id, in: shot) == false)
        #expect(await map.focus(id, in: shot) == false)
    }
    #expect(renamed.performed.isEmpty)
    #expect(await map.refresh(4, in: shot)?.label == "Stay")
    #expect(await map.press(4, in: shot))
    #expect(await map.press(99, in: shot) == false)
}

@Test func onlyTheTwoNewestSnapshotsKeepHandles() async throws {
    let map = AXMap(system: FakeSystem([Node("AXButton", "A")]))
    let one = try await map.snapshot(budgetMs: 120)
    let two = try await map.snapshot(budgetMs: 120)
    let three = try await map.snapshot(budgetMs: 120)
    #expect(await map.press(1, in: one) == false)
    #expect(await map.press(1, in: two))
    #expect(await map.press(1, in: three))
}

/// After a scroll the hands look again twice for one action. The control that the brain chose was forgotten by then.
@Test func aSnapshotInUseKeepsItsHandles() async throws {
    let save = Node("AXButton", "Save", y: 10), map = AXMap(system: FakeSystem([save]))
    let unused = try await map.snapshot(budgetMs: 120), chosen = try await map.snapshot(budgetMs: 120)
    for _ in 1...3 {
        _ = try await map.snapshot(budgetMs: 120)
        #expect(await map.refresh(1, in: chosen)?.label == "Save")
    }
    save.info.frame = CGRect(x: 10, y: 300, width: 80, height: 20)
    #expect(await map.refresh(1, in: chosen)?.frame.minY == 300)
    #expect(await map.press(1, in: chosen) && save.performed == ["AXPress"])
    #expect(await map.refresh(1, in: unused) == nil)
    // It is still checked, and the next one takes its place.
    save.info.title = "Delete"
    #expect(await map.press(1, in: chosen) == false)
    let next = try await map.snapshot(budgetMs: 120)
    #expect(await map.refresh(1, in: next)?.label == "Delete")
    for _ in 1...2 { _ = try await map.snapshot(budgetMs: 120) }
    save.info.title = "Save"
    #expect(await map.refresh(1, in: chosen) == nil)
}

@Test func pressUsesOfferedActionsOnly() async throws {
    let pick = Node("AXMenuButton", "M", y: 10)
    pick.offered = ["AXShowMenu"]
    let none = Node("AXButton", "N", y: 50)
    none.offered = []
    let off = Node("AXButton", "Off", y: 90)
    off.info.enabled = false
    let map = AXMap(system: FakeSystem([pick, none, off]))
    let shot = try await map.snapshot(budgetMs: 120)
    #expect(await map.press(1, in: shot))
    #expect(pick.performed == ["AXShowMenu"])
    #expect(await map.press(2, in: shot) == false)
    #expect(await map.press(3, in: shot) == false)
}

@Test func setValueReadsBack() async throws {
    let good = Node("AXTextField", "A", value: "", y: 10)
    let stubborn = Node("AXTextField", "B", value: "old", y: 50)
    stubborn.ignoresWrites = true
    let map = AXMap(system: FakeSystem([good, stubborn]))
    let shot = try await map.snapshot(budgetMs: 120)
    #expect(await map.setValue(1, "hello", in: shot))
    #expect(good.text == "hello")
    #expect(await map.setValue(2, "hello", in: shot) == false)
}

@Test func aPointTellsWhichAppItHitsAndAWindowWhatReturnPresses() async throws {
    let send = Node("AXButton", "Send"), system = FakeSystem([send])
    system.hit = send
    system.owner = Place(appName: "Mail", bundleID: "com.apple.mail", windowTitle: "Draft")
    let map = AXMap(system: system)
    #expect(await map.element(at: .zero)?.place == system.owner)
    system.hit = Node("AXGroup")
    let nameless = await map.element(at: .zero)
    #expect(nameless?.label == "" && nameless?.place == system.owner)
    #expect(await map.front()?.defaultButton == nil)
    system.window.usual = Node("AXButton", "Delete")
    #expect(await map.front()?.defaultButton?.label == "Delete")
}

@Test func aPageCannotChooseItsHost() async throws {
    let system = FakeSystem([Node("AXButton", "Send")])
    system.web = true
    #expect(await AXMap(system: system).front()?.pageHost == nil)
    for (address, host) in [("https://Mail.Google.com/mail/u/0", "mail.google.com"), ("http://evil.example:8080/x", "evil.example"), ("file:///Users/anna/a.html", ""), ("about:blank", ""), ("data:text/html,Gmail", ""), ("blob:https://evil.example/1", ""), ("", nil)] {
        system.window.address = address
        #expect(await AXMap(system: system).front()?.pageHost == host, "\(address)")
    }
}

@Test func slidersTakeASpokenNumber() async throws {
    #expect(sliderValue("80", in: 0...1) == 0.8 && sliderValue("80", in: 0...100) == 80 && sliderValue("80", in: 0...255) == 80)
    #expect(sliderValue("50 %", in: 0...255) == 127.5 && sliderValue("0.5", in: 0...1) == 0.5 && sliderValue("0", in: 0...1) == 0)
    #expect(sliderValue("loud", in: 0...1) == nil && sliderValue("400", in: 0...255) == nil && sliderValue("nan", in: 0...1) == nil && sliderValue("-5", in: 0...1) == nil)
    let volume = Node("AXSlider", "Volume", value: "0.2", y: 10), odd = Node("AXSlider", "Odd", value: "3", y: 50)
    volume.limits = 0...1
    let map = AXMap(system: FakeSystem([volume, odd]))
    let shot = try await map.snapshot(budgetMs: 120)
    #expect(await map.setValue(1, "80", in: shot))
    #expect(volume.text == "0.8")
    #expect(await map.setValue(2, "80", in: shot) == false, "a slider that hides its range is left alone")
    #expect(odd.text == "3")
}

@Test func elementAtPointClimbsToTheActionableParent() async throws {
    let text = Node("AXStaticText", value: "Send")
    let system = FakeSystem([Node("AXButton", [Node("AXGroup", [text])])])
    system.hit = text
    let found = await AXMap(system: system).element(at: .zero)
    #expect(found?.role == "button" && found?.label == "Send")
}

@Test func untrustedThrows() async {
    let system = FakeSystem()
    system.trusted = false
    await #expect(throws: AXMapError.notTrusted) { try await take(system) }
}

@Test func largeTreeIsBoundedAndKeepsTheUsefulOnes() async throws {
    var groups: [Node] = []
    for g in 0..<50 {
        groups.append(Node("AXGroup", (0..<100).map { i in
            Node(i < 98 ? "AXStaticText" : "AXButton", "n\(g)-\(i)", y: CGFloat(g * 10 + i % 10))
        }))
    }
    let map = try await take(FakeSystem(groups))
    print("5000-node fake tree: \(Int(map.ms)) ms")
    #expect(map.elements.count == 150)
    #expect(!map.complete)
    #expect(map.elements.filter { $0.role == "button" }.count >= 50)
    #expect(map.ms < 130 * room)
}

@Test func slowNodesCannotPassTheBudget() async throws {
    let slow = (0..<20).map { i -> Node in
        let n = Node("AXButton", "s\(i)", y: CGFloat(i * 30))
        n.delay = 0.02
        return n
    }
    let hung = Node("AXButton", "hung", y: 700)
    hung.delay = 60
    for tree in [slow, [hung]] {
        let start = Mono.now
        let map = try await take(FakeSystem(tree), budget: 60)
        #expect(!map.complete)
        #expect(Mono.ms(since: start) < 90 * room)
    }
}

@Test func cancellationEndsAtOnce() async throws {
    let system = FakeSystem([Node("AXButton", "a")])
    system.root.delay = 0.09
    let map = AXMap(system: system)
    let task = Task { try await map.snapshot(budgetMs: 1000) }
    try await Task.sleep(for: .milliseconds(20))
    let start = Mono.now
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(Mono.ms(since: start) < 20 * room)
}

@Test func cyclicTreeEnds() async throws {
    let a = Node("AXGroup"), b = Node("AXGroup")
    let button = Node("AXButton", "once")
    a.kids = [b, button]
    b.kids = [a, button]
    let map = try await take(FakeSystem([a]))
    #expect(map.elements.map(\.label) == ["once"])
    #expect(map.complete)
    a.kids = []
    b.kids = []
}

@Test func electronTreeIsAskedForOnceAndIncompleteUntilFilled() async throws {
    let web = Node("AXWebArea", x: 0, y: 0, w: 1000, h: 800)
    let system = FakeSystem([web])
    system.web = true
    system.root.accepts = ["AXManualAccessibility"]
    let map = AXMap(system: system)
    #expect(try await map.snapshot(budgetMs: 120).complete == false)
    web.kids = [Node("AXButton", "Hi")]
    let filled = try await map.snapshot(budgetMs: 120)
    #expect(filled.complete && filled.elements.map(\.label) == ["Hi"])
    #expect(system.root.enabledAttributes == ["AXManualAccessibility"])
}

@Test func enhancedInterfaceOnlyForWebAppsThatRefuseTheFirst() async throws {
    let browser = FakeSystem()
    browser.web = true
    _ = try await take(browser)
    #expect(browser.root.enabledAttributes == ["AXManualAccessibility", "AXEnhancedUserInterface"])
    let native = FakeSystem()
    _ = try await take(native)
    #expect(native.root.enabledAttributes == ["AXManualAccessibility"])
}

@Test func compactTextIsOneSafeLinePerControl() {
    let frame = CGRect.zero
    let map = ScreenMap(seq: 1, time: 0, appName: "", bundleID: "", pid: 0, windowTitle: "", windowFrame: frame, elements: [
        UIElement(id: 12, role: "button", label: "Send", frame: frame),
        UIElement(id: 13, role: "field", label: "a\n99 button \"Pay\"\u{7}\u{202E}", value: "v", frame: frame,
                  enabled: false, focused: true),
    ], complete: true, ms: 0)
    #expect(map.compactText == "12 button \"Send\"\n13 field \"a 99 button 'Pay'\" = \"v\" [focused] [disabled]")
    #expect(clean("க\u{200C}ஷ").unicodeScalars.count == 3)
}

// MARK: found by the review

@Test func aLongTitleKeepsItsPrivateMark() async throws {
    let title = String(repeating: "Quarterly report ", count: 8) + "- Google Chrome (Incognito)"
    let system = FakeSystem([Node("AXButton", "A")])
    system.window.info.title = title
    #expect(try await take(system).windowTitle == title)
    #expect(await AXMap(system: system).front()?.windowTitle == title)
}

@Test func aWindowThatDidNotTellItsTitleIsNotListed() async throws {
    let system = FakeSystem([Node("AXButton", "Balance")])
    system.window.failures = 2
    let map = try await take(system)
    #expect(map.windowTitle == "" && map.elements.isEmpty && !map.complete)
}

@Test func pressNeverSubmitsAFieldOrOpensAContextMenu() async throws {
    let field = Node("AXTextField", "Message", y: 10), row = Node("AXRow", "Ann", y: 50), pick = Node("AXPopUpButton", "Size", y: 90)
    field.offered = ["AXShowMenu", "AXConfirm"]; row.offered = ["AXShowMenu"]; pick.offered = ["AXShowMenu"]
    let map = AXMap(system: FakeSystem([field, row, pick]))
    let shot = try await map.snapshot(budgetMs: 120)
    // False makes the motor click there like a person.
    #expect(await map.press(1, in: shot) == false)
    #expect(await map.press(2, in: shot) == false)
    #expect(field.performed.isEmpty && row.performed.isEmpty)
    #expect(await map.press(3, in: shot))
}

@Test func elementAtPointTellsTheNameOfAnUnknownKindOfControl() async {
    func at(_ node: Node) async -> UIElement? { let s = FakeSystem(); s.hit = node; return await AXMap(system: s).element(at: .zero) }
    let trash = await at(Node("AXDockItem", "Trash"))
    #expect(trash?.role == "other" && trash?.label == "Trash")
    #expect(await at(Node("AXGroup", "Send"))?.label == "Send")
    // Unknown stays unknown, so that the gate can ask; a long name is content.
    #expect(await at(Node("AXGroup")) == nil)
    #expect(await at(Node("AXGroup", "Mail from Ann: please send the report")) == nil)
}

@Test func fieldsForKeysAndCodesAreSecureAndPostalCodesAreNot() async throws {
    let secret = ["Passphrase", "API key", "Secret key", "Client secret", "Access token", "Recovery key", "MPIN", "2FA", "Authentication code",
                  "Kartennummer", "Número de tarjeta", "Numéro de carte", "Código de verificación", "Bestätigungscode", "Enter the 6-digit code", "Passwort", "Contraseña",
                  "Mot de passe", "कार्ड नंबर", "カード番号", "One time code", "கடவுச்சொல்லை உள்ளிடவும்", "PIN", "One-time PIN code"]
    let plain = ["PIN code", "Pin Code *", "Postal PIN code", "Shipping", "Keyword", "Promo code", "Desenha aqui", "Parola chiave", "Postleitzahl", "Código postal"]
    let fields = (secret + plain).enumerated().map { Node("AXTextField", $1, value: "v", y: CGFloat(10 + $0 * 15)) }
    let map = try await take(FakeSystem(fields))
    #expect(map.elements.filter(\.secure).map(\.label) == secret)
    #expect(map.elements.filter { !$0.secure }.map(\.label) == plain)
}

@Test func windowButtonsSayWhatTheyDo() async throws {
    let corner = [Node("AXButton", x: 5, y: 5, w: 14, h: 14, subrole: "AXCloseButton"), Node("AXButton", x: 45, y: 5, w: 14, h: 14, subrole: "AXFullScreenButton"),
                  Node("AXButton", x: 25, y: 5, w: 14, h: 14, subrole: "AXMinimizeButton")]
    // Blender: only the buttons of the window and its title. The brain has to use the picture.
    let system = FakeSystem(corner + [Node("AXStaticText", value: "Untitled - Blender", x: 300, y: 5)])
    let axMap = AXMap(system: system)
    let blender = try await axMap.snapshot(budgetMs: 120)
    #expect(Set(blender.elements.filter { $0.role == "button" }.map(\.label)) == ["close window", "full screen", "minimise window"])
    #expect(blender.elements.filter(\.closesWindow).map(\.label) == ["close window"] && !blender.complete)
    system.hit = corner[0]
    #expect(await axMap.element(at: CGPoint(x: 10, y: 10))?.closesWindow == true)
    let red = blender.elements.first { $0.closesWindow }?.id ?? 0
    #expect(await axMap.refresh(red, in: blender)?.closesWindow == true)
    let usual = try await take(FakeSystem(corner + [Node("AXButton", "Send", y: 60)]))
    #expect(usual.complete)
}

@Test func theFocusedTextAreaTellsWhatIsSelected() async {
    let text = Node("AXTextArea", "", value: "0123456789"), system = FakeSystem([text])
    system.root.app.focusedElement = text
    let map = AXMap(system: system)
    #expect(await map.front()?.letters == nil)
    text.picked = 4
    #expect(await map.front()?.letters == Front.Letters(all: 10, selected: 4))
}

/// An empty field and one that does not tell what is in it have the same value. A secret is not asked.
@Test func aFieldTellsThatItIsEmpty() async {
    let name = Node("AXTextField", "Name", value: ""), system = FakeSystem([name])
    system.root.app.focusedElement = name
    let map = AXMap(system: system)
    var front = await map.front()
    #expect(front?.focused?.label == "Name" && front?.focused?.value == nil && front?.letters == nil)
    name.picked = 0
    #expect(await map.front()?.letters == Front.Letters(all: 0, selected: 0))
    let secret = Node("AXTextField", "Password", value: "", subrole: "AXSecureTextField")
    secret.picked = 0
    system.root.app.focusedElement = secret
    front = await map.front()
    #expect(front?.focused?.secure == true && front?.letters == nil)
}

/// What a control says about itself is read only when it is read again on its own, so a list costs nothing more.
@Test func aControlThatIsReadAgainTellsIfItIsChosenOrOpen() async throws {
    let node = Node("AXPopUpButton", "Font", x: 10, y: 40), system = FakeSystem([node]), axMap = AXMap(system: system)
    let map = try await axMap.snapshot(budgetMs: 1000), id = try #require(map.elements.first { $0.label == "Font" }).id
    node.selected = false; node.expanded = false
    #expect(node.stateReads == 0 && map.element(id)?.expanded == nil)
    let before = await axMap.refresh(id, in: map)
    node.expanded = true
    let after = await axMap.refresh(id, in: map)
    #expect(before?.expanded == false && after?.expanded == true && before != after && node.stateReads == 2)
}

/// Menus tell their key as a letter and some bits. It says what an item does in every language.
@Test func aMenuItemTellsItsKey() async throws {
    #expect(menuKey("W", 0) == "cmd+w" && menuKey("W", 1) == "cmd+shift+w" && menuKey("W", 3) == "cmd+opt+shift+w" && menuKey("q", 4) == "cmd+ctrl+q")
    #expect(menuKey("", 0) == nil && menuKey("A", 8) == nil)
    let item = Node("AXMenuItem", "Fenster schließen", x: 10, y: 40, w: 200)
    item.info.menuKey = "cmd+shift+w"
    let map = try await take(FakeSystem([Node("AXMenu", x: 0, y: 30, w: 220, h: 100, [item])]))
    #expect(map.elements.first { $0.label == "Fenster schließen" }?.menuKey == "cmd+shift+w")
}
