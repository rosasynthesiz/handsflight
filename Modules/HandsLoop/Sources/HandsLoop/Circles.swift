#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// How the screen looked, in short. Enough to see that a task is back where it was before.
struct Look {
    private let app: String, controls: Int?, picture: [UInt8]?
    private static let wide = 96, high = 60

    init(_ frame: ScreenFrame?, _ map: ScreenMap?) {
        app = map.map { $0.bundleID + "\u{0}" + $0.windowTitle } ?? ""
        // An unfinished list is different every time.
        controls = map.flatMap { m in
            guard m.complete else { return nil }
            var h = Hasher()
            for e in m.elements { h.combine(e.role); h.combine(Self.noClock(e.label)); h.combine(Self.noClock(e.value ?? "")); h.combine(e.enabled); h.combine(e.focused) }
            return h.finalize()
        }
        picture = frame.flatMap { Self.small($0.image) }
    }

    func same(_ o: Look) -> Bool {
        guard app == o.app, controls == nil || o.controls == nil || controls == o.controls else { return false }
        return samePicture(o)
    }

    func samePicture(_ o: Look) -> Bool {
        guard let a = picture, let b = o.picture else { return true }
        // A clock and a blinking text cursor change a spot or two.
        return zip(a, b).lazy.filter { abs(Int($0) - Int($1)) > 12 }.prefix(4).count < 4
    }

    /// "12:45:03" and "1:07" in a player change by themselves.
    private static func noClock(_ s: String) -> String { s.contains(":") && s.allSatisfy { $0.isNumber || ":-−. ".contains($0) } ? ":" : s }

    private static func small(_ image: Picture) -> [UInt8]? {
        #if canImport(CoreGraphics)
        var out = [UInt8](repeating: 0, count: wide * high)
        let ok = out.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high)); return true
        }
        return ok ? out : nil
        #else
        let p = image.resized(width: wide, height: high).pixels
        return stride(from: 0, to: p.count, by: 4).map { UInt8((Int(p[$0]) * 54 + Int(p[$0 + 1]) * 183 + Int(p[$0 + 2]) * 19) >> 8) }
        #endif
    }
}

/// What a task has done so far, and from which screen. The same thing from the same screen again and again leads nowhere,
/// also when other steps lie in between.
final class Tries {
    private var looks: [Look] = [], now = 0, answer: Set<String> = []
    private var counts: [String: Int] = [:], order: [String] = [], told: Set<String> = []

    /// Call after each look. True when the task has not been at this screen yet.
    func saw(_ l: Look) -> Bool {
        answer = []; here = []
        if let i = looks.firstIndex(where: l.same) { now = i; return false }
        looks.append(l); now = looks.count - 1
        return true
    }

    /// False while every look showed the same screen.
    var changed: Bool { looks.count > 1 }
    func shows(_ f: ScreenFrame) -> Bool { looks.last?.samePicture(Look(f, nil)) ?? true }

    private func key(_ what: String, _ e: UIElement?) -> String { "\(now) \(what) \(e.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY))" } ?? "")" }
    /// How often it was tried from this screen, with the next time included. Several times in one answer is on purpose and counts once.
    func next(_ what: String, _ e: UIElement?) -> Int {
        let k = key(what, e)
        return counts[k, default: 0] + (answer.contains(k) ? 0 : 1)
    }
    func did(_ what: String, _ e: UIElement?) {
        let k = key(what, e)
        guard answer.insert(k).inserted else { return }
        counts[k, default: 0] += 1
        if counts[k] == 2, !order.contains(what) { order.append(what) }
    }

    // MARK: on any screen

    /// Steps since the last one that was new: how often each was done, in how many answers, and which are in this answer.
    /// "New Note, milk, New Note, eggs" gets somewhere. "New Note, hello, New Note, hello" does not.
    private var times: [String: Int] = [:], rounds: [String: Int] = [:], here: Set<String> = [], all: [String: Int] = [:]
    /// After how many rounds the next look at the result is due, and how many the person has agreed to.
    var due: Int?, agreed = 0
    private(set) var texts: Set<String> = []
    /// What was written last, when the app does not say what is in the field. Nobody can see from the list that it is there.
    var hidden: String? { didSet { if let hidden { unread.insert(hidden) } } }
    private var unread: Set<String> = []
    /// True when the action writes such words again. Once for each time they were written. Short ones such as "10" stand in many rows on purpose.
    func writesUnread(_ a: Action) -> Bool {
        switch a {
        case .type(let t), .fill(_, let t): t.count >= 8 && unread.remove(t.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
        default: false
        }
    }

    func count(_ step: String, isNew: Bool, text: String?) {
        if isNew, all[step] == nil { times = times.mapValues { _ in 1 }; rounds = rounds.mapValues { _ in 1 }; due = nil }
        if let text { texts.insert(text) }
        times[step, default: 0] += 1; all[step, default: 0] += 1
        if here.insert(step).inserted { rounds[step, default: 0] += 1 }
    }
    /// Nil for the first time, and for the second in one answer, which is on purpose.
    func done(_ step: String) -> (times: Int, rounds: Int, all: Int)? {
        guard !here.contains(step), let r = rounds[step] else { return nil }
        return (times[step] ?? 0, r, all[step] ?? 0)
    }

    /// What was done more than once, for the brain.
    var list: String { order.suffix(6).joined(separator: "; ") }
    /// The brain gets one hint for each thing, and two in all.
    func mayTell(_ what: String) -> Bool { told.count < 2 && told.insert(what).inserted }
}

