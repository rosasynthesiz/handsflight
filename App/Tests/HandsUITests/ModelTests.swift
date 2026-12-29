import Foundation
import HandsCore
import Testing
@testable import HandsUI

struct FakeProbe: PermissionProbe {
    var yes: @Sendable () -> Set<Permission> = { [] }
    func allowed(_ p: Permission) -> Bool { yes().contains(p) }
    func ask(_ p: Permission) {}
}

struct FakeLister: ModelLister {
    struct Broken: LocalizedError { var errorDescription: String? { "No key in the file." } }
    var names: [String]? = ["b/two", "a/one", "a/two-fast"]
    var infos: [ModelInfo] = []
    func models(for brain: BrainChoice) async throws -> [ModelInfo] {
        guard let names else { throw Broken() }
        return infos.isEmpty ? names.map { ModelInfo(id: $0) } : infos
    }
}

final class FakeKeys: KeyKeeper, @unchecked Sendable {
    /// As without a network.
    struct Offline: LocalizedError, RetryHint { var errorDescription: String? { "There is no internet connection." }; var worthRetry: Bool { true } }
    private let lock = NSLock()
    private var kept: [String: String] = [:]
    var left: Double? = 1
    var refuse = false, offline = false, untold = false
    /// How long the service takes to answer.
    var delay = Duration.zero
    private func host(_ b: BrainChoice) -> String { b.url?.host() ?? "" }
    func save(_ key: String, for b: BrainChoice) throws -> BrainChoice { lock.withLock { kept[host(b)] = key }; return placed(b) }
    func placed(_ b: BrainChoice) -> BrainChoice {
        guard lock.withLock({ kept[host(b)] }) != nil else { return b }
        var b = b; b.keyFile = "own"; b.keyName = host(b)
        return b
    }
    func ending(for b: BrainChoice) -> String? { b.keyFile == "own" ? lock.withLock { kept[b.keyName] }.map { String($0.suffix(4)) } : nil }
    func credit(for b: BrainChoice) async throws -> Double? {
        try? await Task.sleep(for: delay)
        if refuse { throw KeyRefused() }
        if offline { throw Offline() }
        if untold { throw KeyUntold() }
        return left
    }
}

/// Made up, and in two parts, so that nobody takes it for a real one.
let goodKey = "sk-or-" + "v1-0123456789abcdef"

final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func up() { lock.withLock { n += 1 } }
}

// MARK: shortcuts

@Test func shortcutsAreRead() throws {
    let k = try #require(HotKey("control+option+space"))
    #expect(k == .typeDefault)
    #expect(k.keyCode == 49)
    #expect(k.carbonModifiers == 0x1800)
    #expect(k.symbols == "⌃⌥Space")
    #expect(HotKey(" Shift + CMD + k ")?.text == "shift+command+k")
    #expect(HotKey("alt+ctrl+.") == .stopDefault)
    #expect(HotKey(keyCode: 47, modifiers: [.control, .option]) == .stopDefault)
}

