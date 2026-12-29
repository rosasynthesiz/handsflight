import AppKit

/// The clickable area of one pill control. The pill itself lets every click through to the app below.
final class HitView: NSView {
    enum Phase { case enter, exit, down, drag, up(inside: Bool) }
    var act: (Phase, NSEvent) -> Void = { _, _ in }
    /// Returns false when a press through Accessibility is not accepted.
    var press: () -> Bool = { false }

    init(label: String, help: String?) {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        name(label, help)
    }
    /// What VoiceOver says, and what shows when the pointer rests here.
    func name(_ label: String, _ help: String? = nil) {
        guard label != accessibilityLabel() || help != accessibilityHelp() else { return }
        setAccessibilityLabel(label)
        setAccessibilityHelp(help)
        toolTip = help ?? label
    }
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hover == nil {
            hover = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
            addTrackingArea(hover!)
        }
    }
    private var hover: NSTrackingArea?
    override func mouseEntered(with e: NSEvent) { act(.enter, e) }
    override func mouseExited(with e: NSEvent) { act(.exit, e) }
    // What we press for the person is never meant for our own buttons: it could end the task or open the microphone.
    override func mouseDown(with e: NSEvent) { if !e.isOurOwn { act(.down, e) } }
    override func mouseDragged(with e: NSEvent) { if !e.isOurOwn { act(.drag, e) } }
    override func mouseUp(with e: NSEvent) { if !e.isOurOwn { act(.up(inside: bounds.contains(convert(e.locationInWindow, from: nil))), e) } }
    override func accessibilityPerformPress() -> Bool { press() }
}

extension NSEvent {
    /// Came from a mouse or trackpad. Clicks made by a program, ours or another, name that program. Only a real click can say yes.
    var isFromHardware: Bool { cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0 }
    /// Made by this very program.
    var isOurOwn: Bool { cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) }
}
