import AppKit

/// The typed request. It takes the keyboard while it is open, without bringing the app to the front.
@MainActor public final class TypeWindow: NSObject, NSWindowDelegate {
    public let panel = FloatingPanel(size: TypeView.size, takesClicks: true, takesKeys: true)
    private let submit: (_ text: String, _ byHand: Bool) -> Void

    public init(submit: @escaping (_ text: String, _ byHand: Bool) -> Void) {
        self.submit = submit
        super.init()
        panel.delegate = self
    }

    public var isOpen: Bool { panel.isVisible }

    /// Opens above the pill, or closes when it is already open.
    public func toggle(above pill: PillWindow) {
        if panel.isVisible { close(); return }
        panel.host(WithComfort {
            TypeView(submit: { [weak self] in
                // The Return that is being handled right now.
                let byHand = NSApp.currentEvent?.isFromHardware ?? false
                self?.close(); self?.submit($0, byHand)
            }, cancel: { [weak self] in self?.close() })
        })
        panel.setFrameOrigin(pill.originAbove())
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() { panel.orderOut(nil) }
    public func windowDidResignKey(_ n: Notification) { close() }
}
