import AppKit
import HandsCore
import HandsUI
import SwiftUI

private struct Probe: PermissionProbe {
    var yes: Set<Permission>
    func allowed(_ p: Permission) -> Bool { yes.contains(p) }
    func ask(_ p: Permission) {}
}

private struct Said: LocalizedError, RetryHint { var errorDescription: String?; var worthRetry: Bool { true } }

private struct Lister: ModelLister {
    var fails: String?
    var names: [String]?
    var isClosed = false, live: String?
    func tryLive(_ brain: BrainChoice) async throws { if let live { throw Said(errorDescription: live) } }
    func models(for brain: BrainChoice) async throws -> [ModelInfo] {
        if isClosed { throw NotRunning(brain.program?.name ?? "") }
        if let fails { throw Said(errorDescription: fails) }
        if let names { return names.map { ModelInfo(id: $0) } }
        return brain.isLocal ? ["gemma4:e4b-it-qat", "gemma4:12b", "qwen3.5-vl:8b"].map { ModelInfo(id: $0) } : sampleModels
    }
}

private let sampleModels = [
    ModelInfo(id: "deepseek/deepseek-v4.1-flash-1214", name: "DeepSeek: DeepSeek V4.1 Flash 1214", thinking: .canBeOff, usdIn: 0.02, usdOut: 0.1),
    ModelInfo(id: "google/gemma-4-31b-it:free", name: "Google: Gemma 4 31B (free)", thinking: .canBeOff, usdIn: 0, usdOut: 0),
    ModelInfo(id: "anthropic/claude-haiku-5.5", name: "Anthropic: Claude Haiku 5.5", thinking: .canBeOff, usdIn: 0.1, usdOut: 0.5),
    ModelInfo(id: "anthropic/claude-opus-5.6", name: "Anthropic: Claude Opus 5.6", thinking: .always, lowestEffort: "low", usdIn: 5, usdOut: 25),
    ModelInfo(id: "a/words-only", name: "A model for words only", seesPictures: false, usdIn: 0.3, usdOut: 1),
    ModelInfo(id: "openrouter/auto", name: "Auto Router", thinking: .canBeOff),
]

private struct Keys: KeyKeeper {
    enum Answer { case left(Double), refused, offline, untold }
    var end: String?
    var answer = Answer.left(1)
    func save(_ key: String, for brain: BrainChoice) throws -> BrainChoice { brain }
    func placed(_ brain: BrainChoice) -> BrainChoice {
        var b = brain
        if end != nil { b.keyFile = "own" }
        return b
    }
    func ending(for brain: BrainChoice) -> String? { end }
    func credit(for brain: BrainChoice) async throws -> Double? {
        switch answer {
        case .left(let usd): return usd
        case .refused: throw KeyRefused()
        case .untold: throw KeyUntold()
        case .offline: throw Said(errorDescription: "There is no internet connection. Connect and try again.")
        }
    }
}

/// A download that stands still, or has just failed.
private struct Fetcher: ModelFetcher {
    var end: String?, isDone = false
    func fetch(_ model: String, from brain: BrainChoice) -> AsyncThrowingStream<FetchProgress, any Error> {
        AsyncThrowingStream { c in
            c.yield(.init(done: 2_140_000_000, total: 6_100_000_000))
            if isDone { c.finish() }
            if let end { c.finish(throwing: Said(errorDescription: end)) }
        }
    }
}

private struct Programs: ProgramKeeper {
    var here: Bool
    func isHere(_ p: BrainChoice.LocalProgram) -> Bool { here }
    func open(_ p: BrainChoice.LocalProgram) {}
    func get(_ p: BrainChoice.LocalProgram) {}
}

private struct Ears: EarsHelper {
    var known = [HeardLanguage(id: "en-IN", name: "English (India)", isReady: true), HeardLanguage(id: "de-DE", name: "German (Germany)", isReady: true),
                 HeardLanguage(id: "pt-BR", name: "Portuguese (Brazil)", isReady: false)]
    var fails: String?
    func languages() async -> [HeardLanguage] { known }
    func prepare(_ ears: EarsChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        progress(0.42)
        try? await Task.sleep(for: .seconds(60))
    }
    func test(_ ears: EarsChoice) async throws { if let fails { throw Said(errorDescription: fails) } }
    var refuses = false
    func models(for ears: EarsChoice) async throws -> [SpeechModelInfo] {
        if refuses { throw KeyRefused() }
        return ears.kind == .service ? [SpeechModelInfo(id: "openai/whisper-large-v3-turbo", name: "OpenAI: Whisper Large V3 Turbo", usdPerMinute: 0.0007)] : []
    }
}

