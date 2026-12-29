import AppKit
import HandsCore
import SwiftUI

/// The pill on screen: one panel that only draws and lets clicks through, and a small click panel over each visible control.
@MainActor public final class PillWindow {
    public let panel: FloatingPanel
    private let model: PillModel
    private let store: SettingsStore
    private(set) var hits: [PillControl: FloatingPanel] = [:]
    /// Takes the keyboard for an open question, only when the person asks for it. It draws nothing.
    private let keys = FloatingPanel(size: CGSize(width: 1, height: 1), takesClicks: false, takesKeys: true)
    private var stand = Standing()
    private var anchor: CGPoint { stand.anchor }
    private var lingering: (control: PillControl, isOver: Bool, wait: Task<Void, Never>)?
    var linger = 0.8
    private var drag: (mouse: CGPoint, anchor: CGPoint)?
    /// The question under the pointer when the button went down.
    private var aimedAt: UUID?

    public init(model: PillModel, store: SettingsStore) {
        self.model = model; self.store = store
        panel = FloatingPanel(size: PillLayout.panel, takesClicks: false)
        panel.host(WithComfort { LivePill(model: model) })
        for c in PillControl.allCases { hits[c] = makeHit(c) }
        let catcher = KeyCatcher()
        catcher.pressed = { [weak self] in self?.pressed($0) ?? false }
        catcher.left = { [weak self] in self?.dropKeys() }
        keys.contentView = catcher
        keys.delegate = catcher
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
    }

    /// Brings the windows in line with the model. Only shows, hides and moves; never takes focus.
    public func sync() {
        let s = model.state
        guard s.mode != .hidden else {
            hits.values.forEach { $0.orderOut(nil) }
            panel.orderOut(nil)
            dropKeys()
            return
        }
        place()
        if !panel.isVisible { panel.orderFrontRegardless() }
        for (c, hit) in hits {
            if s.controls.contains(c) { if !hit.isVisible { hit.orderFrontRegardless() } } else { hit.orderOut(nil) }
        }
        FloatingPanel.letThrough()
        hit(.grip)?.name(s.hasMore ? "Show what needs attention" : "Move HandsFlight", s.hasMore ? nil : "Drag to move")
        hit(.stop)?.name(s.stopEndsTask ? "Stop this task" : "Stop listening")
        if let q = s.question { hit(.yes)?.name("Yes", model.snapshot.deaf ? "Click with the pointer" : "Click with the pointer, or say “\(q.say)”") } else { dropKeys() }
        if let p = model.pressed, !s.controls.contains(p) { model.pressed = nil }
        // The button that takes the place of another one is under the same pointer.
        if let h = model.hovered, !s.controls.contains(h) {
            let swap: PillControl? = h == .stop ? (s.controls.contains(.type) ? .type : .start) : h == .start || h == .type ? .stop : nil
            model.hover(swap.flatMap { s.controls.contains($0) ? $0 : nil }, at: NSEvent.mouseLocation)
        }
    }

    private func hit(_ c: PillControl) -> HitView? { hits[c]?.contentView as? HitView }

    /// Gives an open question the keyboard: Tab, Return and Esc. The app in front stays in front.
    public func takeKeys() {
        guard model.desk.question != nil, !keys.isVisible else { return }
        model.focusQuestion()
        keys.setFrameOrigin(anchor)
        keys.makeKeyAndOrderFront(nil)
    }
    private func dropKeys() {
        model.dropFocus()
        if keys.isVisible { keys.orderOut(nil) }
    }
    private func pressed(_ e: NSEvent) -> Bool { model.focusedKey(e.keyCode, isReal: e.isFromHardware) }

    /// Lower-left corner for a panel that sits just above the pill, or in its place when the pill is hidden.
    func originAbove() -> CGPoint {
        settle()
        let lift = model.state.mode == .hidden ? 0 : PillLayout.height(model.state) + 10
        return CGPoint(x: anchor.x - PillLayout.panel.width / 2, y: anchor.y + lift - PillLayout.margin)
    }

    /// Moves everything to where it belongs now.
    func place() { settle(); move() }

    private func settle() {
        guard drag == nil else { return }
        stand.settle(model.state, home: store.value.place, on: NSScreen.displays)
    }

    private func move() {
        let origin = CGPoint(x: anchor.x - PillLayout.panel.width / 2, y: anchor.y - PillLayout.margin)
        panel.setFrameOrigin(origin)
        for (c, hit) in hits {
            let f = PillLayout.rect(c, in: model.state).offsetBy(dx: origin.x, dy: origin.y)
            if f != hit.frame, !lingers(c) { hit.setFrame(f, display: false) }
        }
        FloatingPanel.letThrough()
    }

