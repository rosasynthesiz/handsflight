import HandsCore
import SwiftUI

/// A calm ring round one control, in the accent. It breathes three times and then stands still.
public struct RingView: View {
    /// Between the control and the edge of the window.
    public nonisolated static let room: CGFloat = 12
    private static let breath = 1.4
    var born: Double
    var frozenAt: Double?
    @Environment(\.comfort) private var comfort
    @State private var still = false

    public init(born: Double = Mono.now, frozenAt: Double? = nil) { self.born = born; self.frozenAt = frozenAt }

    public var body: some View {
        TimelineView(.animation(paused: frozenAt != nil || comfort.reduceMotion || still)) { _ in
            Canvas { g, size in
                let age = (frozenAt ?? Mono.now) - born, calm = comfort.reduceMotion || still || age > Self.breath * 3
                let wave = calm ? 0 : (1 - cos(age / Self.breath * 2 * .pi)) / 2
                let gap = 6 - 4 * wave
                let box = CGRect(origin: .zero, size: size).insetBy(dx: gap, dy: gap)
                let ring = Path(roundedRect: box, cornerRadius: min(12, min(box.width, box.height) / 2), style: .continuous)
                // The dark line under the accent keeps the ring visible on yellow and white.
                g.stroke(ring, with: .color(Ink.night.opacity(0.35)), lineWidth: 5)
                g.stroke(ring, with: .color(Ink.accent), lineWidth: 2.5)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.breath * 3))
            if !Task.isCancelled { still = true }
        }
        .accessibilityHidden(true)
    }
}
