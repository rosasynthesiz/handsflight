#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

// Whether an action did anything. A page can say that it took a press and do nothing, and a field can drop what is typed.

extension Runner {
    /// What a press is compared with.
    struct Before { let id: Int, map: ScreenMap, element: UIElement, frame: ScreenFrame?, copies: Int }

    /// Nil when one press has to be enough: an app that is no page does what it says, the person was asked about it, nobody can take it back, or it may have worked without a sign.
    /// - Parameter agreed: the person said yes to this very press.
    func before(_ a: Action, _ map: ScreenMap?, _ ctx: GateContext, _ m: Marks, agreed: Bool) -> Before? {
        guard case .click(.element(let id), .left, 1) = a, !agreed, let map, map.isWeb, let e = ctx.element, e.label.contains(where: \.isLetter),
              e.role != "checkbox" || e.value != nil, e.keypadKey == nil, !e.isCalculatorSign, !Self.worksUnseen(e.label), isHarmless(a, ctx),
              // What is chosen already stays as it is.
              e.selected != true, e.role != "tab" || e.value != "on", !m.believed.contains(e.role + e.label) else { return nil }
        return Before(id: id, map: map, element: e, frame: parts.eyes.latest(), copies: cfg.copies())
    }

    /// When a press changed nothing, one real click on the same control follows, as a part of the same step.
    /// - Returns: true when that changed nothing either.
    func clickFollows(_ b: Before, _ ctx: GateContext, _ m: Marks) async -> Bool {
        let e = b.element, start = Mono.now
        m.believed.insert(e.role + e.label)
        // These tell it themselves, sooner than any picture.
        if ["checkbox", "tab", "popup", "menu"].contains(e.role), await parts.map.refresh(b.id, in: b.map) != e { return false }
        guard await nothingChanges(since: b.frame, for: cfg.unchangedSeconds, isSame: { await isAsBefore(b) }) else { return false }
        let click = Action.click(.point(e.center)), waited = Mono.ms(since: start)
        // The same checks as for any click, and it has to land on the same control.
        guard let now = await context(click, b.map, m), now.element?.role == e.role, now.element?.label == e.label,
              now.bundleID == ctx.bundleID, now.windowTitle == ctx.windowTitle, review(click, now) == .allow, isHarmless(click, now),
              await stranger(click, b.map, now, m) == nil, (try? parts.motor.check()) != nil, isFree else { return false }
        let frame = parts.eyes.latest()
        let r = await hands.act { await parts.motor.perform(click, map: b.map, window: Self.goesTo(click, now)) }
        Trace.shared.mark("effect", ["ms": r.ms.rounded(), "waited": waited.rounded()], tag: "second \(Self.logged(click, e)) \(r.route) \(Self.logged(r.outcome))")
        if r.outcome == .cancelled { work.add(.note, "A mouse click on it was cut short, so it may have happened already. Look first.") }
        guard r.isOK else { return false }
        m.lastEffect = Mono.now; m.focusMoved = m.lastEffect
        // A control can look different only because the mouse is on it now. No click hangs on this answer, so it comes sooner.
        let isDeaf = await nothingChanges(since: frame, for: cfg.unchangedSeconds / 3, except: e.frame.insetBy(dx: -6, dy: -6), isSame: { await isAsBefore(b, clicked: true) })
        // Here only the mouse works, so the next press may need it too.
        if !isDeaf { m.believed.remove(e.role + e.label) }
        return isDeaf
    }

    /// True only when it is clear that typed words did not arrive: the field tells what is in it, that is what was in it before, and the
    /// picture shows nothing new either.
    func isLost(_ text: String, _ field: UIElement?, since frame: ScreenFrame?, _ ctx: GateContext) async -> Bool {
        // A Return in the text may have sent it, and then the field is empty again.
        guard let field, field.role == "field", !field.secure, frame != nil, text.contains(where: { $0.isLetter || $0.isNumber }), !text.contains(where: \.isNewline),
              ctx.bundleID != BlenderCode.bundleID, !Self.isTerminal(ctx, field) else { return false }
        func isAsBefore() async -> Bool {
            guard let front = await parts.map.front(), let now = front.focused, now.role == "field", !now.secure, now.label == field.label,
                  now.value == field.value else { return false }
            let value = now.value ?? ""
            // The end of a long text is cut off, so the new words may be there.
            return (value.isEmpty ? front.letters?.all == 0 : value.count < 80) && !Self.holds(value, text)
        }
        guard await isAsBefore() else { return false }
        return await nothingChanges(since: frame, for: cfg.unchangedSeconds, isSame: isAsBefore)
    }