    /// When the pill moves by itself, the button under the pointer stays for a moment. A press that was on its way
    /// would else go to the page below, perhaps to the very button that a question is about.
    private func lingers(_ c: PillControl) -> Bool {
        guard c == model.hovered, drag == nil, model.state.controls.contains(c) else { return false }
        if let lingering, lingering.control == c { return !lingering.isOver }
        lingering?.wait.cancel()
        lingering = (c, false, Task { [weak self, linger] in
            try? await Task.sleep(for: .seconds(linger))
            guard !Task.isCancelled, let self else { return }
            lingering?.isOver = true
            move()
            lingering = nil
        })
        return true
    }

    private func makeHit(_ c: PillControl) -> FloatingPanel {
        let p = FloatingPanel(size: PillLayout.rect(c, in: PillState(mode: .paused, taskRuns: true)).size, takesClicks: true)
        let (label, help): (String, String?) = switch c {
        case .grip: ("Move HandsFlight", "Drag to move")
        case .resume: ("Resume", nil)
        case .remember: ("Remember this task", "Next time it runs at once, without a model")
        case .stop: ("Stop listening", nil)
        case .start: ("Start listening", nil)
        case .type: ("Type a request", nil)
        case .fix: ("Open Setup", "Opens the page that puts this right")
        case .close: ("Close", nil)
        case .yes: ("Yes", "Click with the pointer")
        case .no: ("No", "Esc also means no")
        }
        let v = HitView(label: label, help: help)
        v.act = { [weak self] phase, event in self?.act(c, phase, event) }
        v.press = { [weak self] in self?.press(c) ?? false }
        p.contentView = v
        return p
    }

    private func act(_ c: PillControl, _ phase: HitView.Phase, _ event: NSEvent) {
        switch phase {
        case .enter: model.hover(c, at: NSEvent.mouseLocation)
        case .exit: if model.hovered == c { model.hover(nil, at: NSEvent.mouseLocation) }
        case .down:
            model.pressed = c
            aimedAt = model.desk.question?.id
            // Stop does not wait for the button to come up.
            if c == .stop { model.stopButton() }
            if c == .grip { drag = (NSEvent.mouseLocation, anchor) }
        case .drag:
            guard c == .grip, let drag else { return }
            let m = NSEvent.mouseLocation
            stand.drag(to: CGPoint(x: drag.anchor.x + m.x - drag.mouse.x, y: drag.anchor.y + m.y - drag.mouse.y))
            move()
        case .up(let inside):
            model.pressed = nil
            if c == .grip {
                if let drag, drag.anchor != anchor {
                    if let home = stand.drop(at: anchor, model.state, on: NSScreen.displays) { store.value.place = home }
                } else { takeKeys(); model.readAgain() }
                drag = nil
                sync()
            } else if inside, let id = aimedAt, c == .no || (c == .yes && event.isFromHardware) {
                model.answer(c == .yes, to: id)
            } else if inside, c == .resume {
                model.resume()
            } else if inside, c == .remember {
                model.remember()
            } else if inside, c == .start {
                model.startButton()
            } else if inside, c == .type {
                model.type()
            } else if inside, c == .fix {
                model.fix(model.snapshot.problem ?? "")
            } else if inside, c == .close {
                model.stop()
            }
            aimedAt = nil
        }
    }

    /// Yes needs a real click or the voice, so it is refused here.
    private func press(_ c: PillControl) -> Bool {
        switch c {
        case .stop: model.stopButton()
        case .start: model.startButton()
        case .type: model.type()
        case .fix: model.fix(model.snapshot.problem ?? "")
        case .close: model.stop()
        case .resume: model.resume()
        case .remember: model.remember()
        case .no: if let id = model.desk.question?.id { model.answer(false, to: id) }
        case .grip where model.state.hasMore: model.readAgain()
        case .yes, .grip: return false
        }
        return true
    }
}

/// The keyboard for one question.
private final class KeyCatcher: NSView, NSWindowDelegate {
    var pressed: (NSEvent) -> Bool = { _ in false }
    var left: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) { if !pressed(e) { NSSound.beep() } }
    func windowDidResignKey(_ n: Notification) { left() }
}

private struct LivePill: View {
    var model: PillModel
    var body: some View {
        PillView(state: model.state, motion: model.motion, level: { [model] t in model.meter.value(at: t) },
                 hovered: model.hovered, pressed: model.pressed, focused: model.focused)
    }
}
