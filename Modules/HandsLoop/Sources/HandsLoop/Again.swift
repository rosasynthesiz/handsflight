#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// A press that the person said yes to. Many buttons can have the same name, such as one "Remove" in each line of a list,
/// so what stands next to it belongs to it too.
struct Agreed {
    let what: String, times: Int
    /// What stands in the same line, the best name first, and what stands above.
    let line: [String], above: String?
    /// Other buttons on the screen have the same name, so the question has to say which one is meant.
    private let isOneOfMany: Bool
    private let map: ScreenMap?

    init(_ what: String, _ e: UIElement?, _ map: ScreenMap?, times: Int) {
        self.what = what; self.times = times; self.map = map
        let others = e.flatMap { e in map?.elements.filter { $0.frame != e.frame && $0.frame.height > 0 && ($0.role == "field" || Self.names($0)) } } ?? []
        guard let e else { line = []; above = nil; isOneOfMany = false; return }
        isOneOfMany = map?.elements.contains { $0.role == e.role && $0.label == e.label && $0.frame != e.frame && !e.label.isEmpty } ?? false
        let inLine = others.filter { $0.frame.minY < e.frame.midY && e.frame.midY < $0.frame.maxY && $0.frame.height < 200 }
        // A field ends the line: what stands behind it, such as the list of chats beside "Send", has nothing to do with the button.
        let walk = { (side: [UIElement]) in side.sorted { Self.gap($0, e) < Self.gap($1, e) }.prefix { $0.role != "field" } }
        // A name mostly stands before its button.
        let all = walk(inLine.filter { $0.frame.midX <= e.frame.midX }) + walk(inLine.filter { $0.frame.midX > e.frame.midX })
        line = (all.filter { $0.role == "row" } + all.filter { $0.role != "row" }).prefix(3).map(\.label)
        above = others.filter { Self.names($0) && $0.frame.maxY <= e.frame.minY + 2 && $0.frame.minX < e.frame.maxX && $0.frame.maxX > e.frame.minX }
            .max { $0.frame.maxY < $1.frame.maxY }?.label
    }

    /// What stands next to it and did not stand next to the last one. For the question, in which straight quotes stand only around
    /// the name of the button.
    func name(after last: Agreed) -> String? { (line.first { !last.line.contains($0) } ?? above).map(Self.short) }
    /// For the first question: only where the name of the button does not say it.
    var name: String? { isOneOfMany ? (line.first ?? above).map(Self.short) : nil }
    private static func short(_ s: String) -> String {
        let one = s.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "\"", with: "'")
        return one.count > 40 ? one.prefix(39) + "…" : one
    }
    /// A list can move or change under a button while the person thinks about the answer.
    func standsNextToTheSame(_ now: Agreed) -> Bool { !isOneOfMany || (line == now.line && (!line.isEmpty || above == now.above)) }

    /// For a remembered task. After a yes the name alone is never enough where something with a name stands beside it: the next time "Remove"
    /// can stand in the line of something else.
    func control(_ e: UIElement, _ map: ScreenMap, agreed: Bool) -> JobControl {
        let w = map.windowFrame, place = { (v: CGFloat, from: CGFloat, size: CGFloat) in size > 0 ? Double((v - from) / size) : 0 }
        return JobControl(role: e.role, label: e.label, isAlone: map.complete && !isOneOfMany && !(agreed && !line.isEmpty),
                          around: (line.isEmpty ? [above].compactMap { $0 } : line).map(ScreenMark.number),
                          x: place(e.frame.midX, w.minX, w.width), y: place(e.frame.midY, w.minY, w.height))
    }

    /// After a scroll: beyond doubt the same one. A list can use the same control for another line, so what stands around it counts even
    /// when no other has its name.
    func isSurely(_ now: Agreed) -> Bool {
        line == now.line && above == now.above && (!(isOneOfMany || now.isOneOfMany) || !line.isEmpty || above != nil)
    }

    /// True when `next` has the same name but belongs to something else.
    func isOther(than next: Agreed) -> Bool {
        if !next.line.isEmpty, next.line != line { return true }
        // In a chat the text above "Send" is a new one after each message. Above "Delete" the old one is gone.
        guard let above, let now = next.above, now != above else { return false }
        return next.map?.elements.contains { $0.label == above } == false
    }

    /// True when something in a list is gone since then, as after "Delete".
    func tookAway(_ now: ScreenMap?) -> Bool {
        guard let map, let now, map.bundleID == now.bundleID else { return false }
        let left = Set(now.elements.map { $0.role + $0.label })
        return map.elements.contains { ["row", "checkbox", "link"].contains($0.role) && Self.names($0) && !left.contains($0.role + $0.label) }
    }

    /// Texts and things with a name, not what one presses to do something.
    private static func names(_ e: UIElement) -> Bool {
        e.role == "row" ? !e.label.isEmpty : ["text", "image", "link", "checkbox", "other"].contains(e.role) && e.label.contains(where: \.isLetter)
    }
    private static func gap(_ a: UIElement, _ b: UIElement) -> CGFloat { max(0, a.frame.minX - b.frame.maxX, b.frame.minX - a.frame.maxX) }
}