/// A hosting view in a window that is never ordered in, drawn into a bitmap. Needed for text fields, which ImageRenderer leaves out.
@MainActor func hosted(_ view: some View, size: CGSize, dark: Bool, wait: Double = 0.35, scrolled: CGFloat = 0) -> CGImage? {
    let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
    w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let h = NSHostingView(rootView: view)
    h.frame = CGRect(origin: .zero, size: size)
    w.contentView = h
    h.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: .now + wait)
    if scrolled > 0, let s = scroller(in: h) {
        s.contentView.scroll(to: CGPoint(x: 0, y: min(scrolled, (s.documentView?.frame.height ?? 0) - s.contentView.bounds.height)))
        s.reflectScrolledClipView(s.contentView)
        RunLoop.main.run(until: .now + 0.1)
    }
    let c = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: size.height * 2)
    c.scaleBy(x: 2, y: -2)
    h.layer?.render(in: c)
    return c.makeImage()
}

@MainActor private func scroller(in v: NSView) -> NSScrollView? {
    v as? NSScrollView ?? v.subviews.lazy.compactMap { scroller(in: $0) }.first
}

private let sampleNotice = "HandsFlight is open source under the MIT License. It uses the frameworks that come with macOS.\n\nIt finds the sound of a voice with a small network from another open project:\nhttps://example.org/a-very-long-address-of-a-project-that-has-to-wrap-somewhere/because-it-does-not-fit-in-one-line\n\n"
    + String(repeating: "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files, to deal in the software without restriction. ", count: 8)

@MainActor private func setup(_ change: (inout AppSettings) -> Void, allowed: Set<Permission> = [], aside: SetupModel.Aside? = nil,
                              snapshot: SessionSnapshot = .init(), keys: Keys = Keys(end: "1a2b"), lister: Lister = Lister(), ears: Ears = Ears(), fetcher: Fetcher = Fetcher(), hasProgram: Bool = true,
                              mine: String = "en-IN", notice: String? = sampleNotice, jobs: Shelf? = nil, then: @escaping (SetupModel) -> Void = { _ in }) -> some View {
    let defaults = UserDefaults(suiteName: "io.github.handsflight.HandsFlight.previews")!
    defaults.removePersistentDomain(forName: "io.github.handsflight.HandsFlight.previews")
    defer { defaults.removePersistentDomain(forName: "io.github.handsflight.HandsFlight.previews") }
    let store = SettingsStore(defaults)
    change(&store.value)
    let model = SetupModel(store: store, probe: Probe(yes: allowed), lister: lister, keys: keys, ears: ears, fetcher: fetcher, programs: Programs(here: hasProgram), jobs: jobs, notice: notice, mine: [mine])
    model.aside = aside
    if jobs != nil { model.openJobs() }
    then(model)
    let pill = PillModel(session: DemoSession())
    pill.apply(snapshot)
    return SetupView(model: model, pill: pill, listen: {}, type: {})
        .task { await model.watchPermissions() }
        .environment(\.previewBackdrop, AnyView(Color(white: 0.9)))
}

/// Remembered tasks to look at.
private final class Shelf: JobStore {
    private let jobs: [Job]
    init(_ jobs: [(words: String, app: String, runs: Int)]) {
        self.jobs = jobs.map { var j = Job(words: $0.words, appName: $0.app, bundleID: "", steps: []); j.runs = $0.runs; j.isOff = $0.app == "Finder"; return j }
    }
    func all() -> [Job] { jobs }
    func add(_ job: Job) {}
    func remove(_ id: UUID) {}
    func removeAll() {}
    func ran(_ id: UUID, well: Bool) {}
}

