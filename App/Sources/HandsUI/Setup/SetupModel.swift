import Foundation
import HandsCore
import Observation

public enum Permission: String, CaseIterable, Sendable {
    case accessibility, screenRecording, microphone, inputMonitoring

    /// Shown in the pill, where a click opens the right page.
    public var missing: String {
        let name = switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .microphone: "The microphone"
        case .inputMonitoring: "Input Monitoring"
        }
        return name + " is not allowed yet. Open Setup from the menu bar."
    }
}

/// Asks macOS what is allowed. Checking never shows a prompt; only `ask` may.
public protocol PermissionProbe: Sendable {
    func allowed(_ p: Permission) -> Bool
    /// Puts the app on macOS's own list if needed and opens the right System Settings pane. For the microphone, macOS asks
    /// in its own box the first time.
    @MainActor func ask(_ p: Permission)
}

/// Asks the chosen brain which models it has.
public protocol ModelLister: Sendable {
    func models(for brain: BrainChoice) async throws -> [ModelInfo]
    /// Opens a line to the chosen live model and closes it again. Free: nothing is asked and nothing is shown.
    func tryLive(_ brain: BrainChoice) async throws
}
public extension ModelLister {
    func tryLive(_ brain: BrainChoice) async throws {}
}

public enum SetupStep: String, Codable, CaseIterable, Sendable {
    case welcome, ears, brain, model, limits, accessibility, screenRecording, microphone, inputMonitoring, tryIt
    public var permission: Permission? { Permission(rawValue: rawValue) }

    /// What a button says that helps with this step.
    var action: String {
        switch self {
        case .accessibility, .screenRecording, .microphone, .inputMonitoring: "Allow"
        case .model: "Choose another model"
        case .limits: "Change the limit"
        case .ears: "Change how it listens"
        case .welcome, .brain, .tryIt: "Change where it thinks"
        }
    }

    /// The page that puts right what an error sentence is about. Nil when Setup cannot help.
    public static func fixing(_ problem: String) -> SetupStep? {
        let t = problem.lowercased()
        func says(_ words: String...) -> Bool { words.contains(where: t.contains) }
        if says("microphone is not allowed") { return .microphone }
        if says("screen is not allowed", "screen recording is not allowed") { return .screenRecording }
        if says("accessibility") { return .accessibility }
        if says("input monitoring") { return .inputMonitoring }
        if says("still downloading", "download of the model") { return .model }
        guard t.contains("setup") else { return nil }
        // These are said by the ears only, some of them without naming what they are for.
        if says("listen", "speech", "hear", "voice", "language", "download it", "cannot be reached", "safe connection", "complete address") { return .ears }
        if says("promises to keep nothing"), !says("turn that off") { return .ears }
        if says("limit of") { return .limits }
        if says("choose another model", "free model") { return .model }
        if says("key", "address") { return .brain }
        return .welcome
    }

    /// An error sentence for somebody who is in Setup already.
    static func here(_ problem: String) -> String {
        var t = problem.replacingOccurrences(of: " Open Setup from the menu bar.", with: "").replacingOccurrences(of: " in Setup", with: "")
        if let r = t.range(of: "Open Setup and ") {
            let rest = t[r.upperBound...]
            t = String(t[..<r.lowerBound]) + rest.prefix(1).uppercased() + String(rest.dropFirst())
        }
        return t
    }
}

@MainActor @Observable public final class SetupModel {
    /// Plain pages beside the steps.
    public enum Aside: Sendable { case privacy, shortcuts, notice, jobs }
    /// `closed`: the program on this Mac is not running, or not there at all.
    public enum List: Equatable, Sendable { case loading, ready([ModelInfo]), empty, closed, failed(String) }
    /// What must be done before there is a model to choose.
    public enum Need: Equatable, Sendable { case get(BrainChoice.LocalProgram), open(BrainChoice.LocalProgram), download }
    /// Something real work still needs, its page, and what the button there is called.
    public struct Missing: Equatable, Sendable { public var step: SetupStep, words: String, action: String }
    public enum Show: String, CaseIterable, Sendable { case quick = "Quick", free = "Free", all = "All" }
    public enum Slot: CaseIterable, Sendable { case listen, type, stop }

