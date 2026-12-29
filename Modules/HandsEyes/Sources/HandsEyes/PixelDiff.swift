#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// macOS reports a glass window as redrawn 30 times a second although no pixel of it changes. Only the pixels tell the truth.
public enum PixelDiff {
    /// The part of each reported area that is really different, in buffer pixels. Areas without a difference are left out.
    /// Both pictures have 4 bytes per pixel and the same `row` and `size`. Without reported areas the whole picture is compared.
    static func real(_ reported: [CGRect]?, old: Data, new: Data, row: Int, size: (width: Int, height: Int)) -> [CGRect] {
        old.withUnsafeBytes { a in new.withUnsafeBytes { b in real(reported, old: a, new: b, row: row, size: size) } }
    }

    public static func real(_ reported: [CGRect]?, old: UnsafeRawBufferPointer, new: UnsafeRawBufferPointer, row: Int, size: (width: Int, height: Int)) -> [CGRect] {
        let whole = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        guard old.count == new.count, new.count >= row * size.height, row >= size.width * 4 else { return reported ?? [whole] }
        return (reported ?? [whole]).compactMap { area in
            let r = area.integral.intersection(whole)
            guard !r.isEmpty, let a = old.baseAddress, let b = new.baseAddress else { return nil }
            let from = Int(r.minX) * 4, count = Int(r.width) * 4
            var top = -1, bottom = 0, left = count, right = 0
            for y in Int(r.minY)..<Int(r.maxY) {
                let p = a + y * row + from, q = b + y * row + from
                if memcmp(p, q, count) == 0 { continue }
                if top < 0 { top = y }
                bottom = y
                var i = 0
                while i < left, p.load(fromByteOffset: i, as: UInt32.self) == q.load(fromByteOffset: i, as: UInt32.self) { i += 4 }
                left = min(left, i)
                var j = count - 4
                while j > right, p.load(fromByteOffset: j, as: UInt32.self) == q.load(fromByteOffset: j, as: UInt32.self) { j -= 4 }
                right = max(right, j)
            }
            guard top >= 0 else { return nil }
            return CGRect(x: Int(r.minX) + left / 4, y: top, width: (right - left) / 4 + 1, height: bottom - top + 1)
        }
    }
}
