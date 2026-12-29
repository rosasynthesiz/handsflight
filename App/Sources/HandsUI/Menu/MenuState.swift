import AppKit
import HandsCore
import SwiftUI

/// The menu for one snapshot: which lines it has and which of them can be used.
public struct MenuState: Equatable, Sendable {
    public enum Item: String, CaseIterable, Sendable {
        case listen, silence, pause, resume, remember, stop, type, jobs, ears, model, setup, quit
    }
    public var title: String
    public var items: [Item]

    /// - Parameter typesOnly: the person chose to do without the microphone.
    public init(_ s: SessionSnapshot, typesOnly: Bool = false) {
        let running = PillState(s).taskRuns
        title = switch s.phase {
        case .off where s.opening, .idle where s.opening && s.note == nil && s.problem == nil: "Getting ready"
        case .off: typesOnly ? "Ready for typing" : "Not listening"
        case .idle where s.note?.kind == .question: "Waiting for your answer"
        case .idle where s.deaf && s.problem == nil: typesOnly ? "Ready for typing" : "Not listening"
        case .idle: s.problem == nil ? "Ready" : "Needs attention"
        case .hearing where s.unsure, .thinking where s.unsure: "Listening"
        case .hearing: "Hearing you"
        case .thinking: "Thinking"
        case .acting: "Working"
        case .confirming: "Waiting for your answer"
        case .paused: "Paused"
        case .failed: "Needs attention"
        }
        // Numbers only. What was said stays in the pill.
        if running, s.steps > 0 { title += ", \(s.steps) step\(s.steps == 1 ? "" : "s")" }
        if running, s.usd >= 0.001 { title += ", $" + String(format: "%.3f", s.usd) }
        items = s.opening && !running ? [.silence] : [.off, .failed].contains(s.phase) || (s.deaf && !running) ? [.listen] : [s.phase == .paused ? .resume : .pause, s.deaf ? .listen : .silence]
        if s.canGoOn, s.phase == .idle { items.removeAll { $0 == .pause }; items.insert(.resume, at: 0) }
        if s.canRemember, s.phase == .idle { items.insert(.remember, at: 0) }
        if running { items.insert(.stop, at: 0) }
        if typesOnly { items.removeAll { $0 == .listen || $0 == .silence } }
        items += [.type, .jobs, .ears, .model, .setup, .quit]
    }
}

/// The menu bar picture: the same five marks as the pill, standing still.
public enum MenuIcon {
    static let side = 18.0

    public static func image(_ mode: PillMode) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            draw(mode, g)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(_ mode: PillMode, _ g: CGContext) {
        let full = CGRect(x: 0, y: 0, width: side, height: side)
        g.setAlpha(mode == .hidden || mode == .off ? 0.45 : 1)
        // Ready is the raised hand; waiting for an answer is the same hand cut out of a solid tile, so it cannot be missed.
        let asking = mode == .asking, hand = [.hidden, .off, .rest, .asking].contains(mode)
        if asking {
            g.addPath(CGPath(roundedRect: full.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 5, cornerHeight: 5, transform: nil))
            g.fillPath()
            g.setBlendMode(.clear)
        }
        if mode == .acting {
            g.setLineWidth(1.5)
            g.strokeEllipse(in: full.insetBy(dx: 1.5, dy: 1.5))
        }
        let room = asking ? 12.5 : side, k = room / Marks.box
        g.translateBy(x: (side - room) / 2, y: (side - room) / 2)
        for m in Marks.pose(hand ? .asking : mode, level: 0.85, still: true) {
            let w = max(m.w * k, 1.7) * (mode == .acting ? 0.9 : 1), h = max(m.h * k, 1.7) * (mode == .acting ? 0.9 : 1)
            g.saveGState()
            g.translateBy(x: m.x * k, y: m.y * k)
            g.rotate(by: m.turn)
            g.addPath(CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h),
                             cornerWidth: min(w, h) / 2, cornerHeight: min(w, h) / 2, transform: nil))
            g.fillPath()
            g.restoreGState()
        }
    }
}
