import CoreGraphics
import Foundation

/// Where the person put the pill: the middle of its lower edge, counted from the lower middle of that display.
public struct PillPlace: Codable, Equatable, Sendable {
    public var display: String
    public var dx: Double
    public var up: Double
    public init(display: String, dx: Double, up: Double) { self.display = display; self.dx = dx; self.up = up }
}

public struct Display: Equatable, Sendable {
    public var id: String
    /// Cocoa coordinates, origin bottom-left of the first display.
    public var frame: CGRect
    /// Without the menu bar and the Dock.
    public var visible: CGRect
    public init(id: String, frame: CGRect, visible: CGRect) { self.id = id; self.frame = frame; self.visible = visible }
}

public enum Placement {
    static let gap = 20.0

    /// `displays[0]` is the main one. A display that is gone falls back to it, and `place` stays saved for when it returns.
    public static func anchor(_ place: PillPlace?, on displays: [Display], width: CGFloat, height: CGFloat) -> CGPoint? {
        guard let main = displays.first else { return nil }
        let d = displays.first { $0.id == place?.display } ?? main
        let v = d.visible
        return clamp(CGPoint(x: v.midX + (place?.dx ?? 0), y: v.minY + (place?.up ?? gap)), in: v, width: width, height: height)
    }

    public static func clamp(_ p: CGPoint, in v: CGRect, width: CGFloat, height: CGFloat) -> CGPoint {
        let half = width / 2 + 6
        return CGPoint(x: max(v.minX + half, min(p.x, v.maxX - half)), y: max(v.minY + 6, min(p.y, v.maxY - height - 6)))
    }

    /// The nearest spot where the card leaves `place` free. A place that fills the screen is covered as little as possible.
    public static func clear(_ place: CGRect, from home: CGPoint, on displays: [Display], width: CGFloat, height: CGFloat) -> CGPoint {
        func card(_ p: CGPoint) -> CGRect { CGRect(x: p.x - width / 2, y: p.y, width: width, height: height) }
        func covered(_ p: CGPoint) -> CGFloat {
            let both = card(p).intersection(place)
            return both.isNull ? 0 : both.width * both.height
        }
        guard covered(home) > 0, let v = displays.first(where: { $0.frame.contains(home) })?.visible else { return home }
        let around = [CGPoint(x: home.x, y: place.maxY), CGPoint(x: home.x, y: place.minY - height),
                      CGPoint(x: place.minX - width / 2, y: home.y), CGPoint(x: place.maxX + width / 2, y: home.y)]
        return around.map { clamp($0, in: v, width: width, height: height) }.min {
            (covered($0), hypot($0.x - home.x, $0.y - home.y)) < (covered($1), hypot($1.x - home.x, $1.y - home.y))
        } ?? home
    }

    /// The display under the point, or the nearest one when it was dropped between two.
    public static func remember(_ p: CGPoint, on displays: [Display]) -> PillPlace? {
        func far(_ d: Display) -> CGFloat {
            hypot(max(d.frame.minX - p.x, 0, p.x - d.frame.maxX), max(d.frame.minY - p.y, 0, p.y - d.frame.maxY))
        }
        guard let d = displays.min(by: { far($0) < far($1) }) else { return nil }
        return PillPlace(display: d.id, dx: p.x - d.visible.midX, up: p.y - d.visible.minY)
    }

    /// Session points count from the top left of the main display, windows from its bottom left.
    public static func cocoa(_ p: CGPoint, mainHeight: CGFloat) -> CGPoint { CGPoint(x: p.x, y: mainHeight - p.y) }
    public static func cocoa(_ r: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(origin: cocoa(CGPoint(x: r.minX, y: r.maxY), mainHeight: mainHeight), size: r.size)
    }
}

/// Where the pill stands now: at its home, beside what its card asks about, or where the person pushed the open card.
public struct Standing {
    /// Lower middle of the pill, Cocoa coordinates.
    public private(set) var anchor = CGPoint.zero
    private var pushed: (card: UUID, to: CGPoint)?
    /// Between the card and the ring.
    private static let air: CGFloat = 8

    public init() {}

    public mutating func settle(_ s: PillState, home: PillPlace?, on displays: [Display]) {
        let height = PillLayout.height(s)
        guard let kept = Placement.anchor(home, on: displays, width: PillLayout.wide, height: height) else { return }
        if s.card != pushed?.card { pushed = nil }
        anchor = pushed?.to ?? kept
        guard pushed == nil, let place = s.place else { return }
        let ring = RingWindow.frame(around: place, mainHeight: displays[0].frame.height).insetBy(dx: -Self.air, dy: -Self.air)
        anchor = Placement.clear(ring, from: kept, on: displays, width: PillLayout.wide, height: height)
    }

    mutating func drag(to p: CGPoint) { anchor = p }

    /// The new home, or nil when only the open card was pushed aside.
    mutating func drop(at p: CGPoint, _ s: PillState, on displays: [Display]) -> PillPlace? {
        anchor = p
        guard let card = s.card else { return Placement.remember(p, on: displays) }
        pushed = (card, p)
        return nil
    }
}
