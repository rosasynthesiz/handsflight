import CoreGraphics
import HandsCore

/// Lower numbers block what comes after them, so they are listed first.
enum Layer: Int { case menu, dialog, window, menuBar }

struct Limits {
    var nodes = 3000
    var depth = 40
    var children = 200
    var elements = 150
}

struct Entry {
    var node: any AXNode
    var role: String
    var label: String
    var value: String?
    var frame: CGRect
    var enabled: Bool
    var focused: Bool
    var secure: Bool
    var multiline = false
    var windowButton: String?, menuKey: String?
    var layer: Layer
    /// Visible area the element was found in; a later re-read must use the same one.
    var clip: CGRect?
    var childText: [String] = []

    var finalLabel: String { label.isEmpty ? cut(childText.joined(separator: " ")) : label }

    func element(id: Int) -> UIElement {
        var e = UIElement(id: id, role: role, label: finalLabel, value: value, frame: frame,
                          enabled: enabled, focused: focused, secure: secure, multiline: multiline)
        e.closesWindow = windowButton == closeButton
        e.menuKey = menuKey
        return e
    }
}

/// Menus tell the letter, and the other keys as bits: Shift 1, Option 2, Control 4, and 8 for no Command.
func menuKey(_ letter: String, _ bits: Int) -> String? {
    guard !letter.isEmpty, bits & 8 == 0 else { return nil }
    return "cmd+" + [(4, "ctrl+"), (2, "opt+"), (1, "shift+")].filter { bits & $0.0 != 0 }.map(\.1).joined() + letter.lowercased()
}

private let closeButton = "AXCloseButton"
/// The buttons in the corner of a window have no name of their own. Without one, a model presses them to find out.
private let windowButtons = [closeButton: "close window", "AXMinimizeButton": "minimise window", "AXFullScreenButton": "full screen", "AXZoomButton": "zoom window"]

func shortRole(_ read: AXRead) -> String {
    switch read.role {
    case "AXButton", "AXDisclosureTriangle", "AXColorWell": return "button"
    case "AXMenuButton", "AXPopUpButton": return "popup"
    case "AXLink": return "link"
    case "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField": return "field"
    case "AXCheckBox": return "checkbox"
    case "AXRadioButton": return read.subrole == "AXTabButton" ? "tab" : "checkbox"
    case "AXTabButton": return "tab"
    case "AXMenuItem": return "menuitem"
    case "AXMenuBarItem": return "menu"
    case "AXRow": return "row"
    case "AXSlider": return "slider"
    case "AXIncrementor": return "other"
    case "AXStaticText": return "text"
    case "AXImage": return "image"
    default: return ""
    }
}

private let actionable: Set<String> = ["button", "popup", "link", "field", "checkbox", "tab", "menuitem", "menu", "row", "slider", "other"]

func isActionable(_ role: String) -> Bool { actionable.contains(role) }

func looksSecure(_ read: AXRead, label: String) -> Bool {
    if read.subrole == "AXSecureTextField" || read.role == "AXSecureTextField" { return true }
    guard shortRole(read) == "field" else { return false }
    return SecretField.isNamed([label, read.title, read.description, read.placeholder, read.help, read.identifier, read.roleDescription].joined(separator: " | "))
}

/// Breadth-first walk with a deadline. Menus, sheets and popovers jump the queue.
struct Walker {
    private struct Step {
        var node: any AXNode
        var depth: Int
        var layer: Layer
        var clip: CGRect?
        var owner: Int?
    }

    let deadline: Double
    let limits: Limits
    var cancelled: () -> Bool = { false }

    private(set) var entries: [Entry] = []
    private(set) var complete = true
    private(set) var webAreas = 0
    private(set) var emptyWebAreas = 0

    private var urgent: [Step] = []
    private var normal: [Step] = []
    private var visited: Set<AnyHashable> = []
    private var count = 0

    init(deadline: Double, limits: Limits = Limits()) {
        self.deadline = deadline
        self.limits = limits
    }

