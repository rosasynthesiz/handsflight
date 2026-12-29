import AppKit
import SwiftUI

/// Every floating window of the app. It never activates the app, is on all Spaces and over full-screen apps,
/// and asks not to be captured. ScreenCaptureKit ignores that wish since macOS 15, so the screen source must also leave this app out.
public final class FloatingPanel: NSPanel {
    private let takesKeys: Bool, takesClicks: Bool

    public init(size: CGSize, takesClicks: Bool, takesKeys: Bool = false) {
        self.takesKeys = takesKeys; self.takesClicks = takesClicks
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .canJoinAllApplications]
        sharingType = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        allowsToolTipsWhenApplicationIsInactive = true
        appearance = NSAppearance(named: .darkAqua)
        // Setting this at all, even to false, makes clicks depend on the frame alone and not on transparent pixels.
        ignoresMouseEvents = !takesClicks
        if takesClicks { Self.clickable.add(self) }
    }

    private static let clickable = NSHashTable<FloatingPanel>.weakObjects()
    /// Where something is being pressed for the person right now, from the top left of the main display.
    private static var presses: [[CGPoint]] = []

    /// What we press for the person is for the window below, also when one of our buttons lies there. That button lets the pointer through until `comeBack`.
    /// - Returns: whether one that can be seen did not do so before.
    public static func stepAside(at points: [CGPoint]) -> Bool { presses.append(points); return letThrough() }
    /// Called once for every `stepAside`.
    public static func comeBack() { if !presses.isEmpty { presses.removeFirst(); _ = letThrough() } }

    /// Call after a panel has moved, too.
    @discardableResult static func letThrough() -> Bool {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let points = presses.joined().map { CGPoint(x: $0.x, y: top - $0.y) }
        var changed = false
        for p in clickable.allObjects {
            let through = points.contains(where: p.frame.insetBy(dx: -2, dy: -2).contains)
            if through != p.ignoresMouseEvents { p.ignoresMouseEvents = through; changed = changed || through && p.isVisible }
        }
        return changed
    }

    public override var canBecomeKey: Bool { takesKeys }
    public override var canBecomeMain: Bool { false }

    func host(_ view: some View) {
        let h = NSHostingView(rootView: view)
        h.sizingOptions = []
        contentView = h
    }
}

extension NSScreen {
    static var displays: [Display] {
        screens.map { s in
            let number = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
            return Display(id: uuid.map { CFUUIDCreateString(nil, $0) as String } ?? String(number), frame: s.frame, visible: s.visibleFrame)
        }
    }
}

/// Reads the system's accessibility wishes again whenever they change.
struct WithComfort<Content: View>: View {
    @State private var comfort = Comfort.system
    @ViewBuilder var content: Content
    var body: some View {
        content.environment(\.comfort, comfort)
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
                comfort = .system
            }
    }
}
