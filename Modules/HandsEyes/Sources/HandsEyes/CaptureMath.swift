#if canImport(AppKit)
import CoreGraphics

/// The display with the largest share of the window, or nil when it is on none. Both in global points.
func displayHolding(_ window: CGRect, among displays: [(id: CGDirectDisplayID, bounds: CGRect)]) -> CGDirectDisplayID? {
    func shared(_ b: CGRect) -> CGFloat {
        let i = b.intersection(window)
        return i.isNull ? 0 : i.width * i.height
    }
    guard let best = displays.max(by: { shared($0.bounds) < shared($1.bounds) }), shared(best.bounds) > 0 else { return nil }
    return best.id
}

/// Pixel size to capture: native size, shrunk so the long side is at most `maxSide`.
func outputSize(points: CGSize, scale: CGFloat, maxSide: Int) -> (width: Int, height: Int) {
    let w = points.width * scale, h = points.height * scale
    let k = min(1, CGFloat(maxSide) / max(w, h, 1))
    return (max(1, Int((w * k).rounded())), max(1, Int((h * k).rounded())))
}

/// Output-buffer pixels (top-left origin) to global points.
func globalRect(pixels r: CGRect, buffer: CGSize, bounds: CGRect) -> CGRect {
    let sx = bounds.width / max(buffer.width, 1), sy = bounds.height / max(buffer.height, 1)
    return CGRect(x: bounds.minX + r.minX * sx, y: bounds.minY + r.minY * sy, width: r.width * sx, height: r.height * sy)
}

/// A host-clock timestamp on the Mono clock, by its age.
func monoTime(presented: Double, hostNow: Double, monoNow: Double) -> Double {
    monoNow - max(0, hostNow - presented)
}
#endif