    /// Time one call may still take; nil when the budget is spent.
    var timeout: Double? {
        let left = deadline - Mono.now
        return left > 0 ? min(max(left, 0.005), 0.1) : nil
    }

    mutating func add(_ node: any AXNode, layer: Layer, clip: CGRect?) {
        let step = Step(node: node, depth: 0, layer: layer, clip: clip, owner: nil)
        if layer.rawValue < Layer.window.rawValue { urgent.append(step) } else { normal.append(step) }
    }

    mutating func run() {
        var nextUrgent = 0, nextNormal = 0
        while nextUrgent < urgent.count || nextNormal < normal.count {
            guard let t = timeout, !cancelled(), count < limits.nodes else { complete = false; return }
            let step: Step
            if nextUrgent < urgent.count { step = urgent[nextUrgent]; nextUrgent += 1 }
            else { step = normal[nextNormal]; nextNormal += 1 }
            visit(step, timeout: t)
        }
    }

    private mutating func visit(_ step: Step, timeout t: Double) {
        guard visited.insert(step.node.identity).inserted else { return }
        count += 1
        guard let read = step.node.read(timeout: t) else { complete = false; return }

        var layer = step.layer, clip = step.clip, owner = step.owner
        var blocking = false
        if read.role == "AXMenu" { blocking = true; layer = .menu }
        if read.role == "AXSheet" || read.role == "AXPopover" {
            blocking = true
            layer = Layer(rawValue: min(layer.rawValue, Layer.dialog.rawValue))!
        }
        // These can reach past the window that opened them.
        if blocking { clip = nil; owner = nil }

        let sized = read.frame.map { $0.width > 0 && $0.height > 0 } ?? false
        if sized, let clip, !clip.intersects(read.frame!) { return }

        if read.role == "AXWebArea" {
            webAreas += 1
            if read.children.isEmpty { emptyWebAreas += 1 }
        }

        let role = shortRole(read)
        var descend = true
        if role == "text" || role == "image" {
            if let owner { entries[owner].childText.append(ownLabel(step.node, read, role: role) ?? "") }
            else if sized {
                let label = ownLabel(step.node, read, role: role) ?? ""
                if label.contains(where: { $0.isLetter || $0.isNumber }) { append(step.node, read, role, label, layer, clip) }
            }
        } else if !role.isEmpty {
            // Their children repeat their content, which for a password is the secret itself.
            if role == "field" || role == "slider" || read.role == "AXMenuBarItem" { descend = false }
            if sized {
                append(step.node, read, role, ownLabel(step.node, read, role: role), layer, clip)
                owner = entries.count - 1
            }
        }
        guard descend else { return }

        var children = read.children
        switch read.role {
        case "AXTable", "AXOutline": children = read.visibleRows ?? read.visibleChildren ?? children
        case "AXList": children = read.visibleChildren ?? children
        default: break
        }
        guard !children.isEmpty else { return }
        guard step.depth < limits.depth else { complete = false; return }
        if children.count > limits.children { complete = false }

        if sized, ["AXScrollArea", "AXWebArea", "AXTable", "AXOutline", "AXList"].contains(read.role) {
            clip = clip?.intersection(read.frame!) ?? read.frame
        }
        for child in children.prefix(limits.children) {
            let next = Step(node: child, depth: step.depth + 1, layer: layer, clip: clip, owner: owner)
            if layer.rawValue < Layer.window.rawValue { urgent.append(next) } else { normal.append(next) }
        }
    }

    /// The control with keyboard focus, without walking. nil when it could not be read for certain.
    mutating func focusedControl(_ node: any AXNode, isWeb: Bool) -> UIElement? {
        guard let t = timeout, let read = node.read(timeout: t) else { return nil }
        // An empty web area means the tree is not built yet: a password field would be invisible.
        if isWeb, read.role == "AXWebArea", read.children.isEmpty { return nil }
        let role = shortRole(read)
        guard let label = ownLabel(node, read, role: role) else { return nil }
        append(node, read, role, label, .window, nil)
        if role.isEmpty { entries[entries.count - 1].role = "other" }
        var element = entries[entries.count - 1].element(id: 0)
        element.focused = true
        return element
    }

