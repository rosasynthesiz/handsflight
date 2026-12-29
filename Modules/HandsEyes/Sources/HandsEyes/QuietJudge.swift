import Foundation

/// Decides whether a change is big enough to break "the screen is quiet". All sizes are in global points.
public enum QuietJudge {
    /// A text caret: very thin, up to a large-font line height.
    public static let maxCaretWidth: CGFloat = 4
    public static let maxCaretHeight: CGFloat = 64
    /// A menu bar clock or similar one-line readout.
    public static let maxTinyWidth: CGFloat = 200
    public static let maxTinyHeight: CGFloat = 32
    public static let maxTinyTotalArea: CGFloat = 6000
    public static let maxTinyRects = 4

    public static func isSignificant(_ changes: [CGRect]) -> Bool {
        if changes.isEmpty { return false }
        if changes.count > maxTinyRects { return true }
        var area: CGFloat = 0
        for r in changes {
            let caret = r.width <= maxCaretWidth && r.height <= maxCaretHeight
            let readout = r.width <= maxTinyWidth && r.height <= maxTinyHeight
            if !caret && !readout { return true }
            area += r.width * r.height
        }
        return area > maxTinyTotalArea
    }
}