extension Runner {
    /// The person has scrolled since the brain saw the screen. Its answer still counts when what it aims at is there: the same window,
    /// and the same control, wherever it is now.
    func isStillThere(_ a: Action, _ map: ScreenMap?) async -> Bool {
        guard let map, let now = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs), now.bundleID == map.bundleID, now.windowTitle == map.windowTitle else { return false }
        func same(_ old: UIElement, _ new: UIElement?) -> Bool {
            guard let new, new.role == old.role, new.label == old.label, !new.frame.isEmpty else { return false }
            return Agreed("", old, map, times: 0).isSurely(Agreed("", new, now, times: 0))
        }
        switch a {
        // Scrolling does not move the focus.
        case .type, .key: return true
        case .click(let t, _, _), .hover(let t), .fill(let t, _):
            switch t {
            case .element(let i):
                guard let old = map.element(i), let new = await parts.map.refresh(i, in: map), same(old, new) else { return false }
                // It can be out of sight, or under something else.
                let top = await parts.map.element(at: new.center)
                return top?.role == new.role && top?.label == new.label
            case .point(let p):
                // A place in a picture says nothing after a scroll, unless a control that does not scroll is there.
                guard let new = await parts.map.element(at: p), ["button", "menu", "popup", "tab", "checkbox", "radio"].contains(new.role),
                      let old = map.elements.first(where: { $0.role == new.role && $0.label == new.label && $0.frame == new.frame }) else { return false }
                return same(old, new)
            }
        default: return false
        }
    }

    /// The button, read once more after the yes, still belongs to the thing that the question named.
    func isStill(_ asked: Agreed, _ e: UIElement?, _ map: ScreenMap?) async -> Bool {
        guard asked.name != nil else { return true }
        guard let now = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs), now.bundleID == map?.bundleID else { return false }
        return asked.standsNextToTheSame(Agreed(asked.what, e, now, times: 0))
    }

    /// The person has just said yes to a press of the same name. A press for something else, or one more of the number that they said,
    /// gets a question of its own. One yes is never for two presses of the same thing: that would send twice.
    /// - Returns: the question with what is different this time, or what to do instead.
    func again(_ q: String, _ last: Agreed, _ next: Agreed, _ map: ScreenMap?, _ m: Marks) async -> (question: String, flow: Flow?) {
        let n = wanted(m), isOther = last.isOther(than: next), took = last.tookAway(map)
        guard isOther || (took && last.times < n) else {
            m.again += 1
            if m.again > 1 { return (q, .end(.done("Did that \(last.times == 1 ? "once" : "\(last.times) times"). Say it again if you want more."))) }
            work.add(.note, "You did that already, with the person's yes. Never repeat it. Continue with what is left, or write done."
                + (took ? " If another one has to go too, choose that one first." : ""))
            return (q, .look)
        }
        // A small brain does not see that it is finished, and the person should not have to tell it.
        if last.times >= n, m.asked < 3, case .end(let o) = await finished(parts.eyes.latest(), map, m, again: false) { return (q, .end(o)) }
        // The words of other questions are read to the end to know which answers fit.
        guard q.hasPrefix("Press \"") else { return (q, nil) }
        let name = isOther ? next.name(after: last) : nil
        let words: [String?] = [q, name.map { "Next to “\($0)”." }, n > 0 || name == nil ? "This is number \(last.times + 1)." : nil]
        return (words.compactMap { $0 }.joined(separator: " "), nil)
    }
}
