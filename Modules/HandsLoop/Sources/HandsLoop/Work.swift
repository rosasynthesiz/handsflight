import Foundation
import HandsCore

/// What was said in one go, or typed.
final class Sentence: @unchecked Sendable {
    typealias Spot = (app: String, window: String, site: String?)
    let text: String, isFaint: Bool
    /// When the voice began, when it ended, and when we got the words: they count in that order.
    let at: Double, end: Double, heard: Double
    /// The words alone cannot tell if they are a wish of their own. Only the inbox reader touches these two.
    var mayStandAlone: Bool, isAsked = false
    /// A task has these words already.
    var isGiven = false
    private let lock = NSLock(), isPlaced: Permit
    private var _isSure: Bool, _spot: Spot?

    /// - Parameters:
    ///   - isSure: the person surely said it to us. Words that are only suspected to be for us never allow anything.
    ///   - map: tells where it is said. A page or an app that comes to the front later was not meant.
    init(_ text: String, at: Double = Mono.now, end: Double = 0, heard: Double = Mono.now, isFaint: Bool = false, isSure: Bool = true, mayStandAlone: Bool? = nil, in map: (any MapSource)? = nil) {
        self.text = text; self.at = at; self.end = max(at, end); self.heard = heard; self.isFaint = isFaint; _isSure = isSure
        self.mayStandAlone = mayStandAlone ?? (!Words.corrects(text) && !Words.adds(text))
        isPlaced = Permit(map == nil ? .all : .look)
        if let map {
            Task {
                if let f = await map.front() { spot = (f.bundleID, f.windowTitle, f.pageHost) }
                isPlaced.set(.all)
            }
        }
    }
    var isSure: Bool { get { lock.withLock { _isSure } } set { lock.withLock { _isSure = newValue } } }
    /// The app, the window and the site in front when it was said. Nil while nobody can tell.
    var spot: Spot? { get { lock.withLock { _spot } } set { lock.withLock { _spot = newValue } } }
    /// Ends as soon as the Mac has answered where it was said, or when cancelled.
    func placed() async { _ = await isPlaced.pass(.all) }
}

/// One request and everything that happened for it. Survives a pause or a correction.
final class Work: @unchecked Sendable {
    private struct State {
        /// What the person said for it, in the order of time: the goal first.
        var said: [Sentence], turns: [Turn]
        /// Where the turns of this task begin. The ones before are about earlier things.
        let start: Int
        /// The first of the newest sentences that may be a wish of their own, and how many there were before the last pause.
        var alone: Int?, old = 0
        /// A window was closed when there were so many.
        var closed = 0
        /// The app in front now, those that our own actions brought there, and whether the last action can have done that.
        var at: String?, own: Set<String> = [], moved = false
        var opened: [String] = [], wrote: [String] = [], tapped = "", written = "", whole = "", tried = (words: 0, all: Tries())
        var isLeft = false, hasWaited = false, isOver = false, brainFailed = false, reason: String?
        var steps = 0, earlier = 0, usd = 0.0, effects = 0, acted = 0, checks = 0
        /// The remembered task that it is, and whether no model was needed so far.
        var job: UUID?, isByHeart = false
    }
    private let lock = NSLock()
    private var s: State
    private func with<T>(_ f: (inout State) -> T) -> T { lock.withLock { f(&s) } }

    let startedAt = Mono.now, typed: Bool
    /// The reflex does it, without the brain, and all of it only moves the view.
    let isSimple: Bool, isSmall: Bool
    /// The task that this one goes on with. That one stays as it is until we know that the words were for us.
    let origin: Work?
    /// What `Parts.spent` said when the task began.
    private let before: Double?
    /// So that the person can have it remembered.
    let tape: Tape

