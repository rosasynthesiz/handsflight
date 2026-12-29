import Foundation
import HandsBrain
import HandsCore
import HandsEars
import HandsEyes
import HandsLoop
import HandsMotor
import HandsRules

/// The core as a program of its own: the same loop, rules and brain as in the Mac app. The shell is its eyes and hands, over the wire.
public final class CoreProgram: @unchecked Sendable {
    public static let wireNumber = 1, version = "0.1.0"
    /// The shell itself. Nothing in it is pressed, and it is in no picture.
    static let shell = "handsflight.exe"

    private enum Order: Sendable {
        case open(deaf: Bool), close
        /// Ends the session and says why there can be none.
        case refuse(String)
        /// With the number of holds when it came.
        case submit(String, Int, byHand: Bool), resume(Int)
    }

    /// One session, and what of it gets messages.
    private final class Live: @unchecked Sendable {
        let session: HandsLoop, feed: WireFeed, person: WirePerson, ears: any WireEars
        private let lock = NSLock()
        private var closing: Task<Void, Never>?
        /// Its first real state. False when it could not start, and then it never does anything again.
        var awake: Task<Bool, Never>?
        init(_ session: HandsLoop, _ feed: WireFeed, _ person: WirePerson, _ ears: any WireEars) {
            (self.session, self.feed, self.person, self.ears) = (session, feed, person, ears)
        }
        @discardableResult func close() -> Task<Void, Never> {
            lock.withLock {
                let t = closing ?? Task { [session] in await session.shutdown() }
                closing = t
                return t
            }
        }
    }

    private let wire: Wire, os = OS.here
    private let map: WireMap, apps: WireApps, clipboard: WireClipboard
    /// One for all sessions: the shell counts its stops as long as it runs, so we do too.
    private let motor: EventMotor
    private let orders: AsyncStream<Order>, post: AsyncStream<Order>.Continuation
    private let ended: AsyncStream<Int32>, end: AsyncStream<Int32>.Continuation

    /// Guards the rest. Held while a stop or a request is handed to the session, so that a stop never comes in between.
    private let lock = NSLock()
    private var greeted = false, settings: Settings?, gate: SafetyGate?, spend: SpendGuard?, jobs: JobFile?, live: Live?
    /// How often the person has stopped or paused. What was asked for before that is not begun any more.
    private var holds = 0

    public init(wire: Wire) {
        self.wire = wire
        map = WireMap(wire); apps = WireApps(wire); clipboard = WireClipboard(wire)
        motor = EventMotor(map: map, poster: WirePoster(wire: wire), apps: apps, clipboard: clipboard, os: os, isAllowed: { true })
        (orders, post) = AsyncStream.makeStream()
        (ended, end) = AsyncStream.makeStream()
    }

    /// Runs until the shell is gone. Returns the exit code.
    public func run() async -> Int32 {
        WireFeed.makeJPEGs(with: wire)
        wire.send("hello", ["wire": Self.wireNumber, "version": Self.version])
        wire.start({ [self] p in OS.$here.withValue(os) { take(p) } }, end: { [self] trouble in
            halt()
            if let trouble { Trace.shared.mark("wire.broken", tag: "\(trouble)") } else { Trace.shared.mark("app.quit") }
            end.yield(trouble == nil ? 0 : 3)
        })
        let work = Task { for await o in orders { await obey(o) } }
        var code: Int32 = 0
        for await c in ended { code = c; break }
        // The hands have let go already. The rest gets a moment, but nobody is there any more who could wait for it.
        work.cancel()
        let (done, tell) = AsyncStream.makeStream(of: Void.self)
        if let live = lock.withLock({ live }) {
            Task { await live.close().value; tell.yield() }
            Task { try? await Task.sleep(for: .seconds(1)); tell.yield() }
            for await _ in done { break }
        }
        wire.finish(within: 0.3)
        return code
    }

    // MARK: what the shell says. On the reading thread, so nothing here may wait.