@Test(arguments: ["", "space", "shift+a", "control", "control+", "control+a+b", "control+banana", "hyper+a", "return", "esc", "command+esc"])
func badShortcutsAreRefused(_ text: String) { #expect(HotKey(text) == nil) }

@Test func shortcutsSurviveSaving() throws {
    for text in ["control+option+space", "command+shift+f5", "option+left"] {
        let k = try #require(HotKey(text))
        #expect(try JSONDecoder().decode([HotKey].self, from: JSONEncoder().encode([k])) == [k])
    }
}

// MARK: settings

@MainActor @Test func settingsSurviveSavingAndNewFields() {
    let store = scratchStore()
    #expect(store.value == AppSettings())
    store.value.brain.model = "a/one"
    store.value.place = PillPlace(display: "x", dx: 3, up: 40)
    store.value.setupStep = .microphone
    #expect(store.value.brain.model == "a/one")
    #expect(store.value.place?.up == 40)
    let old = SettingsStore.read(Data(#"{"brain":{"model":"kept"},"setupDone":true}"#.utf8))
    #expect(old.brain.model == "kept" && old.setupDone && old.brain.usdPerDay == 1 && old.typeKey == .typeDefault)
    #expect(SettingsStore.read(Data("broken".utf8)) == AppSettings())
    // A value of a later version, or a damaged one, takes only its own setting back.
    let odd = Data(#"{"brain":{"model":"kept"},"setupDone":true,"setupStep":"a later page"}"#.utf8), defaults = MemoryDefaults()
    #expect(SettingsStore.read(odd).brain.model == "kept" && SettingsStore.read(odd).setupDone && SettingsStore.read(odd).setupStep == .welcome)
    defaults.set(odd, forKey: "settings")
    let later = SettingsStore(defaults); later.value.listening = true
    #expect(later.value.brain.model == "kept" && later.value.listening && defaults.data(forKey: "settings.unreadable") == odd)
    later.value.listening = false
    #expect(defaults.data(forKey: "settings.unreadable") == odd)
}

@Test func aKeyNeverTravelsUnencrypted() {
    func url(_ a: String) -> URL? { var b = BrainChoice(); b.address = a; return b.url }
    #expect(url("https://openrouter.ai/api/v1") != nil)
    #expect(url("http://localhost:11434/v1") != nil)
    #expect(url("http://127.0.0.1:1234/v1") != nil)
    for bad in ["http://openrouter.ai/api/v1", "http://localhost.evil.com/v1", "openrouter.ai", "ftp://a.b", "", "https://"] { #expect(url(bad) == nil, "\(bad)") }
}

@Test func privacyFollowsTheChosenBrain() {
    var b = BrainChoice.cloud, e = EarsChoice()
    let cloud = PrivacyFacts(b, e).leaves.joined()
    #expect(cloud.contains("OpenRouter (openrouter.ai)") && cloud.contains("picture") && cloud.contains("80 letters") && cloud.contains("keep nothing"))
    b.privateOnly = false
    #expect(PrivacyFacts(b, e).leaves.joined().contains("may keep it"))
    b.info = ModelInfo(id: "x", seesPictures: false)
    #expect(!PrivacyFacts(b, e).leaves.joined().contains("picture"))
    b.address = "http://localhost:11434/v1"
    #expect(PrivacyFacts(b, e).leaves == ["Nothing. Thinking and listening both happen on this Mac."])
    e.kind = .off
    #expect(PrivacyFacts(b, e).leaves.count == 1 && PrivacyFacts(b, e).stays[0] == "The microphone stays closed.")
}

/// "Simple commands send nothing" was also said when a service turned every sentence into words.
@Test func simpleCommandsSendTheirSoundToAService() {
    let nothing = "Simple commands like “scroll down” send nothing."
    var home = EarsChoice.start(.own)
    home.address = "http://localhost:8000/v1"
    for quiet in [EarsChoice(), .start(.off), home] { #expect(PrivacyFacts(.cloud, quiet).leaves.joined().contains(nothing)) }
    home.address = "http://192.168.1.20:8000/v1"
    for (loud, who) in [(EarsChoice.start(.service), "OpenRouter"), (home, "your own model at 192.168.1.20")] {
        let said = PrivacyFacts(.cloud, loud).leaves.joined(separator: " ")
        #expect(!said.contains("send nothing") && said.contains("only the sound is sent, to \(who)."))
    }
}

/// The gate knows a bank and a private window only by the title, and there is no private list in the app.
@Test func thePrivacyPagePromisesOnlyWhatIsTrue() {
    for brain in [BrainChoice(), .cloud] {
        let never = PrivacyFacts(brain, EarsChoice()).never
        #expect(never.contains { $0.contains("password managers") && $0.contains("cut out") && !$0.contains("bank") })
        #expect(never.contains { $0.contains("banks") && $0.contains("when the window’s title shows it") })
        #expect(!never.joined().contains("private list"))
    }
}

/// Ollama passes models such as "gpt-oss:120b-cloud" on to its own computers.
@Test func aModelThatIsPassedOnLeavesTheMac() {
    var b = BrainChoice()
    b.model = "gpt-oss:120b-cloud"
    let facts = PrivacyFacts(b, EarsChoice()), leaves = facts.leaves.joined(separator: " ")
    #expect(leaves.contains("“gpt-oss:120b-cloud” does not run on this Mac") && leaves.contains("online service of Ollama gets what you said") && !leaves.contains("This Mac ("))
    #expect(facts.never.joined().contains("A picture still shows") && facts.stays.contains("No picture of the screen is saved."))
    #expect(b.shortModel == "gpt-oss:120b-cloud", "the menu does not say “On this Mac”")
    for name in ["gemma4:cloud", "Kimi-K3:Cloud ", "gemma4:31b-cloud"] { b.model = name; #expect(b.isPassedOn, "\(name)") }
    for name in ["gemma4:e4b-it-qat", "cloudy:7b", "nimbus-cloud:latest"] { b.model = name; #expect(!b.isPassedOn, "\(name)") }
    b = .cloud; b.model = "x-cloud"
    #expect(!b.isPassedOn, "a service is named by its address")
}

/// The page once said that all sound is turned into words on this Mac.
@Test func privacyFollowsTheChosenEars() {
    let brain = BrainChoice()
    var e = EarsChoice.start(.service)
    let service = PrivacyFacts(brain, e)
    #expect(service.leaves.count == 1 && service.leaves[0].contains("OpenRouter (openrouter.ai)") && service.leaves[0].contains("only sound with a voice in it"))
    #expect(!service.stays.joined().contains("on this Mac"))
    e = .start(.own); e.address = "http://192.168.1.20:8000/v1"
    #expect(PrivacyFacts(brain, e).leaves[0].contains("192.168.1.20"))
    e.address = "http://localhost:8000/v1"
    #expect(PrivacyFacts(brain, e).leaves[0].hasPrefix("Nothing."))
    #expect(PrivacyFacts(brain, EarsChoice()).stays[0].contains("macOS turns it into words on this Mac"))
}

// MARK: setup

@MainActor @Test func setupAsksOneThingAfterAnother() async {
    let store = scratchStore(), m = setupModel(store, lister: .ollama)
    var seen = [m.step], done = false
    m.finished = { done = true }
    m.next(); seen.append(m.step)
    #expect(!m.canContinue, "macOS has not said yet which languages it knows")
    await m.ears.loadLanguages()
    m.next(); seen.append(m.step)
    #expect(m.brain.isLocal && !m.brain.model.isEmpty, "the free choice is ready to use")
    m.next(); seen.append(m.step)
    await m.loadModels()
    for _ in 0..<4 { m.next(); seen.append(m.step) }
    #expect(seen == [.welcome, .ears, .brain, .model, .accessibility, .screenRecording, .microphone, .inputMonitoring], "nothing costs, so no limits")
    #expect(setupModel(store).step == .inputMonitoring, "a restart comes back to the same page")
    m.next()
    #expect(m.step == .tryIt && m.isLast && !done && !store.value.setupDone)
    m.next()
    #expect(done && store.value.setupDone && m.step == .welcome && setupModel(store).step == .welcome, "the next opening starts at the beginning")
}

@MainActor @Test func aServiceAsksForItsModelAndALimit() {
    let store = scratchStore()
    store.value.setupStep = .brain
    let m = setupModel(store)
    m.use(cloud: true)
    m.brain.address = "http://example.com"
    m.next()
    #expect(m.step == .brain)
    m.brain.address = "https://example.com/v1"
    m.next()
    #expect(m.step == .model && !m.canContinue)
    m.brain.model = "a/one"
    m.next()
    #expect(m.step == .limits)
    m.brain.usdPerTask = 5
    #expect(!m.canContinue)
    m.brain.usdPerTask = 0.05
    m.next()
    #expect(m.step == .accessibility && store.value.brain.model == "a/one" && store.value.brain.usdPerTask == 0.05)
}

@MainActor @Test func switchingBrainsLosesNothing() {
    let m = setupModel()
    m.use(cloud: true)
    m.brain.keyFile = "~/keys/one.env"; m.brain.model = "a/one"
    m.use(cloud: false)
    #expect(m.brain == BrainChoice())
    m.use(cloud: true)
    #expect(m.brain.keyFile == "~/keys/one.env" && m.brain.model == "a/one" && m.brain.name == "OpenRouter")
    m.brain.address = "https://api.example.com/v1"; m.brain.named()
    #expect(m.brain.name == "api.example.com")
}

@MainActor @Test func aLocalModelIsNotAskedAboutMoney() async {
    let store = scratchStore()
    store.value.setupStep = .model
    let m = setupModel(store)
    m.brain.address = "http://localhost:11434/v1"
    m.brain.model = "a/one"
    await m.loadModels()
    m.next()
    #expect(m.step == .accessibility)
    // Only the ears cost something: then just the day counts.
    m.back()
    m.ears.pick(.service)
    m.next()
    #expect(m.step == .limits)
    m.brain.usdPerTask = 0
    #expect(m.canContinue)
    m.brain.usdPerDay = 0
    #expect(!m.canContinue)
}

@MainActor @Test func permissionsAreWatchedOnlyWhileTheWindowIsOpen() async {
    let count = Count()
    let probe = FakeProbe { count.up(); return count.value > 8 ? [.microphone] : [] }
    let m = setupModel(probe: probe)
    let watch = Task { await m.watchPermissions(every: .milliseconds(5)) }
    #expect(await soon { m.allowed == [.microphone] })
    let t = Mono.now
    watch.cancel()
    await watch.value
    #expect(Mono.ms(since: t) < 20)
    let after = count.value
    try? await Task.sleep(for: .milliseconds(40))
    #expect(count.value == after)
}

@MainActor @Test func modelsAreListedAndSearched() async {
    let m = setupModel()
    await m.loadModels()
    m.search = "TWO a/"
    #expect(m.shownModels.map(\.id) == ["a/two-fast"])
    let broken = setupModel(lister: FakeLister(names: nil))
    await broken.loadModels()
    #expect(broken.list == .failed("No key in the file."))
}

@MainActor @Test func shortcutsCanBeChanged() {
    let store = scratchStore()
    let m = setupModel(store, taken: { $0.key == "f5" })
    m.record(.type)
    m.pressed(0, [])
    #expect(m.recording == .type && m.keyNote != nil)
    m.pressed(47, [.control, .option])
    #expect(m.recording == .type, "Stop already uses it")
    m.pressed(96, [.command])
    #expect(m.recording == nil && store.value.typeKey == HotKey("command+f5"))
    #expect(m.keyNote?.contains("macOS") == true)
    m.record(.stop)
    m.pressed(53, [])
    #expect(m.recording == nil && store.value.stopKey == .stopDefault)
}

/// ⌘C as a shortcut stopped copying in every app.
@MainActor @Test func shortcutsOfOtherAppsAreLeftAlone() {
    let store = scratchStore(), m = setupModel(store)
    // C, V, X, A, Z, Q, W, S, Tab, Space, comma, left and delete.
    for code: UInt16 in [8, 9, 7, 0, 6, 12, 13, 1, 48, 49, 43, 123, 51] {
        for mods: Set<HotKey.Modifier> in [[.command], [.command, .shift]] {
            m.record(.type)
            m.pressed(code, mods)
            #expect(m.recording == .type && m.keyNote?.hasPrefix("Other apps need ⇧".dropLast(mods.count == 1 ? 1 : 0)) == true, "\(code)")
        }
    }
    m.pressed(8, [.command])
    #expect(m.keyNote == "Other apps need ⌘C. Try ⌃⌥C.")
    m.pressed(37, [.command])
    #expect(m.keyNote == "Other apps need ⌘L. Choose another one.", "⌃⌥L is taken here")
    // @ on a German keyboard, ą on a Polish one, the end of a program in Terminal, emoji and the lock screen.
    for (code, mods) in [(37, [.option]), (0, [.option]), (8, [.control]), (49, [.control, .command]), (12, [.control, .command])] as [(UInt16, Set<HotKey.Modifier>)] {
        m.pressed(code, mods)
        #expect(m.recording == .type, "\(code)")
    }
    #expect(store.value.typeKey == .typeDefault)
    for (code, mods) in [(8, [.control, .option]), (49, [.option]), (97, [.command]), (40, [.control, .command]), (49, [.control, .option])] as [(UInt16, Set<HotKey.Modifier>)] {
        m.record(.type)
        m.pressed(code, mods)
        #expect(m.recording == nil && store.value.typeKey == HotKey(keyCode: code, modifiers: mods), "\(code)")
    }
}

// MARK: following a session

@MainActor @Test func theVoiceLevelArrivesWithinOneFrame() async {
    let s = FakeSession(), m = PillModel(session: s)
    var sent = 0.0, times: [Double] = [], wrong = 0
    m.changed = {
        times.append(Mono.ms(since: sent))
        if m.meter.value(at: 0) < 0.99 { wrong += 1 }
    }
    for i in 1...60 {
        sent = Mono.now
        s.out.send(.init(phase: .hearing, heard: "\(i)", level: 0.4))
        #expect(await soon { times.count == i })
    }
    times.sort()
    print(String(format: "level: median %.2f ms, slowest %.2f ms", times[30], times[59]))
    #expect(wrong == 0)
    #expect(times[30] < 16.7)
}

@MainActor @Test func theLevelAloneDoesNotRedrawTheWords() {
    let m = PillModel(session: FakeSession())
    var changes = 0
    m.changed = { changes += 1 }
    for i in 0..<20 { m.apply(.init(phase: .hearing, heard: "open", level: Float(i) / 20)) }
    #expect(changes == 1)
}

@MainActor @Test func aResultIsPutAwayAfterItWasRead() async {
    let m = PillModel(session: FakeSession())
    m.readTime = 0.05
    let done = SessionSnapshot(phase: .idle, caption: "Done")
    m.apply(done)
    #expect(m.state.line == "Done" && !m.state.isCompact)
    #expect(await soon { m.state.isCompact })
    m.apply(.init(phase: .hearing, caption: "Done"))
    m.apply(done)
    #expect(m.state.isCompact, "a cough does not bring it back")
    m.apply(.init(phase: .acting, caption: "Opening", startedAt: 1))
    m.apply(done)
    #expect(m.state.line == "Done", "a new task does")
}

@MainActor @Test func aFailedTaskShowsWhyAndTheBrainsQuestionStays() async {
    let m = PillModel(session: FakeSession())
    m.readTime = 0.03
    m.apply(.init(phase: .idle, caption: "Stuck. Stopped.", problem: "Stuck. Stopped."))
    #expect(m.state.mode == .problem && m.state.line == "Stuck. Stopped.")
    #expect(await soon { m.state.isCompact })
    #expect(m.state.mode == .problem, "the mark stays")
    m.apply(.init(phase: .idle, caption: "Which Priya?", note: .init(.question, "Which Priya?")))
    try? await Task.sleep(for: .milliseconds(80))
    #expect(m.state.note?.text == "Which Priya?" && !m.state.isCompact)
}

@MainActor @Test func theMessageAboutALostMicrophoneStaysUntilSoundComesAgain() async {
    let m = PillModel(session: FakeSession())
    m.readTime = 0.03
    var lost = SessionSnapshot(phase: .idle, caption: "No sound from the microphone.", problem: "No sound from the microphone.")
    lost.silent = true
    m.apply(lost)
    try? await Task.sleep(for: .milliseconds(120))
    #expect(m.state.line == "No sound from the microphone." && !m.state.isCompact)
    m.apply(.init(phase: .idle))
    #expect(m.state.mode != .problem)
}

@MainActor @Test func theStopButtonEndsTheTaskFirstAndThenTheListening() {
    let s = FakeSession(), m = PillModel(session: s)
    var silenced = 0, listened = 0
    m.silence = { silenced += 1 }; m.listen = { listened += 1 }
    m.ready = true
    m.apply(.init(phase: .acting, startedAt: 1), now: 10)
    m.stopButton(now: 11)
    #expect(s.stops == 1 && silenced == 0)
    m.apply(.init(phase: .idle, caption: "Stopped"), now: 11.01)
    m.stopButton(now: 11.3)
    #expect(silenced == 0, "the second half of a double click")
    m.stopButton(now: 13)
    #expect(silenced == 1)
    m.apply(.init(phase: .acting, startedAt: 1), now: 20)
    m.apply(.init(phase: .idle, caption: "Done"), now: 21)
    m.stopButton(now: 21.2)
    #expect(silenced == 1, "the task ended just before the press")
    m.apply(.init(), now: 30)
    #expect(m.state.controls == [.grip, .start])
    m.startButton(now: 21.4)
    #expect(listened == 0)
    m.startButton(now: 31)
    #expect(listened == 1)
}

@MainActor @Test func aSpokenStopListeningReachesTheApp() {
    let m = PillModel(session: FakeSession())
    var silenced = 0
    m.silence = { silenced += 1 }
    var s = SessionSnapshot(phase: .idle)
    s.wantsSilence = true
    m.apply(s); m.apply(s)
    #expect(silenced == 1)
}

@MainActor @Test func thePillDoesNotGrowAwayFromThePointer() {
    let m = PillModel(session: FakeSession())
    m.apply(.init(phase: .idle))
    m.hover(.stop)
    m.apply(.init(phase: .acting, caption: "Opening", startedAt: 1))
    #expect(m.state.isCompact && m.state.stopEndsTask)
    m.hover(nil)
    #expect(!m.state.isCompact)
    m.hover(.stop)
    #expect(!m.state.isCompact, "and does not shrink under it")
}

/// After a click on the microphone the pointer rests on the button, and the pill hid every word until it moved.
@MainActor @Test func aClickLetsThePillSpeak() {
    let m = PillModel(session: FakeSession())
    m.ready = true
    m.hover(.start)
    m.startButton(now: 10)
    var opening = SessionSnapshot(phase: .off)
    opening.opening = true
    m.apply(opening)
    #expect(m.state.line.hasPrefix("Speak now") && !m.state.isCompact)
    // The window hands the pointer from the microphone to the Stop button.
    m.hover(.stop)
    m.apply(.init(phase: .idle))
    #expect(m.state.isCompact)
    m.apply(.init(phase: .hearing, heard: "open mail"))
    #expect(m.state.line == "open mail" && !m.state.isCompact)
    m.hover(nil)
    m.apply(.init(phase: .idle)); m.hover(.stop)
    m.apply(.init(phase: .acting, caption: "Opening", startedAt: 1))
    #expect(m.state.isCompact, "a new visit of the pointer holds the button again")
}

/// Listening was started by the shortcut while the pointer rested on the button, and the pill hid every word.
@MainActor @Test func aRestingPointerHidesNoWords() {
    let rest = CGPoint(x: 10, y: 10), m = PillModel(session: FakeSession())
    m.ready = true
    m.hover(.start, at: rest)
    m.apply(.init(phase: .idle))
    m.hover(.stop, at: rest)
    m.apply(.init(phase: .hearing, heard: "open calculator"))
    #expect(!m.state.isCompact && m.state.line == "open calculator")
    // The wide pill has its button elsewhere. When it gets small again, the button comes back under the same pointer.
    m.hover(nil, at: rest)
    m.apply(.init(phase: .idle))
    m.hover(.stop, at: rest)
    m.apply(.init(phase: .acting, caption: "Opening Calculator", startedAt: 1))
    #expect(!m.state.isCompact, "the second request too")
    m.apply(.init(phase: .idle))
    m.hover(nil, at: CGPoint(x: 40, y: 10)); m.hover(.stop, at: CGPoint(x: 12, y: 10))
    m.apply(.init(phase: .acting, caption: "Opening", startedAt: 2))
    #expect(m.state.isCompact, "somebody came to press it")

    // A typed request, and then listening on top of it.
    let n = PillModel(session: FakeSession())
    n.ready = true
    n.hover(.start, at: rest)
    var typed = SessionSnapshot(phase: .acting, caption: "Opening", startedAt: 1)
    typed.deaf = true
    n.apply(typed)
    #expect(!n.state.isCompact)
}

@MainActor @Test func gettingReadyAndProblemsAreNeverHidden() {
    let m = PillModel(session: FakeSession())
    m.ready = true
    m.hover(.start)
    var opening = SessionSnapshot(phase: .off)
    opening.opening = true
    m.apply(opening)
    #expect(!m.state.isCompact, "started by the shortcut while the pointer rests there")
    m.apply(.init(phase: .idle)); m.hover(nil); m.hover(.stop)
    #expect(m.state.isCompact)
    m.apply(.init(phase: .failed, problem: "There is no microphone."))
    #expect(!m.state.isCompact && m.state.line == "There is no microphone.")
}

/// The words stayed hidden for as long as the pointer rested there.
@MainActor @Test func thePointerHoldsThePillOnlyForAMoment() async {
    let m = PillModel(session: FakeSession())
    m.holdTime = 0.1
    m.apply(.init(phase: .idle)); m.hover(.stop)
    try? await Task.sleep(for: .milliseconds(200))
    #expect(m.state.isCompact, "nothing to say yet")
    m.apply(.init(phase: .hearing, heard: "open"))
    #expect(m.state.isCompact, "somebody may be about to press")
    m.apply(.init(phase: .hearing, heard: "open mail"))
    #expect(await soon { !m.state.isCompact && m.state.line == "open mail" })
    m.apply(.init(phase: .idle))
    #expect(m.state.isCompact)
    m.apply(.init(phase: .hearing, heard: "close"))
    #expect(m.state.isCompact, "each time anew")
}

/// A reason was gone after a while and only "!" was left, but a refusal stayed for ever.
@MainActor @Test func everyReasonGetsSmallAndComesBackWhenAsked() async {
    for refused in [false, true] {
        let m = PillModel(session: FakeSession())
        m.ready = true; m.readTime = 0.04; m.pointTime = 0.03
        func say() {
            if refused { m.refuse(Permission.accessibility.missing) } else {
                var s = SessionSnapshot(phase: .idle, problem: Permission.accessibility.missing)
                s.deaf = true
                m.apply(s)
            }
        }
        let isSmall = { m.state.isCompact && m.state.mode == .problem }
        say()
        #expect(m.state.line == "Accessibility is not allowed yet.")
        #expect(await soon { isSmall() })
        #expect(m.state.controls == [.grip, .start])
        m.readAgain()
        #expect(m.state.line == "Accessibility is not allowed yet.", "a click")
        #expect(await soon { isSmall() })
        m.hover(.start)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(isSmall(), "the way to the button moves nothing")
        m.hover(nil); m.hover(.grip)
        #expect(await soon { !m.state.isCompact }, "the pointer rests on it")
        m.hover(nil)
        #expect(await soon { isSmall() })
        if refused { say(); #expect(!m.state.isCompact, "refused once more, so it is said once more") }
    }
}

@MainActor @Test func theButtonDoesNotVanishUnderThePointer() async {
    let m = PillModel(session: FakeSession())
    m.readTime = 0.02
    m.refuse(Permission.accessibility.missing)
    m.hover(.fix)
    try? await Task.sleep(for: .milliseconds(150))
    #expect(m.state.controls.contains(.fix))
    m.hover(nil)
    #expect(await soon { m.state.isCompact })
}

/// A click on play would have landed in the app below.
@MainActor @Test func playDoesNotVanishUnderThePointer() async {
    let m = PillModel(session: FakeSession())
    m.readTime = 0.02
    var s = SessionSnapshot(phase: .idle, caption: "Stopped"); s.canGoOn = true
    m.apply(s)
    m.hover(.resume)
    try? await Task.sleep(for: .milliseconds(150))
    #expect(m.state.controls.contains(.resume))
    m.hover(nil)
    #expect(await soon { m.state.isCompact })
}

@MainActor @Test func aHintAboutTheQuestionReplacesSayYesOrNo() {
    let m = PillModel(session: FakeSession())
    var s = asking(expires: Mono.now + 60)
    s.caption = "Opening Messages"
    m.apply(s)
    #expect(m.state.line == "Say “yes” or click Yes", "the last step is not about the question")
    s.caption = "Please say yes again."
    m.apply(s)
    #expect(m.state.line == "Please say yes again." && m.state.question != nil)
}

@MainActor @Test func nothingFromAnOldSessionIsDrawn() async {
    let old = FakeSession(), new = FakeSession(), m = PillModel(session: old)
    old.out.send(.init(phase: .failed, problem: "old"))
    m.use(new)
    old.out.send(.init(phase: .failed, problem: "old"))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(m.snapshot.phase == .off)
    new.out.send(.init(phase: .idle))
    #expect(await soon { m.snapshot.phase == .idle })
}

@MainActor @Test func theMarkerShowsOncePerPointerStep() {
    let m = PillModel(session: FakeSession())
    var points: [CGPoint] = []
    m.landed = { points.append($0) }
    let p = CGPoint(x: 5, y: 6)
    m.apply(.init(phase: .acting, steps: 1, startedAt: 1, point: p))
    m.apply(.init(phase: .acting, caption: "still going", steps: 1, startedAt: 1, point: p))
    m.apply(.init(phase: .acting, steps: 2, startedAt: 1, point: p))
    m.apply(.init(phase: .acting, steps: 3, startedAt: 1))
    #expect(points == [p, p])
}

@Test func theDemoWalksThroughEveryPhase() {
    var phases: Set<Phase> = [.off]
    for beat in DemoSession.script("open it") {
        switch beat {
        case .show(let s, _): phases.insert(s.phase)
        case .ask: phases.insert(.confirming)
        }
    }
    #expect(phases == [.off, .idle, .hearing, .thinking, .acting, .confirming, .paused, .failed])
}

@Test func theDemoStopsAtOnce() async {
    let d = DemoSession(), seen = Count()
    let reader = Task { for await s in d.snapshots() { if s.phase != .idle { seen.up() } } }
    await d.start()
    try? await Task.sleep(for: .milliseconds(1700))
    d.stopNow()
    try? await Task.sleep(for: .milliseconds(20))
    let n = seen.value
    #expect(n > 0)
    try? await Task.sleep(for: .milliseconds(700))
    #expect(seen.value == n)
    reader.cancel()
}

@Test @MainActor func theGateLearnsTheShortcutsThatThePersonSet() throws {
    let name = "handsflight-shortcuts-" + UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(SettingsStore.shortcuts(in: defaults) == [HotKey.typeDefault, .stopDefault, .listenDefault].map(\.text))
    let store = SettingsStore(defaults)
    store.value.stopKey = try #require(HotKey("control+option+k"))
    #expect(SettingsStore.shortcuts(in: defaults)[1] == "control+option+k")
}
