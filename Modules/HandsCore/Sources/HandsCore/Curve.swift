#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The way of a pen: a smooth line that goes through every point it is given.
public enum Curve {
    /// - Parameters:
    ///   - points: a point given twice in a row is a sharp corner.
    ///   - step: how far apart the places on the way are, at most.
    /// - Returns: the places in their order, with the first and the last point as they are.
    public static func through(_ points: [CGPoint], step: CGFloat) -> [CGPoint] {
        var parts: [[CGPoint]] = [[]]
        for p in points where p.x.isFinite && p.y.isFinite {
            if let last = parts[parts.count - 1].last, distance(last, p) < 0.5 {
                if parts[parts.count - 1].count > 1 { parts.append([last]) }
            } else { parts[parts.count - 1].append(p) }
        }
        var way: [CGPoint] = []
        for part in parts {
            let next = smooth(part, max(step, 0.5))
            way += way.isEmpty ? next[...] : next.dropFirst()
        }
        return way
    }

    private static func smooth(_ p: [CGPoint], _ step: CGFloat) -> [CGPoint] {
        guard p.count > 1 else { return p }
        // A line that ends where it began is round there too.
        let isClosed = p.count > 3 && distance(p[0], p[p.count - 1]) < 1.5
        var way = [p[0]]
        for i in 0..<(p.count - 1) {
            let a = p[i], b = p[i + 1]
            let before = i > 0 ? p[i - 1] : isClosed ? p[p.count - 2] : beyond(a, b)
            let after = i + 2 < p.count ? p[i + 2] : isClosed ? p[1] : beyond(b, a)
            let n = max(1, Int((distance(a, b) / step).rounded(.up)))
            for k in 1...n { way.append(k == n ? b : between(before, a, b, after, CGFloat(k) / CGFloat(n))) }
        }
        return way
    }

    /// Catmull and Rom's curve in its centripetal form: it makes no loops and does not swing out where points lie close together.
    private static func between(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ f: CGFloat) -> CGPoint {
        func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { max(distance(a, b).squareRoot(), 0.0001) }
        let t1 = gap(p0, p1), t2 = t1 + gap(p1, p2), t3 = t2 + gap(p2, p3), t = t1 + (t2 - t1) * f
        func mix(_ a: CGPoint, _ b: CGPoint, _ from: CGFloat, _ to: CGFloat) -> CGPoint {
            let w = (t - from) / (to - from)
            return CGPoint(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w)
        }
        let a1 = mix(p0, p1, 0, t1), a2 = mix(p1, p2, t1, t2), a3 = mix(p2, p3, t2, t3)
        return mix(mix(a1, a2, 0, t2), mix(a2, a3, t1, t3), t1, t2)
    }

    /// The point on the other side of `a`, as far away as `b`.
    private static func beyond(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: 2 * a.x - b.x, y: 2 * a.y - b.y) }
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
