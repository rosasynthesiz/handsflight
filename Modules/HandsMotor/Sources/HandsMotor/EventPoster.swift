#if canImport(AppKit)
import Carbon
import CoreGraphics
import Foundation
import HandsCore

public final class CGEventPoster: EventPoster, @unchecked Sendable {
    private let source: CGEventSource?
    private let stepAside: @MainActor @Sendable ([CGPoint]) -> Bool
    private let comeBack: @MainActor @Sendable () -> Void

    /// - Parameter stepAside: makes our own floating buttons at these points let the pointer through, and says whether there were any.
    /// - Parameter comeBack: they take clicks again. Called once for every `stepAside`.
    public init(stepAside: @escaping @MainActor @Sendable ([CGPoint]) -> Bool = { _ in false }, comeBack: @escaping @MainActor @Sendable () -> Void = {}) {
        self.stepAside = stepAside; self.comeBack = comeBack
        source = CGEventSource(stateID: .privateState)
        // Without this the person's own input is swallowed for a moment after each of our events.
        source?.localEventsSuppressionInterval = 0
    }

    public func post(_ event: InputEvent) { make(event)?.post(tap: .cghidEventTap) }

    /// The window server hears of the change a moment later, and an event that was posted arrives a moment later too.
    public func makeWay(at points: [CGPoint]) async { if await stepAside(points) { try? await Task.sleep(for: .milliseconds(30)) } }
    public func closeWay() {
        Task { @MainActor [comeBack] in
            try? await Task.sleep(for: .milliseconds(150))
            comeBack()
        }
    }

    public func secureInputActive() -> Bool { IsSecureEventInputEnabled() }

    func make(_ e: InputEvent) -> CGEvent? {
        let event: CGEvent?
        switch e.kind {
        case .move: event = mouse(.mouseMoved, e.point, .left)
        case .down(let b, let click):
            event = mouse(b == .left ? .leftMouseDown : .rightMouseDown, e.point, b)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
        case .up(let b, let click):
            event = mouse(b == .left ? .leftMouseUp : .rightMouseUp, e.point, b)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
        case .drag(let b): event = mouse(b == .left ? .leftMouseDragged : .rightMouseDragged, e.point, b)
        case .scroll(let dx, let dy):
            event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                            wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0)
            event?.location = e.point
        case .key(let code, let down):
            event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        case .text(let text, let code, let down):
            event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            let units = Array(text.utf16)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        event?.flags = e.flags
        event?.setIntegerValueField(.eventSourceUserData, value: e.marker)
        return event
    }

    private func mouse(_ type: CGEventType, _ point: CGPoint, _ button: MouseButton) -> CGEvent? {
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point,
                mouseButton: button == .left ? .left : .right)
    }

    /// Text Input Sources must be asked on the main thread.
    @MainActor public func stroke(for character: Character, command: Bool) -> KeyStroke? {
        // A Tamil layout has no Latin letters, so shortcuts fall back to the ASCII-capable one.
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        for source in sources {
            guard let input = source?.takeRetainedValue(),
                  let raw = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            if let found = data.withUnsafeBytes({ bytes -> KeyStroke? in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
                return Self.search(layout, for: String(character), command: command)
            }) { return found }
        }
        return nil
    }

    @MainActor public func rewritesTyping() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        return (Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String) != (kTISTypeKeyboardLayout as String)
    }

    private static func search(_ layout: UnsafePointer<UCKeyboardLayout>, for wanted: String, command: Bool) -> KeyStroke? {
        for shift in [false, true] {
            let state = UInt32(((command ? cmdKey : 0) | (shift ? shiftKey : 0)) >> 8)
            // 65 and up is the keypad, which would shadow the main keys.
            for code in UInt16(0)..<65 {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), state, UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
                if status == noErr, String(utf16CodeUnits: chars, count: length) == wanted {
                    return KeyStroke(code: code, shift: shift)
                }
            }
        }
        return nil
    }
}
#endif