    init(_ said: [Sentence], history: [Turn] = [], script: [Action]? = nil, typed: Bool = false, spent: Double? = nil, tape: Tape = Tape()) {
        s = State(said: said, turns: history + said.dropFirst().map { Turn(.user, $0.text) }, start: history.count)
        s.acted = history.count { $0.who == .hands }
        self.typed = typed; before = spent; origin = nil; self.tape = tape
        isSimple = script != nil; isSmall = Self.isSmall(script)
    }
    init(copyOf w: Work) {
        s = w.with { $0 }
        typed = w.typed; isSimple = w.isSimple; isSmall = w.isSmall; before = w.before; origin = w; tape = w.tape
    }
    /// A formula to which something can still be added. After "=SUM(A1:A9)" a click goes to another cell.
    private static func isOpenFormula(_ s: String) -> Bool {
        guard let first = s.first, "=+-@＝".contains(first), let last = s.last else { return false }
        return s.filter { $0 == "(" }.count != s.filter { $0 == ")" }.count || !(last.isNumber || ")\"%".contains(last))
    }
    static func isSmall(_ script: [Action]?) -> Bool {
        guard let script, !script.isEmpty else { return false }
        return script.allSatisfy { switch $0 { case .scroll: true; case .key(let k): ["cmd+=", "cmd+-", "cmd+0"].contains(k); default: false } }
    }

    // MARK: what was said

    var goal: String { with { $0.said[0].text } }
    var history: [Turn] { with { $0.turns } }
    func add(_ who: Turn.Who, _ text: String) { with { $0.turns.append(Turn(who, text)) } }
    /// New words of the person. Those that were judged for long keep their place in time, so what was said last still counts last.
    func hears(_ new: Sentence) {
        with { s in
            let n = s.said.firstIndex { $0.heard > new.heard } ?? s.said.count, isNewest = n == s.said.count
            // Words from before the first ones become the goal, and the goal that they had is said after them.
            let turn = n == 0 ? s.said[0] : new
            var i = isNewest ? s.turns.count : n == 0 ? s.start : s.turns.indices.filter { s.turns[$0].who == .user }[n - 1]
            if !isNewest {
                if n > 0, i > s.start, s.turns[i - 1] == Self.mayBeNew { i -= 1 }
                if n < s.old { s.old += 1 }
                if s.closed == s.said.count { s.closed += 1 }
                if let a = s.alone, a >= n { s.alone = a + 1 }
            }
            if turn.mayStandAlone {
                if isNewest || (s.alone.map { $0 < n } ?? true) { s.alone = max(n, 1) }
                s.turns.insert(Self.mayBeNew, at: i); i += 1
            }
            s.turns.insert(Turn(.user, turn.text), at: i); s.said.insert(new, at: n)
            s.acted = 0
        }
    }
    private static let mayBeNew = Turn(.note, "The person's next words may be a new wish of their own. Then the task at the top is over: do only what they ask now, and write done. If they add to the task or correct it, go on with it.")
    /// How many sentences the person has said for this task, the newest, and when we got it.
    var sentences: Int { with { $0.said.count } }
    var words: String { with { $0.said.last!.text } }
    var newest: Double { with { $0.said.last!.heard } }
    /// Everything the person said for this task, and only what is surely theirs.
    var asked: String { with { Self.text($0.said) } }
    var sure: String { with { Self.text($0.said.filter(\.isSure)) } }
    /// The words that may be a wish of their own, with all that was said since.
    var aside: String? { with { s in s.alone.map { Self.text(s.said[$0...]) } } }
    private static func text(_ said: some Sequence<Sentence>) -> String { said.map(\.text).joined(separator: "\n") }

    /// What the person can have allowed, and where they said it. An action needs the permission of each: words that may be a wish of
    /// their own and the task lend each other none, and nor do words that are only suspected to be for us.
    var readings: [(words: String, app: String, site: String?)] {
        with { s in
            [0, s.alone].compactMap { $0 }.flatMap { from -> [[Sentence]] in
                let all = Array(s.said[from...]), sure = all.filter(\.isSure)
                return sure.count == all.count ? [all] : [all, sure]
            }.map { (Self.text($0), $0.first?.spot?.app ?? "", $0.first?.spot?.site) }
        }
    }

    // MARK: where it was said