    public private(set) var step: SetupStep
    /// Leaving the shortcuts page also ends the recording, so the shortcuts work again.
    public var aside: Aside? { didSet { if aside != .shortcuts, recording != nil { record(nil) } } }
    public var brain: BrainChoice { didSet { store.value.brain = brain } }
    /// The choice not in use, so that switching back and forth loses nothing.
    public var cloud = BrainChoice.cloud
    private var local = BrainChoice()
    public private(set) var usesCloud = false
    public let ears: EarsModel
    /// The key of the brain's service.
    public let key: KeyDesk
    /// The first model on its way to this Mac.
    public let fetch: ModelDesk
    /// A request was carried out on the last page.
    public private(set) var hasWorked = false
    /// The person wants to type an address of their own.
    private var typesAddress = false
    public enum Live: Equatable, Sendable { case unknown, checking, ready, trouble(String) }
    /// Whether the chosen live model answers.
    public private(set) var live = Live.unknown
    public private(set) var shortcuts: [Slot: HotKey]
    public private(set) var allowed: Set<Permission> = []
    /// False until macOS was asked for the first time.
    private var hasLooked = false
    public internal(set) var list = List.loading
    private var programIsHere = true
    public var search = ""
    public var show = Show.quick
    /// The one page this visit is about, when Setup was opened for it from the menu or the pill.
    public private(set) var visit: SetupStep?
    /// Why Setup opened by itself.
    public private(set) var why: String?
    /// The text of the licences, when the app has one.
    public let notice: String?
    /// Nil hides the line that leads there.
    var showNotice: (() -> Void)? { notice?.isEmpty == false ? { self.aside = .notice } : nil }
    /// The tasks that run without a model, the newest first.
    public private(set) var jobs: [Job] = []
    /// "Remove all" was clicked once. The second click does it.
    private(set) var asksToForgetAll = false
    /// Why one of them could not be removed.
    public private(set) var jobNote: String?
    /// The window was opened for a side page alone, and closes with it.
    private var isAsideOnly = false
    public private(set) var recording: Slot?
    public private(set) var keyNote: String?

    @ObservationIgnored let probe: PermissionProbe
    @ObservationIgnored let lister: ModelLister
    @ObservationIgnored private let programs: ProgramKeeper
    @ObservationIgnored private let keys: KeyKeeper
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let jobStore: (any JobStore)?
    /// The working choices when the window opened. Nil during the first Setup.
    @ObservationIgnored private var before: (brain: BrainChoice, ears: EarsChoice)?
    @ObservationIgnored private var isOpen = false
    /// True when macOS itself already uses the shortcut.
    @ObservationIgnored private let taken: (HotKey) -> Bool
    /// Called when a shortcut changed, and when recording starts or ends: the global shortcuts must be off while recording.
    @ObservationIgnored public var keysChanged: () -> Void = {}
    @ObservationIgnored public var finished: () -> Void = {}

    /// The memory of this Mac in GB.
    @ObservationIgnored public var memory = Int((ProcessInfo.processInfo.physicalMemory + 1 << 29) >> 30)
    /// The model has to fit into the memory next to everything else that is open.
    var firstModelWords: String {
        "A good first model. The download is \(BrainChoice.download.size)." + (memory < 16 ? " This Mac has \(memory) GB of memory, and 16 GB is better for it. A model in the cloud needs none." : "")
    }

    public init(store: SettingsStore, probe: PermissionProbe, lister: ModelLister, keys: KeyKeeper, ears: EarsHelper, fetcher: ModelFetcher, programs: ProgramKeeper, jobs: (any JobStore)? = nil, notice: String? = nil,
                mine: [String] = Locale.preferredLanguages, taken: @escaping (HotKey) -> Bool = { _ in false }) {
        self.store = store; self.probe = probe; self.lister = lister; self.programs = programs; self.keys = keys; jobStore = jobs; self.notice = notice; self.taken = taken
        let s = store.value
        step = s.setupDone ? .welcome : s.setupStep
        brain = s.brain; shortcuts = [.listen: s.listenKey, .type: s.typeKey, .stop: s.stopKey]
        self.ears = EarsModel(store: store, helper: ears, keys: keys, mine: mine)
        key = KeyDesk(keys)
        fetch = ModelDesk(fetcher)
        usesCloud = !s.brain.isLocal
        cloud = keys.placed(cloud)
        if usesCloud { brain = keys.placed(brain); store.value.brain = brain }
    }

