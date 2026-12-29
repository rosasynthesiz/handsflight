import HandsCore
import SwiftUI

/// Shows where a pointer action landed: the same ring as the pill's working mark, gone in under half a second.
public struct MarkerView: View {
    public static let life = 0.42
    public static let side: CGFloat = 56
    var born: Double
    var frozenAt: Double?
    @Environment(\.comfort) private var comfort

    public init(born: Double, frozenAt: Double? = nil) { self.born = born; self.frozenAt = frozenAt }

    public var body: some View {
        TimelineView(.animation(paused: frozenAt != nil)) { _ in
            Canvas { g, size in
                let k = min(max(((frozenAt ?? Mono.now) - born) / Self.life, 0), 1)
                let out = comfort.reduceMotion ? 0.7 : 1 - pow(1 - k, 3)
                let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                func circle(_ r: Double) -> Path {
                    Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2))
                }
                let ring = circle(5 + 15 * out), alpha = 1 - k * k
                // The dark line under the accent keeps the ring visible on yellow and white.
                g.stroke(ring, with: .color(Ink.night.opacity(0.32 * alpha)), lineWidth: 3.5)
                g.stroke(ring, with: .color(Ink.accent.opacity(alpha)), lineWidth: 1.75)
                g.fill(circle(3.6 * (1 - k)), with: .color(Ink.accent.opacity(alpha)))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }
}