    /// Where nobody could tell at the time, it is what is in front at the first look after it.
    func place(_ front: () async -> Front?) async {
        let said = with { $0.said }
        for x in said { await x.placed() }
        let lost = said.filter { $0.spot == nil }
        if !lost.isEmpty, let f = await front() { lost.forEach { $0.spot = (f.bundleID, f.windowTitle, f.pageHost) } }
    }
    /// The app and the site in front when the task was asked for.
    var askedIn: String { with { $0.said[0].spot?.app ?? "" } }
    var askedHost: String? { with { $0.said[0].spot?.site } }
    /// Where the newest words were said.
    var saidIn: String? { with { $0.said.last!.spot?.app } }
    /// Anything can be in front now.
    func wasPaused() {
        with { s in
            s.at = nil; s.own = []; s.moved = false; s.old = s.said.count
            for x in s.said where x.spot == nil { x.spot = ("", "", nil) }
        }
    }
    func sees(_ bundleID: String) { with { s in if let at = s.at, at != bundleID, s.moved { s.own.insert(bundleID) }; s.at = bundleID } }
    /// What comes to the front when a window closes is just the next one.
    func acted(closing: Bool) { with { s in s.moved = !closing; if closing { s.closed = s.said.count } } }
    /// A window was closed since the newest words.
    var hasClosed: Bool { with { $0.closed == $0.said.count } }
    /// True when a sentence that asks to close something can mean this window: it was said there, it names the app, or the task went there itself.
    func means(_ app: String, _ window: String, names: (String) -> Bool, asks: (String) -> Bool) -> Bool {
        let s = with { $0 }
        return s.said.enumerated().contains { i, x in
            guard x.isSure, asks(x.text) else { return false }
            guard !s.own.contains(app), !names(x.text), let spot = x.spot else { return true }
            return spot.app == app && (i >= s.old || spot.window == window)
        }
    }

    // MARK: what was done

