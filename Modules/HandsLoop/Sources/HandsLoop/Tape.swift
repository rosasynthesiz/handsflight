#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

// "Remember that": what the hands did in a task, and what showed that each step had worked.

/// Why a finished task cannot be remembered.
enum Hitch: Error, Equatable {
    case word(String), chosen(String), changed, helped, web, code, secret, nameless, kind, blind, twice, refused, order, unsaid, unseen, long, nothing

    var sentence: String {
        let why = switch self {
        case .word(let w): "“\(w)” can mean something else next time"
        case .chosen(let w): "I could not see whether “\(w)” was chosen"
        case .changed: "you changed it or paused it on the way"
        case .helped: "you used the \(OS.here.computerName) while it ran"
        case .web: "it worked on a web page"
        case .code: "it worked in Blender"
        case .secret: "it used a secret field"
        case .nameless: "it clicked a place without a name"
        case .kind: "it needed more than clicks, keys and text"
        case .blind: "I could not see where the keys went"
        case .twice: "it did the same thing twice after your yes"
        case .refused: "you said no to a part of it"
        case .order: "a part of the text sounds like an order to me"
        case .unsaid: "it wrote words that you did not say"
        case .unseen: "I could not see what one of its steps did"
        case .long: "it has more than \(Job.mostSteps) steps"
        case .nothing: "nothing was done on the screen"
        }
        return "This one cannot be remembered: \(why)."
    }
    /// For the log: never a word of the person.
    var tag: String { switch self { case .word: "word"; case .chosen: "chosen"; default: "\(self)" } }
}

/// What can be told about the screen at one moment.
struct Scene: Sendable {
    let appName: String, bundleID: String, title: String, window: Int?
    let focused: UIElement?, letters: Int?
    /// Nil between two actions of one answer, when nobody has looked.
    let map: ScreenMap?

    init(_ map: ScreenMap, _ front: Front? = nil) {
        // Another app has come to the front in between.
        let front = front?.bundleID == map.bundleID ? front : nil
        appName = map.appName; bundleID = map.bundleID; title = front?.windowTitle ?? map.windowTitle; window = front?.window ?? map.window
        focused = front?.focused ?? map.elements.first(where: \.focused)
        // A long value is cut, so its length says nothing.
        letters = front?.letters?.all ?? focused?.value.flatMap { $0.count < 80 ? $0.count : nil }
        self.map = map
    }
    /// - Parameter menuIsOpen: the focus that apps report stays where it was, but the keys go to the menu.
    init(_ c: GateContext, _ map: ScreenMap?, menuIsOpen: Bool) {
        appName = c.appName; bundleID = c.bundleID; title = c.windowTitle; window = c.window
        focused = menuIsOpen ? nil : c.focused; letters = menuIsOpen ? nil : c.letters
        self.map = map
    }

    private func all(_ k: ScreenMark) -> [UIElement] { map?.elements.filter { $0.role == k.role && ScreenMark($0) == k } ?? [] }
    /// Nil when it is not in a list that has no end yet.
    func has(_ k: ScreenMark) -> Bool? { all(k).isEmpty ? (map?.complete == true ? false : nil) : true }
    func labels(_ k: ScreenMark) -> Set<String> { Set(all(k).map(\.label)) }
    func state(_ k: ScreenMark) -> UInt32? { all(k).onlyOne.flatMap(Self.state) }
    static func state(_ e: UIElement) -> UInt32? {
        ["checkbox", "radio", "tab", "popup"].contains(e.role) ? e.value.map(ScreenMark.number) : nil
    }
    /// The control that the step presses: the only one with exactly this name.
    func own(_ step: JobStep) -> UIElement? {
        guard let c = step.control else { return nil }
        return map?.elements.filter { $0.role == c.role && $0.label == c.label }.onlyOne
    }
    /// What stands in the field that the step writes into.
    func text(of step: JobStep) -> String? {
        guard let c = step.control else { return nil }
        if let focused, focused.role == c.role, focused.label == c.label { return focused.value }
        let all = map?.elements.filter { $0.role == c.role && $0.label == c.label } ?? []
        return all.onlyOne?.value
    }
    var isEmptyText: Bool { (letters ?? focused?.value?.count ?? 0) == 0 }
    /// The exact one. A star in front only says that something is not saved yet.
    var exactName: UInt32 { ScreenMark.number(String(title.drop { "*•● ".contains($0) })) }
    var name: UInt32 { ScreenMark.number(String(title.map { $0.isNumber ? "0" : $0 })) }
    var marks: Set<ScreenMark>? { map.flatMap { $0.complete ? Set($0.elements.map(ScreenMark.init)) : nil } }
}