    private func take(_ p: Packet) {
        let f = p.fields
        guard lock.withLock({ greeted }) else { return greet(p) }
        switch p.kind {
        case "stopped":
            // The shell has let go of everything already. A `resume` of ours that crossed this message does not count there.
            halt()
            motor.countStop()
            Trace.shared.mark("stopped", tag: f.text("why"))
        case "person": now()?.person.take(f)
        case "copied": f.int("count").map(clipboard.copied)
        case "do": act(f)
        case "session":
            if f.isOn("on") { post.yield(.open(deaf: f.isOn("deaf"))) } else { now()?.close(); post.yield(.close) }
        case "settings": use(Settings(f))
        case "mayLook":
            // Until we know the person's own list of private apps, nothing may be shown.
            let ok = lock.withLock { gate }?.mayLook(bundleID: f.text("program"), windowTitle: f.text("title")) ?? false
            wire.reply(p, Fields.filled(["ok": ok]))
        case "models", "check", "checkKey", "checkLive", "checkEars", "spent", "jobs", "removeJob", "removeJobs": Task { [self] in await answer(p) }
        default:
            if let live = now(), live.feed.take(p) || live.ears.take(p) { return }
            // Pictures and sound that nobody wants any more.
            if p.id != nil { wire.refuse(p, "“\(p.kind)” is not known here.") }
        }
    }

    private func now() -> Live? { lock.withLock { live } }

    private func greet(_ p: Packet) {
        guard p.kind == "hello", p.fields.int("wire") == Self.wireNumber else {
            Trace.shared.mark("wire.other-number", ["wire": p.fields.number("wire") ?? -1])
            wire.send("state", SessionSnapshot(phase: .failed, problem: "The two parts of HandsFlight are not of the same version. Install HandsFlight again.").fields)
            return _ = end.yield(2)
        }
        lock.withLock { greeted = true }
    }

    /// Nothing is pressed after this, and nothing begins that was asked for before it.
    private func halt() {
        lock.withLock {
            holds += 1
            if let live { live.session.stopNow() } else { motor.halt() }
        }
    }

    private func act(_ f: Fields) {
        switch f.text("what") {
        case "stop": halt()
        case "pause": lock.withLock { holds += 1; live?.session.pause() }
        case "remember": now()?.session.remember()
        case "answer": if let id = UUID(uuidString: f.text("question")) { now()?.session.answer(f.isOn("yes"), to: id) }
        // These two may have to wait until the session is there.
        case "submit": post.yield(.submit(f.text("text"), lock.withLock { holds }, byHand: f.isOn("byHand")))
        case "resume": post.yield(.resume(lock.withLock { holds }))
        default: break
        }
    }

    private func use(_ s: Settings) {
        let own = s.ownShortcuts
        let gate = SafetyGate(ownBundleID: Self.shell, privateApps: s.privateApps, ownShortcuts: { own })
        if let folder = s.folder, folder != lock.withLock({ settings?.folder }) {
            try? Trace.shared.open(folder.appendingPathComponent("HandsFlight.log"))
            Trace.shared.mark("app.start", tag: Self.version)
        }
        lock.withLock {
            if let folder = s.folder, folder != settings?.folder {
                spend = SpendGuard(file: folder.appendingPathComponent("spend.json"))
                jobs = JobFile(file: folder.appendingPathComponent("jobs.json"))
            }
            settings = s; self.gate = s.problem == nil ? gate : nil
        }
        if let problem = s.problem {
            halt()
            post.yield(.refuse(problem))
        }
        // The list of apps takes a moment, and the next session needs it.
        Task { [apps] in _ = await apps.all() }
    }

    // MARK: sessions

