import CoreGraphics
import Foundation

/// Five marks, one per finger. Every state is a different arrangement of the same five, so a change of state is a movement.
public struct Mark: Equatable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    /// Radians, clockwise.
    public var turn: Double = 0
    public var alpha: Double = 1
    /// 0 ivory, 1 accent.
    public var warm: Double = 0

    func mixed(_ o: Mark, _ k: Double) -> Mark {
        func m(_ a: Double, _ b: Double) -> Double { a + (b - a) * k }
        return Mark(x: m(x, o.x), y: m(y, o.y), w: m(w, o.w), h: m(h, o.h), turn: m(turn, o.turn), alpha: m(alpha, o.alpha), warm: m(warm, o.warm))
    }
}

public enum Marks {
    /// Marks live in a square of this side, origin top-left.
    public static let box = 28.0
    static let turnTime = 1.5
    static let beatTime = 1.1

    public static func pose(_ mode: PillMode, time t: Double = 0, level: Double = 0, still: Bool = false) -> [Mark] {
        let c = box / 2
        switch mode {
        case .hidden, .off, .rest:
            return (0..<5).map { Mark(x: c + Double($0 - 2) * 5.6, y: c, w: 3.4, h: 3.4, alpha: mode == .off ? 0.4 : 0.85) }
        case .hearing:
            let share = [0.55, 0.85, 1.0, 0.75, 0.5], pace = [9.1, 11.3, 8.3, 12.7, 10.1]
            return (0..<5).map { i in
                let sway = still ? 1 : 0.8 + 0.2 * sin(t * pace[i] + Double(i) * 1.7)
                return Mark(x: c + Double(i - 2) * 5.6, y: c, w: 3.2, h: 5 + 21 * level * share[i] * sway)
            }
        case .thinking:
            let spin = still ? 0 : t / turnTime * 2 * .pi
            return (0..<5).map { i in
                let a = spin - Double(i) * 2 * .pi / 5 - .pi / 2
                return Mark(x: c + 9 * cos(a), y: c + 9 * sin(a), w: 5, h: 5, alpha: 1 - Double(i) * 0.16)
            }
        case .acting:
            return (0..<5).map { _ in Mark(x: c, y: c, w: 12, h: 12, warm: 1) }
        case .asking:
            // An open, raised hand.
            return [Mark(x: 4.6, y: 18.2, w: 3.6, h: 9.5, turn: -0.62),
                    Mark(x: 9.8, y: 13.0, w: 3.6, h: 17),
                    Mark(x: 14.8, y: 11.8, w: 3.6, h: 20),
                    Mark(x: 19.8, y: 12.8, w: 3.6, h: 17.6),
                    Mark(x: 24.6, y: 15.4, w: 3.4, h: 12.6)]
        case .paused:
            return (0..<5).map { Mark(x: $0 < 2 ? c - 4.6 : c + 4.6, y: c, w: 4.6, h: 16, alpha: 1) }
        case .problem:
            return (0..<5).map { $0 < 4 ? Mark(x: c, y: c - 3.4, w: 4, h: 14) : Mark(x: c, y: c + 9, w: 4, h: 4) }
        }
    }

    /// A press ring that leaves the disc while the hands work. `age` runs from the last real step.
    static func ring(age: Double) -> (radius: Double, alpha: Double) {
        let k = (age / beatTime).truncatingRemainder(dividingBy: 1)
        return (6 + 7 * (1 - pow(1 - k, 2.4)), 0.85 * pow(1 - k, 1.5))
    }
}

/// Moves the five marks from one state to the next.
public struct MarkMotion: Equatable, Sendable {
    static let time = 0.32
    public private(set) var mode: PillMode = .hidden
    private var last: PillMode = .hidden
    private var changed = -1.0
    public var beat = 0.0
    public init(_ mode: PillMode = .hidden) { self.mode = mode; last = mode }

    public mutating func go(_ m: PillMode, at t: Double) {
        guard m != mode else { return }
        last = mode; mode = m; changed = t
        if m == .acting { beat = t }
    }
    /// 0 just after a change, 1 once the marks are in place.
    func arrived(at t: Double) -> Double { min(max((t - changed) / Self.time, 0), 1) }

    public func marks(at t: Double, level: Double, still: Bool) -> [Mark] {
        let to = Marks.pose(mode, time: t, level: level, still: still)
        let k = arrived(at: t)
        if still || k >= 1 { return to }
        let eased = 1 - pow(1 - k, 3)
        return zip(Marks.pose(last, time: t, level: level), to).map { $0.mixed($1, eased) }
    }
}
