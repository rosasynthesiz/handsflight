import HandsCore
import CoreGraphics

/// What one batched read of an element returns. AXValue is deliberately not part of it:
/// it may only be asked for after the element is known not to be secure.
struct AXRead {
    var role = ""
    var subrole = ""
    var roleDescription = ""
    var title = ""
    var help = ""
    var placeholder = ""
    var description = ""
    var identifier = ""
    var frame: CGRect?
    var enabled = true
    var focused = false
    var selected = false
    var modal = false
    var menuKey: String?
    var parent: (any AXNode)?
    var titleElement: (any AXNode)?
    var children: [any AXNode] = []
    var visibleChildren: [any AXNode]?
    var visibleRows: [any AXNode]?
}

struct AXAppRead {
    var focusedElement: (any AXNode)?
    var focusedWindow: (any AXNode)?
    var mainWindow: (any AXNode)?
    var menuBar: (any AXNode)?
    var windows: [any AXNode] = []
    var children: [any AXNode] = []
}

/// One Accessibility element. `timeout` is in seconds and bounds the call.
protocol AXNode: AnyObject {
    var identity: AnyHashable { get }
    /// nil when the element is dead or did not answer in time.
    func read(timeout: Double) -> AXRead?
    func readApp(timeout: Double) -> AXAppRead?
    func value(timeout: Double) -> String?
    /// Letters in a field, and how many are selected.
    func letters(timeout: Double) -> Front.Letters?
    /// Nil for what the app does not tell.
    func state(timeout: Double) -> (selected: Bool?, expanded: Bool?)
    /// The button Return presses in a window.
    func defaultButton(timeout: Double) -> (any AXNode)?
    /// The address of what a window shows.
    func document(timeout: Double) -> String?
    func actions(timeout: Double) -> [String]
    func perform(_ action: String, timeout: Double) -> Bool
    func focus(timeout: Double) -> Bool
    func setValue(_ text: String, timeout: Double) -> Bool
    /// Lowest and highest value of a slider.
    func range(timeout: Double) -> ClosedRange<Double>?
    func setNumber(_ n: Double, timeout: Double) -> Bool
    /// Sets a boolean attribute to true. False when the app does not accept it.
    func enable(_ attribute: String, timeout: Double) -> Bool
}

struct FrontApp {
    var pid: Int32
    var name: String
    var bundleID: String
    /// A browser or an Electron app: its tree must be asked for and lives in a web area.
    var isWeb: Bool
    var root: any AXNode
    /// This very process. Accessibility answers those reads on the calling thread, and AppKit only bears that on the main one.
    var isOurs: Bool { pid == getpid() }
}

protocol AXSystem: Sendable {
    func isTrusted() -> Bool
    func frontmost() -> FrontApp?
    func node(at point: CGPoint) -> (any AXNode)?
    /// The node belongs to this very process.
    func isOurs(_ node: any AXNode) -> Bool
    /// The app and window the node belongs to.
    func place(of node: any AXNode, timeout: Double) -> Place?
}
