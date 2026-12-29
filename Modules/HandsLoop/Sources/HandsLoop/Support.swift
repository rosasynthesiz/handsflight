#if canImport(AppKit)
import AppKit
#endif
import Foundation
import HandsCore

public struct LoopConfig: Sendable {
    public var quietMs = 90, settleTimeoutMs = 1200, mapBudgetMs = 120
    /// So long after an action a new window may have no control in it.
    public var openSeconds = 2.5
    /// How long a step of a remembered task may take to show that it worked, and the next one to become possible.
    public var proofSeconds = 2.5
    public var maxSteps = 60
    public var maxSeconds = 300.0
    public var maxUSD = 0.10
    public var confirmSeconds = 20.0
    /// Apps report a moved focus a little late. Keys that act on the focused control wait this long after the move.
    public var focusSettleMs = 60.0
    /// So long nothing at all may change before a press, or typed text, counts as ignored. A page that loads shows some sign of it sooner.
    public var unchangedSeconds = 1.5
    /// How long keys wait for an app that gives no answer.
    public var busySeconds = 4.0
    /// Our own program, where its menu and its Setup come to the front like any other window, and how long a task waits for them to go away.
    public var ownApp: String?, ownSeconds = 60.0
    /// Ask the brain before the final words arrive. Off for slow or costly brains.
    public var headStart = true
    public var maxHeadStarts = 5
    /// The brain runs on this Mac, so a picture of the screen does not leave it.
    public var brainIsHere = false
    /// This soon after the microphone was opened or a task ended, words are most likely for us.
    public var attentionSeconds = 20.0
    /// Silence after a partial that counts as "probably finished".
    public var headStartLull = 0.16
    /// The person must have been quiet this long, or the words must have stopped changing, before a head start.
    public var headStartQuiet = 0.12
    /// Slow check after "done", only for tasks that took at least this many brain steps.
    public var checkFromStep = 2
    /// A shorter sound that is no word we know is a noise. A real "yes" takes about 0.4 seconds.
    public var noiseSeconds = 0.2
    /// So long a running task waits to hear if words were for us. Then they were not.
    public var doubtSeconds = 1.5
    /// Mouse travel right after a click on our own card or a typed request is not a takeover.
    public var takeoverGrace = 0.7
    /// A shorter way of the mouse, in points, is a nudge: the next action waits this long. After a longer one it waits until the hand
    /// has rested, and what is being done ends at once.
    public var nudgePoints = 50.0, nudgeSeconds = 0.7, restSeconds = 2.0
    /// "now close it" may refer to the task before.
    public var rememberSeconds = 120.0
    /// Talk that was not for us may still be the first half of a request that follows this soon.
    public var halfSentenceSeconds = 8.0
    /// How long talk without a pause holds a running task back: when it may be a wish, and when it does not sound like one.
    public var wishSeconds = 20.0, talkSeconds = 6.0
    /// The same for one clear sentence after a quiet time. It may still become a correction.
    public var sentenceSeconds = 12.0
    /// So long after a stop they may still talk to somebody else.
    public var awaySeconds = 30.0
    /// Two wishes this close are said together: the second does not end the first.
    public var breathSeconds = 3.0
    /// Shorter pauses are part of the same talk.
    public var roomPause = 3.0
    /// Softer words belong to the sentence before only when they follow this soon. Else they are most likely a television's.
    public var softHalfSeconds = 1.2
    /// "Not that one" this soon after a task is still about it.
    public var correctionSeconds = 20.0
    /// How long a message from the ears stays, and how long we say that words were not for us.
    public var noticeSeconds = 4.0, notForMeSeconds = 2.0
    /// How often the clipboard has changed. Never what is in it.
    #if canImport(AppKit)
    public var copies: @Sendable () -> Int = { NSPasteboard.general.changeCount }
    #else
    public var copies: @Sendable () -> Int = { 0 }
    #endif
    /// What is copied now (its change count, and what was typed into Blender so far) could not run as code.
    public var harmlessCopy: @Sendable (Int, String) async -> Bool = { _, _ in false }
    /// An app or a page may write to the clipboard for some seconds after our action, also when the task is over.
    public var lateCopySeconds = 6.0
    public init() {}
}

