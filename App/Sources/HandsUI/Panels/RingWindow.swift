import AppKit
import HandsCore

/// Rings the place on the screen that a card is about. Clicks go through it. It goes away with the card; for a note also by itself
/// after a while, because the page below may scroll.
@MainActor public final class RingWindow {
    public let panel = FloatingPanel(size: .zero, takesClicks: false)
    private var shown: (card: UUID?, place: CGRect?)
    private var going: Task<Void, Never>?
    var life = 12.0
    public init() {}

    /// Call after every change of the pill.
    public func follow(_ s: PillState) {
        guard shown != (s.card, s.place) else { return }
        shown = (s.card, s.place)
        going?.cancel()
        guard let place = s.place, let main = NSScreen.screens.first else { return hide() }
        panel.setFrame(Self.frame(around: place, mainHeight: main.frame.height), display: false)
        panel.host(WithComfort { RingView() })
        panel.orderFrontRegardless()
        guard s.question == nil else { return }
        going = Task { [weak self, life] in
            try? await Task.sleep(for: .seconds(life))
            if !Task.isCancelled { self?.hide() }
        }
    }

    private func hide() { panel.orderOut(nil); panel.contentView = nil }

    /// Global top-left points in, window points out, with room for the ring.
    nonisolated static func frame(around r: CGRect, mainHeight: CGFloat) -> CGRect {
        Placement.cocoa(r, mainHeight: mainHeight).insetBy(dx: -RingView.room, dy: -RingView.room)
    }
}
