import AppKit
import ApplicationServices
import HandsCore

struct SystemAX: AXSystem {
    func isTrusted() -> Bool { AXIsProcessTrusted() }

    func frontmost() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let bundleID = app.bundleIdentifier ?? ""
        let pid = app.processIdentifier
        return FrontApp(pid: pid, name: app.localizedName ?? "", bundleID: bundleID,
                        isWeb: Self.isWeb(bundleID: bundleID, url: app.bundleURL),
                        root: SystemNode(AXUIElementCreateApplication(pid)))
    }

    func node(at point: CGPoint) -> (any AXNode)? {
        guard let hit = node(at: point, in: AXUIElementCreateSystemWide()) else { return nil }
        // Our floating buttons let through what we press, so what counts is the window below them. While nobody can say what that is, it stays ours.
        guard isOurs(hit), let below = Self.appBelowOurs(at: point) else { return hit }
        return node(at: point, in: AXUIElementCreateApplication(below)) ?? hit
    }

    private func node(at point: CGPoint, in place: AXUIElement) -> SystemNode? {
        // On the system-wide element this is also the default for the whole process.
        AXUIElementSetMessagingTimeout(place, 0.2)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(place, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        return hit.map(SystemNode.init)
    }

    private static func appBelowOurs(at point: CGPoint) -> pid_t? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let displays = NSScreen.screens.map(\.frame.size)
        return below(all.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int, let b = w[kCGWindowBounds as String],
                  let frame = CGRect(dictionaryRepresentation: b as! CFDictionary) else { return nil }
            return Pane(pid: pid, layer: layer, frame: frame)
        }, at: point, ours: getpid(), displays: displays)
    }

    struct Pane { var pid: pid_t, layer: Int, frame: CGRect }

    /// The app whose ordinary window lies below our floating ones. Nil when something else floats there, a menu for example, or when that window is ours too.
    /// - Parameter panes: front first.
    static func below(_ panes: [Pane], at point: CGPoint, ours: pid_t, displays: [CGSize]) -> pid_t? {
        // Something as large as a display that floats over everything only draws.
        let there = panes.filter { $0.frame.contains(point) && !($0.layer > 0 && ($0.pid == ours || displays.contains($0.frame.size))) }
        return there.first.flatMap { $0.layer == 0 && $0.pid != ours ? $0.pid : nil }
    }

    private func pid(of node: any AXNode) -> pid_t? {
        var pid: pid_t = 0
        guard let node = node as? SystemNode, AXUIElementGetPid(node.element, &pid) == .success else { return nil }
        return pid
    }

    func isOurs(_ node: any AXNode) -> Bool { pid(of: node) == getpid() }

    func place(of node: any AXNode, timeout: Double) -> Place? {
        guard let node = node as? SystemNode, let pid = pid(of: node), let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        return Place(appName: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "",
                     windowTitle: pid == getpid() ? "" : node.related(kAXWindowAttribute, timeout: timeout)?.read(timeout: timeout)?.title ?? "")
    }

    private static func isWeb(bundleID: String, url: URL?) -> Bool {
        if Browsers.has(bundleID) { return true }
        guard let framework = url?.appendingPathComponent("Contents/Frameworks/Electron Framework.framework") else { return false }
        return FileManager.default.fileExists(atPath: framework.path)
    }
}

final class SystemNode: AXNode {
    let element: AXUIElement
    init(_ element: AXUIElement) { self.element = element }

    private struct Identity: Hashable {
        let element: AXUIElement
        static func == (a: Identity, b: Identity) -> Bool { CFEqual(a.element, b.element) }
        func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
    }
    var identity: AnyHashable { Identity(element: element) }