    /// Links that this task opened, also those it typed. The gate looks at them together.
    var opened: [String] { with { $0.opened } }
    /// Addresses that this task has typed, wherever that was.
    var wrote: [String] { with { $0.wrote } }
    /// Letters and digits pressed one by one, for the same reason.
    var tapped: String { with { $0.tapped } }
    /// What was typed last, in pieces or whole, as long as it went into the same place.
    var written: String { with { $0.written } }
    /// "=5", a click into the same cell, and then "&A1" is one formula. "- read it" is none.
    func written(before a: Action) -> String {
        let (now, whole) = with { ($0.written, $0.whole) }
        guard now.isEmpty, !whole.isEmpty, case .type(let t) = a, let c = t.first else { return now }
        return "&;,^<>=".contains(c) || ("+-*/(".contains(c) && t.dropFirst().first?.isWhitespace == false) ? whole : now
    }
    func did(_ a: Action, _ ctx: GateContext, agreed: Bool) {
        if case .click = a, let key = ctx.element?.keypadKey {
            with { $0.tapped = agreed ? "" : $0.tapped.isEmpty ? key : $0.tapped + " " + key }
        } else if case .click = a, ctx.element?.isCalculatorSign == true {
            with { if !$0.tapped.isEmpty { $0.tapped += " |" } }
        }
        switch a {
        case .type(let t):
            let before = written(before: a)
            with { $0.written = String((before + t).suffix(2000)); $0.whole = "" }
        // "=" and then the rest of a formula. A click can put a cell into it.
        case .key(let k) where k.count == 1: with { $0.written = String(($0.written + k).suffix(2000)) }
        case .key(let k) where ["shift+=", "shift+2"].contains(k.lowercased()): with { $0.written += k.hasSuffix("2") ? "@" : "+" }
        case .fill(_, let t): with { $0.written = String(t.suffix(2000)) }
        case .click where Self.isOpenFormula(written): break
        case .key(let k) where ["up", "down"].contains(k.lowercased()) && Self.isOpenFormula(written): break
        case .key(let k) where !["return", "enter", "tab", "escape", "esc", "up", "down"].contains(k.lowercased()): break
        case .scroll, .wait, .watch: break
        case .click: with { if let c = $0.written.first { $0.whole = "=+-@＝".contains(c) ? $0.written : "" }; $0.written = "" }
        default: with { $0.written = ""; $0.whole = "" }
        }
        let text: String? = switch a {
        case .openURL(let link): link
        case .type(let t), .fill(_, let t): t
        case .key(let k) where ["return", "enter"].contains(k.lowercased()): ctx.focused?.value
        default: nil
        }
        // Typed into a note or a page it is a link that the next click can open.
        switch a {
        case .type, .fill:
            let links = written.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.contains(".") && ($0.contains("/") || $0.contains("?")) }
            if !links.isEmpty { with { s in for l in links where !s.wrote.contains(l) { s.wrote = s.wrote.suffix(40) + [l] } } }
        default: break
        }
        guard let link = text?.trimmingCharacters(in: .whitespacesAndNewlines), link.contains("."), !link.contains(where: \.isWhitespace) else { return }
        with { if $0.opened.last != link { $0.opened.append(link) } }
    }
    /// For the next task, when this one ends in the middle.
    func leftAt(_ end: String) -> String {
        let did = history.filter { $0.who == .hands }.suffix(6).map(\.text).joined(separator: "; ")
        return "\(end), before it was finished.\(did.isEmpty ? "" : " Done by then: \(did).") It is over, unless the new words only add to it or correct it."
    }
    /// What was tried since the person last said something. Only the run at work may touch it.
    var tries: Tries {
        with { s in
            if s.said.count != s.tried.words { s.tried = (s.said.count, Tries()) }
            return s.tried.all
        }
    }
    var brainHasFailed: Bool { with { $0.brainFailed } }
    /// - Parameter isOver: it would fail again, as with a limit that is reached.
    func brainFailed(isOver: Bool) { with { $0.brainFailed = true; $0.reason = "brain"; $0.isOver = isOver } }
    /// For a sentence that names something on the screen: the log gets this instead.
    func logAs(_ r: String) { with { $0.reason = r } }
    /// One line for the log at the end. What the brain or a server said stays out of it; our own reasons do not.
    func log(_ o: Outcome, spent: Double?) {
        let instead = with { $0.reason }
        switch o {
        case .done: log("done", spent: spent)
        case .asked: log("asked", spent: spent)
        case .told: log("told", spent: spent)
        case .ignored: log("ignored", spent: spent)
        case .cancelled: log("stopped", spent: spent)
        case .failed(let why): log("failed: " + (instead ?? why), spent: spent)
        }
    }
    func log(_ tag: String, spent: Double?) {
        let paid = paid(spent)
        Trace.shared.mark("task", ["ms": Mono.ms(since: startedAt).rounded(), "steps": Double(steps), "actions": Double(effects), "usd": paid], tag: tag)
    }
    /// The brain tells the price of its steps only. The difference also holds the looks at the result.
    private func paid(_ spent: Double?) -> Double { if let spent, let before { max(usd, spent - before) } else { usd } }
    /// For the person: what the task took until now.
    func receipt(spent: Double?) -> String { Receipt.words(seconds: Mono.now - startedAt, usd: paid(spent), fromMemory: isByHeart) }
    /// Said once, and never paused or corrected.
    var isOneGo: Bool { with { $0.said.count == 1 && $0.old == 0 } }
    var job: UUID? { with { $0.job } }
    var isByHeart: Bool { with { $0.isByHeart } }
    func runs(_ job: Job) { with { $0.job = job.id; $0.isByHeart = true } }
    func handsOver() { with { $0.isByHeart = false } }
    var steps: Int { with { $0.steps } }
    /// Steps since the person last told a stopped task to go on. That word allows as many again; the money limit stays.
    var stepsNow: Int { with { $0.steps - $0.earlier } }
    func isTakenUp() { with { $0.earlier = $0.steps; $0.checks = 0; $0.isLeft = false; $0.hasWaited = false } }
    /// It ends before it is done, so the person can say "continue".
    func isLeft(_ o: Outcome) -> Outcome { with { $0.isLeft = true }; return o }
    var isLeft: Bool { with { $0.isLeft } }
    /// It was paused, and the next words may be a wish of their own: "save it". When that is done, the rest can still go on.
    var hasWaited: Bool { with { $0.hasWaited } }
    func waited(_ mayStandAlone: Bool) { with { $0.hasWaited = mayStandAlone } }
    /// False when going on could only end at once.
    func canGoOn(_ limit: Double) -> Bool { with { !$0.isOver && $0.usd < limit } }
    var usd: Double { with { $0.usd } }
    var effects: Int { with { $0.effects } }
    func countStep() { with { $0.steps += 1 } }
    /// Steps that did something since the person last spoke. A wait is none.
    var acted: Int { with { $0.acted } }
    func countEffect(acted: Bool) { with { $0.effects += 1; if acted { $0.acted += 1 } } }
    func spend(_ u: Usage) { with { $0.usd += u.usd } }
    /// A copy of it has thought for nothing.
    func pays(for copy: Work) { let usd = copy.usd; with { $0.usd = max($0.usd, usd) } }
    func countCheck() -> Int { with { $0.checks += 1; return $0.checks } }
}