extension [UIElement] {
    /// Windows names the lines of an open list twice, at the same place.
    var onlyOne: UIElement? { allSatisfy { $0.frame == first?.frame } ? first : nil }
}

extension UIElement {
    /// Its kind and its exact name.
    var exact: UInt32 { ScreenMark.number(role + " " + label) }
}

extension JobSign {
    /// Whether it is so on this screen. Nil when nobody can tell, and for a sign that needs two screens.
    private func isSo(_ step: JobStep, _ s: Scene) -> Bool? {
        // For the control itself every digit counts: "Invoice 13" is another line.
        let own = step.kind == .click ? step.control.map { ScreenMark(role: $0.role, label: $0.label) } : nil
        return switch self {
        case .front: s.bundleID == step.bundleID
        case .came(let k): s.has(k)
        case .gone(let k): s.has(k).map { !$0 }
        case .turned(let k, let v): (k == own ? s.own(step).flatMap(Scene.state) : s.state(k)).map { $0 == v }
        case .focus(let k) where k == own: s.focused?.role == k.role && s.focused?.label == step.control?.label
        case .focus(let k): s.focused.map { ScreenMark($0) == k } ?? false
        case .emptied: s.letters.map { $0 == 0 }
        case .written, .counted, .window, .anything: nil
        }
    }
    /// It is not so yet, so it can show that the step has worked.
    func canShow(_ step: JobStep, on old: Scene) -> Bool {
        switch self {
        case .written, .window: true
        case .counted(let k): old.has(k) == true
        case .anything: old.marks != nil
        default: isSo(step, old) == false
        }
    }
    func shows(_ step: JobStep, from old: Scene, to now: Scene) -> Bool {
        guard now.bundleID == step.bundleID, canShow(step, on: old) else { return false }
        switch self {
        case .written:
            guard let text = step.text else { return false }
            if let new = now.text(of: step), new != old.text(of: step), Runner.holds(new, text) { return true }
            guard step.kind == .type, let new = now.letters, let was = old.letters else { return false }
            return new - was >= max(1, text.count / 2)
        case .counted(let k):
            let new = now.labels(k)
            return !new.isEmpty && new != old.labels(k)
        case .window: return now.window != old.window || now.name != old.name
        case .anything: return now.marks.map { $0 != old.marks } ?? false
        default: return isSo(step, now) == true
        }
    }

    /// Everything that shows the step, the best first.
    /// - Parameters:
    ///   - isLast: nothing was done since.
    ///   - isClear: nothing else can have changed the list either.
    static func all(_ step: JobStep, from old: Scene, to now: Scene, isLast: Bool, isClear: Bool) -> [JobSign] {
        switch step.kind {
        case .open: return [JobSign.front].filter { $0.shows(step, from: old, to: now) }
        case .fill, .type: return [JobSign.written].filter { $0.shows(step, from: old, to: now) }
        case .click, .key: break
        }
        var all: [JobSign] = []
        if step.kind == .click, let c = step.control, let e = now.map?.elements.first(where: { $0.role == c.role && $0.label == c.label }), let v = Scene.state(e) { all.append(.turned(ScreenMark(e), v)) }
        if isLast {
            all += [.emptied, .window]
            // A button keeps the focus after a press, which would hide the next one.
            if let f = now.focused, step.kind == .key || Self.canBeChosen(f.role) || f.role != step.control?.role || f.label != step.control?.label { all.append(.focus(ScreenMark(f))) }
        }
        if isLast, isClear, let was = old.map, let new = now.map {
            // A time or a sign such as "•" says nothing.
            func named(_ m: ScreenMap) -> [UIElement] { m.elements.filter { $0.label.contains(where: \.isLetter) && !$0.secure } }
            let texts = ["text", "row", "image", "other"]
            let came = named(new).filter { old.has(ScreenMark($0)) == false }
            all += named(new).compactMap { e in Scene.state(e).map { JobSign.turned(ScreenMark(e), $0) } }
            all += came.filter { !texts.contains($0.role) }.map { .came(ScreenMark($0)) }
            all += named(new).filter { $0.label.contains(where: \.isNumber) }.map { .counted(ScreenMark($0)) }
            all += named(was).map { .gone(ScreenMark($0)) }
            all += came.filter { texts.contains($0.role) }.map { .came(ScreenMark($0)) }
        }
        let good = all.filter { $0.shows(step, from: old, to: now) }
        return good.isEmpty ? [JobSign.anything].filter { $0.shows(step, from: old, to: now) } : good
    }
    /// To press it is only to go there.
    static func canBeChosen(_ role: String) -> Bool { ["field", "row"].contains(role) }
    var mark: ScreenMark? { switch self { case .came(let k), .focus(let k): k; default: nil } }
}