    public func use(cloud wanted: Bool) {
        guard wanted != usesCloud else { return }
        // The key may have been pasted on the ears page in the meantime.
        if wanted { local = brain; brain = keys.placed(cloud) } else { cloud = brain; brain = local }
        usesCloud = wanted
        typesAddress = false
        list = .loading; live = .unknown
        key.forget()
    }

    /// Ollama comes with a good first choice; another program has its own models.
    public func use(_ p: BrainChoice.LocalProgram) {
        typesAddress = false
        guard brain.program != p else { return }
        brain.address = p.address
        brain.model = p.address == BrainChoice().address ? BrainChoice().model : ""
        addressChanged()
    }

    public func useOpenRouter() { typesAddress = false; setAddress(BrainChoice.cloud.address) }
    public func useOther() { typesAddress = true }
    /// The usual places are known by their names.
    public var showsAddress: Bool { typesAddress || !(brain.isOpenRouter || brain.program != nil) }

    // MARK: the key

    public func setAddress(_ text: String) {
        guard text != brain.address else { return }
        brain.address = text
        addressChanged()
    }

    /// A key belongs to one service, so another address must not get it.
    public func addressChanged() {
        brain.named()
        brain.keyFile = ""; brain.info = nil; brain.liveModel = nil
        list = .loading; live = .unknown
        brain = keys.placed(brain)
        key.forget()
    }

    public func paste(_ text: String?) async {
        guard let b = key.save(text, for: brain) else { return }
        brain = b
        await checkKey()
    }

    public func checkKey() async { await key.check(brain) }

    // MARK: watching live

    /// The model that does the steps, when it sees pictures, and the live ones that some services have.
    public var liveModels: [LiveModel] { LiveModel.offered(at: brain.address, seesPictures: brain.info?.seesPictures != false) }

    /// Nil turns it off.
    public func watch(with id: String?) async {
        brain.liveModel = id
        guard id != nil else { live = .unknown; return }
        live = .checking
        let asked = brain, result: Live
        do { try await lister.tryLive(asked); result = .ready } catch {
            result = .trouble((error as? LocalizedError)?.errorDescription ?? "It could not be tried right now.")
        }
        // Another choice came in between.
        if !Task.isCancelled, brain.liveModel == id, brain.address == asked.address { live = result }
    }

    // MARK: opening and closing

    /// Call before the window is shown: only the list of remembered tasks.
    public func openJobs() {
        // Somebody in the middle of Setup goes on there afterwards.
        let alone = !isOpen || isAsideOnly
        if !isOpen { open() }
        isAsideOnly = alone
        jobNote = nil; asksToForgetAll = false; jobs = jobStore?.all() ?? []
        aside = .jobs
    }

    func forget(_ job: Job) { change { try $0.remove(job.id) } }
    func forgetAllJobs() {
        guard asksToForgetAll else { return asksToForgetAll = true }
        change { try $0.removeAll() }
    }
    private func change(_ f: (any JobStore) throws -> Void) {
        guard let jobStore else { return }
        do { try f(jobStore); jobNote = nil } catch { jobNote = (error as? LocalizedError)?.errorDescription ?? "It could not be removed." }
        jobs = jobStore.all(); asksToForgetAll = false
    }

    func closeAside() {
        if aside == .notice { return aside = .privacy }
        if isAsideOnly { finished() } else { aside = nil }
    }

    /// Call before the window is shown: with a page to go straight to, or with none for the whole Setup.
    public func open(_ page: SetupStep? = nil, why: String? = nil) {
        aside = nil; isAsideOnly = false
        self.why = why
        let done = store.value.setupDone
        if !isOpen {
            isOpen = true
            before = done ? (brain, ears.choice) : nil
            visit = done && page != .welcome ? page : nil
        } else if let page, visit != nil { visit = page == .welcome ? nil : page }
        guard let page else { return }
        if steps.contains(page) { step = page }
    }

    /// The page for an error sentence. A missing key can be the one of the ears.
    public func page(for problem: String) -> SetupStep? {
        let page = SetupStep.fixing(problem)
        return page == .brain && brain.isLocal && [.service, .own].contains(ears.choice.kind) ? .ears : page
    }

