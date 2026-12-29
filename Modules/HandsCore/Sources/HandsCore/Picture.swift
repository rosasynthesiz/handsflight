#if canImport(CoreGraphics)
import CoreGraphics

public typealias Picture = CGImage
#else
import Foundation

/// A picture of the screen where there is no CoreGraphics: four bytes for each pixel, red first, without gaps between the rows.
public final class Picture: Sendable {
    public let width: Int, height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * 4)
        (self.width, self.height, self.pixels) = (width, height, pixels)
    }

    /// Each new pixel is the mean of the old ones that it covers.
    public func resized(width w: Int, height h: Int) -> Picture {
        var out = [UInt8](repeating: 255, count: w * h * 4)
        pixels.withUnsafeBufferPointer { p in
            for y in 0..<h {
                let y0 = y * height / h, y1 = max(y0 + 1, (y + 1) * height / h)
                for x in 0..<w {
                    let x0 = x * width / w, x1 = max(x0 + 1, (x + 1) * width / w)
                    var sum = (0, 0, 0)
                    for row in y0..<y1 { for i in x0..<x1 {
                        let at = (row * width + i) * 4
                        sum.0 += Int(p[at]); sum.1 += Int(p[at + 1]); sum.2 += Int(p[at + 2])
                    } }
                    let n = (y1 - y0) * (x1 - x0), to = (y * w + x) * 4
                    out[to] = UInt8(sum.0 / n); out[to + 1] = UInt8(sum.1 / n); out[to + 2] = UInt8(sum.2 / n)
                }
            }
        }
        return Picture(width: w, height: h, pixels: out)
    }

    /// The app sets this at the start. Without it the model gets no picture. Another program may do the work, so it is waited for without holding a thread.
    nonisolated(unsafe) public static var jpeg: @Sendable (Picture, Double) async -> Data? = { _, _ in nil }
}
#endif
