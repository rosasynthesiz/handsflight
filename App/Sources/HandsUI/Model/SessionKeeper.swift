import HandsCore

/// Starts, ends and replaces the session. A session that was shut down or has failed is never started again: a new one takes its place.
@MainActor public final class SessionKeeper {
    private let pill: PillModel
    private let store: SettingsStore
    private let make: () -> SessionControl
    private let probe: PermissionProbe
    /// What the current session was made with.
    private var made: (brain: BrainChoice, ears: EarsChoice)
    private var closing: Task<Void, Never>?
    private var starts: [Task<Void, Never>] = []
    private var waiting: (text: String, byHand: Bool)?
    /// Ends a session that was started for a typed request, so that the screen is not watched for nothing.
    private var rest: (long: Bool, wait: Task<Void, Never>)?
    /// How long such a session stays for a follow-up, and how long while words for the person are still open.
    var restTime = 60.0, readTime = 600.0

    /// Why nobody can be at the Mac: the display sleeps, the screen is locked, or another person uses it.
    public enum Absence: Sendable { case asleep, locked, switched }
    private var absent: Set<Absence> = []
    private var listenedBefore = false
    /// The pill says that a permission is missing.
    private var refused = false

    public init(pill: PillModel, store: SettingsStore, probe: PermissionProbe, make: @escaping () -> SessionControl) {
        self.pill = pill; self.store = store; self.probe = probe; self.make = make
        made = (store.value.brain, store.value.ears)
        // Also forgets a request that still waits for its session.
        pill.stopped = { [weak self] in self?.waiting = nil }
    }

    public func listen() {
        guard store.value.ears.kind != .off, absent.isEmpty else { return }
        store.value.listening = true
        start(deaf: false)
    }

    public func silence() {
        store.value.listening = false
        waiting = nil
        renew()
    }

    /// Call when Setup closes. A changed brain or other ears need a new session, and a start that failed gets another try.
    public func settingsMayHaveChanged() {
        let changed = isOutdated, on = isListening
        // Going back to a microphone later starts with a click.
        if store.value.ears.kind == .off { store.value.listening = false }
        if changed { renew() }
        let wanted = on || (store.value.listening && store.value.setupDone && [.off, .failed].contains(pill.snapshot.phase))
        if wanted, changed || !on, store.value.ears.kind != .off, absent.isEmpty { start(deaf: false) }
        else if refused, missing(deaf: true) == nil { renew() }
    }

    /// Ends the task and closes the microphone. An open microphone would also keep the Mac awake.
    public func leave(_ why: Absence) {
        if absent.isEmpty { listenedBefore = isListening }
        guard absent.insert(why).inserted, absent.count == 1 else { return }
        waiting = nil
        if pill.snapshot.phase != .off || pill.snapshot.opening || !starts.isEmpty { renew() }
    }

    /// Listens again only when it did before, and only when the person can be there.
    public func comeBack(_ why: Absence) {
        guard absent.remove(why) != nil, absent.isEmpty, listenedBefore else { return }
        listenedBefore = false
        start(deaf: false)
    }

    private var isListening: Bool { pill.snapshot.opening || (![.off, .failed].contains(pill.snapshot.phase) && !pill.snapshot.deaf) }
    private var isOutdated: Bool { store.value.brain != made.brain || store.value.ears != made.ears }

    /// A typed request. When the session is off it is started first, without the microphone, and the request follows as soon as it is ready.
    public func submit(_ text: String, byHand: Bool = true) {
        guard mayType() else { return }
        guard [.off, .failed].contains(pill.snapshot.phase) else { return pill.session.submit(text, byHand: byHand) }
        waiting = (text, byHand)
        start(deaf: true)
    }

    /// Call after every change of the pill.
    public func follow() {
        if let (text, byHand) = waiting, pill.snapshot.phase != .off {
            waiting = nil
            // After a failed start the pill shows the reason instead.
            if pill.snapshot.phase != .failed { pill.session.submit(text, byHand: byHand) }
        }
        let s = pill.snapshot, long = s.note != nil
        guard s.deaf, !s.opening, s.phase == .idle, s.startedAt == nil else { rest?.wait.cancel(); rest = nil; return }
        if rest?.long == long { return }
        rest?.wait.cancel()
        rest = (long, Task { [weak self, wait = long ? readTime : restTime] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.rest = nil
            self.renew()
        })
    }

    /// Asked before the typing field opens too, so that nobody types for nothing. Says in the pill what is missing.
    public func mayType() -> Bool {
        guard let p = missing(deaf: true) else { return true }
        refuse(p)
        return false
    }

    /// Asked at every start, because a permission can be taken away while the app runs. Without one the hands would only pretend.
    private func missing(deaf: Bool) -> Permission? {
        Permission.allCases.first { ($0 != .microphone || !deaf) && !probe.allowed($0) }
    }

    private func refuse(_ p: Permission) {
        waiting = nil
        if pill.snapshot.phase != .off || pill.snapshot.opening || !starts.isEmpty { renew() }
        refused = true
        pill.refuse(p.missing)
    }

    private func start(deaf: Bool) {
        // A typed task goes on when only the microphone is missing. Then the session itself says so.
        if let p = missing(deaf: deaf), p != .microphone || pill.snapshot.startedAt == nil { return refuse(p) }
        if pill.snapshot.phase == .failed || isOutdated { renew() }
        let session = pill.session
        starts.append(Task.detached { [closing] in
            await closing?.value
            if !Task.isCancelled { await session.start(deaf: deaf) }
        })
    }

    private func renew() {
        let old = pill.session, begun = starts
        starts = []
        refused = false
        begun.forEach { $0.cancel() }
        old.stopNow()
        closing = Task.detached { [closing] in
            await closing?.value
            await old.shutdown()
        }
        // A start that slipped in after the shutdown would leave the microphone open with nobody to close it.
        if !begun.isEmpty { Task.detached { [closing] in
            await closing?.value
            for s in begun { await s.value }
            await old.shutdown()
        } }
        made = (store.value.brain, store.value.ears)
        pill.use(make())
    }
}