@MainActor func setupSheets() {
    func pair(_ name: String, wait: Double = 0.6, scrolled: CGFloat = 0, _ view: @escaping () -> some View) {
        run("setup-" + name) {
            let pics = [false, true].compactMap { hosted(view(), size: SetupView.size, dark: $0, wait: wait, scrolled: scrolled) }
            return draw(HStack(spacing: 0) { ForEach(pics.indices, id: \.self) { Image(decorative: pics[$0], scale: 2) } })
        }
    }
    func ears(_ kind: EarsChoice.Kind, _ change: @escaping (inout EarsChoice) -> Void = { _ in }) -> (inout AppSettings) -> Void {
        { $0.setupStep = .ears; $0.ears = .start(kind); change(&$0.ears) }
    }
    func opening(_ p: Phase) -> SessionSnapshot { var s = SessionSnapshot(phase: p); s.opening = true; return s }
    let all = Set(Permission.allCases)
    var typed = SessionSnapshot(phase: .acting, caption: "Opening Calculator", startedAt: 1)
    typed.deaf = true
    let cloud: (inout AppSettings) -> Void = { $0.setupStep = .brain; $0.brain = .cloud }

    pair("01-welcome") { setup { _ in } }

    pair("02-ears") { setup(ears(.builtIn)) }
    pair("02-ears-download") { setup(ears(.builtIn) { $0.language = "pt-BR" }) }
    pair("02-ears-downloading") { setup(ears(.builtIn) { $0.language = "pt-BR" }) { m in Task { await m.ears.loadLanguages(); await m.ears.getLanguage() } } }
    pair("02-ears-unknown") { setup(ears(.builtIn), mine: "ta-IN") }
    pair("02-ears-update") { setup({ $0.setupDone = true }, mine: "ta-IN") { $0.open(.ears, why: "Choose how HandsFlight should hear you, then it is ready again.") } }
    pair("02-ears-own") { setup(ears(.own)) }
    pair("02-ears-own-typed") { setup(ears(.own) { $0.address = "http://localhost:8080/v1" }, keys: Keys(end: nil)) }
    pair("02-ears-own-failed") {
        setup(ears(.own) { $0.address = "http://192.168.100.200:8000/v1"; $0.model = "a-speech-model-with-a-very-long-name-large-v3-turbo-int8"; $0.language = "ta" },
              keys: Keys(end: nil), ears: Ears(fails: "No speech server answers at 192.168.100.200:8000. Start it, and allow HandsFlight in System Settings, Privacy & Security, Local Network.")) { m in Task { await m.ears.tryOut() } }
    }
    pair("02-ears-own-asks", wait: 0.8) { setup(ears(.own) { $0.address = "http://localhost:8000/v1" }, keys: Keys(end: nil), ears: Ears(refuses: true)) }
    pair("02-ears-own-asks-openly") {
        setup(ears(.own) { $0.address = "http://192.168.1.20:8000/v1" }, keys: Keys(end: nil),
              ears: Ears(fails: "This speech service needs a key. Add it in Setup.")) { m in Task { await m.ears.tryOut() } }
    }
    pair("02-ears-own-https", wait: 0.8) { setup(ears(.own) { $0.address = "https://speech.example.com/v1" }, keys: Keys(end: nil)) }
    pair("02-ears-own-key", wait: 0.8) { setup(ears(.own) { $0.address = "https://speech.example.com/v1"; $0.model = "large-v3"; $0.keyFile = "own"; $0.language = "nb" }, keys: Keys(end: "1a2b", answer: .offline)) }
    pair("02-ears-no-program") { setup(ears(.own)) { $0.ears.use(program: true) } }
    pair("02-ears-program") { setup(ears(.own) { $0.program = "/bin/cat" }) }
    pair("02-ears-service") { setup(ears(.service), keys: Keys(end: nil)) }
    pair("02-ears-service-ready") { setup(ears(.service) { $0.keyFile = "own"; $0.model = "openai/whisper-large-v3-turbo" }) { m in Task { await m.ears.tryOut() } } }
    pair("02-ears-service-language", wait: 0.8) { setup(ears(.service) { $0.keyFile = "own"; $0.model = "openai/whisper-large-v3-turbo"; $0.usdPerMinute = 0.0007; $0.language = "hi" }) }
    pair("02-ears-service-no-model", wait: 0.8) { setup(ears(.service) { $0.keyFile = "own" }) }
    pair("02-ears-service-key", wait: 0.8) { setup(ears(.service) { $0.keyFile = "own"; $0.model = "openai/whisper-large-v3-turbo" }, keys: Keys(end: "1a2b", answer: .refused)) }
    pair("02-ears-service-offline", wait: 0.8) { setup(ears(.service) { $0.keyFile = "own"; $0.model = "openai/whisper-large-v3-turbo" }, keys: Keys(end: "1a2b", answer: .offline)) }
    pair("02-ears-typing") { setup(ears(.off)) }

    pair("03-brain") { setup { $0.setupStep = .brain } }
    pair("03-brain-other") { setup({ $0.setupStep = .brain }) { $0.useOther() } }
    pair("03-brain-cloud") { setup(cloud) }
    pair("03-brain-no-key") { setup(cloud, keys: Keys(end: nil)) }
    pair("03-brain-wrong-key") { setup(cloud, keys: Keys(end: "1a2b", answer: .refused)) }
    pair("03-brain-untold", wait: 0.9) { setup({ $0.setupStep = .brain; $0.brain = .cloud; $0.brain.address = "https://api.example.com/v1" }, keys: Keys(end: "1a2b", answer: .untold)) }
    pair("03-brain-offline") { setup(cloud, keys: Keys(end: "1a2b", answer: .offline)) }

    pair("04-model") { setup { $0.setupStep = .model; $0.brain = .cloud; $0.brain.model = "deepseek/deepseek-v4.1-flash-1214" } }
    pair("04-model-live") { setup({ $0.setupStep = .model; $0.brain = .cloud; $0.brain.model = "deepseek/deepseek-v4.1-flash-1214" }) { m in Task { await m.watch(with: m.liveModels[1].id) } } }
    pair("04-model-live-same") { setup({ $0.setupStep = .model; $0.brain = .cloud; $0.brain.model = "deepseek/deepseek-v4.1-flash-1214" }) { m in Task { await m.watch(with: LiveModel.same.id) } } }
    pair("04-model-live-google") {
        setup({ $0.setupStep = .model; $0.brain = .cloud; $0.brain.address = "https://generativelanguage.googleapis.com/v1beta/openai"; $0.brain.model = "gemini-3.8-flash" }) { m in Task { await m.watch(with: m.liveModels[1].id) } }
    }
    pair("04-model-mac-live") { setup({ $0.setupStep = .model }) { m in Task { await m.watch(with: LiveModel.same.id) } } }
    pair("04-model-live-trouble") {
        setup({ $0.setupStep = .model; $0.brain = .cloud; $0.brain.model = "deepseek/deepseek-v4.1-flash-1214" },
              lister: Lister(live: "OpenRouter did not open this live model. The limit of the key may be too low: leave at least $1 on it.")) { m in Task { await m.watch(with: m.liveModels[2].id) } }
    }
    pair("04-model-all") { setup({ $0.setupStep = .model; $0.brain = .cloud; $0.brain.model = "anthropic/claude-opus-5.6" }) { $0.show = .all } }
    pair("04-model-free") { setup({ $0.setupDone = true; $0.brain = .cloud; $0.brain.model = "google/gemma-4-31b-it:free" }) { $0.open(.model) } }
    pair("04-model-mac") { setup { $0.setupStep = .model } }
    pair("04-model-no-ollama") { setup({ $0.setupStep = .model }, lister: Lister(isClosed: true), hasProgram: false) }
    pair("04-model-closed-ollama") { setup({ $0.setupStep = .model }, lister: Lister(isClosed: true)) }
    pair("04-model-no-lm-studio") { setup({ $0.setupStep = .model; $0.brain.address = BrainChoice.LocalProgram.all[1].address }, lister: Lister(isClosed: true), hasProgram: false) }

    pair("04-model-empty") { setup({ $0.setupStep = .model }, lister: Lister(names: [])) }
    pair("04-model-small-mac") { setup({ $0.setupStep = .model }, lister: Lister(names: [])) { $0.memory = 8 } }
    pair("04-model-other") { setup({ $0.setupStep = .model }, lister: Lister(names: ["qwen3.5-vl:8b", "llama4:scout", "gpt-oss:120b-cloud"])) }
    let getting: (SetupModel) -> Void = { m in Task { await m.loadModels(); m.getModel() } }
    pair("04-model-downloading") { setup({ $0.setupStep = .model }, lister: Lister(names: []), then: getting) }
    // Nothing comes, so the page starts to wait.
    pair("04-model-download-waits", wait: 4.8) { setup({ $0.setupStep = .model }, lister: Lister(names: []), then: getting) }
    pair("04-model-here", wait: 0.8) {
        setup({ $0.setupStep = .model; $0.fetching = true }, lister: Lister(names: [BrainChoice().model]), fetcher: Fetcher(isDone: true)) { $0.resumeDownload() }
    }
    pair("04-model-download-failed") {
        setup({ $0.setupStep = .model }, lister: Lister(names: []),
              fetcher: Fetcher(end: "The download stopped. Check the internet connection, then press Download. It goes on where it was."), then: getting)
    }
    pair("04-model-other-downloading") { setup({ $0.setupStep = .model }, lister: Lister(names: ["qwen3.5-vl:8b", "llama4:scout"]), then: getting) }
    pair("04-model-passed-on") { setup({ $0.setupStep = .model; $0.brain.model = "gpt-oss:120b-cloud" }) }
    pair("04-model-unreadable") { setup({ $0.setupStep = .model }, lister: Lister(fails: "The list of models from Ollama could not be read. Look for an update of Ollama, then try again.")) }

    pair("05-limits") { setup { $0.setupStep = .limits; $0.brain = .cloud } }
    pair("05-limits-ears") { setup { $0.setupStep = .limits; $0.ears = .start(.service) } }

    pair("06-accessibility") { setup { $0.setupStep = .accessibility } }
    pair("07-screen-allowed") { setup({ $0.setupStep = .screenRecording }, allowed: [.accessibility, .screenRecording]) }
    pair("08-microphone") { setup { $0.setupStep = .microphone } }
    pair("08-microphone-service") { setup { $0.setupStep = .microphone; $0.ears = .start(.service) } }
    pair("09-input") { setup { $0.setupStep = .inputMonitoring } }

    pair("10-try") { setup({ $0.setupStep = .tryIt }, allowed: all) }
    pair("10-try-missing") { setup({ $0.setupStep = .tryIt }, lister: Lister(names: [])) }
    pair("10-try-one-missing") { setup({ $0.setupStep = .tryIt }, allowed: all.subtracting([.accessibility])) }
    pair("10-try-no-model") { setup({ $0.setupStep = .tryIt }, allowed: all, lister: Lister(isClosed: true)) }
    pair("10-try-downloading") { setup({ $0.setupStep = .tryIt }, allowed: all, lister: Lister(names: []), then: getting) }
    pair("10-try-needs-model") {
        setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: .init(phase: .idle, problem: "The model is still downloading, 33%."), lister: Lister(names: []), then: getting)
    }
    pair("10-try-worked") {
        setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: .init(phase: .idle, heard: "Open Calculator", caption: "Done")) {
            $0.tried(from: .init(phase: .acting, startedAt: 1), to: .init(phase: .idle, caption: "Done"))
        }
    }
    pair("10-try-typed") { setup({ $0.setupStep = .tryIt; $0.ears = .start(.off) }, allowed: all, snapshot: typed) }
    pair("10-try-opening") { setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: opening(.idle)) }
    pair("10-try-listening") { setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: .init(phase: .idle, caption: "Listening. Say what to do.")) }
    pair("10-try-heard") { setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: .init(phase: .acting, heard: "கால்குலேட்டரைத் திற", caption: "Opening Calculator", startedAt: 1)) }
    pair("10-try-problem") { setup({ $0.setupStep = .tryIt }, allowed: all, snapshot: .init(phase: .failed, problem: "The microphone is not allowed yet. Open Setup from the menu bar.")) }
    pair("10-try-typing") { setup({ $0.setupStep = .tryIt; $0.ears = .start(.off) }, allowed: all) }

    pair("privacy") { setup({ _ in }, aside: .privacy) }
    pair("privacy-cloud") { setup({ $0.brain = .cloud; $0.ears = .start(.service) }, aside: .privacy) }
    pair("privacy-cloud-2", scrolled: 290) { setup({ $0.brain = .cloud; $0.ears = .start(.service) }, aside: .privacy) }
    pair("privacy-cloud-3", scrolled: 9000) { setup({ $0.brain = .cloud; $0.ears = .start(.service) }, aside: .privacy) }
    pair("privacy-notice") { setup({ _ in }, aside: .notice) }
    // Fixed sizes: the text size of macOS must change nothing here.
    pair("largest-text") { setup(ears(.own) { $0.address = "http://192.168.1.20:8000/v1"; $0.model = "large-v3" }, keys: Keys(end: nil)).environment(\.dynamicTypeSize, .accessibility5) }
    pair("privacy-passed-on") { setup({ $0.brain.model = "gpt-oss:120b-cloud" }, aside: .privacy) }
    pair("privacy-passed-on-2", scrolled: 330) { setup({ $0.brain.model = "gpt-oss:120b-cloud" }, aside: .privacy) }
    pair("shortcuts-refused") { setup({ _ in }, aside: .shortcuts) { $0.record(.type); $0.pressed(8, [.command]) } }
    pair("08-tasks") { setup({ $0.setupDone = true }, jobs: Shelf([("open my notes and start a new note", "Notes", 12), ("show me the displays settings", "System Settings", 1), ("sort this folder by date", "Finder", 3)])) }
    pair("08-tasks-none") { setup({ $0.setupDone = true }, jobs: Shelf([])) }
    pair("shortcuts") { setup({ _ in }, aside: .shortcuts) }
    // A model may have written its settings after its picture was taken.
    UserDefaults.standard.removePersistentDomain(forName: "io.github.handsflight.HandsFlight.previews")
}
