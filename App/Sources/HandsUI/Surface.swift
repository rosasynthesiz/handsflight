import SwiftUI

/// The dark glass that the pill, the card and the typing field are made of.
/// The night layer is thick enough that ivory text stays readable over a pure white page.
struct Surface: View {
    static let space = "panel"
    static let nightShare = 0.88
    var radius: CGFloat
    @Environment(\.comfort) private var comfort
    @Environment(\.previewBackdrop) private var backdrop

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var solid: Bool { comfort.reduceTransparency || comfort.moreContrast }

    var body: some View {
        shape.fill(Ink.night.opacity(solid ? 1 : Self.nightShare))
            .background { if !solid { glass } }
            .overlay { edge }
            .compositingGroup()
            .shadow(color: .black.opacity(0.30), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.34), radius: 22, y: 10)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glass: some View {
        if let backdrop {
            GeometryReader { g in
                let f = g.frame(in: .named(Self.space))
                backdrop.offset(x: -f.minX, y: -f.minY)
            }
            .clipShape(shape)
        } else {
            Color.clear.glassEffect(.regular, in: shape)
        }
    }

    /// A lit upper rim gives the slab thickness and keeps it visible on a black desktop.
    private var edge: some View {
        shape.strokeBorder(
            LinearGradient(colors: comfort.moreContrast ? [Ink.ivory.opacity(0.85)] : [Ink.ivory.opacity(0.30), Ink.ivory.opacity(0.10)],
                           startPoint: .top, endPoint: .bottom),
            lineWidth: 1)
    }
}
