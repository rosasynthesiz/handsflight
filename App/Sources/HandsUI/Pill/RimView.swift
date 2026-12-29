import HandsCore
import SwiftUI

/// The pill's edge says the same as the five marks, large enough to catch from the corner of an eye:
/// it glows with the voice, a light runs round it while thinking, and it is lit in the accent while the hands work.
struct RimView: View {
    var motion: MarkMotion
    var radius: CGFloat
    var level: (Double) -> Double
    var frozenAt: Double?
    @Environment(\.comfort) private var comfort

    private var moves: Bool { motion.mode == .hearing || (motion.mode == .thinking && !comfort.reduceMotion) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !moves || frozenAt != nil)) { _ in
            Canvas { draw($0, $1, at: frozenAt ?? Mono.now) }
        }
        .animation(comfort.fade, value: motion.mode)
        .accessibilityHidden(true)
    }

    private func draw(_ g: GraphicsContext, _ size: CGSize, at t: Double) {
        // Wide enough to stand out from the bright border that Increase Contrast adds.
        let width = comfort.moreContrast ? 3.5 : 1.5
        let edge = Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: width / 2, dy: width / 2),
                        cornerRadius: radius - width / 2, style: .continuous)
        switch motion.mode {
        case .hearing:
            g.stroke(edge, with: .color(Ink.ivory.opacity(0.7 * level(t))), lineWidth: width)
        case .thinking where comfort.reduceMotion:
            g.stroke(edge, with: .color(Ink.ivory.opacity(0.45)), lineWidth: width)
        case .thinking:
            // Shorter and shorter strokes on top of each other: a soft tail with no seams.
            let head = (t / Marks.turnTime / 1.4).truncatingRemainder(dividingBy: 1), tail = 0.3, layers = 16
            for i in 0..<layers {
                let from = head - tail * pow(1 - Double(i) / Double(layers), 1.4)
                for (a, b) in from < 0 ? [(from + 1, 1), (0, head)] : [(from, head)] {
                    g.stroke(edge.trimmedPath(from: a, to: b), with: .color(Ink.ivory.opacity(0.14)),
                             style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
        case .acting:
            g.stroke(edge, with: .color(Ink.accent.opacity(0.9)), lineWidth: width)
        default: break
        }
    }
}
