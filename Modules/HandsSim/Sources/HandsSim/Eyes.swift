#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

private struct Paint: Equatable {
    var rect: CGRect
    var role: String
    var label: String
    var value: String
    var style: SimStyle
    var focused: Bool
    var enabled: Bool
    /// Fade-in step 0...4 of a newly shown layout.
    var fade: Int
}

public final class SimEyes: ScreenSource, @unchecked Sendable {
    public static let animationMs = 120.0
    private let world: SimWorld
    private let dark: Bool
    private let lock = NSLock()
    private let out = Broadcast<ScreenFrame>(keep: 1)
    private var pump: Task<Void, Never>?
    private var paints: [Paint] = []
    private var layout: [String] = []
    private var layoutAt = 0.0
    private var frame: ScreenFrame?
    private var changedAt = 0.0

    public init(world: SimWorld, dark: Bool = false) { self.world = world; self.dark = dark }

    public func start() async throws {
        let task = Task.detached { [weak self] in
            while !Task.isCancelled {
                _ = self?.capture()
                try? await Task.sleep(for: .milliseconds(12))
            }
        }
        lock.withLock { pump?.cancel(); pump = task }
    }
    public func stop() async { pump?.cancel(); out.finish() }
    public func latest() -> ScreenFrame? { capture() }
    public func frames() -> AsyncStream<ScreenFrame> { out.stream() }

    public func settled(after: Double, quietMs: Int, timeoutMs: Int) async -> ScreenFrame? {
        let deadline = Mono.now + Double(timeoutMs) / 1000
        while !Task.isCancelled {
            let f = capture()
            let since = lock.withLock { max(changedAt, after) }
            if f.time > after && Mono.now - since >= Double(quietMs) / 1000 || Mono.now >= deadline { return f }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    private func capture() -> ScreenFrame {
        lock.lock(); defer { lock.unlock() }
        let now = Mono.now
        let state = world.state
        let controls = world.controls(now: now)
        let keys = controls.map(\.key)
        if keys != layout { layout = keys; layoutAt = frame == nil ? 0 : now }
        let fade = min(4, Int(world.clock.ms(since: layoutAt, now: now) / (Self.animationMs / 4)))
        let next = controls.map {
            Paint(rect: $0.frame, role: $0.role, label: $0.label,
                  value: $0.secure ? String(repeating: "•", count: state.value($0.key).count) : ($0.value ?? ""),
                  style: $0.style, focused: state.focus == $0.key, enabled: $0.enabled, fade: fade)
        }
        if let old = frame, next == paints {
            return ScreenFrame(seq: old.seq, time: now, image: old.image, bounds: old.bounds, changed: 0, changedRect: nil)
        }
        let dirty = next.filter { !paints.contains($0) }.map(\.rect) + paints.filter { !next.contains($0) }.map(\.rect)
        let rect = frame == nil ? SimWorld.screen : dirty.reduce(CGRect.null) { $0.union($1) }.intersection(SimWorld.screen)
        paints = next
        let share = rect.isNull ? 0 : Double(rect.width * rect.height / (SimWorld.screen.width * SimWorld.screen.height))
        let f = ScreenFrame(seq: (frame?.seq ?? 0) + 1, time: now, image: draw(next, title: state.front),
                            bounds: SimWorld.screen, changed: share, changedRect: rect.isNull ? nil : rect)
        frame = f; changedAt = now
        out.send(f)
        return f
    }

    private func draw(_ paints: [Paint], title: String) -> Picture {
        let size = SimWorld.screen.size
        let pen = Pen(width: Int(size.width), height: Int(size.height))
        let ink = dark ? Ink(236, 236, 240) : Ink(28, 28, 32)
        let face = dark ? Ink(70, 70, 78) : Ink(255, 255, 255)
        let edge = dark ? Ink(110, 110, 120) : Ink(190, 190, 198)
        let blue = Ink(10, 110, 255), white = Ink(255, 255, 255)

        pen.box(SimWorld.screen, dark ? Ink(20, 24, 40) : Ink(120, 160, 210), radius: 0)
        pen.box(CGRect(x: 0, y: 0, width: size.width, height: 24), dark ? Ink(40, 40, 46) : Ink(240, 240, 244), radius: 0)
        pen.box(SimWorld.window, dark ? Ink(44, 44, 50) : Ink(246, 246, 248), radius: 12)
        pen.text(title, CGRect(x: SimWorld.window.minX, y: SimWorld.window.minY, width: SimWorld.window.width, height: 30), ink, centered: true)

        for p in paints {
            pen.alpha = (p.enabled ? 1 : 0.4) * (0.2 + 0.2 * CGFloat(p.fade))
            switch p.role {
            case "button", "tab", "menuitem", "menu", "link", "row":
                var fill = face, label = ink
                if p.style == .primary { fill = blue; label = white }
                if p.style == .danger { fill = Ink(215, 60, 50); label = white }
                if p.style == .go { fill = Ink(40, 170, 80); label = white }
                if !p.value.isEmpty && p.role == "tab" { fill = blue; label = white }
                pen.box(p.rect, fill, stroke: edge)
                pen.text(p.label, p.rect, label, centered: p.role != "row" && p.role != "menuitem")
            case "field":
                pen.box(p.rect, face, stroke: p.focused ? blue : edge)
                pen.text(p.label, CGRect(x: p.rect.minX - 8, y: p.rect.minY - 18, width: p.rect.width, height: 16), ink, size: 11)
                pen.text(p.value + (p.focused ? "|" : ""), p.rect, ink)
            case "popup":
                pen.box(p.rect, face, stroke: edge)
                pen.text("\(p.label): \(p.value)  ▾", p.rect, ink)
            case "slider":
                pen.text("\(p.label) \(p.value)", CGRect(x: p.rect.minX - 8, y: p.rect.minY - 18, width: p.rect.width, height: 16), ink, size: 12)
                pen.box(CGRect(x: p.rect.minX, y: p.rect.midY - 3, width: p.rect.width, height: 6), edge, radius: 3)
                let x = p.rect.minX + p.rect.width * CGFloat(Int(p.value) ?? 0) / 100
                pen.box(CGRect(x: x - 9, y: p.rect.midY - 9, width: 18, height: 18), blue, radius: 9)
            case "list":
                pen.box(p.rect, face, stroke: edge)
            case "image":
                pen.arc(CGPoint(x: p.rect.midX, y: p.rect.midY), radius: 24, from: CGFloat(Int(p.value) ?? 0) * .pi / 4, length: 4, ink)
            default:
                pen.text(p.value.isEmpty ? p.label : "\(p.label): \(p.value)", p.rect, ink)
            }
        }
        return pen.picture()
    }
}