    private static let elementNames = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXRoleDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute,
        kAXPlaceholderValueAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXPositionAttribute, kAXSizeAttribute,
        kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute, kAXModalAttribute, kAXParentAttribute,
        kAXTitleUIElementAttribute, kAXChildrenAttribute, kAXVisibleChildrenAttribute, kAXVisibleRowsAttribute,
        kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute,
    ]
    private static let appNames = [
        kAXFocusedWindowAttribute, kAXMainWindowAttribute, kAXMenuBarAttribute, kAXWindowsAttribute, kAXChildrenAttribute,
        kAXFocusedUIElementAttribute,
    ]

    private func setTimeout(_ seconds: Double) { AXUIElementSetMessagingTimeout(element, Float(seconds)) }

    /// Missing attributes come back as error placeholders, which every cast below turns into nil.
    private func copy(_ names: [String], timeout: Double) -> [String: AnyObject]? {
        setTimeout(timeout)
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(), &out) == .success,
              let values = out as? [AnyObject], values.count == names.count, !values.contains(where: Self.timedOut) else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(names, values))
    }

    /// A single attribute can fail to answer while the call as a whole succeeds.
    private static func timedOut(_ value: AnyObject) -> Bool {
        axValue(value, .axError, AXError.success) == .cannotComplete
    }

    private static func node(_ value: AnyObject?) -> SystemNode? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return SystemNode(value as! AXUIElement)
    }

    private static func nodes(_ value: AnyObject?) -> [any AXNode]? {
        (value as? [AnyObject])?.compactMap { node($0) }
    }

    private static func axValue<T: BitwiseCopyable>(_ value: AnyObject?, _ type: AXValueType, _ into: T) -> T? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = into
        return AXValueGetValue(value as! AXValue, type, &result) ? result : nil
    }

    func read(timeout: Double) -> AXRead? {
        guard let v = copy(Self.elementNames, timeout: timeout), let role = v[kAXRoleAttribute] as? String else { return nil }
        func string(_ name: String) -> String { v[name] as? String ?? "" }
        func flag(_ name: String, _ fallback: Bool = false) -> Bool { v[name] as? Bool ?? fallback }
        var frame: CGRect?
        if let p = Self.axValue(v[kAXPositionAttribute], .cgPoint, CGPoint.zero),
           let s = Self.axValue(v[kAXSizeAttribute], .cgSize, CGSize.zero) {
            frame = CGRect(origin: p, size: s)
        }
        return AXRead(
            role: role, subrole: string(kAXSubroleAttribute), roleDescription: string(kAXRoleDescriptionAttribute),
            title: string(kAXTitleAttribute), help: string(kAXHelpAttribute), placeholder: string(kAXPlaceholderValueAttribute),
            description: string(kAXDescriptionAttribute), identifier: string(kAXIdentifierAttribute), frame: frame,
            enabled: flag(kAXEnabledAttribute, true), focused: flag(kAXFocusedAttribute), selected: flag(kAXSelectedAttribute),
            modal: flag(kAXModalAttribute),
            menuKey: menuKey(string(kAXMenuItemCmdCharAttribute), (v[kAXMenuItemCmdModifiersAttribute] as? NSNumber)?.intValue ?? 0), parent: Self.node(v[kAXParentAttribute]),
            titleElement: Self.node(v[kAXTitleUIElementAttribute]),
            children: Self.nodes(v[kAXChildrenAttribute]) ?? [],
            visibleChildren: Self.nodes(v[kAXVisibleChildrenAttribute]),
            visibleRows: Self.nodes(v[kAXVisibleRowsAttribute]))
    }

    func readApp(timeout: Double) -> AXAppRead? {
        guard let v = copy(Self.appNames, timeout: timeout) else { return nil }
        return AXAppRead(focusedElement: Self.node(v[kAXFocusedUIElementAttribute]),
                         focusedWindow: Self.node(v[kAXFocusedWindowAttribute]), mainWindow: Self.node(v[kAXMainWindowAttribute]),
                         menuBar: Self.node(v[kAXMenuBarAttribute]), windows: Self.nodes(v[kAXWindowsAttribute]) ?? [],
                         children: Self.nodes(v[kAXChildrenAttribute]) ?? [])
    }

    func related(_ name: String, timeout: Double) -> SystemNode? {
        setTimeout(timeout)
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success else { return nil }
        return Self.node(out)
    }

    func defaultButton(timeout: Double) -> (any AXNode)? { related(kAXDefaultButtonAttribute, timeout: timeout) }

    func document(timeout: Double) -> String? {
        setTimeout(timeout)
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXDocumentAttribute as CFString, &out) == .success else { return nil }
        return out as? String ?? (out as? URL)?.absoluteString
    }

    func value(timeout: Double) -> String? {
        setTimeout(timeout)
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &out) == .success else { return nil }
        return out as? String ?? (out as? NSNumber)?.stringValue
    }

    func letters(timeout: Double) -> Front.Letters? {
        setTimeout(timeout)
        var out: CFTypeRef?, range = CFRange()
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &out) == .success, let all = (out as? NSNumber)?.intValue,
              AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &out) == .success, let v = out,
              CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cfRange, &range) else { return nil }
        return Front.Letters(all: all, selected: range.length)
    }

    func state(timeout: Double) -> (selected: Bool?, expanded: Bool?) {
        let v = copy([kAXSelectedAttribute, kAXExpandedAttribute], timeout: timeout)
        return (v?[kAXSelectedAttribute] as? Bool, v?[kAXExpandedAttribute] as? Bool)
    }

    func actions(timeout: Double) -> [String] {
        setTimeout(timeout)
        var out: CFArray?
        guard AXUIElementCopyActionNames(element, &out) == .success else { return [] }
        return out as? [String] ?? []
    }

    func perform(_ action: String, timeout: Double) -> Bool {
        setTimeout(timeout)
        let error = AXUIElementPerformAction(element, action as CFString)
        // No answer in time usually means the action opened a modal loop. Reporting failure
        // would make the caller click again and do it twice.
        return error == .success || error == .cannotComplete
    }

    func focus(timeout: Double) -> Bool {
        setTimeout(timeout)
        return AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    func setValue(_ text: String, timeout: Double) -> Bool {
        setTimeout(timeout)
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) == .success
    }

    func range(timeout: Double) -> ClosedRange<Double>? {
        guard let v = copy([kAXMinValueAttribute, kAXMaxValueAttribute], timeout: timeout),
              let low = (v[kAXMinValueAttribute] as? NSNumber)?.doubleValue, let high = (v[kAXMaxValueAttribute] as? NSNumber)?.doubleValue,
              low < high else { return nil }
        return low...high
    }

    func setNumber(_ n: Double, timeout: Double) -> Bool {
        setTimeout(timeout)
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, n as CFNumber) == .success
    }

    func enable(_ attribute: String, timeout: Double) -> Bool {
        setTimeout(timeout)
        return AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue) == .success
    }
}
