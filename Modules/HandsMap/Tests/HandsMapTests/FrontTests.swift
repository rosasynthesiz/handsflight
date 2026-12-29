import CoreGraphics
import HandsCore
import Testing
@testable import HandsMap

private func system(focused: Node?) -> FakeSystem {
    let system = FakeSystem()
    system.root.app.focusedElement = focused
    return system
}

@Test func frontReadsTheFocusedControl() async {
    let field = Node("AXTextField", "To", value: "ann")
    let front = await AXMap(system: system(focused: field)).front()
    #expect(front?.appName == "Fake" && front?.bundleID == "test.fake" && front?.windowTitle == "Win")
    #expect(front?.focused == UIElement(id: 0, role: "field", label: "To", value: "ann",
                                        frame: CGRect(x: 10, y: 10, width: 50, height: 20), focused: true))
}

@Test func frontNeverReadsASecureValue() async {
    let native = Node("AXTextField", value: "s1", subrole: "AXSecureTextField")
    let linked = Node("AXTextField", value: "s2")
    linked.info.titleElement = Node("AXStaticText", value: "Password")
    for field in [native, linked] {
        let focused = await AXMap(system: system(focused: field)).front()?.focused
        #expect(focused?.secure == true && focused?.value == nil)
        #expect(field.valueReads == 0)
    }
}

@Test func frontIsNilForAHungApp() async {
    let fake = system(focused: Node("AXTextField", "To"))
    fake.root.delay = 60
    let start = Mono.now
    #expect(await AXMap(system: fake).front() == nil)
    #expect(Mono.ms(since: start) < 70 * room)
}

@Test func frontIsNilWhenTheFocusedControlOrItsNameDoesNotAnswer() async {
    let slow = Node("AXTextField", "To")
    slow.delay = 60
    #expect(await AXMap(system: system(focused: slow)).front() == nil)
    let field = Node("AXTextField", value: "s")
    let name = Node("AXStaticText", value: "Password")
    name.dead = true
    field.info.titleElement = name
    #expect(await AXMap(system: system(focused: field)).front() == nil)
    #expect(field.valueReads == 0)
}

@Test func frontHandlesNoFocusAndUnbuiltWebTrees() async {
    #expect(await AXMap(system: system(focused: nil)).front()?.focused == nil)
    let group = Node("AXGroup", value: "x")
    #expect(await AXMap(system: system(focused: group)).front()?.focused?.role == "other")
    #expect(group.valueReads == 0)
    let web = system(focused: Node("AXWebArea", []))
    web.web = true
    #expect(await AXMap(system: web).front() == nil)
}

@Test func frontDoesNotWaitForARunningSnapshot() async throws {
    let slow = Node("AXButton", "s")
    slow.delay = 0.3
    let map = AXMap(system: FakeSystem([slow]))
    let task = Task { try await map.snapshot(budgetMs: 500) }
    try await Task.sleep(for: .milliseconds(10))
    let start = Mono.now
    #expect(await map.front() != nil)
    #expect(Mono.ms(since: start) < 30 * room)
    _ = try await task.value
}

/// Reading our own windows from a background thread makes AppKit fail.
@Test func ourOwnWindowsAreNeverRead() async throws {
    let button = Node("AXButton", "Continue")
    let fake = FakeSystem([button])
    fake.pid = getpid(); fake.hit = button; fake.owner = Place(appName: "Fake", bundleID: "test.fake", windowTitle: "")
    let map = AXMap(system: fake)
    let shot = try await map.snapshot(budgetMs: 100)
    #expect(shot.bundleID == "test.fake" && shot.elements.isEmpty && shot.windowTitle.isEmpty)
    #expect(await map.front()?.bundleID == "test.fake")
    let hit = await map.element(at: .zero)
    #expect(hit?.label == "" && hit?.place?.bundleID == "test.fake")
    #expect(fake.root.reads == 0 && fake.window.reads == 0 && button.reads == 0)
}

@Test func belowOurFloatingButtonsLiesTheWindowThatGetsThePress() {
    let display = CGSize(width: 1000, height: 800), at = CGPoint(x: 50, y: 50)
    func pane(_ pid: pid_t, _ layer: Int = 0, x: CGFloat = 0, _ size: CGSize = CGSize(width: 100, height: 100)) -> SystemAX.Pane {
        .init(pid: pid, layer: layer, frame: CGRect(origin: CGPoint(x: x, y: 0), size: size))
    }
    func below(_ panes: SystemAX.Pane...) -> pid_t? { SystemAX.below(panes, at: at, ours: 7, displays: [display]) }
    #expect(below(pane(7, 25), pane(7, 25), pane(3), pane(4)) == 3)
    #expect(below(pane(7, 25), pane(5, 24, display), pane(3)) == 3, "it covers the whole display and only draws")
    #expect(below(pane(7, 25), pane(3, x: 60), pane(4)) == 4, "beside the point")
    #expect(below(pane(7, 25), pane(5, 101), pane(3)) == nil, "a menu is in between")
    #expect(below(pane(7, 25), pane(7), pane(3)) == nil, "our own Setup")
    #expect(below(pane(7, 25)) == nil)
}