    /// Call when the window closes. A half-made choice is taken back.
    public func leave() {
        if let before {
            if brain != before.brain, !brainIsReady { brain = before.brain; usesCloud = !brain.isLocal; list = .loading; key.forget() }
            if ears.choice != before.ears, !ears.isReady { ears.restore(before.ears) }
        }
        before = nil; visit = nil; why = nil; isOpen = false; typesAddress = false
        fetch.seen()
        if store.value.setupDone { step = .welcome }
    }

    private var brainIsReady: Bool {
        guard brain.url != nil, !brain.model.isEmpty, modelIsThere || isComing, brain.limitsMakeSense else { return false }
        return !key.state.isBad && (!brain.needsKey || keys.ending(for: brain) != nil)
    }

    // MARK: steps

    public var quick: Bool { visit != nil }

    /// Everything on this Mac costs nothing; then the money question is left out.
    public var somethingCosts: Bool { !brain.isLocal || ears.choice.costs }

    public var steps: [SetupStep] {
        let all: [SetupStep] = switch visit {
        case nil: SetupStep.allCases
        case .brain, .model: [.brain, .model, .limits]
        case .ears: [.ears, .limits]
        case let only?: [only]
        }
        return all.filter { ($0 != .limits || somethingCosts || visit == .limits) && ($0 != .microphone || ears.choice.kind != .off) }
    }
    public var number: Int { (steps.firstIndex(of: step) ?? 0) + 1 }

    /// The page "Continue" leads to. A visit to one page ends there, but the first time that something costs, the limit is asked for.
    private var following: SetupStep? {
        guard let i = steps.firstIndex(of: step), i + 1 < steps.count else { return nil }
        if quick, step != .brain, before.map({ !$0.brain.isLocal || $0.ears.costs }) ?? true { return nil }
        return steps[i + 1]
    }
    public var isLast: Bool { following == nil }

    public var canContinue: Bool {
        switch step {
        case .ears: ears.isReady
        case .brain: brain.url != nil && (brain.isLocal || key.allows(brain))
        // Nobody has to wait for the first model: it is used as soon as it is here.
        case .model: !brain.model.isEmpty && (modelIsThere || isComing)
        case .limits: brain.limitsMakeSense
        default: true
        }
    }

    /// A model on this Mac counts only when its program says that it has it.
    private var modelIsThere: Bool {
        guard brain.isLocal else { return true }
        guard case .ready(let all) = list else { return false }
        return all.contains { $0.id == brain.model }
    }

    /// The chosen model is the one that is being downloaded.
    var isComing: Bool { fetch.isRunning && isFirstModel }
    private var isFirstModel: Bool { brain.program == BrainChoice.LocalProgram.all[0] && brain.model == BrainChoice().model }

    /// Starts only from a click.
    public func getModel() {
        guard download != nil else { return }
        if !modelIsThere { brain.model = BrainChoice().model }
        startFetch(from: brain)
    }

    public func cancelDownload() { store.value.fetching = false; fetch.stop() }

    /// Goes on with a download that the person started before the app ended, or before Ollama was closed. Call at launch.
    public func resumeDownload() { if store.value.fetching { startFetch(from: BrainChoice()) } }

    /// Call when an app was opened. Ollama needs a moment before it answers.
    public func opened(_ bundleID: String, wait: Duration = .seconds(3)) async {
        guard bundleID == BrainChoice.LocalProgram.all[0].bundleID else { return }
        for _ in 1...5 where store.value.fetching && !fetch.isRunning {
            try? await Task.sleep(for: wait)
            resumeDownload()
            try? await Task.sleep(for: wait)
        }
    }

    private func startFetch(from brain: BrainChoice) {
        store.value.fetching = true
        fetch.start(BrainChoice().model, from: brain) { [weak self] error in
            guard let self else { return }
            // After any other end the person is told, and clicks again.
            if !(error is NotRunning) { store.value.fetching = false }
            if error == nil || error is NotRunning, self.brain.isLocal { await loadModels(quietly: true) }
        }
    }

    /// In place of "not found", for the chosen model.
    public var notHereWords: String? {
        if case .failed = fetch.state, isFirstModel { return "The download of the model stopped. Go on with it in Setup." }
        return comingWords
    }
    public var comingWords: String? {
        guard isComing, case .running(let p) = fetch.state else { return nil }
        return "The model is still downloading, \(p.share.formatted(.percent.precision(.fractionLength(0))))."
    }