    /// Title, description, linked title, placeholder, help. Static text also has its value.
    /// nil when a linked title exists but did not answer, so the name is unknown.
    private func ownLabel(_ node: any AXNode, _ read: AXRead, role: String) -> String? {
        if role == "button", let name = windowButtons[read.subrole] { return name }
        for text in [read.title, read.description] where !clean(text).isEmpty {
            return role == "text" && clean(text).count > labelLimit ? "" : cut(text)
        }
        if role == "text" {
            guard let t = timeout, let value = node.value(timeout: t), clean(value).count <= labelLimit else { return "" }
            return cut(value)
        }
        if let linked = read.titleElement {
            guard let t = timeout, let other = linked.read(timeout: t) else { return nil }
            var text = other.title.isEmpty ? other.description : other.title
            if text.isEmpty, other.role == "AXStaticText", let t = timeout { text = linked.value(timeout: t) ?? "" }
            if !clean(text).isEmpty { return cut(text) }
        }
        return cut(clean(read.placeholder).isEmpty ? read.help : read.placeholder)
    }

    private mutating func append(_ node: any AXNode, _ read: AXRead, _ role: String, _ name: String?,
                                 _ layer: Layer, _ clip: CGRect?) {
        let label = name ?? ""
        // A field whose name is unknown is treated as secret.
        let secure = looksSecure(read, label: label) || (name == nil && role == "field")
        var value: String?
        if !secure, ["field", "checkbox", "tab", "popup", "slider", "other"].contains(role), let t = timeout,
           let raw = node.value(timeout: t) {
            value = cut(raw)
            if role == "checkbox" || role == "tab" { value = ["0": "off", "1": "on", "2": "mixed"][raw] ?? value }
            if value?.isEmpty == true { value = nil }
        }
        entries.append(Entry(node: node, role: role, label: label, value: value, frame: read.frame ?? .zero,
                             enabled: read.enabled, focused: read.focused, secure: secure, multiline: read.role == "AXTextArea",
                             windowButton: windowButtons[read.subrole] == nil ? nil : read.subrole, menuKey: read.menuKey, layer: layer, clip: clip))
    }
}

/// Lower is more useful.
private func rank(_ e: Entry) -> Int {
    if e.focused { return 0 }
    var r: Int
    switch e.role {
    case "text": r = 5
    case "image": r = 6
    case "row": r = 3
    case "link": r = 2
    default: r = 1
    }
    if e.finalLabel.isEmpty { r = max(r, 4) }
    return e.enabled ? r : r + 2
}

/// Cuts to `limit` keeping the most useful, then returns them in reading order.
func arrange(_ entries: [Entry], limit: Int) -> [Entry] {
    var kept = entries.filter { isActionable($0.role) || !$0.finalLabel.isEmpty }
    if kept.count > limit {
        kept = kept.enumerated()
            .sorted { a, b in
                let ka = (a.element.layer == .menu ? 0 : 1, rank(a.element), a.element.layer.rawValue, a.offset)
                let kb = (b.element.layer == .menu ? 0 : 1, rank(b.element), b.element.layer.rawValue, b.offset)
                return ka < kb
            }
            .prefix(limit).map(\.element)
    }
    let byHeight = kept.sorted { ($0.layer.rawValue, $0.frame.midY, $0.frame.minX) < ($1.layer.rawValue, $1.frame.midY, $1.frame.minX) }
    var result: [Entry] = []
    var line: [Entry] = []
    func flush() {
        result += line.sorted { $0.frame.minX < $1.frame.minX }
        line.removeAll()
    }
    // Controls within a few points of each other vertically are one line.
    for e in byHeight {
        if let first = line.first, first.layer != e.layer || e.frame.midY - first.frame.midY > 8 { flush() }
        line.append(e)
    }
    flush()
    return result
}