    private func obey(_ o: Order) async {
        switch o {
        case .open(let deaf):
            if let live = now() {
                if await live.awake?.value == true { Task { await live.session.start(deaf: deaf) }; return }
                await live.close().value
            }
            await open(deaf: deaf)
        case .close:
            guard let live = now() else { return }
            await live.close().value
            lock.withLock { self.live = nil }
        case .refuse(let why):
            if let live = now() {
                await live.close().value
                lock.withLock { self.live = nil }
                // What the old session still had to say goes first.
                try? await Task.sleep(for: .milliseconds(100))
            }
            say(problem: why)
        case .submit(let text, let before, let byHand): lock.withLock { if before == holds { live?.session.submit(text, byHand: byHand) } }
        case .resume(let before): lock.withLock { if before == holds { live?.session.resume() } }
        }
    }

    private func open(deaf: Bool) async {
        let (settings, gate, spend, jobs) = lock.withLock { (self.settings, self.gate, self.spend, self.jobs) }
        if let problem = settings?.problem { return say(problem: problem) }
        guard let settings, let gate, let spend, let provider = settings.provider else {
            return say(problem: "Choose a model first. Open Setup.")
        }
        let chat = ChatBrain(config: provider, spend: spend, askKey: askKey)
        let feed = WireFeed(wire, maxSide: max(provider.pictureMaxSide, [nil, .steps].contains(provider.live?.way) ? 640 : LiveBrain.side)), person = WirePerson(), reflex = CommandReflex(apps: await apps.all())
        let ears = ears(settings, spend) { reflex.standsAlone($0) }
        let eyes = DisplayEyes(feed: feed), watcher = provider.live.map { LiveBrain(chat, $0, eyes: eyes) }
        var parts = Parts(eyes: eyes, map: map, motor: motor, person: person, ears: ears, brain: watcher ?? chat,
                          reflex: reflex, gate: gate)
        parts.newTask = { chat.beginTask() }
        parts.watching = watcher?.watching()
        parts.spent = { try? spend.today().usd }
        parts.jobs = jobs
        var config = LoopConfig()
        config.brainIsHere = provider.isOnThisMac
        config.confirmSeconds = settings.confirmSeconds
        config.ownApp = Self.shell
        config.copies = { [clipboard] in clipboard.changeCount }
        config.harmlessCopy = { [clipboard] count, typed in
            let text = await clipboard.text(of: count)
            return Copied.isHarmless(count: count, typed: typed, mayRead: text != nil, changeCount: { clipboard.changeCount }, text: { text })
        }
        if let limit = provider.taskLimitUSD { config.maxUSD = limit }
        let session = HandsLoop(parts: parts, config: config), now = Live(session, feed, person, ears)
        now.awake = tell(session)
        lock.withLock { self.live = now }
        Task { await session.start(deaf: deaf) }
        // A request that is right behind this one needs a session that is awake.
        _ = await now.awake?.value
    }

    private func say(problem: String) { wire.send("state", SessionSnapshot(phase: .failed, problem: problem).fields) }

    private func ears(_ s: Settings, _ spend: SpendGuard, standsAlone: @escaping @Sendable (String) -> Bool) -> any WireEars {
        switch s.ears.text("kind") {
        case "words": return ToldEars()
        case "service":
            do { return ServiceEars(wire, try EarsService(s.ears, dailyUSD: s.dailyUSD, spend: spend, askKey: askKey), standsAlone: standsAlone) }
            // Typing goes on without them.
            catch { return NoEars(error as? EarsError ?? EarsError(error.localizedDescription)) }
        default: return NoEars()
        }
    }