    /// The model page then has one main button, which does this.
    public var need: Need? {
        guard step == .model else { return nil }
        if list == .closed, let p = brain.program { return programIsHere ? .open(p) : .get(p) }
        return list == .empty && download != nil && !fetch.isRunning ? .download : nil
    }

    public func meet(_ n: Need) {
        switch n {
        case .get(let p): programs.get(p)
        case .open(let p): programs.open(p)
        case .download: getModel()
        }
    }

    /// The page is about the first model only, because there is no other one to choose.
    var isAboutFirstModel: Bool {
        if need == .download { return true }
        guard brain.program == BrainChoice.LocalProgram.all[0], brain.model == BrainChoice().model else { return false }
        if case .ready(let all) = list { return (fetch.isRunning || fetch.state == .done) && all.allSatisfy { $0.id == BrainChoice().model } }
        return fetch.isRunning
    }

    /// The line that gets a good first model. Nil when the program is not Ollama, did not answer, or has this model.
    var download: String? {
        guard brain.program == BrainChoice.LocalProgram.all[0] else { return nil }
        switch list {
        case .empty: return BrainChoice.download.line
        case .ready(let all): return all.contains { $0.id == BrainChoice().model } ? nil : BrainChoice.download.line
        case .loading, .closed, .failed: return nil
        }
    }

    /// For the last page: "Open Calculator" works without a model, so a good first try does not show that one is missing.
    public var missing: [Missing] {
        var all: [Missing] = []
        if hasLooked {
            for s in steps { if let p = s.permission, !allowed.contains(p) { all.append(.init(step: s, words: SetupStep.here(p.missing), action: s.action)) } }
        }
        if brain.url == nil { all.append(.init(step: .brain, words: "The address of the model is not complete.", action: "Fix it")) }
        else if brain.needsKey, keys.ending(for: brain) == nil { all.append(.init(step: .brain, words: "\(brain.name) needs a key.", action: "Add it")) }
        else if brain.model.isEmpty { all.append(.init(step: .model, words: "No model is chosen yet.", action: "Choose")) }
        else if let comingWords { all.append(.init(step: .model, words: comingWords, action: "Show")) }
        else if brain.isLocal, !modelIsThere {
            switch list {
            case .loading: break
            case .closed:
                let name = brain.program?.name ?? brain.name
                all.append(.init(step: .model, words: programIsHere ? "\(name) is not running." : "\(name) is not on this Mac yet.", action: programIsHere ? "Open it" : "Get it"))
            case .failed(let why): all.append(.init(step: .model, words: why, action: "Fix it"))
            case .empty, .ready: all.append(.init(step: .model, words: "The model is not on this Mac yet.", action: "Get it"))
            }
        }
        return all
    }

    public func next() {
        guard canContinue else { return }
        if let s = following { return go(s) }
        store.value.setupDone = true
        finished()
        if visit == nil { go(.welcome) }
    }

    /// Without a key or a model the rest of Setup can still be done. The last page says what is missing.
    public var canSkip: Bool { !quick && !canContinue && (step == .brain || (step == .model && list != .loading)) }
    public func skip() { if canSkip, let s = following { go(s) } }

    public func back() {
        if let i = steps.firstIndex(of: step), i > 0 { go(steps[i - 1]) }
    }

    /// Saved at every step, because macOS may restart the app after Screen Recording is turned on.
    private func go(_ s: SetupStep) {
        step = s
        if !quick { store.value.setupStep = s }
    }

    /// Something was asked for on the last page. A stop, a failure and a question back are no try that worked.
    public func tried(from old: SessionSnapshot, to new: SessionSnapshot) {
        guard old.startedAt != nil, new.startedAt == nil, new.phase == .idle, new.problem == nil, new.note?.kind != .question else { return }
        if !["", "Stopped"].contains(new.caption) { hasWorked = true }
    }

    public func openLimits() { if steps.contains(.limits) { go(.limits) } }

    // MARK: permissions

    /// Runs until cancelled; the window starts it when it opens and cancels it when it closes.
    public func watchPermissions(every pause: Duration = .seconds(1)) async {
        while !Task.isCancelled {
            let probe = probe
            let now = await Task.detached { Set(Permission.allCases.filter(probe.allowed)) }.value
            if Task.isCancelled { return }
            if now != allowed { allowed = now }
            if !hasLooked { hasLooked = true }
            try? await Task.sleep(for: pause)
        }
    }

