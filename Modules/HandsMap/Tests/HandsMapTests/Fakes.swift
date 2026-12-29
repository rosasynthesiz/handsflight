import CoreGraphics
import Foundation
import HandsCore
@testable import HandsMap

final class Node: AXNode {
    var info: AXRead
    var text: String?
    var kids: [Node] = [] { didSet { kids.forEach { $0.up = self } } }
    weak var up: Node?
    var app = AXAppRead()
    var delay = 0.0
    var dead = false
    /// How many of the next reads do not answer.
    var failures = 0
    var offered = ["AXPress"]
    var accepts: Set<String> = []
    var ignoresWrites = false
    private(set) var performed: [String] = []
    private(set) var enabledAttributes: [String] = []
    private(set) var valueReads = 0
    private(set) var reads = 0

    init(_ role: String, _ title: String = "", value: String? = nil, x: CGFloat = 10, y: CGFloat = 10,
         w: CGFloat = 50, h: CGFloat = 20, subrole: String = "", _ children: [Node] = []) {
        info = AXRead(role: role, subrole: subrole, title: title, frame: CGRect(x: x, y: y, width: w, height: h))
        text = value
        defer { kids = children }
    }

    convenience init(_ role: String, x: CGFloat = 10, y: CGFloat = 10, w: CGFloat = 50, h: CGFloat = 20,
                     _ children: [Node]) {
        self.init(role, "", x: x, y: y, w: w, h: h, children)
    }

    var identity: AnyHashable { ObjectIdentifier(self) }
    private func wait(_ timeout: Double) -> Bool {
        if delay > 0 { Thread.sleep(forTimeInterval: min(delay, timeout)) }
        return delay <= timeout
    }
    func read(timeout: Double) -> AXRead? {
        reads += 1
        guard wait(timeout), !dead else { return nil }
        if failures > 0 { failures -= 1; return nil }
        var r = info
        r.children = kids
        r.parent = up
        return r
    }
    func readApp(timeout: Double) -> AXAppRead? { reads += 1; return wait(timeout) ? app : nil }
    func value(timeout: Double) -> String? { valueReads += 1; return text }
    var picked: Int?
    func letters(timeout: Double) -> Front.Letters? { picked.map { Front.Letters(all: text?.count ?? 0, selected: $0) } }
    var selected: Bool?, expanded: Bool?, stateReads = 0
    func state(timeout: Double) -> (selected: Bool?, expanded: Bool?) { stateReads += 1; return (selected, expanded) }
    var usual: Node?
    func defaultButton(timeout: Double) -> (any AXNode)? { usual }
    var address: String?
    func document(timeout: Double) -> String? { address }
    func actions(timeout: Double) -> [String] { offered }
    func perform(_ action: String, timeout: Double) -> Bool { performed.append(action); return true }
    func focus(timeout: Double) -> Bool { info.focused = true; return true }
    func setValue(_ new: String, timeout: Double) -> Bool { if !ignoresWrites { text = new }; return true }
    var limits: ClosedRange<Double>?
    func range(timeout: Double) -> ClosedRange<Double>? { limits }
    func setNumber(_ n: Double, timeout: Double) -> Bool { text = "\(n)"; return true }
    func enable(_ attribute: String, timeout: Double) -> Bool {
        enabledAttributes.append(attribute)
        return accepts.contains(attribute)
    }
}

final class FakeSystem: AXSystem, @unchecked Sendable {
    var trusted = true
    var pid: Int32 = 42
    var web = false
    var hit: Node?
    let root = Node("AXApplication")
    let window: Node
    init(_ children: [Node] = []) {
        window = Node("AXWindow", "Win", x: 0, y: 0, w: 1000, h: 800, children)
        root.app = AXAppRead(focusedWindow: window, windows: [window], children: [window])
    }
    func isTrusted() -> Bool { trusted }
    func frontmost() -> FrontApp? { FrontApp(pid: pid, name: "Fake", bundleID: "test.fake", isWeb: web, root: root) }
    func node(at point: CGPoint) -> (any AXNode)? { hit }
    func isOurs(_ node: any AXNode) -> Bool { pid == getpid() }
    var owner: Place?
    func place(of node: any AXNode, timeout: Double) -> Place? { owner }
}