public struct Parts: Sendable {
    public var eyes: any ScreenSource, map: any MapSource, motor: any Motor, person: (any UserInputSource)?
    public var ears: (any Ears)?, brain: any Brain, reflex: any Reflex, gate: any Gate
    /// Called when a new task begins, so that the brain can reset its per-task money count.
    public var newTask: @Sendable () -> Void = {}
    /// All the money spent so far, looks at the result included. Only for the log; nil when nobody counts.
    public var spent: @Sendable () -> Double? = { nil }
    /// Whether a live model is shown the screen as it changes. For the pill, so that the person always sees it.
    public var watching: AsyncStream<Bool>?
    /// The tasks that the person had us remember. Without it nothing can be.
    public var jobs: (any JobStore)?
    public init(eyes: any ScreenSource, map: any MapSource, motor: any Motor, person: (any UserInputSource)?, ears: (any Ears)?,
                brain: any Brain, reflex: any Reflex, gate: any Gate) {
        self.eyes = eyes; self.map = map; self.motor = motor; self.person = person; self.ears = ears
        self.brain = brain; self.reflex = reflex; self.gate = gate
    }
}

/// The one switch between "may act" and "must not". Stop and arm share a lock, so a late start can never undo a stop.
final class Switch: @unchecked Sendable {
    private let lock = NSLock(), motor: any Motor
    private var epoch = 0
    init(_ motor: any Motor) { self.motor = motor }
    var now: Int { lock.lock(); defer { lock.unlock() }; return epoch }
    @discardableResult func cut() -> Int { lock.lock(); defer { lock.unlock() }; epoch += 1; motor.halt(); return epoch }
    func arm(_ e: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard e == epoch else { return false }
        motor.resume(); return true
    }
}

/// Knows whether the person's hand moves the mouse, and whether ours do something that would get in its way.
final class Hands: @unchecked Sendable {
    private let lock = NSLock()
    /// How often the person has pressed something while the hands were at work.
    private var pressed = 0
    var touches: Int { lock.withLock { pressed } }
    private var until = 0.0, far = false, acting = false, resting = false, stirred: (Bool, pressed: Bool, app: String?) = (false, false, nil)
    /// The person's hand moved. Ours keep still for so long.
    func moved(_ seconds: Double, far f: Bool) { lock.withLock { until = max(until, Mono.now + seconds); far = f || far } }
    func forget() { lock.withLock { until = 0; far = false } }
    /// They scrolled or pressed a key: what we saw may be somewhere else now, until the next look.
    func stir(_ seconds: Double, _ t: Touch) { moved(seconds, far: true); lock.withLock { stirred.0 = true; if t != .scroll { stirred.pressed = true; pressed += 1 } } }
    func looksAgain() { lock.withLock { stirred = (false, false, nil) } }
    /// The app in front when they began.
    func began(in app: String?) { lock.withLock { if stirred.0, stirred.app == nil { stirred.app = app } } }
    var wasStirred: Bool { lock.withLock { stirred.0 } }
    /// A key can also change what is selected.
    var onlyScrolled: Bool { lock.withLock { stirred.0 && !stirred.pressed } }
    var app: String? { lock.withLock { stirred.app } }
    var areActing: Bool { lock.withLock { acting } }
    /// The work goes on by itself once the person's hand rests.
    var rest: Bool { get { lock.withLock { resting } } set { lock.withLock { resting = newValue } } }
    /// Nil when nothing has to wait, otherwise whether the mouse went far.
    var wait: Bool? { lock.withLock { until > Mono.now ? far : nil } }
    /// Waits until the person's hand rests. False when cancelled.
    func free() async -> Bool {
        while !Task.isCancelled {
            let left = lock.withLock { until - Mono.now }
            if left <= 0 { forget(); return true }
            try? await Task.sleep(for: .seconds(left))
        }
        return false
    }
    func act(_ f: () async -> ActionResult) async -> ActionResult {
        lock.withLock { acting = true }
        defer { lock.withLock { acting = false } }
        return await f()
    }
}

