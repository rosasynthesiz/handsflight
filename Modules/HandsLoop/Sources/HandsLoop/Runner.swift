#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

enum Outcome: Equatable, Sendable {
    case done(String)
    /// The brain needs an answer; the work stays open.
    case asked(String)
    /// Words for the person to read, and the place on the screen they are about.
    case told(String, CGRect?)
    /// The words were not meant for us.
    case ignored
    case failed(String)
    case cancelled
}

/// Look, act while the answer is still being written, wait for quiet, look again.
struct Runner: Sendable {
    let id: Int
    let parts: Parts, cfg: LoopConfig, work: Work, permit: Permit, board: Board, console: Console, hands: Hands
    /// It began with words that were not final yet.
    let isGuess: Bool
    /// The person went to another app: the task waits for a word.
    let leave: @Sendable () -> Void
    /// Shows a question to the person, with the place on the screen it is about, and waits. False on no, on timeout and on cancellation.
    let confirm: @Sendable (String, CGRect?) async -> Bool

    enum Flow { case next, look, end(Outcome) }
    enum Menu { case closed, maybe, open }
    enum Keep { case window, text }
    final class Marks { var lastEffect = 0.0, focusMoved = 0.0, menu = Menu.closed, trouble = 0, drops = 0, blocked = 0, same = 0, sameKey = ""
        /// The last thing done, when the person said yes to it, and how often the brain wanted it again.
        var agreed: Agreed?, again = 0
        /// The controls before the last actions, to say what they changed.
        var before: ScreenMap?, told = 0
        /// Actions of this answer that were already true, and how often we asked if the task is finished.
        var idle = 0, asked = 0
        /// The row that was clicked with the right button, or had the focus, when the menu came up.
        var menuOf: UIElement?
        /// The row that was clicked last, and its window. Any other step that can move the choice forgets it.
        var chosen: (row: UIElement, window: String)?
        /// The last thing done was choosing from a menu.
        var picked = false
        /// The button that was pressed last, while nothing else was done since.
        var button: UIElement?
        /// Whether the brain was told that there is text already in what it has just opened.
        var toldOfText = false
        /// What the person did not want changed.
        var kept: Set<Keep> = []
        /// Windows whose text this task wrote from the first letter, whether the last key selected everything,
        /// and whether we already said that there is somebody's text.
        var mine: Set<String> = [], selectedAll = false, warned = false
        /// The task has gone to an app or pressed something there, or was told once that the wrong app is in front.
        var placed = false
        /// How often the brain wanted to save without being asked, and what the person said to it.
        var saves = 0, maySave: Bool?
        /// What the last look at the result found wrong.
        var missing = ""
        /// Code was run since the last look.
        var coded = false
        /// Keys that open Blender's console. They wait until the code for it is judged.
        var console: [Action] = []
        var app = ""
        /// Looks in a row that showed no change, and the newest picture then.
        var still = 0, frozen = 0, seq: UInt64 = 0, unfocused = 0
        /// Clicks of the last watch.
        var hits: Int?
        /// Number of this answer, the one that acted last, the one that went to another app, and the words it wrote.
        var answer = 0, actedIn = 0, moved = 0, wrote = ""
        /// How much was done before this answer.
        var begun = 0
        /// Where a whole picture was drawn, after how many sentences of the person, and how often the brain wanted it again.
        var drawn: (page: CGRect, sentences: Int)?, redraws = 0
        /// The last thing done, keys included, how often in a row, and how many times the person asked for something.
        var last = "", row = 0, wanted: Int?
        /// The person asked for something that takes many steps, and how much was done at the last look at the result.
        var long: Bool?, judged = -1
        /// Controls whose next press is believed: it worked once, or both ways were tried. A tool that is chosen already has nothing to change.
        var believed: Set<String> = []
        /// The last press was not made, because another window lay there by then.
        var slipped = false
        /// A text that the window cut in two: all of it, and what of it is there.
        var cut: (all: String, there: String)?
        /// Steps done before the first look, and whether the last one is of a kind that shows nothing on the screen.
        var actedBefore: Int?, unseen = false
        /// The answer in which a look at the result said "not yet", and the one that opened a menu that it could not see.
        var doubted = 0, menuIn = 0
        /// Apps that never told us about a single control, so nobody waits for one.
        var bare: Set<String> = []
        /// The brain was told once that nobody asked to close anything.
        var toldToKeep = false
        /// It was told once that the end of its text sounds like an order to it.
        var toldOfOrder = false, toldOfUndo = false
        /// A remembered task runs. Nobody is there who could take a hint or judge the result, so what needs one is asked or not done.
        var isReplay = false
        /// How often the person had used the mouse or the keyboard when it began, and how many ms a list of controls may take.
        var touches = 0, budget = 0
        let tries: Tries
        init(_ t: Tries) { tries = t }
    }

    func run(script: [Action]? = nil, job: Job? = nil) async -> Outcome {
        let m = Marks(work.tries)
        console.begins(cfg, goesOn: work.effects > 0 || work.history.contains { $0.who == .hands }); defer { console.ends(cfg) }
        if let script { return await play(script, m) }
        if let job, let o = await replay(job, m) { return o }
        await openNamed(m)
        var first = job == nil || work.effects == 0
        let began = Mono.now
        while !Task.isCancelled {
            if work.stepsNow >= cfg.maxSteps { return .failed("Too many steps. Stopped.") }
            if Mono.now - began > cfg.maxSeconds { return .failed("Took too long. Stopped.") }
            if work.usd >= cfg.maxUSD { return .failed("Money limit for one task reached.") }
            if m.trouble >= 4 || m.blocked >= 2 { return .failed("Stuck. Stopped.") }
            // A second paid request needs the person's final words.
            if !first, !(await permit.pass(safe: false)) { return .cancelled }
            var seen = await look(m)
            // Words that may not be for us: nothing leaves this Mac before the yes. Then the look still counts if nothing has moved.
            if !permit.mayAsk {
                guard await permit.pass(.nothing) else { return .cancelled }
                if hands.wasStirred {
                    guard await handRests() else { return .cancelled }
                    if await wentAway() { leave(); return .cancelled }
                    seen = await look(m)
                } else if let new = parts.eyes.latest(), let old = seen?.0, new.seq == old.seq || Look(new, nil).samePicture(Look(old, nil)) { seen?.0 = new } else { seen = await look(m) }
            }
            guard let (frame, map) = seen else {
                if Task.isCancelled { return .cancelled }
                return .failed("Can't see the screen.")
            }
            if let map, !parts.gate.mayLook(bundleID: map.bundleID, windowTitle: map.windowTitle) {
                return isPrivate()
            }
            if let map { work.tape.sees(Scene(map)) }
            await work.place { await parts.map.front() ?? map.map { Front(appName: $0.appName, bundleID: $0.bundleID, windowTitle: $0.windowTitle) } }
            // "click Save" with exactly one Save on screen needs no model.
            if first, let map, case .act(let acts) = parts.reflex.match(work.goal, isFinal: true, map: map), work.history.allSatisfy({ $0.who != .user }) {
                let o = await play(acts, m, map)
                if case .failed = o {} else { return o }
                if hands.wasStirred { first = false; continue }
            }
            first = false
            // Only a screen we have not seen yet shows that the task gets somewhere.
            if m.tries.saw(Look(frame, map)) { m.trouble = 0; m.same = min(m.same, 1) }
            m.actedBefore = m.actedBefore ?? work.acted
            let many = m.row > 1 ? wanted(m) : 0
            var still = false
            if let old = m.before, let map, work.effects > m.told {
                let changes = map.changes(since: old)
                still = changes == ScreenMap.unchanged
                // A list cannot show what happens in a drawing or a game, so a picture that moves gets more time.
                m.still = still ? m.still + 1 : 0
                m.frozen = still && frame?.seq == m.seq ? m.frozen + 1 : 0
                if m.frozen >= max(6, many + 1) || m.still >= max(12, many + 1) { return .failed("Nothing is changing. Stopped.") }
                m.tries.hidden = m.wrote.isEmpty || map.shows(m.wrote) || BlenderCode.read(m.wrote) != nil ? nil : m.wrote
                // "Nothing changed" would make the brain write it once more.
                work.add(.note, "After that: \(changes)." + (m.tries.hidden == nil ? "" : " The list cannot show the text that you wrote here. It is most likely there: look at the picture, and do not write it there again."))
            }
            m.before = map ?? m.before; m.told = work.effects; m.seq = frame?.seq ?? m.seq
            // The same action twice, and the second changed nothing: a small model often fails to see that it is finished.
            // One piece of code can be the whole job, and a small model would write it again and again.
            let coded = m.coded
            m.coded = false
            if coded || (still && (m.same >= max(2, many) || m.still == max(3, many))), case .end(let o) = await finished(frame, map, m) { return o }
            // Three looks at three tries. More of the same only costs time and money, so the person decides.
            if coded, m.asked >= 3 {
                return work.isLeft(.told(m.missing.isEmpty ? "I made it, but I'm not sure it is right. Tell me what to change." : "I made it, but this is not right yet: \(m.missing). Tell me what to change.", nil))
            }
            work.countStep()
            show(.thinking); count()
            let flow = await answer(BrainRequest(goal: work.goal, history: work.history, frame: frame, map: map, isCertain: !permit.isHeld), map, m)
            if case .end(let o) = flow { return o }
        }
        return .cancelled
    }

