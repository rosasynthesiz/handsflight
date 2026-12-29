import AppKit
import HandsCore

/// Shows a ring where a pointer action landed, then removes itself.
@MainActor public final class MarkerWindow {
    public let panel = FloatingPanel(size: CGSize(width: MarkerView.side, height: MarkerView.side), takesClicks: false)
    private var going: Task<Void, Never>?
    public init() {}

    public func show(at point: CGPoint) {
        guard let main = NSScreen.screens.first else { return }
        let p = Placement.cocoa(point, mainHeight: main.frame.height)
        panel.setFrameOrigin(CGPoint(x: p.x - MarkerView.side / 2, y: p.y - MarkerView.side / 2))
        panel.host(WithComfort { MarkerView(born: Mono.now) })
        panel.orderFrontRegardless()
        going?.cancel()
        going = Task { [panel] in
            try? await Task.sleep(for: .seconds(MarkerView.life))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }
}