/// The steps of one task. Only the run at work writes on it, and when that is over the look at the last step.
final class Tape: @unchecked Sendable {
    private struct Take { var step: JobStep, appName: String; let before: Scene, isClear: Bool, agreed: Bool, what: String }
    private let lock = NSLock()
    private var takes: [Take] = [], hitch: Hitch?, sinceLook: [JobStep.Kind] = []
    /// How often the person had used the mouse or the keyboard when it began.
    let touches: Int
    init(touches: Int = 0) { self.touches = touches }

    /// The first reason counts.
    func spoil(_ h: Hitch) { lock.withLock { spoiled(h) } }
    private func spoiled(_ h: Hitch) { if hitch == nil { hitch = h; takes = [] } }

    /// What is there now shows what the steps before have done.
    func sees(_ now: Scene) {
        lock.withLock {
            for i in takes.indices where takes[i].step.signs.isEmpty {
                let t = takes[i]
                if t.step.kind == .open, now.bundleID != t.before.bundleID { takes[i].step.bundleID = now.bundleID; takes[i].appName = now.appName }
                takes[i].step.signs = JobSign.all(takes[i].step, from: t.before, to: now, isLast: i == takes.count - 1, isClear: t.isClear)
                    // That a clock went on must never stand for "it was sent".
                    .filter { !t.agreed || $0 != .anything }
            }
            if now.map != nil { sinceLook = [] }
        }
    }

    /// - Parameter map: the list that the step was chosen from.
    func did(_ a: Action, _ ctx: GateContext, _ map: ScreenMap?, menuIsOpen: Bool, agreed: Bool) {
        if case .wait = a { return }
        lock.withLock {
            guard hitch == nil else { return }
            let before = Scene(ctx, map, menuIsOpen: menuIsOpen)
            do {
                guard let step = try Self.step(a, ctx, before, agreed: agreed) else { return }
                let what = Words.describe(a, map)
                if agreed, takes.contains(where: { $0.agreed && $0.what == what }) { throw Hitch.twice }
                if takes.count >= Job.mostSteps { throw Hitch.long }
                takes.append(Take(step: step, appName: ctx.appName, before: before, isClear: sinceLook.allSatisfy { [.fill, .type].contains($0) }, agreed: agreed, what: what))
                sinceLook.append(step.kind)
            } catch { spoiled(error as? Hitch ?? .kind) }
        }
    }
    /// A step of a remembered task that was so already.
    func keep(_ step: JobStep, _ s: Scene) {
        lock.withLock { if hitch == nil { takes.append(Take(step: step, appName: s.appName, before: s, isClear: false, agreed: false, what: "")) } }
    }
    /// The last step is one of a remembered task, and what showed it the first time has shown it again.
    func proved(_ step: JobStep, _ s: Scene) {
        lock.withLock {
            guard let i = takes.indices.last, takes[i].step.kind == step.kind else { return }
            takes[i].step = step; takes[i].appName = s.appName; sinceLook = []
        }
    }

    /// Nobody has seen yet what the last step did.
    var isWaiting: Bool { lock.withLock { hitch == nil && takes.last?.step.signs.isEmpty == true } }

