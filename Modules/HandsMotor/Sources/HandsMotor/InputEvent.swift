#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Written into `eventSourceUserData` of every event we make, so the watcher can tell ours from the person's.
public let handsEventMarker: Int64 = 0x48414E4453

/// One physical event, fully described. Flags are always explicit.
public struct InputEvent: Equatable, @unchecked Sendable {
    public enum Kind: Equatable, Sendable {
        case move
        case down(MouseButton, click: Int)
        case up(MouseButton, click: Int)
        case drag(MouseButton)
        /// Pixel wheel deltas; positive is up / left.
        case scroll(dx: Int, dy: Int)
        case key(code: UInt16, down: Bool)
        /// `code` is the key that writes the text, for apps that look at the key and not at the text. 0 when there is none.
        case text(String, code: UInt16 = 0, down: Bool)
    }
    public var kind: Kind
    public var point: CGPoint
    public var flags: CGEventFlags
    public var marker: Int64
    public init(_ kind: Kind, at point: CGPoint = .zero, flags: CGEventFlags = [], marker: Int64 = handsEventMarker) {
        self.kind = kind; self.point = point; self.flags = flags; self.marker = marker
    }
}

public struct KeyStroke: Equatable, Sendable {
    public var code: UInt16
    public var shift: Bool
    public init(code: UInt16, shift: Bool = false) { self.code = code; self.shift = shift }
}

/// What became of events that were for one window.
public enum Landing: Equatable, Sendable {
    case landed
    /// Another window was there, so the rest was not sent. `letters`: how many UTF-16 units of a text had gone out by then.
    case moved(letters: Int)
    /// Nobody can say whether they were sent.
    case unknown
}

public protocol EventPoster: Sendable {
    /// Must return quickly: it is called under the halt lock.
    func post(_ event: InputEvent)
    /// Posts what presses or writes, only as long as this window gets it. A text can end in the middle, everything else goes whole or not at all. Called under the halt lock too; the answer is waited for outside.
    /// - Parameter window: nil where windows have no numbers.
    func post(_ events: [InputEvent], in window: Int?) -> @Sendable () async -> Landing
    func secureInputActive() async -> Bool
    /// The key that produces `character` on the current keyboard layout.
    func stroke(for character: Character, command: Bool) async -> KeyStroke?
    /// True while an input method, such as Tamil transliteration, would rewrite the letters we type.
    func rewritesTyping() async -> Bool
    /// Why nothing can be typed now, as a reason for the model.
    func typingRefused() async -> String?
    /// Why the system does not let us press here at all.
    func pressingRefused() async -> String?
    /// Our own floating buttons let the pointer through at these points, so that a press arrives in the window below. Returns when they do.
    func makeWay(at points: [CGPoint]) async
    /// They take clicks again, once the last event has arrived. Called once for every `makeWay`.
    func closeWay()
    /// Everything was let go, and nothing more comes until `resumed`. Called under the halt lock, like `post`.
    func halted()
    /// - Parameter stops: how many stops of somebody else were counted so far.
    func resumed(stops: Int)
}

public extension EventPoster {
    func post(_ events: [InputEvent], in window: Int?) -> @Sendable () async -> Landing {
        for e in events { post(e) }
        return { .landed }
    }
    func typingRefused() async -> String? { await secureInputActive() ? "secure input is on" : nil }
    func pressingRefused() async -> String? { nil }
    func makeWay(at points: [CGPoint]) async {}
    func closeWay() {}
    func halted() {}
    func resumed(stops: Int) {}
}

#if !canImport(CoreGraphics)
/// The held modifiers, with their names on a Mac.
public struct CGEventFlags: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let maskShift = Self(rawValue: 1), maskControl = Self(rawValue: 2), maskAlternate = Self(rawValue: 4), maskCommand = Self(rawValue: 8)
    public static let maskSecondaryFn = Self(rawValue: 16), maskNumericPad = Self(rawValue: 32)
}
#endif