    /// Fields change capitals, add spaces, format a number or complete a word. The beginning is enough for a long text.
    static func holds(_ value: String, _ text: String) -> Bool {
        let one = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber } }
        let start = one(String(text.prefix(40))).prefix(24)
        return !start.isEmpty && one(value).contains(start)
    }

    // MARK: how it is seen

    /// Nobody stopped us, talks to us, or uses the mouse or the keyboard.
    private var isFree: Bool { !Task.isCancelled && hands.wait == nil && !hands.wasStirred && permit.lets(safe: false) }

    /// False at the first change in the picture, also when that is only a sign of slow work. True when there was none for so long.
    /// - Parameter isSame: asks the app itself. That takes longer than a look at the picture, so it is asked a few times only.
    private func nothingChanges(since old: ScreenFrame?, for seconds: Double, except own: CGRect = .null, isSame: () async -> Bool) async -> Bool {
        let start = Mono.now
        var due = min(0.1, seconds), seq = old?.seq, isOver = false
        while isFree {
            let new = parts.eyes.latest()
            if new?.seq != seq {
                guard let old, let new else { return false }
                let area = Pixels.changed(from: old, to: new), isCursor = area.width <= 4 && area.height <= 64
                guard isCursor || own.contains(area) else { return false }
                seq = new.seq
            }
            if isOver { return true }
            if Mono.now - start < due { try? await Task.sleep(for: .milliseconds(15)); continue }
            guard await isSame() else { return false }
            isOver = due >= seconds
            due = min(due * 2 + 0.1, seconds)
        }
        return false
    }

    /// The control, the list and the clipboard.
    /// - Parameter clicked: with the mouse, which takes the focus to the control even when it does nothing.
    private func isAsBefore(_ b: Before, clicked: Bool = false) async -> Bool {
        func same(_ old: UIElement, _ new: UIElement) -> Bool {
            var new = new
            new.id = old.id
            if clicked { new.focused = old.focused }
            return new == old
        }
        guard cfg.copies() == b.copies, let e = await parts.map.refresh(b.id, in: b.map), same(b.element, e),
              let now = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs) else { return false }
        let old = b.map
        return now.bundleID == old.bundleID && now.pid == old.pid && now.windowTitle == old.windowTitle
            && now.elements.count == old.elements.count && zip(old.elements, now.elements).allSatisfy(same)
            // An unfinished list proves nothing where no picture is at hand.
            && (b.frame?.bounds.contains(b.element.center) == true || (now.complete && old.complete))
    }

    /// The gate has nothing against it, whatever the person asked for.
    private func isHarmless(_ a: Action, _ ctx: GateContext) -> Bool {
        var c = ctx
        c.goal = ""
        return Closing.by(a, on: ctx.element) == nil && parts.gate.review(a, c) == .allow
    }

    /// When these work, nothing has to change on the screen. A second press would take some of them back, and make a second thing of others.
    private static func worksUnseen(_ label: String) -> Bool {
        !silent.isDisjoint(with: label.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init))
    }
    private static let silent: Set = ["save", "copy", "cut", "download", "export", "print", "refresh", "reload", "sync", "sound", "listen", "speak",
                                      "record", "play", "pause", "mute", "unmute", "bookmark", "like", "follow", "star", "favorite", "favourite", "pin",
                                      "add", "new", "create", "insert", "duplicate", "import", "upload",
                                      "சேமி", "நகலெடு", "பதிவிறக்கு", "புதுப்பி", "சேர்", "உருவாக்கு", "விரும்பு"]

    /// It may take words without showing them, as for a password.
    private static func isTerminal(_ ctx: GateContext, _ field: UIElement) -> Bool {
        let id = ctx.bundleID.lowercased()
        return ["terminal", "iterm", "warp", "alacritty", "kitty", "ghostty", "wezterm", "hyper", "tabby"].contains(where: id.contains)
            || field.label.lowercased().contains("terminal")
    }
}

extension Pixels {
    /// Where two pictures differ, in global points. Null when nowhere, and everywhere when they cannot be compared.
    static func changed(from old: ScreenFrame, to new: ScreenFrame) -> CGRect {
        let a = old.image, b = new.image
        #if canImport(CoreGraphics)
        let row = a.bytesPerRow
        guard old.bounds == new.bounds, a.width == b.width, a.height == b.height, row == b.bytesPerRow, a.bitsPerPixel == 32, b.bitsPerPixel == 32,
              let was = a.dataProvider?.data as Data?, let now = b.dataProvider?.data as Data?, was.count >= row * (a.height - 1) + a.width * 4, was.count == now.count else { return .infinite }
        #else
        let row = a.width * 4, was = a.pixels, now = b.pixels
        guard old.bounds == new.bounds, a.width == b.width, a.height == b.height else { return .infinite }
        #endif
        var left = a.width, right = -1, top = a.height, bottom = -1
        was.withUnsafeBytes { p in
            now.withUnsafeBytes { q in
                for y in 0..<a.height where memcmp(p.baseAddress! + y * row, q.baseAddress! + y * row, a.width * 4) != 0 {
                    let x = (0..<a.width).lazy.filter { memcmp(p.baseAddress! + y * row + $0 * 4, q.baseAddress! + y * row + $0 * 4, 4) != 0 }
                    left = min(left, x.first!); right = max(right, x.last!)
                    top = min(top, y); bottom = y
                }
            }
        }
        guard right >= 0 else { return .null }
        let p = new.globalPoint(pixel: CGPoint(x: left, y: top)), q = new.globalPoint(pixel: CGPoint(x: right + 1, y: bottom + 1))
        return CGRect(x: p.x, y: p.y, width: q.x - p.x, height: q.y - p.y)
    }
}