    /// The task, ready to be remembered.
    func job(_ words: String) throws(Hitch) -> Job {
        let (all, hitch) = lock.withLock { (takes, self.hitch) }
        if let w = Words.thatChanges(in: words) { throw .word(w) }
        if let hitch { throw hitch }
        guard let last = all.last else { throw .nothing }
        for t in all where t.step.kind != .open {
            guard let text = t.step.text else { continue }
            if t.step.kind != .key || Self.isLetter(text) { if !Words.says(words, text) { throw .unsaid } }
        }
        guard all.allSatisfy({ !$0.step.signs.isEmpty }) else { throw .unseen }
        let named = Named(in: words)
        var steps = all.map(\.step), seen: [String] = []
        for i in steps.indices {
            seen += Self.bind(&steps[i], all[i].before, named, isInItsWindow: all[..<i].contains { $0.step.kind != .open && ($0.before.title != all[i].before.title || $0.step.signs.contains(.window)) })
        }
        try Self.checkNames(steps, all.map(\.before), named, seen: seen)
        for i in steps.indices {
            // What the next step needs is the best sign of all. The focus can be somewhere for a moment only, as when a list opens.
            let next = steps.indices.contains(i + 1) ? steps[i + 1].control : nil
            if let next, [.click, .key].contains(steps[i].kind), [.click, .fill].contains(steps[i + 1].kind), let before = all[...i].last(where: { $0.before.map != nil })?.before {
                let mark = ScreenMark(role: next.role, label: next.label)
                if before.has(mark) == false, !steps[i].signs.contains(.came(mark)) { steps[i].signs.append(.came(mark)) }
            }
            let isNeeded = { (s: JobSign) in next.map { n in s.mark == ScreenMark(role: n.role, label: n.label) } ?? false }
            steps[i].signs = Array((steps[i].signs.filter(isNeeded) + steps[i].signs.filter { !isNeeded($0) }).prefix(3))
        }
        return Job(words: words.trimmingCharacters(in: .whitespacesAndNewlines), appName: last.appName, bundleID: last.step.bundleID, steps: steps)
    }

    /// What the step belongs to, so that the same words never do it to something else.
    /// - Parameter isInItsWindow: a step before has opened or chosen this window.
    /// - Returns: every name that is looked at again the next time.
    private static func bind(_ step: inout JobStep, _ s: Scene, _ request: Named, isInItsWindow: Bool) -> [String] {
        var seen = [s.appName, step.text ?? "", step.control?.label ?? ""]
        guard step.kind != .open else { return seen }
        // What the button itself says needs nothing beside it: "Add row", and next to it "3 rows".
        let own = seen
        func named(_ label: String) -> Bool { request.word(for: label, except: own) != nil }
        // "Archive room 12": the only "Archive" there is can stand beside another room the next time.
        if step.control?.isAlone == true, [.click, .fill].contains(step.kind), let c = step.control, let map = s.map,
           let e = map.elements.first(where: { $0.role == c.role && $0.label == c.label }), case let near = Agreed("", e, map, times: 0),
           (near.line + [near.above].compactMap { $0 }).contains(where: named) {
            step.control?.isAlone = false
        }
        if let c = step.control, !c.isAlone, let map = s.map, let e = map.elements.first(where: { $0.role == c.role && $0.label == c.label && Self.place(of: $0, in: map) == [c.x, c.y] }) {
            let near = Agreed("", e, map, times: 0)
            if let above = near.above, named(above) { step.control?.above = ScreenMark.number(above); seen.append(above) }
            seen += near.line
        }
        // A shortcut works on what has the focus, and a button in the toolbar on the chosen line.
        if let f = s.focused, step.kind == .key || (step.kind == .click && !["button", "popup", "checkbox", "radio", "tab", "slider", "link", "field"].contains(f.role)), !f.label.isEmpty, named(f.label) { step.focus = f.exact; seen.append(f.label) }
        let app = Job.key(s.appName).split(separator: " ")
        let title = Job.key(s.title).split(separator: " ").filter { !app.contains($0) }.joined(separator: " ")
        let isAnywhere = switch step.kind {
        // "Set the size to 12" is meant for the window in front. "Put milk on my list" is not.
        case .fill: step.control.map { request.word(for: $0.label) != nil } ?? false
        case .type: false
        case .key: isShortcut(step.text ?? "")
        case .click, .open: true
        }
        if named(title) || !(isInItsWindow || isAnywhere) { step.window = s.exactName; seen.append(title) }
        return seen
    }
    private static func place(of e: UIElement, in map: ScreenMap) -> [Double] {
        let c = Agreed("", nil, nil, times: 0).control(e, map, agreed: false)
        return [c.x, c.y]
    }