/// Decides which actions may run now. Nothing while we don't know if the words were for us. Only easy-to-undo ones before the
/// final words, and while the person is talking over a task.
final class Permit: @unchecked Sendable {
    /// `look`: the screen may be read on this Mac, and nothing may leave it. `nothing`: the brain may think as well.
    enum Level: Int { case look, nothing, safe, all }
    private let lock = NSLock()
    private var level: Level
    private var waiting: [UUID: (need: Level, go: CheckedContinuation<Bool, Never>)] = [:]
    init(_ l: Level) { level = l }
    var isFull: Bool { lock.lock(); defer { lock.unlock() }; return level == .all }
    var isHeld: Bool { lock.lock(); defer { lock.unlock() }; return level.rawValue <= Level.nothing.rawValue }
    var mayAsk: Bool { lock.lock(); defer { lock.unlock() }; return level != .look }
    func set(_ l: Level) {
        lock.lock(); level = l
        let go = waiting.filter { $0.value.need.rawValue <= l.rawValue }
        go.keys.forEach { waiting[$0] = nil }
        lock.unlock(); go.values.forEach { $0.go.resume(returning: true) }
    }
    /// False when cancelled.
    func lets(safe: Bool) -> Bool { lock.lock(); defer { lock.unlock() }; return level.rawValue >= (safe ? Level.safe : .all).rawValue }
    func pass(safe: Bool) async -> Bool { await pass(safe ? .safe : .all) }
    func pass(_ need: Level) async -> Bool {
        if Task.isCancelled { return false }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                lock.lock()
                if Task.isCancelled { lock.unlock(); c.resume(returning: false); return }
                if level.rawValue >= need.rawValue { lock.unlock(); c.resume(returning: true); return }
                waiting[id] = (need, c); lock.unlock()
            }
        } onCancel: {
            lock.lock(); let w = waiting.removeValue(forKey: id); lock.unlock(); w?.go.resume(returning: false)
        }
    }
}

/// What went into Blender by hand, and where the last copy was made. Blender's console keeps an unfinished line and the clipboard its text
/// from one task to the next, so this lives as long as the loop.
final class Console: @unchecked Sendable {
    typealias Origin = (app: String, bundleID: String, host: String?, before: Bool)
    private let lock = NSLock()
    private var typed = BlenderCode.Typed(), isNew = true
    /// `asked`: where a copy was asked for and the clipboard has not changed since. `typed` last: what is put back late is the old text.
    private var count: Int?, from: [Origin] = [], last: Origin?, asked: Origin?, wasTyped = false, ended = -Double.infinity

    /// - Parameters:
    ///   - copies: the clipboard's change count now.
    ///   - here: the wish was said in Blender.
    func value(_ copies: Int, here: Bool) -> String {
        lock.withLock {
            if isNew { typed.begins(copies: copies, here: here); isNew = false } else { typed.sees(copies: copies) }
            return typed.value
        }
    }
    func add(_ a: Action, agreed: Bool, copies: Int) { lock.withLock { typed.add(a, agreed: agreed, copies: copies) } }

    /// What was copied since the last run, the person copied, unless an app was only slow.
    /// - Parameter goesOn: the same wish, after a pause or a question.
    func begins(_ cfg: LoopConfig, goesOn: Bool) {
        lock.withLock {
            isNew = true
            let now = cfg.copies()
            if Mono.now - ended < cfg.lateCopySeconds { sees(now) } else if now != count { from = []; asked = nil; count = now }
            if !goesOn { from = from.map { ($0.app, $0.bundleID, $0.host, true) } }
        }
    }
    func ends(_ cfg: LoopConfig) { lock.withLock { sees(cfg.copies()); ended = Mono.now } }

    /// Where the last copy was made.
    func origins(_ copies: Int) -> [Origin] { lock.withLock { sees(copies); return from } }
    /// A change since the last look came from the place of the action before, or from the one where a copy was asked for.
    private func sees(_ copies: Int) {
        guard copies != count else { return }
        if !wasTyped { from = [] }
        for place in [asked, last].compactMap({ $0 }) { note(place) }
        asked = nil; count = copies
    }
    private func note(_ place: Origin) { from.removeAll { $0.bundleID == place.bundleID && $0.host == place.host }; from.append(place) }
    /// A copy that was asked for counts at once: the app may need a moment, or nothing was selected and the old text is still there.
    /// Our own typing goes by way of the clipboard, which is put back.
    func did(_ a: Action, _ ctx: GateContext, copies: Int) {
        lock.withLock {
            let place = (ctx.appName, ctx.bundleID, ctx.pageHost, false)
            let isCopy = switch a {
            case .key(let k): ["c", "x"].contains(k.lowercased().split(separator: "+").last ?? "") && (k.lowercased().contains("cmd") || k.lowercased().contains("command"))
            case .click: ["copy", "cut"].contains(ctx.element?.label.lowercased().split(whereSeparator: { !$0.isLetter }).first ?? "")
            default: false
            }
            last = place; wasTyped = false
            if isCopy { asked = place; note(place) }
            switch a { case .type, .fill: wasTyped = true; count = copies; default: sees(copies) }
        }
    }
}

