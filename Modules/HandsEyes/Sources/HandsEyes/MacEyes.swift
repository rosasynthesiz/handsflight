#if canImport(AppKit)
import CoreGraphics

public enum DisplayChoice: Equatable, Sendable {
    /// The display that holds the frontmost window.
    case automatic
    case display(CGDirectDisplayID)
}

public extension DisplayEyes {
    convenience init(display: DisplayChoice = .automatic, maxSide: Int = 1280, excluding bundleIDs: [String] = [],
                     mayLook: @escaping @Sendable (_ bundleID: String, _ windowTitle: String) -> Bool = { _, _ in true }) {
        self.init(feed: ScreenKitFeed(display: display, maxSide: maxSide, excluding: bundleIDs, mayLook: mayLook))
    }
}
#endif
