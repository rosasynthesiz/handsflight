#if canImport(CoreText)
import CoreGraphics
import CoreText
#endif
import Foundation
import HandsCore

struct Ink {
    var r: CGFloat, g: CGFloat, b: CGFloat
    init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { (self.r, self.g, self.b) = (r, g, b) }
}

/// Draws the practice screen, from the top left.
final class Pen {
    var alpha: CGFloat = 1

    #if canImport(CoreText)
    private let ctx: CGContext

    init(width: Int, height: Int) {
        ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }

    private func color(_ i: Ink) -> CGColor { CGColor(srgbRed: i.r / 255, green: i.g / 255, blue: i.b / 255, alpha: 1) }

    func box(_ r: CGRect, _ fill: Ink, stroke: Ink? = nil, radius: CGFloat = 6) {
        let radius = min(radius, r.width / 2, r.height / 2)
        let path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.setAlpha(alpha)
        ctx.addPath(path); ctx.setFillColor(color(fill)); ctx.fillPath()
        if let stroke { ctx.setLineWidth(1); ctx.addPath(path); ctx.setStrokeColor(color(stroke)); ctx.strokePath() }
    }

    func text(_ s: String, _ r: CGRect, _ c: Ink, centered: Bool = false, size: CGFloat = 14) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color(c),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState(); ctx.setAlpha(alpha); ctx.clip(to: r)
        ctx.textPosition = CGPoint(x: centered ? r.midX - width / 2 : r.minX + 8, y: r.midY + size * 0.36)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func arc(_ center: CGPoint, radius: CGFloat, from: CGFloat, length: CGFloat, _ c: Ink) {
        ctx.setAlpha(alpha); ctx.setStrokeColor(color(c)); ctx.setLineWidth(5)
        ctx.addArc(center: center, radius: radius, startAngle: from, endAngle: from + length, clockwise: false)
        ctx.strokePath()
    }

    func picture() -> Picture { ctx.makeImage()! }

    #else
    // No fonts here: each letter is a small pattern of its own, so that other words look different. Real models need the Mac's picture.
    private let width: Int, height: Int
    private var pixels: [UInt8]

    init(width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        pixels = [UInt8](repeating: 255, count: width * height * 4)
    }

    private func fill(_ r: CGRect, _ c: Ink, _ a: CGFloat) {
        let x0 = max(0, Int(r.minX.rounded())), x1 = min(width, Int(r.maxX.rounded())), y0 = max(0, Int(r.minY.rounded())), y1 = min(height, Int(r.maxY.rounded()))
        guard x0 < x1, y0 < y1 else { return }
        let k = Int(a * 256), add = (Int(c.r) * k, Int(c.g) * k, Int(c.b) * k), keep = 256 - k
        pixels.withUnsafeMutableBufferPointer { p in
            guard let top = p.baseAddress else { return }
            let bytes = (x1 - x0) * 4, first = top + (y0 * width + x0) * 4
            if k == 256 {
                // The plain parts of a screen: one row, and then copies of it.
                for i in stride(from: 0, to: bytes, by: 4) { first[i] = UInt8(c.r); first[i + 1] = UInt8(c.g); first[i + 2] = UInt8(c.b) }
                for y in 1..<max(1, y1 - y0) { memcpy(first + y * width * 4, first, bytes) }
                return
            }
            for y in 0..<(y1 - y0) { for i in stride(from: y * width * 4, to: y * width * 4 + bytes, by: 4) {
                first[i] = UInt8((Int(first[i]) * keep + add.0) >> 8)
                first[i + 1] = UInt8((Int(first[i + 1]) * keep + add.1) >> 8)
                first[i + 2] = UInt8((Int(first[i + 2]) * keep + add.2) >> 8)
            } }
        }
    }

    func box(_ r: CGRect, _ fill: Ink, stroke: Ink? = nil, radius: CGFloat = 6) {
        if let stroke { self.fill(r, stroke, alpha) }
        self.fill(stroke == nil ? r : r.insetBy(dx: 1, dy: 1), fill, alpha)
    }

    func text(_ s: String, _ r: CGRect, _ c: Ink, centered: Bool = false, size: CGFloat = 14) {
        let step = (size * 0.55).rounded(), dot = size / 8
        var x = centered ? r.midX - step * CGFloat(s.count) / 2 : r.minX + 8
        for letter in s.unicodeScalars {
            if x + step > r.maxX { return }
            if !letter.properties.isWhitespace {
                var bits = letter.value &* 2_654_435_761
                for n in 0..<15 {
                    if bits & 3 != 0 {
                        fill(CGRect(x: x + CGFloat(n % 3) * dot, y: r.midY + (CGFloat(n / 3) - 2.5) * dot, width: dot, height: dot), c, alpha * CGFloat(bits & 3) / 3)
                    }
                    bits = bits >> 2 | bits << 30
                }
            }
            x += step
        }
    }

    func arc(_ center: CGPoint, radius: CGFloat, from: CGFloat, length: CGFloat, _ c: Ink) {
        for a in stride(from: from, to: from + length, by: 0.1) {
            fill(CGRect(x: center.x + radius * cos(a) - 2.5, y: center.y + radius * sin(a) - 2.5, width: 5, height: 5), c, alpha)
        }
    }

    func picture() -> Picture { Picture(width: width, height: height, pixels: pixels) }
    #endif
}