    func look(_ m: Marks) async -> (ScreenFrame?, ScreenMap?)? {
        let t = Mono.now
        hands.looksAgain()
        var frame: ScreenFrame?
        if m.lastEffect == 0 { frame = parts.eyes.latest() }
        if frame == nil { frame = await parts.eyes.settled(after: m.lastEffect, quietMs: cfg.quietMs, timeoutMs: cfg.settleTimeoutMs) }
        // Any change would have delivered a picture, so the newest one is still true.
        if frame == nil { frame = parts.eyes.latest() }
        if Task.isCancelled { return nil }
        let t2 = Mono.now
        var map = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs)
        // Our own menu is open. There is nothing in it for the brain, which would be asked again and again and then give up.
        if let own = cfg.ownApp, map?.bundleID == own, await goesAway(own) { return await look(m) }
        // A window that has just opened shows itself before its controls. Without them the brain would open it once more.
        if m.lastEffect > 0, let app = map?.bundleID, !m.bare.contains(app) {
            while let empty = map, empty.elements.isEmpty, !empty.complete, !Task.isCancelled {
                if Mono.now - m.lastEffect > cfg.openSeconds { m.bare.insert(app); break }
                try? await Task.sleep(for: .milliseconds(60))
                map = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs)
                frame = parts.eyes.latest() ?? frame
            }
        }
        if m.menu == .maybe, let map, !map.elements.contains(where: { $0.role == "menuitem" }) { m.menu = .closed }
        Trace.shared.mark("look", ["settle": ((t2 - t) * 1000).rounded(), "map": Mono.ms(since: t2).rounded(), "controls": Double(map?.elements.count ?? 0),
                                   "picture": frame == nil ? 0 : 1], tag: map.map { $0.complete ? "whole" : "part" } ?? "none")
        if let map, map.bundleID != m.app {
            m.app = map.bundleID
            Trace.shared.mark("app", tag: parts.gate.mayLook(bundleID: map.bundleID, windowTitle: map.windowTitle) ? map.bundleID : "private")
        }
        if Task.isCancelled || (frame == nil && (map?.elements.isEmpty ?? true)) { return nil }
        return (frame, map)
    }

    /// True when another app is in front again.
    private func goesAway(_ own: String) async -> Bool {
        let end = Mono.now + cfg.ownSeconds
        while Mono.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            if let front = await parts.map.front(), front.bundleID != own { return true }
        }
        return false
    }

    private func answer(_ req: BrainRequest, _ map: ScreenMap?, _ m: Marks) async -> Flow {
        let t = Mono.now, effects = work.effects, sentences = work.sentences
        var acted = false
        m.idle = 0; m.answer += 1; m.console = []; m.begun = effects
        do {
            for try await e in parts.brain.act(req) {
                if Task.isCancelled { return .end(.cancelled) }
                switch e {
                case .action(let a):
                    if !acted { acted = true; Trace.shared.mark("first-action", ["ms": Mono.ms(since: t)]) }
                    let f = await perform(a, map, m)
                    guard case .next = f else { return f }
                    // The rest of the answer does not know what was said since.
                    if work.sentences != sentences { return .look }
                case .unreadable(let line):
                    m.trouble += 1; Trace.shared.mark("unreadable")
                    work.add(.note, "You wrote: \(line.prefix(200)) - that is no action, and nothing was done. Write only lines of your list, for example: click 12")
                    return .look
                case .finished(let u):
                    work.spend(u); count()
                }
            }
        } catch {
            if Task.isCancelled { return .end(.cancelled) }
            // Only the kind: a server can repeat our words in its message.
            Trace.shared.mark("brain.error", tag: (error as? URLError).map { "network \($0.code.rawValue)" } ?? (error as? any RetryHint)?.kind ?? "unknown")
            // A dropped line is worth one more try. No internet, a money limit or a missing key is not.
            if error is URLError || error is any RetryHint, !Self.lasts(error), m.drops == 0 { m.drops += 1; return .look }
            work.brainFailed(isOver: Self.isFinal(error))
            return .end(.failed(Self.plain(error)))
        }
        if Task.isCancelled { return .end(.cancelled) }
        if !acted { m.trouble += 1; work.add(.note, "You wrote no action.") }
        if m.idle > 0, work.effects == effects { return await finished(req.frame, map, m) }
        return .look
    }

    /// Before the final words the person sees their own words, not our work.
    func show(_ p: Phase, _ caption: String? = nil) {
        guard permit.isFull else { return }
        board.update(run: id) { $0.phase = p; if let caption { $0.caption = caption } }
    }

    /// Work for words that may not be for us stays out of sight.
    private func count() {
        if !permit.isHeld { board.update(run: id) { $0.steps = work.steps; $0.usd = work.usd } }
    }

    private func play(_ script: [Action], _ m: Marks, _ seen: ScreenMap? = nil) async -> Outcome {
        var map = seen
        if map == nil { map = try? await parts.map.snapshot(budgetMs: cfg.mapBudgetMs) }
        for a in script {
            switch await perform(a, map, m) {
            case .next: continue
            case .look:
                // A watch ends with a look so that a brain can go on. Without a brain, its clicks are the whole job.
                guard case .watch = a, let hits = m.hits else { return .failed("That didn't work.") }
                if hits == 0 { return .failed("It never showed up.") }
            case .end(let o): return o
            }
        }
        return Task.isCancelled ? .cancelled : .done("")
    }

    // MARK: one action

    /// A press that did not reach its window: what the rules saw then, and the question that the person said yes to.
    struct Slip { let ctx: GateContext, question: String? }

    /// - Parameter slip: from the first try, when this is the second one.
    func perform(_ a: Action, _ map: ScreenMap?, _ m: Marks, after slip: Slip? = nil) async -> Flow {
        switch a {
        case .say(let s):
            guard await permit.pass(safe: true) else { return .end(.cancelled) }
            board.update(run: id) { $0.caption = s }
            return .next
        case .ask(let s):
            guard await permit.pass(safe: false) else { return .end(.cancelled) }
            work.add(.hands, "ask \"\(s)\""); return .end(.asked(s))
        case .done(let s): return await finish(s, m)
        case .answer(let s):
            guard await permit.pass(safe: false) else { return .end(.cancelled) }
            return .end(.told(s, nil))
        case .show(let t, let s):
            guard await permit.pass(safe: false) else { return .end(.cancelled) }
            if case .point(let p) = t { return .end(.told(s, CGRect(x: p.x - 28, y: p.y - 28, width: 56, height: 56))) }
            guard let e = await context(a, map, m)?.element else { return stale(a, map, m) }
            return .end(.told(s, e.frame))
        case .ignore:
            guard await permit.pass(safe: false) else { return .end(.cancelled) }
            if !work.typed, work.effects == 0, work.history.allSatisfy({ $0.who != .user }) { return .end(.ignored) }
            m.trouble += 1; work.add(.note, work.typed ? "The person typed these words to you. Do not ignore them." : "Then leave those words out. Go on with the task, or write done.")
            return .look
        default: break
        }
        let isSafe = isSafeNow(a, m)
        if !permit.lets(safe: isSafe) { board.update(run: id) { if $0.phase == .acting { $0.phase = .thinking; $0.caption = "Listening to you first." } } }
        guard await permit.pass(safe: isSafe) else { return .end(.cancelled) }
        if let flow = await yields(a, map, m) { return flow }
        // It could not see what stands in the menu when it wrote this, and a click beside a menu only closes it.
        if m.menuIn == m.answer, m.answer > 0, Self.aims(a) {
            work.add(.note, "The menu is open now. Nothing else was done yet: choose from what it shows.")
            return .look
        }
        // A page that opened or moved after the last look lies somewhere else than it thinks, and a whole drawing would go there.
        if case .trace = a, m.answer > 0, work.effects != m.begun {
            work.add(.note, "Nothing was traced yet: the screen has changed since you saw it. Look where the picture and the empty page are now, and write trace with their boxes.")
            return .look
        }
        // Lines over lines spoil a drawing that was good. A new empty page at the same place is fine, and so is a new wish.
        if case .trace(_, let page) = a, let old = m.drawn, old.sentences == work.sentences, old.page.intersects(page), await parts.eyes.emptyPage(around: page) == nil {
            m.redraws += 1
            Trace.shared.mark("sketch.again")
            if m.redraws > 1 { return await finish("The drawing is on the page.", m) }
            work.add(.note, "The drawing is on this page already, so nothing was drawn over it. When the task has nothing else, write done.")
            return .look
        }
        // Another app can come to the front while the model thinks.
        if m.answer > 0, m.moved != m.answer, let map, let front = await parts.map.front(), front.bundleID != map.bundleID {
            switch a {
            case .type, .fill, .key, .click, .drag, .draw, .trace:
                work.add(.note, "Another app came to the front, so this was not done. Look again.")
                return .look
            default: break
            }
        }
        if case .watch(let rule) = a { return await watch(rule, map, m) }

        let settle = m.focusMoved + cfg.focusSettleMs / 1000 - Mono.now
        if settle > 0, Self.actsOnFocus(a) { try? await Task.sleep(for: .seconds(settle)) }
        guard let ctx = await context(a, map, m) else { return stale(a, map, m) }
        work.tape.sees(Scene(ctx, nil, menuIsOpen: m.menu != .closed))
        // Its number may be another one, but what the model chose for one window never goes into one that it has not seen.
        if let slip, !Self.sameThing(a, slip.ctx, ctx, anyWindow: true) { return slipped(a, map, m) }
        if ctx.bundleID == BlenderCode.bundleID, m.console.count < BlenderCode.opening.count, a == BlenderCode.opening[m.console.count] {
            m.console.append(a)
            return .next
        }
        // Typing would go nowhere, or somewhere unseen. Apps that never report a focus get it after two tries.
        if case .type = a, ctx.focused == nil, m.unfocused < 2, map?.elements.contains(where: { $0.role == "field" }) == true {
            m.unfocused += 1; Trace.shared.mark("no-focus"); work.add(.note, "No field is focused, so nothing was typed. Use fill with the field's number.")
            return .look
        }
        // It opened this in the same answer, so it does not know that somebody's text is in there: some programs begin with what was open last.
        if !m.toldOfText, m.moved == m.answer, m.answer > 0, case .type = a, ctx.focused?.multiline == true, let old = ctx.letters, old > 0, !m.mine.contains(Self.window(ctx)) {
            m.toldOfText = true; Trace.shared.mark("gate", ["letters": Double(old)], tag: "text is there")
            work.add(.note, "\(ctx.appName) has text in it that was there before, so nothing was typed. Make a new document, note or tab first. Only if the person wants the words in that text, write the same line again.")
            return .look
        }
        // It has just written what was asked for, and takes it back in the same breath.
        if !m.toldOfUndo, case .key(let k) = a, ["cmd+z", "command+z"].contains(k.lowercased()), !m.wrote.isEmpty, m.actedIn == m.answer {
            m.toldOfUndo = true; Trace.shared.mark("gate", tag: "undo of its own")
            work.add(.note, "Nothing was undone: that would take away what you just wrote. If the text is right, write done.")
            return .look
        }
        // "Type: hello, but don't save it": small brains write all of that. Whoever does mean it gets it at the second try.
        if !m.toldOfOrder, let order = Words.orderAtEnd(of: a, in: work.goal) {
            m.toldOfOrder = true; Trace.shared.mark("gate", tag: "order in text")
            if Words.isPlainlyAnOrder(order) {
                work.add(.note, "Nothing was typed. \"\(order)\" is most likely meant for you and is no part of the text. Type only the text itself. If the person does want these words there, write the same line again.")
                return .look
            }
            // Only the person knows. Words that are left out of a message change what it says.
            let belongs = await confirm("Do the words “\(order)” belong in the text?", nil)
            if Task.isCancelled { return .end(.cancelled) }
            work.add(.note, belongs ? "Nothing was typed yet. The person wants the words \"\(order)\" in the text: write the same line again."
                : "Nothing was typed. The person says that \"\(order)\" is meant for you and is no part of the text. Type only the text itself.")
            return .look
        }
        // The person named an app, and this would write into another one.
        if !m.placed, let app = elsewhere(a, ctx) {
            m.placed = true; Trace.shared.mark("gate", tag: "other app")
            work.add(.note, "\(ctx.appName) is in front, not \(app). Nothing was typed. If the task is for \(app), write: open \(app)")
            return .look
        }
        if case .key(let k) = a, ["cmd+s", "cmd+shift+s", "shift+cmd+s", "command+s"].contains(k.lowercased()), m.maySave != true, !Words.asksToSave(work.sure) {
            m.saves += 1; Trace.shared.mark("gate", tag: "unasked save")
            // Many brains save out of habit, and a hint is enough for them. One that tries again may have understood more than we did.
            if m.saves == 1, !m.isReplay {
                work.add(.note, "The person did not seem to ask to save, so nothing was pressed. Go on without saving, or write done. Only if they did ask for it, press it again.")
                return .look
            }
            if m.maySave == nil {
                m.maySave = await confirm("Save this?", nil)
                if Task.isCancelled { return .end(.cancelled) }
            } else {
                m.blocked += 1
                if m.blocked >= 2 { return .end(.done("Okay, I didn't save it.")) }
            }
            if m.maySave == false { work.tape.spoil(.refused) }
            guard m.maySave == true else {
                if m.isReplay { return .end(.done("Okay, I didn't save it.")) }
                work.add(.note, "The person does not want to save now. Nothing was pressed. Go on without saving, or write done.")
                return .look
            }
            guard let now = await context(a, map, m), Self.sameThing(a, ctx, now) else {
                work.add(.note, "The screen changed before the yes. Look again.")
                return .look
            }
        }
        // The space key on the button that was just pressed is the same press once more.
        let (same, on) = Self.pressedAgain(a, ctx.focused, map, m) ?? (a, ctx.element)
        if !m.isReplay {
            if let flow = await circles(same, map, on, m) { return flow }
            if let flow = await repeats(same, map, on, m) { return flow }
        }
        if Self.alreadySo(a, ctx.element) || Self.justWritten(a, ctx.focused, m) {
            m.idle += 1; work.add(.note, "\(Words.describe(a, map)): it is already like that. Not repeated.")
            return .next
        }
        // Opening a menu again right after choosing from it: the choice often shows nowhere, so a small model starts over.
        if m.picked, !m.isReplay, case .click(_, .left, _) = a, ctx.element?.role == "menu" {
            m.picked = false
            if m.judged != work.effects, case .end(let o) = await finished(parts.eyes.latest(), map, m) { return .end(o) }
        }
        // A small model starts again from the first letter. It is told once more.
        if case .type(let t) = a, let cut = m.cut, cut.all == t {
            m.cut = nil; m.trouble += 1
            work.add(.note, "Nothing was typed: \"\(cut.there.suffix(40))\" of this text is there already. Type only the rest, or use fill for all of it.")
            return .look
        }
        var asked = false, question: String?
        let what = Words.describe(a, map)
        let review = review(a, ctx)
        if case .block = review {} else if let other = await stranger(a, map, ctx, m) {
            m.trouble += 1; Trace.shared.mark("gate", tag: "other window")
            work.add(.note, "At that point there is a window of \(other.appName), not of \(map?.appName ?? "the app in front"). Nothing was done. Choose a point inside the right window. If the task needs \(other.appName), write: open \(other.appName)")
            return .look
        }
        switch review {
        case .allow: break
        case .block(let why):
            m.blocked += 1; Trace.shared.mark("gate", tag: "blocked " + Self.logged(a, ctx.element))
            work.add(.note, "Not allowed: \(why). Do not try it again.")
            board.update(run: id) { $0.caption = "Not allowed: \(why)" }
            m.console = []
            return .look
        case .confirm(let q):
            question = q
            var words = q
            let next = Agreed(what, ctx.element, map, times: 0)
            // Something lay over the very same window for a moment. The yes was for this press.
            if let slip, slip.question == q, Self.sameThing(a, slip.ctx, ctx), await isStill(next, ctx.element, map) { asked = true; break }
            if let last = m.agreed, last.what == what, !m.isReplay {
                let r = await again(q, last, next, map, m)
                if let flow = r.flow { return flow }
                words = r.question
            } else if q.hasPrefix("Press \""), let name = next.name { words += " Next to “\(name)”." }
            asked = true
            let keep: Keep? = Closing.by(a, on: ctx.element) != nil ? .window : ctx.replaces != nil ? .text : nil
            // Most often the brain forgot to make a new document. That needs no question.
            if keep == .text, !m.warned, !m.isReplay {
                m.warned = true; Trace.shared.mark("gate", tag: "kept text")
                work.add(.note, "There is text here that you did not write. Nothing was typed. For a new document press \(Shortcut.shown("cmd+n")) first. To add to this one, click where the words belong and type.")
                return .look
            }
            // "Type this, but don't save it": some brains close the window after that. A hint is enough for most of them.
            if keep == .window, !m.toldToKeep, !m.isReplay, !work.readings.contains(where: { parts.reflex.closes($0.words) }) {
                m.toldToKeep = true; Trace.shared.mark("gate", tag: "unasked close")
                work.add(.note, "The person did not seem to ask to close anything, so nothing was closed. Go on, or write done. Only if they did ask for it, do it again.")
                return .look
            }
            Trace.shared.mark("gate", tag: "asked " + Self.logged(a, ctx.element))
            if let keep, m.kept.contains(keep) { m.blocked += 1; return leave(keep) }
            let sentences = work.sentences, yes = await ask(words, a, ctx, next, map)
            if !Task.isCancelled { Trace.shared.mark("gate", tag: yes ? "yes" : "no") }
            guard yes else {
                if Task.isCancelled { return .end(.cancelled) }
                work.add(.note, "The person said no to: \(q)"); work.tape.spoil(.refused)
                // Closing or replacing was never the task, so the task itself goes on.
                if let keep, !m.isReplay { m.kept.insert(keep); return leave(keep) }
                // Nor is what the person had said just before the question.
                if work.sentences != sentences { return .look }
                return .end(.done("Okay, not done."))
            }
            // The screen may have changed while the person was thinking. The yes counts only for the same thing.
            guard let now = await context(a, map, m), Self.sameThing(a, ctx, now), self.review(a, now) == .confirm(question: q),
                  await isStill(next, now.element, map) else {
                work.add(.note, "The screen changed before the yes. Look again.")
                return .look
            }
        }
        if let flow = await yields(a, map, m) { return flow }
        if Task.isCancelled { return .end(.cancelled) }
        let effects = work.effects, menuWasOpen = m.menu != .closed
        while let key = m.console.first {
            m.console.removeFirst()
            guard case .next = await press(key, map, ctx, m, agreed: asked) else { m.console = []; return Task.isCancelled ? .end(.cancelled) : m.slipped ? slipped(key, map, m) : .look }
        }
        let flow = await press(a, map, ctx, m, agreed: asked)
        // Nothing was sent. The rules look at what is there now, and then it is tried once more.
        if m.slipped { return slip == nil ? await perform(a, map, m, after: Slip(ctx: ctx, question: question)) : slipped(a, map, m) }
        if ctx.bundleID == BlenderCode.bundleID { console.add(a, agreed: asked && work.effects > effects, copies: cfg.copies()) }
        // Of a text that was cut in two only the first part counts.
        let done: Action = if let there = m.cut?.there { if case .fill(let t, _) = a { .fill(t, there) } else { .type(there) } } else { a }
        // Also when it was cut short: the key may be down already.
        console.did(done, ctx, copies: cfg.copies()); work.did(done, ctx, agreed: asked)
        if work.effects > effects {
            if m.cut != nil { work.tape.spoil(.unseen) } else if Words.orderAtEnd(of: a, in: work.goal) != nil { work.tape.spoil(.order) }
            work.tape.did(a, ctx, map, menuIsOpen: menuWasOpen, agreed: asked)
        }
        if work.effects > effects { m.agreed = asked ? Agreed(what, ctx.element, map, times: (m.agreed?.what == what ? m.agreed!.times : 0) + 1) : nil; m.again = 0 }
        return flow
    }

    /// A wish to close something counts only for the window that it can mean, not for the next one that comes to the front.
    func review(_ a: Action, _ ctx: GateContext) -> GateDecision {
        let decision = allWays(a, ctx)
        guard decision == .allow, let closing = Closing.by(a, on: ctx.element) else { return decision }
        func judge(_ goal: String) -> GateDecision { var c = ctx; c.goal = goal; return parts.gate.review(a, c) }
        let names = { (said: String) in parts.reflex.apps(in: said).contains(ctx.appName) }
        // "Close this window" is one window. It is neither the next one nor the whole app.
        let covers = { (said: String) in
            let reach = parts.reflex.reach(ofClosing: said, named: names(said))
            return reach == .app || (closing == .window && (reach == .windows || (!Closing.takesMany(a, on: ctx.element, tab: reach < .window) && (reach == .tabs || !work.hasClosed))))
        }
        // "Quit this app and open Notes" closes what was there before, and never Notes.
        let opensLast = { (said: String) in
            guard parts.reflex.named(in: said).contains(where: { $0.name == ctx.appName && $0.isOpened }),
                  let name = said.range(of: ctx.appName, options: [.caseInsensitive, .diacriticInsensitive, .backwards]) else { return false }
            return parts.reflex.closes(String(said[..<name.lowerBound])) && !parts.reflex.closes(String(said[name.upperBound...]))
        }
        let means = work.means(ctx.bundleID, ctx.windowTitle, names: names, asks: { judge($0) == .allow && covers($0) && !opensLast($0) })
        return means ? .allow : judge("")
    }

    /// The strictest answer to all the ways in which the person's words can be read.
    private func allWays(_ a: Action, _ ctx: GateContext) -> GateDecision {
        var strictest = GateDecision.allow
        for r in work.readings {
            var c = ctx
            c.goal = r.words; c.askedIn = r.app; c.askedHost = r.site
            let answer = parts.gate.review(a, c)
            if case .block = answer { return answer }
            if strictest == .allow { strictest = answer }
        }
        return strictest
    }

    /// It goes to something on the screen, or to what has the focus there.
    private static func aims(_ a: Action) -> Bool {
        switch a {
        case .click, .hover, .drag, .draw, .trace, .fill, .type, .key: true
        default: false
        }
    }

    /// Waits while the person moves the mouse. False when cancelled.
    private func handRests() async -> Bool {
        guard let far = hands.wait else { return true }
        if far { show(.thinking, hands.wasStirred ? "You used the \(OS.here.computerName). Going on soon." : "You moved the mouse. Going on soon.") }
        return await hands.free()
    }
    /// Words that ask to open an app can still end with "only when I say so". Until they are final only the reflex opens it.
    private func isSafeNow(_ a: Action, _ m: Marks) -> Bool {
        guard isGuess, m.answer > 0, case .openApp(let app) = a else { return a.isSafeEarly }
        return !parts.reflex.named(in: work.goal).contains { $0.isOpened && $0.name == app }
    }

    /// Lets the person go first. After a scroll or a key nothing may be where the brain saw it, so it looks again.
    private func yields(_ a: Action, _ map: ScreenMap?, _ m: Marks) async -> Flow? {
        guard await handRests() else { return .end(.cancelled) }
        guard hands.wasStirred else { return nil }
        if await wentAway() { leave(); return .end(.cancelled) }
        switch a {
        case .openApp, .openURL, .focusWindow, .wait, .watch: return nil
        // Most of what the reflex does has no picture to go by.
        default: if m.answer == 0, Self.target(a) == nil { return nil }
        }
        // A person who reads on scrolls again and again, and a slow brain would never get to it.
        if hands.onlyScrolled, await isStillThere(a, map) { return nil }
        work.add(.note, "\(Words.describe(a, nil)) was not done: the person used the \(OS.here.computerName), so the screen may look different. Look again.")
        return .look
    }

    /// The person used the Mac, and another app is in front now than when they began.
    private func wentAway() async -> Bool {
        guard let app = hands.app ?? (work.effects == 0 ? work.saidIn : nil), !app.isEmpty, let front = await parts.map.front() else { return false }
        return front.bundleID != app
    }

    /// Asks, and follows the control on the screen for as long as the question is open. No place is better than a wrong one.
    private func ask(_ question: String, _ a: Action, _ ctx: GateContext, _ asked: Agreed, _ map: ScreenMap?) async -> Bool {
        guard Closing.by(a, on: ctx.element) == nil, let target = Self.target(a), let seen = ctx.element, !seen.frame.isEmpty else { return await confirm(question, nil) }
        let follow = Task {
            while (try? await Task.sleep(for: .milliseconds(300))) != nil {
                var now: UIElement?
                switch target {
                case .element(let i): if let map { now = await parts.map.refresh(i, in: map) }
                case .point(let p): now = await parts.map.element(at: p)
                }
                var place: CGRect?
                if now?.role == seen.role, now?.label == seen.label, await isStill(asked, now, map) { place = now?.frame }
                let found = place
                if !Task.isCancelled { board.update(run: id) { if $0.question?.text == question { $0.question?.place = found } } }
            }
        }
        defer { follow.cancel() }
        return await confirm(question, seen.frame)
    }

    private func leave(_ k: Keep) -> Flow {
        work.add(.note, k == .window ? "Leave the window open. Never close it. Go on with the task another way."
            : "Leave the text that was there. Never replace or delete it. Go on with the task another way.")
        return .look
    }

    /// How many letters that this task did not write would be gone after the action.
    private static func replaces(_ a: Action, _ element: UIElement?, _ front: Front?, in window: String, _ m: Marks) -> Int? {
        if m.mine.contains(window) { return nil }
        if case .fill = a {
            guard let element, element.multiline, let n = element.value?.count, n > 0 else { return nil }
            return n
        }
        switch a {
        case .type: break
        case .key(let k):
            let parts = k.lowercased().split(separator: "+").map(String.init), key = parts.last ?? ""
            guard ["delete", "backspace", "forwarddelete"].contains(key) || (["v", "x"].contains(key) && !Set(parts).isDisjoint(with: ["cmd", "command"])) else { return nil }
        default: return nil
        }
        guard let front, let focused = front.focused, focused.multiline else { return nil }
        let all = front.letters?.all ?? focused.value?.count ?? 0, n = front.letters?.selected ?? (m.selectedAll ? all : 0)
        // A word or two is an edit.
        return n > 0 && (n >= all || n >= 40) ? n : nil
    }

    /// True when the words go into a text area that has none yet.
    private static func beginsText(_ a: Action, _ ctx: GateContext) -> Bool {
        let field: UIElement?
        switch a { case .type: field = ctx.focused; case .fill: field = ctx.element; default: return false }
        return field.map { $0.multiline && ($0.value?.isEmpty ?? true) } ?? false
    }

    /// "Open Blender and make an apple": the first step needs no model. It is taken only when exactly one app is named.
    private func openNamed(_ m: Marks) async {
        // The reflex knows whether opening is the first thing that was asked for. In "copy this and open Notes" it is not.
        guard work.effects == 0, work.sentences == 1, case .prepare(let first) = parts.reflex.match(work.goal, isFinal: false, map: nil),
              first.count == 1, case .openApp(let app)? = first.first, parts.reflex.apps(in: work.goal) == [app],
              let front = await parts.map.front(), front.appName != app, !parts.reflex.apps(in: front.appName).contains(app) else { return }
        await work.place { front }
        _ = await perform(.openApp(app), nil, m)
    }

    /// The app that the person named, when the keys would go to one they did not name.
    private func elsewhere(_ a: Action, _ ctx: GateContext) -> String? {
        switch a { case .type, .key, .fill: break; default: return nil }
        // The app belongs to the goal, which may be over.
        if work.aside != nil { return nil }
        let named = parts.reflex.named(in: work.goal), names = named.map(\.name)
        guard !names.contains(ctx.appName), Set(names).isDisjoint(with: parts.reflex.apps(in: ctx.appName)) else { return nil }
        // In "copy this and open Notes" the first steps belong here. So does the copy in "copy this and put it into Notes".
        return named.first { !($0.isLater && ($0.isOpened || Self.onlyCopies(a))) }?.name
    }
    private static func onlyCopies(_ a: Action) -> Bool {
        if case .key(let k) = a { ["cmd+a", "cmd+c", "command+a", "command+c"].contains(k.lowercased()) } else { false }
    }

    private static func window(_ c: GateContext) -> String { c.bundleID + "\u{0}" + c.windowTitle }

    private func press(_ a: Action, _ map: ScreenMap?, _ ctx: GateContext, _ m: Marks, agreed: Bool) async -> Flow {
        // The person can take the permission back at any time.
        do { try parts.motor.check() } catch { return .end(.failed(Self.plain(error))) }
        show(.acting, Words.caption(a, ctx.element))
        let sentences = work.sentences, before = before(a, map, ctx, m, agreed: agreed)
        let field: UIElement?, frame: ScreenFrame?
        switch a {
        case .type: (field, frame) = (ctx.focused, parts.eyes.latest())
        case .fill: (field, frame) = (ctx.element, parts.eyes.latest())
        default: (field, frame) = (nil, nil)
        }
        let r = switch a {
        // These need neither the pointer nor the keyboard.
        case .wait, .openApp, .openURL, .focusWindow: await parts.motor.perform(a, map: map)
        case .trace(let photo, let page): await hands.act { await sketch(photo, onto: page, map, ctx) }
        default: await hands.act { await parts.motor.perform(a, map: map, window: Self.goesTo(a, ctx)) }
        }
        var numbers = ["ms": r.ms.rounded()]
        switch a { case .type(let t), .fill(_, let t): numbers["letters"] = Double(t.count); default: break }
        Trace.shared.mark("effect", numbers, tag: "\(Self.logged(a, ctx.element)) \(r.route) \(Self.logged(r.outcome))")
        m.slipped = r.outcome == .moved; m.cut = nil
        if m.slipped { return .look }
        let what = Words.describe(a, map)
        m.tries.did(what, ctx.element)
        switch r.outcome {
        case .ok:
            m.lastEffect = Mono.now
            if case .trace(_, let page) = a { m.drawn = (page, work.sentences) }
            switch a { case .type, .scroll, .hover, .wait: break; default: m.focusMoved = m.lastEffect }
            m.menu = Self.menu(after: a, ctx.element, m.menu)
            if m.menu == .closed { m.menuOf = nil } else if case .click(_, .right, _) = a { m.menuOf = ctx.element } else if case .key = a { m.menuOf = m.menuOf ?? ctx.focused }
            switch a {
            case .wait, .hover, .scroll: break
            case .click(_, _, let count): m.chosen = count == 1 && ["row", "text", "image", "other"].contains(ctx.element?.role) ? ctx.element.map { ($0, Self.window(ctx)) } : m.menu == .closed ? nil : m.chosen
            // Escape and a look at the file with Space leave the choice as it is.
            case .key(let k) where ["esc", "escape", "space"].contains(k.lowercased()): break
            default: m.chosen = nil
            }
            switch a {
            case .wait, .hover: break
            default: work.acted(closing: Closing.by(a, on: ctx.element) != nil); m.actedIn = m.answer; m.row = what == m.last ? m.row + 1 : 1; m.last = what
            }
            switch a { case .fill(_, let t), .type(let t): m.wrote = t.trimmingCharacters(in: .whitespacesAndNewlines); default: m.wrote = "" }
            if case .click = a { m.picked = ctx.element?.role == "menuitem" } else { m.picked = false }
            switch a {
            case .wait, .hover: break
            case .click(_, .left, 1): m.button = ctx.element?.role == "button" ? ctx.element : nil
            default: m.button = nil
            }
            if case .click(_, let button, _) = a, button == .right || ["menu", "popup"].contains(ctx.element?.role) { m.menuIn = m.answer }
            switch a {
            case .openApp, .focusWindow, .openURL: m.placed = true; m.moved = m.answer
            case .click: m.placed = true
            default: break
            }
            if case .type(let t) = a, BlenderCode.read(t) != nil { m.coded = true }
            if Self.beginsText(a, ctx) { m.mine.insert(Self.window(ctx)) }
            if case .key(let k) = a { m.selectedAll = ["cmd+a", "command+a"].contains(k.lowercased()) } else if case .wait = a {} else { m.selectedAll = false }
            let waits = switch a { case .wait, .hover: true; default: false }
            // What was under way when new words came is no work for them.
            work.countEffect(acted: !waits && work.sentences == sentences); work.add(.hands, what)
            if !waits { m.unseen = ["key cmd+c", "key cmd+s"].contains(what) }
            let isNew = if waits { false } else if case .scroll = a { false } else { true }
            let text: String? = switch a { case .type(let t), .fill(_, let t): t; default: nil }
            m.tries.count(Self.step(a, map, ctx.element), isNew: isNew, text: text)
            if let p = r.point { board.update(run: id) { $0.point = p } }
            let flow = repeated(a, what, m)
            if let before, r.route == "ax", await clickFollows(before, ctx, m) {
                work.add(.note, "Both a press and a real mouse click on it changed nothing so far. If it did not work, choose another way.")
                return .look
            }
            if let text, r.route == "event", await isLost(text, field, since: frame, ctx) {
                m.wrote = ""
                work.add(.note, "The field is as it was before: the text that you wrote is not in it. Look at the field first.")
                return .look
            }
            return flow
        case .stale, .moved: return stale(a, map, m)
        case .failed(let why):
            m.trouble += 1; work.add(.note, "\(what) failed: \(why)")
            if let there = r.written {
                // These letters are ours as if the whole text had been written.
                switch a { case .type(let t), .fill(_, let t): m.cut = (t, there); default: break }
                m.lastEffect = Mono.now; m.wrote = ""; m.actedIn = m.answer; m.selectedAll = false
                if Self.beginsText(a, ctx) { m.mine.insert(Self.window(ctx)) }
                work.acted(closing: false); work.countEffect(acted: work.sentences == sentences)
            }
            return .look
        case .cancelled:
            switch a {
            case .type, .fill: work.add(.note, "\(what) was cut short, so a part of it may be there. Look first, and write only what is missing.")
            // The button or the key may have been down already.
            case .draw, .trace: work.add(.note, "\(what) was cut short, so a part of it may be there. Look first.")
            case .key, .click, .drag: work.add(.note, "\(what) was cut short, so it may have happened already. Look first.")
            default: break
            }
            return .end(.cancelled)
        }
    }

    func stale(_ a: Action, _ map: ScreenMap?, _ m: Marks) -> Flow {
        m.trouble += 1; m.lastEffect = Mono.now
        work.add(.note, "\(Words.describe(a, map)): that control changed or is gone. Look again.")
        return .look
    }

    private func slipped(_ a: Action, _ map: ScreenMap?, _ m: Marks) -> Flow {
        m.trouble += 1; m.lastEffect = Mono.now
        work.add(.note, "\(Words.describe(a, map)): The window changed, so nothing was done. Look again.")
        return .look
    }

    /// The window that the press has to reach. A drag is pressed where it begins.
    static func goesTo(_ a: Action, _ ctx: GateContext) -> Int? { a.pull == nil ? ctx.window : ctx.draggedOut }

    private func repeated(_ a: Action, _ what: String, _ m: Marks) -> Flow {
        guard Self.countsAsRepeat(a) else { return .next }
        m.same = what == m.sameKey ? m.same + 1 : 1; m.sameKey = what
        if m.same == 2, wanted(m) < 2 { work.add(.note, "You did the same thing twice. If the task is finished, write done.") }
        guard m.same >= max(4, wanted(m) + 1) else { return .next }
        work.add(.note, "You did the same thing \(m.same) times. Look at what it did before you go on.")
        return .look
    }

    /// Asks a busy app again and again, but not for ever.
    private func answerOfFront() async -> Front? {
        let end = Mono.now + cfg.busySeconds
        var front: Front?
        while front == nil, Mono.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(120))
            front = await parts.map.front()
        }
        return Task.isCancelled ? nil : front
    }
    private static func presses(_ a: Action) -> Bool {
        switch a { case .click, .drag, .draw, .trace, .type, .fill, .key: true; default: false }
    }

    /// Live facts for the gate. Nil when the control is gone, or when we can't tell where keys would go.
    func context(_ a: Action, _ map: ScreenMap?, _ m: Marks) async -> GateContext? {
        async let live = parts.map.front()
        // Without a look before, as for what the reflex does, this is the first one.
        await work.place { await parts.map.front() }
        var element: UIElement?
        if let t = Self.target(a) {
            switch t {
            case .element(let i):
                guard let map, let seen = map.element(i), let e = await parts.map.refresh(i, in: map),
                      e.role == seen.role, e.label == seen.label else { return nil }
                element = e
            case .point(let p): element = await parts.map.element(at: p)
            }
        }
        var front = await live
        // On Windows a program that is silent gets no click either: only the shell could say what is there now.
        if front == nil, OS.here == .windows, Self.presses(a) {
            front = await answerOfFront()
            if front == nil { return nil }
        }
        // Where nothing answers for a point, the rules go by the window in front.
        let inFront = front?.window
        var window = inFront
        switch Self.target(a) {
        case .element:
            window = map?.window
            // The list speaks of its own window. The rules would judge it by the name of another one.
            if let window, let inFront, window != inFront, front?.bundleID != map?.bundleID || front?.windowTitle != map?.windowTitle { return nil }
        case .point: window = element?.window ?? inFront
        case nil: break
        }
        // A click on a window behind lands in that app, not in the one in front.
        if let p = element?.place, p.bundleID != front?.bundleID || (!p.windowTitle.isEmpty && p.windowTitle != front?.windowTitle) {
            guard parts.gate.mayLook(bundleID: p.bundleID, windowTitle: p.windowTitle) else { return nil }
            front = Front(appName: p.appName, bundleID: p.bundleID, windowTitle: p.windowTitle, focused: front?.focused)
        }
        // A busy app gives no answer for a moment. Keys sent blind could land anywhere, so they wait for it.
        if front == nil {
            switch a {
            case .type, .key, .fill:
                front = await answerOfFront()
                if front == nil { return nil }
            default: break
            }
        }
        var focused = front?.focused
        // An open menu takes the keys, but the focus that apps report stays where it was. An item without a name makes the gate ask.
        if m.menu != .closed, focused?.role != "menuitem" { focused = UIElement(id: 0, role: "menuitem", label: "", frame: .zero) }
        var c = GateContext(goal: work.asked, appName: front?.appName ?? map?.appName ?? "", bundleID: front?.bundleID ?? map?.bundleID ?? "",
                            windowTitle: front?.windowTitle ?? map?.windowTitle ?? "", element: element, focused: focused, defaultButton: front?.defaultButton)
        work.sees(c.bundleID)
        c.askedIn = work.askedIn; c.pageHost = front?.pageHost; c.hidesDefault = front?.hidesDefault ?? false
        c.askedHost = work.askedHost; c.window = window
        c.menuOf = m.menuOf; c.wrote = work.wrote
        c.chosen = m.chosen.flatMap { $0.window == Self.window(c) ? $0.row : nil }
        if OS.here == .windows {
            if let map, map.bundleID == c.bundleID { c.shown = map.elements.filter { $0.file != nil } }
        }
        let copies = cfg.copies()
        c.copiedIn = console.origins(copies); c.opened = work.opened; c.tapped = work.tapped; c.written = work.written(before: a)
        if c.bundleID == BlenderCode.bundleID {
            let typed = console.value(copies, here: work.askedIn == BlenderCode.bundleID)
            // Only for what the person copied. What a page put there in a task is always asked.
            let isFree = c.copiedIn.isEmpty ? await cfg.harmlessCopy(copies, typed) : false
            c.typed = isFree ? BlenderCode.Typed.letters(typed) : typed
        }
        if let from = a.pull?.from {
            if case .point(let p) = from {
                let held = await parts.map.element(at: p), place = held?.place
                c.draggedOut = held?.window ?? inFront
                c.draggedFrom = place.map { $0.bundleID == c.bundleID && !$0.windowTitle.isEmpty && $0.windowTitle != c.windowTitle ? $0.bundleID + " " + $0.windowTitle : $0.bundleID }
            } else { c.draggedFrom = map?.bundleID; c.draggedOut = map?.window }
        }
        c.replaces = Self.replaces(a, element, front, in: Self.window(c), m)
        c.letters = front?.letters?.all ?? focused?.value?.count
        return c
    }

    static func target(_ a: Action) -> Target? {
        switch a {
        case .click(let t, _, _), .hover(let t), .fill(let t, _), .show(let t, _): return t
        case .drag, .draw, .trace: return a.pull?.to
        case .scroll(_, _, let t): return t
        default: return nil
        }
    }

    /// What the log may hold about an action: its kind, the kind of control, and a key that is not a letter somebody typed.
    static func logged(_ a: Action, _ e: UIElement?) -> String {
        if case .key(let k) = a {
            let last = k.split(separator: "+").last.map(String.init) ?? k
            return "key " + (k.contains("+") || (last.count > 1 && last.allSatisfy(\.isASCII)) ? String(k.prefix(30)) : "letter")
        }
        if e?.closesWindow == true { return a.kind + " window-close-button" }
        return a.kind + (e.map { " " + $0.role } ?? "") + { if case .point = target(a) { return " by-point" }; return "" }()
    }

    static func logged(_ o: ActionResult.Outcome) -> String {
        switch o { case .ok: "ok"; case .stale: "stale"; case .cancelled: "cancelled"; case .moved: "moved"; case .failed(let why): "failed: " + why.prefix { $0 != "." } }
    }

    private static func menu(after a: Action, _ e: UIElement?, _ now: Menu) -> Menu {
        switch a {
        case .click(_, .right, _): return .open
        case .click:
            if e?.role == "menu" { return .open }
            // A pop-up that shows a value is a choice such as a country; one without is a list of commands.
            return e?.role == "popup" && e?.value == nil ? .maybe : .closed
        case .key(let k):
            if OS.here == .windows, opensMenuOnWindows(k) { return .open }
            switch k.lowercased() {
            case "ctrl+f2", "control+f2", "ctrl+return", "control+return": return .open
            case "esc", "escape", "return", "enter", "space": return .closed
            default: return now
            }
        case .openApp, .focusWindow, .openURL, .fill, .drag, .draw, .trace: return .closed
        default: return now
        }
    }

    /// F10 goes to the menu bar, Shift+F10 is a right click, and Alt opens the menu of a letter or, with Space, the one of the window. Alt+D is the address bar.
    private static func opensMenuOnWindows(_ k: String) -> Bool {
        let parts = k.lowercased().split(separator: "+").map(String.init), key = parts.last ?? "", with = Set(parts.dropLast())
        if key == "f10" { return with.isSubset(of: ["shift"]) }
        return !with.isEmpty && with.isSubset(of: ["alt", "opt", "option", "shift"]) && !with.isSubset(of: ["shift"]) && key != "d" && (key == "space" || key.count == 1)
    }

    private static func actsOnFocus(_ a: Action) -> Bool {
        switch a {
        case .type: return true
        case .key(let k): return ["return", "enter", "space", "delete", "backspace", "forwarddelete", "v"].contains(k.lowercased().split(separator: "+").last.map(String.init) ?? "")
        default: return false
        }
    }

    /// - Parameter anyWindow: also in another window that looks the same.
    private static func sameThing(_ action: Action, _ a: GateContext, _ b: GateContext, anyWindow: Bool = false) -> Bool {
        if !anyWindow, a.window != b.window || a.draggedOut != b.draggedOut { return false }
        // A point can come to lie on the next row, whose button has the same name.
        if case .point = target(action), a.element?.frame != b.element?.frame { return false }
        return a.bundleID == b.bundleID && a.windowTitle == b.windowTitle && a.element?.role == b.element?.role && a.element?.label == b.element?.label
            && a.element?.file == b.element?.file && a.focused?.file == b.focused?.file
            && a.focused?.role == b.focused?.role && a.focused?.label == b.focused?.label && a.defaultButton?.label == b.defaultButton?.label && a.hidesDefault == b.hidesDefault
    }

    // MARK: finish

    private func finish(_ text: String, _ m: Marks) async -> Flow {
        guard await permit.pass(safe: false) else { return .end(.cancelled) }
        // These words were written before the look that said "not yet".
        if m.doubted == m.answer, m.answer > 0 { return .look }
        // After a fresh look with nothing done since, the brain has just seen the result itself.
        // What it chose from a menu that it opened in the same breath was a guess.
        let unseen = (work.steps >= cfg.checkFromStep || (m.menuIn == m.answer && m.answer > 0)) && m.actedIn == m.answer && work.effects > 0
        let nothing = unseen ? work.acted == 0 : await showsNothing(m)
        if Task.isCancelled { return .end(.cancelled) }
        guard unseen || nothing else { return .end(.done(text)) }
        guard work.countCheck() <= 2 else {
            return .end(nothing ? work.isLeft(.told(m.missing.isEmpty ? Self.notSure : "This is not done yet: \(m.missing). Tell me how to go on.", nil)) : .done(text))
        }
        // What the brain says is not true before somebody has looked.
        board.update(run: id) { $0.phase = .thinking; $0.caption = text.isEmpty || nothing ? "Checking" : text }
        guard let (frame, map) = await look(m) else { return .end(Task.isCancelled ? .cancelled : .done(text)) }
        if let map, !parts.gate.mayLook(bundleID: map.bundleID, windowTitle: map.windowTitle) { return .end(.done(text)) }
        if let map { work.tape.sees(Scene(map)) }
        let v = try? await parts.brain.check(BrainRequest(goal: work.goal, history: work.history, frame: frame, map: map))
        if Task.isCancelled { return .end(.cancelled) }
        switch v {
        case .notYet(let why): m.missing = why; work.add(.note, "Not finished yet: \(why)"); return .look
        case .unknown, nil: return .end(nothing ? work.isLeft(.done(Self.notSure)) : .done(text.isEmpty ? "Done, but I couldn't check it." : text))
        case .success: return .end(.done(text))
        }
    }
    private static let notSure = "I'm not sure this is done. Please have a look."

    /// A change was asked for, and nothing was done, or the screen looks as it did before.
    private func showsNothing(_ m: Marks) async -> Bool {
        if Words.asks(work.words) { return false }
        if work.acted == 0 { return true }
        // What was done before the first look has no picture to compare with.
        if m.tries.changed || m.unseen || m.actedBefore != 0 { return false }
        // Said in one go with the action: a quick look of our own, without the brain.
        guard m.actedIn == m.answer else { return true }
        if let f = parts.eyes.latest(), !m.tries.shows(f) { return false }
        guard let (frame, map) = await look(m) else { return false }
        return !m.tries.saw(Look(frame, map))
    }

    /// Scrolling, keys and waits are repeated on purpose.
    private static func countsAsRepeat(_ a: Action) -> Bool {
        switch a { case .scroll, .key, .wait: false; default: true }
    }

    /// The click that a key stands for, when it goes to the button that was pressed last and nothing else was done since.
    private static func pressedAgain(_ a: Action, _ focused: UIElement?, _ map: ScreenMap?, _ m: Marks) -> (Action, UIElement)? {
        guard case .key(let k) = a, ["space", "return", "enter"].contains(k.lowercased()), m.actedIn != m.answer, let b = m.button, let focused,
              focused.role == b.role, focused.label == b.label, focused.frame == b.frame,
              let now = map?.elements.first(where: { $0.role == b.role && $0.label == b.label && $0.frame == b.frame }) else { return nil }
        return (.click(.element(now.id)), now)
    }

    /// Typing the words that were just put there.
    private static func justWritten(_ a: Action, _ focused: UIElement?, _ m: Marks) -> Bool {
        guard case .type(let text) = a, m.actedIn != m.answer, let focused, !focused.secure, let value = focused.value else { return false }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !words.isEmpty && words == m.wrote && value.hasSuffix(words)
    }

    /// True when the action would leave the control as it is.
    private static func alreadySo(_ a: Action, _ e: UIElement?) -> Bool {
        guard let e, !e.secure, let value = e.value else { return false }
        switch a {
        case .fill(_, let text): return !text.isEmpty && value == text
        case .click(_, .left, 1): return e.role == "tab" && value == "on"
        default: return false
        }
    }

    /// The brain wants nothing new, so ask it plainly whether the task is finished.
    /// - Parameter again: false when the same step may well be what is still needed.
    func finished(_ frame: ScreenFrame?, _ map: ScreenMap?, _ m: Marks, again: Bool = true) async -> Flow {
        m.asked += 1; m.judged = work.effects
        guard m.asked <= 3 else { m.trouble += 1; return .look }
        guard await permit.pass(safe: false) else { return .end(.cancelled) }
        var v: Verdict?
        do { v = try await parts.brain.check(BrainRequest(goal: work.goal, history: work.history, frame: frame, map: map)) }
        catch { if !Task.isCancelled, Self.lasts(error) { work.brainFailed(isOver: Self.isFinal(error)); return .end(.failed(Self.plain(error))) } }
        if Task.isCancelled { return .end(.cancelled) }
        switch v {
        case .success: return .end(.done(""))
        case .notYet(let why): m.missing = why; m.doubted = m.answer; work.add(.note, "Not finished yet: \(why)." + (again ? " The same thing again will not help. Change what is wrong." : ""))
        case .unknown, nil: work.add(.note, "If the task is finished, write done." + (again ? " If not, do something else." : ""))
        }
        return .look
    }

    // MARK: errors

    /// Trying again cannot help: no internet, no money, a wrong key.
    /// It fails the same way until something in Setup is changed, and that is a new session.
    static func isFinal(_ e: any Error) -> Bool {
        guard let hint = e as? any RetryHint, !hint.worthRetry else { return false }
        return hint.kind != "server" && !hint.kind.hasPrefix("http")
    }
    static func lasts(_ e: any Error) -> Bool {
        if let u = e as? URLError { return ![.timedOut, .networkConnectionLost, .cannotConnectToHost, .badServerResponse].contains(u.code) }
        guard let hint = e as? any RetryHint else { return false }
        return !hint.worthRetry || hint.kind == "offline"
    }

    /// A sentence for the person. An error that has none of its own gets `other`; names of types and numbers help nobody.
    static func plain(_ e: any Error, or other: String = "Something went wrong with the brain. Please try again.") -> String {
        if let u = e as? URLError {
            return [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(u.code) ? "There is no internet right now. Try again when it is back." : "The brain didn't answer."
        }
        if let own = (e as? any LocalizedError)?.errorDescription { return own }
        return (e as? any RetryHint)?.worthRetry == true ? "The brain didn't answer." : other
    }
}
