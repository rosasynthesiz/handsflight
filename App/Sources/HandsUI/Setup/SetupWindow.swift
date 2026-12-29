import AppKit
import SwiftUI

/// The setup window. Permissions are checked only while it is open.
@MainActor public final class SetupWindow: NSObject, NSWindowDelegate {
    public let window: NSWindow
    private let model: SetupModel
    private let pill: PillModel
    private let listen: () -> Void, type: () -> Void
    private let closed: () -> Void
    private var watch: Task<Void, Never>?

    public init(model: SetupModel, pill: PillModel, listen: @escaping () -> Void, type: @escaping () -> Void, closed: @escaping () -> Void) {
        self.model = model; self.pill = pill; self.listen = listen; self.type = type; self.closed = closed
        window = KeyWindow(model: model)
        super.init()
        window.delegate = self
    }

    public func show() {
        if watch == nil {
            let h = NSHostingView(rootView: WithComfort { [model, pill, listen, type] in SetupView(model: model, pill: pill, listen: listen, type: type) })
            h.sizingOptions = []
            window.contentView = h
            window.setContentSize(SetupView.size)
            window.center()
            watch = Task { [model] in await model.watchPermissions() }
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    public func close() { window.close() }

    public func windowWillClose(_ n: Notification) {
        watch?.cancel()
        watch = nil
        model.record(nil)
        window.contentView = nil
        closed()
    }
}

/// Hands key presses to the shortcut recorder while it is recording.
private final class KeyWindow: NSWindow {
    private let model: SetupModel

    init(model: SetupModel) {
        self.model = model
        super.init(contentRect: CGRect(origin: .zero, size: SetupView.size), styleMask: [.titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        title = "HandsFlight"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        sharingType = .none
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool { record(e) || super.performKeyEquivalent(with: e) }
    override func sendEvent(_ e: NSEvent) { if !(e.type == .keyDown && record(e)) { super.sendEvent(e) } }

    private func record(_ e: NSEvent) -> Bool {
        guard model.recording != nil else { return false }
        let f = e.modifierFlags
        let pairs: [(NSEvent.ModifierFlags, HotKey.Modifier)] = [(.control, .control), (.option, .option), (.shift, .shift), (.command, .command)]
        model.pressed(e.keyCode, Set(pairs.filter { f.contains($0.0) }.map(\.1)))
        return true
    }
}