extension Runner {
    /// The third time from the same screen: say what was tried and ask if the task is finished. Then one more way, then the end.
    func circles(_ a: Action, _ map: ScreenMap?, _ e: UIElement?, _ m: Marks) async -> Flow? {
        let what = Words.describe(a, map)
        switch a { case .wait, .hover: return nil; default: break }
        // The keys around code are the same each time; the code is looked at on its own. One yes is for one press, which has its own rule.
        if m.coded || (BlenderCode.isRoutine(what) && what != "key return") || m.agreed?.what == what { return nil }
        let n = m.tries.next(what, e)
        guard n >= 3, what != m.last || n > wanted(m) else { return nil }
        Trace.shared.mark("circle", ["times": Double(n)], tag: Self.logged(a, e))
        guard m.tries.mayTell(what) else {
            work.logAs("in circles")
            let doing = Words.caption(a, e)
            return .end(.failed("I tried \(doing.prefix(1).lowercased() + doing.dropFirst()) a few times and it didn't work. Tell me another way."))
        }
        work.add(.note, "The screen is the same as before, so you are going in circles. Already tried: \(m.tries.list). Go another way.")
        return await finished(parts.eyes.latest(), map, m)
    }

    /// The same step again, alone or in a round with others, while the screen changes each time: a small model that does not see
    /// that it is finished made sixty notes instead of one. First we ask if the task is finished. After three times "not yet"
    /// only the person can say whether more of it is wanted.
    func repeats(_ a: Action, _ map: ScreenMap?, _ e: UIElement?, _ m: Marks) async -> Flow? {
        let what = Words.describe(a, map), t = m.tries
        switch a { case .wait, .hover, .scroll: return nil; default: break }
        if m.coded || (BlenderCode.isRoutine(what) && what != "key return") || m.agreed?.what == what { return nil }
        guard let done = t.done(Self.step(a, map, e)) else { return nil }
        var many = wanted(m)
        // "A note that says buy 12 eggs" is one note.
        if many > 0, t.texts.contains(where: { Words.numbers(in: $0).contains(many) }) { many = 0 }
        let isLong = m.long ?? Words.isLong(work.asked), n = many > 0 ? done.times : done.rounds
        m.long = isLong
        let patient = isLong || Self.moves(a, e)
        // The brain cannot see in the list that it is there. When it really is not, the brain may write it once more.
        if many == 0, !patient, m.asked < 3, t.writesUnread(a) {
            Trace.shared.mark("repeat", ["times": Double(done.all)], tag: "unread " + Self.logged(a, e))
            return await finished(parts.eyes.latest(), map, m)
        }
        guard n >= t.due ?? max(t.agreed, many > 0 ? many : what == m.sameKey && !patient ? 1 : 2) else { return nil }
        Trace.shared.mark("repeat", ["times": Double(done.all)], tag: Self.logged(a, e))
        t.due = patient ? n * 4 : n + 1
        if m.asked < 3, case .end(let o) = await finished(parts.eyes.latest(), map, m, again: false) { return .end(o) }
        guard m.asked >= 3 else { return nil }
        guard await confirm("I did this \(done.all) times. Go on?", nil) else { return .end(Task.isCancelled ? .cancelled : work.isLeft(.done("Okay, I stopped there."))) }
        m.asked = 0; t.agreed = 20; t.due = n + t.agreed
        return nil
    }

    /// The name of a step on any screen. The place belongs to it only when the name does not tell which control it was.
    static func step(_ a: Action, _ map: ScreenMap?, _ e: UIElement?) -> String {
        let what = Words.describe(a, map)
        guard let e else { return what }
        let place = " \(Int(e.frame.minX)),\(Int(e.frame.minY))"
        if case .click(.point, _, _) = a, !e.label.isEmpty, ["button", "checkbox", "link", "menu", "menuitem", "popup", "tab"].contains(e.role) {
            return "click \(e.role) \"\(e.label)\"" + place
        }
        return map?.elements.count { $0.role == e.role && $0.label == e.label } == 1 ? what : what + place
    }

    /// Keys and buttons that only go somewhere, as in paging and in games. A few too many do no harm.
    private static func moves(_ a: Action, _ e: UIElement?) -> Bool {
        switch a {
        case .click: return e.map { Words.goesOn($0.label) } ?? false
        case .key(let k):
            return ["left", "right", "up", "down", "pageup", "pagedown", "home", "end", "tab", "space"].contains(k.lowercased().split(separator: "+").last.map(String.init) ?? "")
        default: return false
        }
    }

    /// How many times the person asked for something, or 0.
    func wanted(_ m: Marks) -> Int {
        if m.wanted == nil { m.wanted = Words.number(in: work.asked) ?? 0 }
        return m.wanted!
    }
}

extension ScreenMap {
    /// True when a control says that this text is in it, or a field something like it. Long texts are cut off, so the beginning is enough.
    func shows(_ text: String) -> Bool {
        let one = { (s: String) in s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let start = one(String(text.prefix(40))).prefix(24)
        return elements.contains { e in
            [e.value, e.label].compactMap { $0 }.contains { one($0).contains(start) } || (e.role == "field" && Runner.holds(e.value ?? "", text))
        }
    }
}
