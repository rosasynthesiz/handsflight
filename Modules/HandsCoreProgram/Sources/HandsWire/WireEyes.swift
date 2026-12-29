#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import HandsEyes

/// The pictures of the screen, as the shell sends them.
final class WireFeed: FrameFeed, @unchecked Sendable {
    private let wire: Wire, maxSide: Int
    /// Making and comparing pictures takes some milliseconds, and a stop may be right behind them on the pipe.
    private let work = DispatchQueue(label: "wire.eyes", qos: .userInteractive)
    // Touched only by `work`.
    private var sink: (@Sendable (FeedEvent) -> Void)?
    private var last: (pixels: [UInt8], size: [Double], area: CGRect)?

    init(_ wire: Wire, maxSide: Int) { self.wire = wire; self.maxSide = maxSide }

    func start(_ sink: @escaping @Sendable (FeedEvent) -> Void) async throws {
        work.sync { self.sink = sink; last = nil }
        do { _ = try await wire.ask("eyes", ["on": true, "maxSide": maxSide], within: 10) }
        catch {
            work.sync { self.sink = nil }
            if error is CancellationError { throw error }
            throw EyesError.told((error as? LocalizedError)?.errorDescription ?? "The screen cannot be seen.")
        }
    }

    func stop() async {
        work.sync { sink = nil; last = nil }
        wire.send("eyes")
    }

    /// Takes the messages about pictures. True when this was one.
    func take(_ p: Packet) -> Bool {
        switch p.kind {
        case "frame": work.async { [self] in show(p) }
        case "still": work.async { [self] in if last != nil, let t = p.fields.number("time") { sink?(.idle(time: t)) } }
        case "withheld": work.async { [self] in last = nil; sink?(.withheld) }
        case "eyesFailed": work.async { [self] in last = nil; sink?(.failed(.told(p.fields.string("error") ?? "The screen cannot be seen."))) }
        default: return false
        }
        return true
    }

    private func show(_ p: Packet) {
        // Also for a picture that nobody wants any more, or no other would ever come.
        defer { wire.send("seen", ["seq": p.fields.int("seq") ?? 0]) }
        guard let sink, let size = p.fields.numbers("size"), size.count == 2, let area = p.fields.area("area"), area.width > 0, area.height > 0,
              let time = p.fields.number("time"), let w = Int(exactly: size[0]), let h = Int(exactly: size[1]),
              (1...16384).contains(w), (1...16384).contains(h), p.bytes.count == w * h * 4, let image = Self.picture(p.bytes, w, h) else {
            return Trace.shared.mark("wire.bad-picture")
        }
        let old = last.flatMap { $0.size == size && $0.area == area ? $0.pixels : nil }
        last = (p.bytes, size, area)
        guard let old else { return sink(.picture(image: image, time: time, bounds: area, dirty: nil)) }
        // The system calls more areas changed than really are, and a clock in the corner is not the whole screen.
        let sx = area.width / CGFloat(w), sy = area.height / CGFloat(h)
        let told = p.fields.areas("dirty")?.map {
            CGRect(x: ($0.minX - area.minX) / sx, y: ($0.minY - area.minY) / sy, width: $0.width / sx, height: $0.height / sy).insetBy(dx: -1, dy: -1)
        }
        let real = old.withUnsafeBytes { a in p.bytes.withUnsafeBytes { b in PixelDiff.real(told, old: a, new: b, row: w * 4, size: (w, h)) } }
        if real.isEmpty { return sink(.idle(time: time)) }
        sink(.picture(image: image, time: time, bounds: area, dirty: real.map {
            CGRect(x: area.minX + $0.minX * sx, y: area.minY + $0.minY * sy, width: $0.width * sx, height: $0.height * sy)
        }))
    }

    private static func picture(_ pixels: [UInt8], _ w: Int, _ h: Int) -> Picture? {
        #if canImport(CoreGraphics)
        CGDataProvider(data: Data(pixels) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        #else
        Picture(width: w, height: h, pixels: pixels)
        #endif
    }

    /// Where no library can make a JPEG, the shell does it.
    static func makeJPEGs(with wire: Wire) {
        #if !canImport(CoreGraphics)
        Picture.jpeg = { picture, quality in
            guard let a = try? await wire.ask("jpeg", ["size": [picture.width, picture.height], "quality": quality], bytes: picture.pixels, within: 5),
                  !a.bytes.isEmpty else { return nil }
            return Data(a.bytes)
        }
        #endif
    }
}
