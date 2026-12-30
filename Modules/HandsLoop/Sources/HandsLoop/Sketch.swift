import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HandsCore

/// A picture on the screen, drawn again with the pen: line after line, as a person would trace it.
extension Runner {
    /// The lines of the picture where they go on the page: as large as fits, in the middle, and not out of shape.
    static func placed(_ lines: [[CGPoint]], from photo: CGRect, onto page: CGRect) -> [[CGPoint]] {
        let long = max(photo.width, photo.height)
        guard long > 0 else { return [] }
        let k = scale(photo, page), size = long * k
        let x = page.midX - photo.width * k / 2, y = page.midY - photo.height * k / 2
        let inside = page.insetBy(dx: 2, dy: 2)
        return lines.compactMap { l in
            let p = l.map { CGPoint(x: x + $0.x * size, y: y + $0.y * size) }
            return p.count > 1 && p.allSatisfy(inside.contains) ? p : nil
        }
    }

    private static func isInPlace(_ photo: CGRect, _ page: CGRect) -> Bool {
        abs(photo.midX - page.midX) < 3 && abs(photo.midY - page.midY) < 3 && abs(photo.width - page.width) < 6 && abs(photo.height - page.height) < 6
    }
    /// A little rim stays free, except where the drawing has to lie on the photo itself.
    private static func scale(_ photo: CGRect, _ page: CGRect) -> CGFloat {
        isInPlace(photo, page) ? 1 : min(page.width / photo.width, page.height / photo.height) * 0.96
    }
    /// A model shows about where the page is. Its real edges are on the screen.
    static func fitted(_ asked: CGRect, _ blank: CGRect?) -> CGRect {
        guard let blank, blank.width > 60, blank.height > 60 else { return asked }
        let both = asked.intersection(blank)
        // A box that is most of the page both ways means the page. A half or a corner is a place on it.
        return both.width > blank.width * 0.55 && both.height > blank.height * 0.55 || min(both.width, both.height) < 60 ? blank.insetBy(dx: 2, dy: 2) : both
    }
    private static func box(_ l: [CGPoint]) -> CGRect { l.reduce(CGRect(origin: l[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) } }
    private static func length(_ l: [CGPoint]) -> CGFloat { zip(l, l.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } }
    private static func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 1.5 }

    /// Something to press that lies on the page. A line that begins there would press it.
    private static func pressable(on page: CGRect, _ map: ScreenMap?) -> [CGRect] {
        (map?.elements ?? []).filter { presses.contains($0.role) && $0.frame.intersects(page) && $0.frame.width * $0.frame.height < page.width * page.height * 0.5 }
            .map { $0.frame.insetBy(dx: -3, dy: -3) }
    }
    private static let presses: Set<String> = ["button", "link", "field", "checkbox", "radio", "popup", "menu", "menuitem", "slider", "tab", "row", "switch"]

    /// The page needs a moment to show a line.
    private var penLookMs: Int { 250 }

    func sketch(_ photo: CGRect, onto asked: CGRect, _ map: ScreenMap?, _ ctx: GateContext) async -> ActionResult {
        let start = Mono.now, page = Self.isInPlace(photo, asked) ? asked : Self.fitted(asked, await parts.eyes.emptyPage(around: asked)), middle = CGPoint(x: page.midX, y: page.midY)
        func end(_ o: ActionResult.Outcome) -> ActionResult { ActionResult(o, point: middle, ms: Mono.ms(since: start), route: "event") }
        guard min(photo.width, photo.height) > 30, min(page.width, page.height) > 60 else { return end(.failed("the boxes for trace are too small. The first one goes round the picture, the second one round the empty page")) }
        show(.acting, "Looking at the picture")
        let taken = Self.pressable(on: page, map)
        func found(_ pen: CGFloat?) async -> [[CGPoint]] {
            Self.placed(await parts.eyes.lines(in: photo, pen: pen), from: photo, onto: page).filter { l in !taken.contains { $0.contains(l[0]) || $0.contains(l[l.count - 1]) } }
        }
        var lines = await found(nil)
        guard lines.count > 3 else { return end(.failed("no clear lines are in that picture. Look where it is, and give its box again")) }
        Trace.shared.mark("sketch", ["lines": Double(lines.count), "ms": Mono.ms(since: start).rounded()])
        var looked = 0.0, percent = -1
        // How dark it was where the first line goes.
        let first = lines[0], around = Self.box(first).insetBy(dx: -10, dy: -10).intersection(page), paper = Self.isInPlace(photo, page) ? nil : await parts.eyes.ink(in: around)
        var n = -1
        while n + 1 < lines.count {
            n += 1
            let line = lines[n]
            func stopped(_ why: String) -> ActionResult { end(.failed("\(why) \(n) of \(lines.count) lines are drawn")) }
            if Task.isCancelled { return end(.cancelled) }
            // The page may be somewhere else after a scroll or a key.
            if hands.wasStirred { return n == 0 ? end(.moved) : stopped("The person used the \(OS.here.computerName).") }
            if hands.wait != nil { guard await hands.free() else { return end(.cancelled) } }
            if Mono.now - looked > 0.5 {
                // A window or a message can come up in the middle of a long drawing.
                if let now = await parts.map.element(at: line[0]) {
                    let place = now.place
                    if let place, !place.bundleID.isEmpty, place.bundleID != ctx.bundleID, !place.bundleID.hasPrefix(ctx.bundleID + ".") { return n == 0 ? end(.moved) : stopped("Another window came up.") }
                    if Self.presses.contains(now.role), now.frame.width * now.frame.height < page.width * page.height * 0.5 { continue }
                }
                looked = Mono.now
                if n * 20 / lines.count != percent { percent = n * 20 / lines.count; show(.acting, "Drawing, \(percent * 5) %") }
            }
            let r = await parts.motor.perform(.draw(line), map: map, window: ctx.draggedOut)
            switch r.outcome {
            case .ok: break
            case .moved, .stale: return n == 0 ? end(r.outcome) : stopped("The window changed.")
            case .failed(let why): return n == 0 ? end(.failed(why)) : stopped(why + ".")
            case .cancelled: return end(.cancelled)
            }
            guard n == 0, let paper else { continue }
            // The first line shows how wide the pen is, or that there is none.
            var mark: CGFloat = 0
            for _ in 0..<3 where mark < 0.12 {
                do { try await Task.sleep(for: .milliseconds(penLookMs)) } catch { return end(.cancelled) }
                mark = ((await parts.eyes.ink(in: around) ?? paper) - paper) / max(Self.length(first), 1)
            }
            guard mark >= 0.12 else { return end(.failed("the first line left no mark on the page. Choose the pen first, and look whether it is chosen")) }
            let pen = min(max(mark * 1.1 / (max(photo.width, photo.height) * Self.scale(photo, page)), 0.0007), 0.006)
            Trace.shared.mark("sketch.pen", ["points": Double(mark * 11).rounded() / 10])
            guard abs(pen - LineArt.pen) > LineArt.pen * 0.15 else { continue }
            let better = await found(pen).filter { l in !(Self.isNear(l[0], first[0]) && Self.isNear(l[l.count - 1], first[first.count - 1])) && !(Self.isNear(l[0], first[first.count - 1]) && Self.isNear(l[l.count - 1], first[0])) }
            if better.count > 3 { lines = [first] + better }
        }
        work.add(.note, "The drawing is there: \(lines.count) lines. Look at it. Do not trace it a second time.")
        return end(.ok)
    }
}