    /// "Archive room 12", and somewhere on the screen stands "Room 12". Which line of a list is chosen the list does not tell, and the next time
    /// it can be another one, so then the task is not kept.
    private static func checkNames(_ steps: [JobStep], _ scenes: [Scene], _ request: Named, seen: [String]) throws(Hitch) {
        for (step, s) in zip(steps, scenes) where step.kind != .open {
            // A long text is no name.
            for e in s.map?.elements ?? [] where e.role == "row" || (["text", "image"].contains(e.role) && e.label.count <= 60) {
                if let word = request.word(for: e.label, except: seen, isHeading: e.role == "text") { throw .chosen(word) }
            }
        }
    }

    private static func step(_ a: Action, _ ctx: GateContext, _ s: Scene, agreed: Bool) throws -> JobStep? {
        // It was in front already.
        if case .openApp(let name) = a { return ctx.appName == name ? nil : JobStep(.open, in: "", text: name) }
        if ctx.bundleID == BlenderCode.bundleID { throw Hitch.code }
        if s.map?.isWeb == true || ctx.pageHost != nil || Browsers.has(ctx.bundleID) { throw Hitch.web }
        for e in [ctx.element, ctx.focused].compactMap({ $0 }) where e.secure || (e.role == "field" && SecretField.isNamed(e.label)) { throw Hitch.secret }
        switch a {
        case .click(let t, .left, 1): return JobStep(.click, in: ctx.bundleID, control: try control(t, ctx, s.map, agreed))
        case .fill(let t, let text): return JobStep(.fill, in: ctx.bundleID, text: text, control: try control(t, ctx, s.map, agreed))
        case .type(let text):
            guard let f = s.focused else { throw Hitch.blind }
            var step = JobStep(.type, in: ctx.bundleID, text: text, control: JobControl(role: f.role, label: f.label))
            step.isIntoEmpty = s.isEmptyText
            return step
        case .key(let k):
            if isShortcut(k) { return JobStep(.key, in: ctx.bundleID, text: k) }
            guard let f = s.focused else { throw Hitch.blind }
            return JobStep(.key, in: ctx.bundleID, text: k, control: JobControl(role: f.role, label: f.label))
        default: throw Hitch.kind
        }
    }
    private static func control(_ t: Target, _ ctx: GateContext, _ map: ScreenMap?, _ agreed: Bool) throws -> JobControl {
        guard let live = ctx.element, !live.label.allSatisfy(\.isWhitespace), let map else { throw Hitch.nameless }
        // A place in the picture counts when the list knows what is there.
        let seen = switch t {
        case .element(let i): map.element(i)
        case .point(let p): map.elements.first { $0.role == live.role && $0.label == live.label && $0.frame.contains(p) }
        }
        guard let seen else { throw Hitch.nameless }
        return Agreed("", seen, map, times: 0).control(seen, map, agreed: agreed)
    }
    /// It means the same wherever the focus is.
    private static func isShortcut(_ k: String) -> Bool {
        k.lowercased().split(separator: "+").dropLast().contains { !["shift", "fn"].contains($0) }
    }
    private static func isLetter(_ k: String) -> Bool { !isShortcut(k) && (k.split(separator: "+").last ?? "+").count == 1 }
}

extension Work {
    /// What the task has to be remembered by, or why it cannot be.
    /// - Parameter touches: how often the person has used the mouse or the keyboard until now.
    func job(touches: Int) throws(Hitch) -> Job {
        guard isOneGo else { throw .changed }
        guard tape.touches == touches else { throw .helped }
        return try tape.job(goal)
    }
}