/// The picture of the session that the app draws. Late messages from an ended run are dropped here.
final class Board: @unchecked Sendable {
    private let lock = NSLock(), out = Broadcast<SessionSnapshot>(keep: 16)
    private var snap = SessionSnapshot(), run = 0, finished = false
    /// A short message over the caption. What is below it goes on, and shows again afterwards.
    private var over: (text: String, id: Int)?, overs = 0
    /// How a paused task goes on. Without ears it is a click.
    static let say = "Say “continue”."
    /// The microphone gives no sound: the message about it, and what was on the board before.
    private var lost: (text: String, before: SessionSnapshot)?
    /// The end of the last task and what it took. It belongs to these words only.
    private var ended: (caption: String, receipt: String)?
    private var shown: SessionSnapshot {
        var s = snap
        if let lost {
            // Nobody can say yes to it, or "continue".
            if s.phase == .confirming { s.deaf = true }
            // A pause that ends by itself waits for no word.
            if s.phase == .confirming || (s.phase == .paused && s.caption.contains(Board.say)) { s.silent = true }
            if s.phase == .idle {
                // How a task ended meanwhile is said too.
                let end = (s.problem != lost.before.problem ? s.problem : nil) ?? (s.caption != lost.before.caption ? s.caption : "")
                s.caption = end.isEmpty ? lost.text : end + (end.last!.isPunctuation ? " " : ". ") + lost.text
                s.problem = s.caption; s.silent = true
            }
        }
        if s.phase == .paused, s.deaf || s.silent { s.caption = s.caption.replacingOccurrences(of: Board.say, with: "Click play to go on.") }
        if let over { s.caption = over.text }
        if let ended, s.phase == .idle, s.caption == ended.caption { s.receipt = ended.receipt }
        return s
    }
    func stream() -> AsyncStream<SessionSnapshot> {
        lock.lock(); defer { lock.unlock() }
        let s = out.stream(); out.send(shown); return s
    }
    var current: SessionSnapshot { lock.lock(); defer { lock.unlock() }; return shown }
    var activeRun: Int { lock.lock(); defer { lock.unlock() }; return run }
    func activate(_ r: Int) { lock.lock(); run = r; lock.unlock() }
    func update(run r: Int? = nil, _ f: (inout SessionSnapshot) -> Void) {
        change { if r == nil || r == run { f(&snap); if snap.phase != .idle { ended = nil } } }
    }
    func end(_ receipt: String) { change { ended = (snap.caption, receipt) } }
    func cover(_ text: String) -> Int {
        change { overs += 1; over = (text, overs) }
        return overs
    }
    /// Takes away the message with this number, or any when nil.
    func uncover(_ id: Int? = nil) { change { if id == nil || id == over?.id { over = nil } } }
    /// Until sound comes again (nil) the board does not look like listening.
    func lose(_ text: String?) { change { lost = text.map { ($0, lost?.before ?? snap) } } }
    func finish() { lock.lock(); finished = true; lock.unlock(); out.finish() }

    private func change(_ f: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        if finished { return }
        let old = shown; f()
        // Sent under the lock, or an older picture could arrive last and stay on the screen.
        if shown != old { out.send(shown) }
    }
}

/// Fast local colour test for WatchRule.color.
enum Pixels {
    /// Global centre of the matching pixels, or nil when there are fewer than asked for.
    static func find(r: Int, g: Int, b: Int, tolerance: Int, minPixels: Int, in rect: CGRect, of f: ScreenFrame) -> CGPoint? {
        let a = f.pixelPoint(global: rect.origin), z = f.pixelPoint(global: CGPoint(x: rect.maxX, y: rect.maxY))
        let px = CGRect(x: a.x, y: a.y, width: z.x - a.x, height: z.y - a.y).integral
            .intersection(CGRect(x: 0, y: 0, width: f.image.width, height: f.image.height))
        guard px.width >= 1, px.height >= 1 else { return nil }
        let w = Int(px.width), h = Int(px.height)
        #if canImport(CoreGraphics)
        guard let crop = f.image.cropping(to: px) else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { return nil }
        #else
        let left = Int(px.minX), top = Int(px.minY)
        let buf = (top..<(top + h)).flatMap { f.image.pixels[(($0 * f.image.width + left) * 4)..<(($0 * f.image.width + left + w) * 4)] }
        #endif
        var n = 0, sx = 0, sy = 0
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            if abs(Int(buf[i]) - r) <= tolerance, abs(Int(buf[i + 1]) - g) <= tolerance, abs(Int(buf[i + 2]) - b) <= tolerance { n += 1; sx += x; sy += y }
        } }
        guard n >= max(1, minPixels) else { return nil }
        return f.globalPoint(pixel: CGPoint(x: px.minX + CGFloat(sx) / CGFloat(n) + 0.5, y: px.minY + CGFloat(sy) / CGFloat(n) + 0.5))
    }
}
