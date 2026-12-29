#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A picture of the screen in 96 by 60 greys, to tell whether something that matters has changed.
public struct Thumbnail: Sendable {
    private let greys: [UInt8]
    private static let wide = 96, high = 60

    public init?(_ image: Picture) {
        #if canImport(CoreGraphics)
        var out = [UInt8](repeating: 0, count: Self.wide * Self.high)
        let ok = out.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: Self.wide, height: Self.high, bitsPerComponent: 8, bytesPerRow: Self.wide,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: Self.wide, height: Self.high)); return true
        }
        guard ok else { return nil }
        greys = out
        #else
        let p = image.resized(width: Self.wide, height: Self.high).pixels
        greys = stride(from: 0, to: p.count, by: 4).map { UInt8((Int(p[$0]) * 54 + Int(p[$0 + 1]) * 183 + Int(p[$0 + 2]) * 19) >> 8) }
        #endif
    }

    /// A clock and a blinking text cursor change a spot or two. That is still the same.
    public func same(_ o: Thumbnail) -> Bool {
        zip(greys, o.greys).lazy.filter { abs(Int($0) - Int($1)) > 12 }.prefix(4).count < 4
    }
}