    /// Sends what the pill shows, at most 30 times a second and always the newest. Returns when the session is awake.
    private func tell(_ session: HandsLoop) -> Task<Bool, Never> {
        let all = session.snapshots()
        let (newest, relay) = AsyncStream.makeStream(of: SessionSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        let (first, wake) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingOldest(1))
        Task {
            for await s in all { relay.yield(s); if s.phase != .off { wake.yield(s.phase != .failed) } }
            relay.finish(); wake.finish()
        }
        Task { [wire] in
            var last: SessionSnapshot?
            for await s in newest where s != last {
                wire.send("state", s.fields)
                last = s
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
        return Task { for await ok in first { return ok }; return false }
    }

    // MARK: questions of the shell

    /// The shell has the keys. They are asked for right before each request and kept nowhere.
    private var askKey: @Sendable (String) async -> String? {
        { [wire] name in try? await wire.ask("key", ["name": name], within: 30).fields.string("key") }
    }

    private func answer(_ p: Packet) async {
        let (spend, jobs, daily) = lock.withLock { (self.spend, self.jobs, settings?.dailyUSD ?? 0) }
        do {
            guard let spend, let jobs else { throw Untold(errorDescription: "The settings have not come yet.") }
            if p.kind == "spent" { return wire.reply(p, ["today": try spend.today().usd]) }
            switch p.kind {
            case "jobs": return wire.reply(p, ["jobs": jobs.all().map(\.fields)])
            case "removeJob":
                // Its name here is `job`, because `id` is the number of the message.
                guard let id = UUID(uuidString: p.fields.text("job")) else { throw Untold(errorDescription: "That task could not be found.") }
                try jobs.remove(id)
                return wire.reply(p, [:])
            case "removeJobs": try jobs.removeAll(); return wire.reply(p, [:])
            default: break
            }
            let start = Mono.now
            if p.kind == "checkEars" {
                try await EarsEngine.service(try EarsService(p.fields.inner("ears") ?? Fields(), dailyUSD: daily, spend: spend, askKey: askKey)).test()
                return wire.reply(p, ["ok": true, "ms": Mono.ms(since: start).rounded()])
            }
            let chosen = p.fields.inner("provider")
            if p.kind == "models" {
                // The person chooses the model from this list, so there may be none yet.
                guard let service = chosen.flatMap({ Settings.config($0, model: $0.text("model")) }) else { throw Untold(errorDescription: "Choose a service first.") }
                let live = LiveModel.offered(at: service.baseURL).map { ["id": $0.id, "name": $0.name] }
                do { return wire.reply(p, ["models": try await ChatBrain(config: service, spend: spend, askKey: askKey).listModels().map(\.fields), "live": live]) }
                // An older program without models answers with something that is no list. That is no trouble of its service that passes.
                catch BrainError.provider { throw Untold(errorDescription: Self.unreadable(service)) }
            }
            if p.kind == "checkLive" {
                guard let service = chosen.flatMap({ Settings.config($0, model: $0.text("model")) }), service.live != nil else { throw Untold(errorDescription: "Choose a live model first.") }
                try await LiveBrain.tryOut(ChatBrain(config: service, spend: spend, askKey: askKey))
                return wire.reply(p, ["ok": true, "ms": Mono.ms(since: start).rounded()])
            }
            if p.kind == "checkKey" {
                guard let service = chosen.flatMap({ Settings.config($0, model: $0.text("model")) }) else { throw Untold(errorDescription: "Choose a service first.") }
                do {
                    switch try await ChatBrain(config: service, spend: spend, askKey: askKey).judgeKey() {
                    case .good(let left): return wire.reply(p, Fields.filled(["ok": true, "left": left]))
                    case .refused: return wire.reply(p, ["refused": true])
                    case .untold: return wire.reply(p, ["untold": true])
                    }
                }
                // Only what passes by itself is worth a sentence of its own here.
                catch let e where (e as? RetryHint)?.worthRetry != true { throw Untold(errorDescription: "It could not be checked right now.") }
            }
            guard let provider = chosen.flatMap(Settings.config) else { throw Untold(errorDescription: "Choose a service and a model first.") }
            let brain = ChatBrain(config: provider, spend: spend, askKey: askKey)
            _ = try await brain.meant("open the calculator", after: "")
            wire.reply(p, ["ok": true, "ms": Mono.ms(since: start).rounded()])
        } catch { wire.refuse(p, (error as? LocalizedError)?.errorDescription ?? "It did not answer. Try again.") }
    }
    private struct Untold: LocalizedError { var errorDescription: String? }

    private static func unreadable(_ service: ProviderConfig) -> String {
        "The list of models from \(service.name) could not be read. "
            + (service.isOnThisMac ? "Look for an update of \(service.name), then try again." : "Check the address, then try again.")
    }
}
