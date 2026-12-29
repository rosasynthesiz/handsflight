import AppKit
import SwiftUI

/// Near-black, ivory and one accent. The accent always means "the hands are doing something".
public enum Ink {
    public static let night = Color(red: 0.071, green: 0.067, blue: 0.059)
    public static let ivory = Color(red: 0.965, green: 0.945, blue: 0.906)
    public static let accent = Color(red: 1.0, green: 0.647, blue: 0.227)
    /// The accent, dark enough to be read as a thin mark on ivory.
    public static let accentOnIvory = Color(red: 0.659, green: 0.353, blue: 0.0)
}

/// The only three type sizes in the app. Fixed line heights keep Tamil and English lines equally tall.
public enum Type {
    case large, body, small
    public var size: CGFloat { switch self { case .large: 24; case .body: 15; case .small: 12 } }
    var nudge: CGFloat { switch self { case .large: 2; case .body: 1.75; case .small: 1.25 } }
    public var line: CGFloat { switch self { case .large: 34; case .body: 23; case .small: 18 } }

    /// How long the text is in one line, with digits of equal width.
    func width(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)]).width)
    }

    /// How many lines the text needs at this width.
    func lines(_ text: String, width: CGFloat, _ weight: NSFont.Weight) -> Int {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = line; style.maximumLineHeight = line
        let box = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .paragraphStyle: style])
        return Int((box.height / line).rounded())
    }
}

extension View {
    func type(_ t: Type, _ weight: Font.Weight = .regular) -> some View {
        // A fixed line height leaves its extra room below the letters; the nudge puts them back in the optical middle.
        font(.system(size: t.size, weight: weight)).lineHeight(.exact(points: t.line)).offset(y: t.nudge)
    }
}

/// What the person asked macOS for in Accessibility settings.
public struct Comfort: Equatable, Sendable {
    public var reduceMotion: Bool
    public var reduceTransparency: Bool
    public var moreContrast: Bool
    public init(reduceMotion: Bool = false, reduceTransparency: Bool = false, moreContrast: Bool = false) {
        self.reduceMotion = reduceMotion; self.reduceTransparency = reduceTransparency; self.moreContrast = moreContrast
    }
    @MainActor public static var system: Comfort {
        let w = NSWorkspace.shared
        return Comfort(reduceMotion: w.accessibilityDisplayShouldReduceMotion,
                       reduceTransparency: w.accessibilityDisplayShouldReduceTransparency,
                       moreContrast: w.accessibilityDisplayShouldIncreaseContrast)
    }
    /// Growing and moving; nil means the change is made at once.
    var grow: Animation? { reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.1) }
    var fade: Animation { .easeOut(duration: 0.16) }
}

private struct ComfortKey: EnvironmentKey { static let defaultValue = Comfort() }
private struct BackdropKey: EnvironmentKey { static let defaultValue: AnyView? = nil }

public extension EnvironmentValues {
    var comfort: Comfort { get { self[ComfortKey.self] } set { self[ComfortKey.self] = newValue } }
    /// Previews only: a blurred picture of what is behind the panel, because real glass is not drawn offscreen.
    var previewBackdrop: AnyView? { get { self[BackdropKey.self] } set { self[BackdropKey.self] = newValue } }
}
