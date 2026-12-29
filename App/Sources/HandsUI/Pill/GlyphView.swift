import HandsCore
import SwiftUI

/// Draws the five marks. Runs at the display's own rate while something moves, and not at all when nothing does.
struct GlyphView: View {
    var motion: MarkMotion
    var level: (Double) -> Double
    /// Previews pass a fixed moment.
    var frozenAt: Double?
    @Environment(\.comfort) private var comfort
    @State private var settled = false

    private var moves: Bool { [.hearing, .thinking, .acting].contains(motion.mode) || !settled }

    var body: some View {
        Group {
            if let frozenAt {
                Canvas { draw($0, $1, at: frozenAt) }
            } else {
                TimelineView(.animation(paused: !moves)) { _ in
                    Canvas { draw($0, $1, at: Mono.now) }
                }
            }
        }
        .task(id: motion.mode) {
            settled = false
            try? await Task.sleep(for: .seconds(MarkMotion.time + 0.1))
            if !Task.isCancelled { settled = true }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ g: GraphicsContext, _ size: CGSize, at t: Double) {
        var g = g
        g.scaleBy(x: size.width / Marks.box, y: size.height / Marks.box)
        let marks = motion.marks(at: t, level: level(t), still: comfort.reduceMotion)
        if motion.mode == .acting {
            let r = comfort.reduceMotion ? (radius: 11.0, alpha: 0.55) : Marks.ring(age: t - motion.beat)
            let box = CGRect(x: Marks.box / 2 - r.radius, y: Marks.box / 2 - r.radius, width: r.radius * 2, height: r.radius * 2)
            g.stroke(Path(ellipseIn: box), with: .color(Ink.accent.opacity(r.alpha * motion.arrived(at: t))), lineWidth: 1.6)
        }
        for m in marks {
            var one = g
            one.translateBy(x: m.x, y: m.y)
            one.rotate(by: .radians(m.turn))
            let shape = Path(roundedRect: CGRect(x: -m.w / 2, y: -m.h / 2, width: m.w, height: m.h), cornerRadius: min(m.w, m.h) / 2)
            one.fill(shape, with: .color(Ink.ivory.mix(with: Ink.accent, by: m.warm).opacity(m.alpha)))
        }
    }
}

/// One still moment of a change of state, for the previews.
public struct MarksFrame: View {
    var motion: MarkMotion
    var at: Double
    public init(from: PillMode, to: PillMode, at: Double) {
        var m = MarkMotion(from); m.go(to, at: 0)
        motion = m; self.at = at
    }
    public var body: some View {
        GlyphView(motion: motion, level: { 0.5 + 0.4 * sin($0 * 14) }, frozenAt: at).frame(width: 56, height: 56)
    }
}
