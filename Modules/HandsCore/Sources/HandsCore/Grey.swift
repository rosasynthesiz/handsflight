#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The brightness of a picture, or of a part of it, at a size of its own.
public struct Grey: Sendable {
    /// 0 is black and 1 is white, row by row.
    public let values: [Float], width: Int, height: Int

    /// - Parameters:
    ///   - part: in pixels of the picture, from the top left.
    ///   - longer: how many pixels the longer side gets.
    public init?(_ image: Picture, part: CGRect? = nil, longer: Int) {
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height), r = (part ?? all).intersection(all).integral
        guard r.width >= 8, r.height >= 8 else { return nil }
        let k = CGFloat(longer) / max(r.width, r.height)
        let w = max(1, Int((r.width * k).rounded())), h = max(1, Int((r.height * k).rounded()))
        #if canImport(CoreGraphics)
        guard let cut = image.cropping(to: r) else { return nil }
        var out = [UInt8](repeating: 0, count: w * h)
        let ok = out.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { return nil }
        values = out.map { Float($0) / 255 }
        #else
        // Between two pixels the brightness goes over smoothly, so that a small picture gets no steps.
        let p = image.pixels
        func at(_ x: Int, _ y: Int) -> Float {
            let i = (min(max(y, 0), image.height - 1) * image.width + min(max(x, 0), image.width - 1)) * 4
            return (Float(p[i]) * 0.299 + Float(p[i + 1]) * 0.587 + Float(p[i + 2]) * 0.114) / 255
        }
        var out: [Float] = []
        out.reserveCapacity(w * h)
        for y in 0..<h { for x in 0..<w {
            let sx = Float(r.minX) + (Float(x) + 0.5) / Float(k) - 0.5, sy = Float(r.minY) + (Float(y) + 0.5) / Float(k) - 0.5
            let x0 = Int(sx.rounded(.down)), y0 = Int(sy.rounded(.down)), fx = sx - Float(x0), fy = sy - Float(y0)
            let top = at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx, low = at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx
            out.append(top * (1 - fy) + low * fy)
        } }
        values = out
        #endif
        (width, height) = (w, h)
    }

    /// In square points of black, when this is a picture of that part of the screen.
    public func ink(on area: CGRect) -> CGFloat {
        CGFloat(values.reduce(0) { $0 + 1 - $1 }) / CGFloat(max(values.count, 1)) * area.width * area.height
    }

    /// The evenly coloured rectangle around the middle of a box, both in pixels of this picture.
    public func blank(around box: CGRect) -> CGRect? {
        let b = box.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
        guard b.width > 9, b.height > 9 else { return nil }
        func at(_ x: Int, _ y: Int) -> Float { values[min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)] }
        let core = b.insetBy(dx: b.width * 0.2, dy: b.height * 0.2)
        var seen: [Float] = []
        for i in 0..<20 { for j in 0..<20 { seen.append(at(Int(core.minX + core.width * CGFloat(i) / 19), Int(core.minY + core.height * CGFloat(j) / 19))) } }
        let paper = seen.sorted()[seen.count / 2]
        func isPaper(_ v: Float) -> Bool { abs(v - paper) < 0.02 }
        guard seen.lazy.filter(isPaper).count > 380 else { return nil }
        /// From the middle outwards on five lines. One of them may meet something that lies on the page.
        func edge(_ dx: Int, _ dy: Int) -> Int {
            let ends = (-2...2).map { n -> Int in
                var x = Int(b.midX) + (dx == 0 ? n * Int(b.width) / 8 : 0), y = Int(b.midY) + (dy == 0 ? n * Int(b.height) / 8 : 0), steps = 0
                while x + dx >= 0, y + dy >= 0, x + dx < width, y + dy < height, isPaper(at(x + dx, y + dy)) || isPaper(at(x + 2 * dx, y + 2 * dy)) { x += dx; y += dy; steps += 1 }
                return steps
            }
            return ends.sorted()[2]
        }
        let left = edge(-1, 0), right = edge(1, 0), up = edge(0, -1), down = edge(0, 1)
        return CGRect(x: Int(b.midX) - left, y: Int(b.midY) - up, width: left + right + 1, height: up + down + 1)
    }
}

extension ScreenSource {
    /// From the last picture of the screen, without knowing where a face is.
    public func lines(in area: CGRect, pen: CGFloat?) async -> [[CGPoint]] {
        guard let g = await grey(of: area, longer: 800) else { return [] }
        return LineArt(grey: g.values, width: g.width, height: g.height, pen: pen ?? LineArt.pen).lines
    }
    public func grey(of area: CGRect, longer: Int) async -> Grey? { latest().flatMap { Grey($0.image, part: $0.pixels(area), longer: longer) } }
    public func ink(in area: CGRect) async -> CGFloat? {
        guard let f = latest(), f.bounds.contains(area) else { return nil }
        return await grey(of: area, longer: Int(max(area.width, area.height) * 2))?.ink(on: area)
    }
    public func emptyPage(around box: CGRect) async -> CGRect? {
        guard let all = latest()?.bounds, all.intersects(box), let g = await grey(of: all, longer: Int(max(all.width, all.height))) else { return nil }
        let k = CGFloat(g.width) / all.width
        return g.blank(around: CGRect(x: (box.minX - all.minX) * k, y: (box.minY - all.minY) * k, width: box.width * k, height: box.height * k))
            .map { CGRect(x: all.minX + $0.minX / k, y: all.minY + $0.minY / k, width: $0.width / k, height: $0.height / k) }
    }
}

extension ScreenFrame {
    /// A part of the screen in the pixels of this picture.
    public func pixels(_ area: CGRect) -> CGRect {
        let a = pixelPoint(global: area.origin), b = pixelPoint(global: CGPoint(x: area.maxX, y: area.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}
