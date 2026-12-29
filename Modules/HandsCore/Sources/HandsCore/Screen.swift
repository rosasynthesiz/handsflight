#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// One captured picture of a display. `image` is already scaled for the model.
public struct ScreenFrame: @unchecked Sendable {
    public let seq: UInt64
    /// Monotonic seconds (Mono.now) when the picture was captured, not when it was delivered.
    public let time: Double
    public let image: Picture
    /// The display area the picture covers, in global points.
    public let bounds: CGRect
    /// Share of the picture that changed since the previous frame, 0...1.
    public let changed: Double
    /// Changed area in global points; nil when nothing changed.
    public let changedRect: CGRect?
    public init(seq: UInt64, time: Double, image: Picture, bounds: CGRect, changed: Double = 1, changedRect: CGRect? = nil) {
        self.seq = seq; self.time = time; self.image = image; self.bounds = bounds
        self.changed = changed; self.changedRect = changedRect
    }
    public var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }
    public func globalPoint(pixel p: CGPoint) -> CGPoint {
        CGPoint(x: bounds.minX + p.x / CGFloat(max(image.width, 1)) * bounds.width,
                y: bounds.minY + p.y / CGFloat(max(image.height, 1)) * bounds.height)
    }
    /// p is 0...1000 on both axes (Qwen, DeepSeek and Gemini style).
    public func globalPoint(norm1000 p: CGPoint) -> CGPoint {
        CGPoint(x: bounds.minX + p.x / 1000 * bounds.width, y: bounds.minY + p.y / 1000 * bounds.height)
    }
    public func pixelPoint(global p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - bounds.minX) / max(bounds.width, 1) * CGFloat(image.width),
                y: (p.y - bounds.minY) / max(bounds.height, 1) * CGFloat(image.height))
    }
}

/// The app and window a control belongs to.
public struct Place: Equatable, Sendable, Codable {
    public var appName: String, bundleID: String, windowTitle: String
    public init(appName: String, bundleID: String, windowTitle: String) {
        self.appName = appName; self.bundleID = bundleID; self.windowTitle = windowTitle
    }
}

/// One control on screen, from the Accessibility tree.
public struct UIElement: Equatable, Sendable, Codable {
    public var id: Int
    /// Short lowercase role: button, field, link, checkbox, menu, menuitem, tab, row, text, image, slider, popup, other.
    public var role: String
    public var label: String
    /// Current value, cut to 80 characters. Always nil for secure fields.
    public var value: String?
    public var frame: CGRect
    public var enabled: Bool
    public var focused: Bool
    public var secure: Bool
    /// A text area that takes several lines.
    public var multiline: Bool
    /// The red button in the corner of a window.
    public var closesWindow = false
    /// The key that does the same as this menu item: "cmd+shift+w". It tells what the item does in every language.
    public var menuKey: String?
    /// Set for a control found by position: it can belong to an app that is not in front.
    public var place: Place?
    /// The number of its window, on Windows, for a control found by position: `GateContext.window`.
    public var window: Int?
    /// The real name of the file that a row stands for, on Windows, which hides endings: "invoice.pdf.exe". For a shortcut also what it starts:
    /// "Invoice.lnk > powershell.exe". A folder ends with "\\", and "?" is one that nobody could name.
    public var file: String?
    /// One click opens this file, on Windows, where a person can set it so.
    public var oneClick = false
    /// It belongs to the browser itself and to no page, on Windows. A drop-down list of a page has it too, so it is never a reason to ask less.
    public var chrome = false
    /// Whether it is chosen, and whether what it opens is open. Only for a control that was read again on its own, when the app tells.
    public var selected: Bool?, expanded: Bool?
    public init(id: Int, role: String, label: String, value: String? = nil, frame: CGRect,
                enabled: Bool = true, focused: Bool = false, secure: Bool = false, multiline: Bool = false) {
        self.id = id; self.role = role; self.label = label; self.value = value; self.frame = frame
        self.enabled = enabled; self.focused = focused; self.secure = secure; self.multiline = multiline
    }
    public var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

public struct ScreenMap: Equatable, Sendable, Codable {
    public var seq: UInt64
    public var time: Double
    public var appName: String
    public var bundleID: String
    public var pid: Int32
    public var windowTitle: String
    public var windowFrame: CGRect
    public var elements: [UIElement]
    /// False when the time budget ran out or the app exposes no tree. The brain must then use the picture.
    public var complete: Bool
    public var ms: Double
    /// A browser, or an app made of web pages. A page can say that it took a press and do nothing.
    public var isWeb = false
    /// The number of the window on Windows: `GateContext.window`.
    public var window: Int?
    public init(seq: UInt64, time: Double, appName: String, bundleID: String, pid: Int32, windowTitle: String,
                windowFrame: CGRect, elements: [UIElement], complete: Bool, ms: Double) {
        self.seq = seq; self.time = time; self.appName = appName; self.bundleID = bundleID; self.pid = pid
        self.windowTitle = windowTitle; self.windowFrame = windowFrame; self.elements = elements
        self.complete = complete; self.ms = ms
    }
    public func element(_ id: Int) -> UIElement? { elements.first { $0.id == id } }
}