    // MARK: models

    /// While the program on this Mac is closed or has no good model, the page notices by itself when that changes.
    public func watchModels(every pause: Duration = .seconds(3)) async {
        if case .failed = list { list = .loading }
        await loadModels(quietly: true)
        while brain.program != nil, download != nil || !hasList, (try? await Task.sleep(for: pause)) != nil { await loadModels(quietly: true) }
    }

    var hasList: Bool { if case .ready = list { true } else { false } }

    /// - Parameter quietly: what is known stays in view until the answer is there.
    public func loadModels(quietly: Bool = false) async {
        if !quietly { list = .loading }
        do {
            let here = brain.isLocal
            // The page says "on this Mac", so what a program passes on to other computers has no place in the list.
            let found = try await lister.models(for: brain).filter { !here || !BrainChoice.isPassedOn($0.id) }
            guard !Task.isCancelled else { return }
            list = found.isEmpty ? .empty : .ready(found)
            if !brain.isLocal, let fresh = found.first(where: { $0.id == brain.model }), fresh != brain.info { brain.info = fresh }
            // The first time, one is chosen already. Later a look around must not end with a paid model.
            if !store.value.setupDone, brain.isOpenRouter, brain.model.isEmpty, let first = found.first(where: \.isQuick) { choose(first) }
            // The chosen model must be somewhere in the list that is shown.
            if search.isEmpty, found.contains(where: { $0.id == brain.model }), !shownModels.contains(where: { $0.id == brain.model }) { show = .all }
            if here { resumeDownload() }
        } catch {
            guard !Task.isCancelled else { return }
            if error is NotRunning, let p = brain.program {
                programIsHere = programs.isHere(p)
                list = .closed
                return
            }
            list = .failed((error as? LocalizedError)?.errorDescription ?? "Could not get the list from \(brain.name).")
        }
    }

    public func choose(_ m: ModelInfo) {
        var b = brain
        b.model = m.id; b.info = b.isLocal ? nil : m
        if !m.seesPictures, b.liveModel == LiveModel.same.id { b.liveModel = nil }
        brain = b
    }

    /// A search looks through all models, whatever is picked above the list.
    public var shownModels: [ModelInfo] {
        guard case .ready(let all) = list else { return [] }
        let words = search.lowercased().split(separator: " ")
        if !words.isEmpty { return all.filter { m in let t = (m.name + " " + m.id).lowercased(); return words.allSatisfy(t.contains) } }
        guard !brain.isLocal else { return all }
        return switch show {
        case .quick: all.filter(\.isQuick)
        case .free: all.filter(\.isFree)
        case .all: all
        }
    }

    // MARK: shortcuts

    public func record(_ slot: Slot?) { recording = slot; keyNote = nil; keysChanged() }

    /// One key press while recording. Esc keeps the old shortcut.
    public func pressed(_ code: UInt16, _ modifiers: Set<HotKey.Modifier>) {
        guard let slot = recording else { return }
        if code == 53, modifiers.isEmpty { record(nil); return }
        guard let k = HotKey(keyCode: code, modifiers: modifiers) else { keyNote = "Add Control, Option or Command to a key."; return }
        guard !k.isNeededElsewhere else {
            let other = HotKey(keyCode: code, modifiers: [.control, .option])
            keyNote = "Other apps need \(k.symbols)." + (other.map { shortcuts.values.contains($0) ? " Choose another one." : " Try \($0.symbols)." } ?? "")
            return
        }
        guard !shortcuts.contains(where: { $0.key != slot && $0.value == k }) else { keyNote = "\(k.symbols) is already used here."; return }
        shortcuts[slot] = k
        switch slot {
        case .listen: store.value.listenKey = k
        case .type: store.value.typeKey = k
        case .stop: store.value.stopKey = k
        }
        recording = nil
        keyNote = taken(k) ? "macOS also uses \(k.symbols). If nothing happens, choose another one." : nil
        keysChanged()
    }
}

private extension ModelInfo {
    /// Sees the screen and answers at once.
    var isQuick: Bool { seesPictures && thinking != .always }
}
