import AppKit
import HandsCore
import SwiftUI
import Testing
@testable import HandsUI

// MARK: the Try page

/// It said "Listening" whenever the pill was on screen, also when nothing listened.
@Test func theTryPageSaysWhatIsTrue() {
    func now(_ p: Phase, heard: String = "", caption: String = "", problem: String? = nil, deaf: Bool = false, opening: Bool = false) -> TryState {
        var s = SessionSnapshot(phase: p, heard: heard, caption: caption, problem: problem)
        s.deaf = deaf; s.opening = opening
        return TryState(s)
    }
    #expect(now(.off) == .start)
    #expect(now(.idle, deaf: true) == .start, "a session for typing does not listen")
    #expect(now(.off, opening: true) == .opening && now(.idle, opening: true) == .opening)
    #expect(now(.idle, caption: "Listening. Say what to do.") == .listening && now(.hearing) == .listening)
    #expect(now(.acting, heard: "open calculator", caption: "Opening") == .words("open calculator", caption: "Opening"))
    #expect(now(.thinking, deaf: true) == .working("") && now(.acting, caption: "Opening Calculator", deaf: true) == .working("Opening Calculator"), "nobody listens to a typed request")
    #expect(now(.acting, caption: "Opening") == .working("Opening"), "typed while it listens")
    #expect(now(.failed, problem: "There is no microphone.") == .trouble("There is no microphone.", on: false))
    #expect(now(.failed) == .trouble("Something went wrong. Try again.", on: false))
    #expect(now(.idle, heard: "open x", problem: "Stuck.") == .trouble("Stuck.", on: true))
}

/// "Open Calculator" works without a model, so Setup ended well while nothing else could work.
@MainActor @Test func theLastPageSaysWhatIsMissing() async {
    let store = scratchStore(), allowed = Allowed()
    store.value.setupStep = .tryIt
    let m = setupModel(store, probe: allowed.probe, lister: FakeLister(names: []))
    #expect(m.missing.isEmpty, "nobody was asked yet")
    func look() async { let t = Task { await m.watchPermissions(every: .seconds(9)) }; _ = await soon { m.allowed == allowed.now }; t.cancel(); await t.value }
    allowed.now = [.screenRecording, .inputMonitoring]
    await look()
    #expect(m.missing == [.init(step: .accessibility, words: "Accessibility is not allowed yet.", action: "Allow"), .init(step: .microphone, words: "The microphone is not allowed yet.", action: "Allow")])
    m.ears.pick(.off)
    allowed.now = Set(Permission.allCases).subtracting([.microphone])
    await look()
    #expect(m.missing.isEmpty, "typing needs no microphone")
    await m.loadModels()
    #expect(m.missing == [.init(step: .model, words: "The model is not on this Mac yet.", action: "Get it")])
    m.open(m.missing.first?.step)
    #expect(m.step == .model)

    let offline = setupModel(lister: FakeLister(names: nil))
    await offline.loadModels()
    #expect(offline.missing == [.init(step: .model, words: "No key in the file.", action: "Fix it")], "in the words of the error")
    let good = setupModel(lister: .ollama)
    await good.loadModels()
    #expect(good.missing.isEmpty)
    good.use(cloud: true)
    #expect(good.missing.map(\.step) == [.brain])
    good.setAddress("https://models.example/v1")
    #expect(good.missing.map(\.step) == [.model])
}

/// "Finish" stood beside "Start listening", equally strong, before anything had been tried.
@MainActor @Test func setupIsFinishedAfterATryThatWorked() {
    let m = setupModel()
    func now(_ p: Phase, caption: String = "", started: Double? = nil, problem: String? = nil) -> SessionSnapshot {
        SessionSnapshot(phase: p, caption: caption, startedAt: started, problem: problem)
    }
    let working = now(.acting, caption: "Opening Calculator", started: 1)
    var asks = now(.idle, caption: "Which one?")
    asks.note = .init(.question, "Which one?")
    for end in [now(.idle, caption: "Stopped"), now(.idle, caption: "Stuck.", problem: "Stuck."), now(.paused, started: 1), now(.off), asks] {
        m.tried(from: working, to: end)
        #expect(!m.hasWorked, "\(end.phase) \(end.caption)")
    }
    m.tried(from: now(.off), to: now(.idle, caption: "Listening. Say what to do."))
    #expect(!m.hasWorked)
    m.tried(from: working, to: now(.idle, caption: "Done"))
    #expect(m.hasWorked)
}

/// Without a model or a key, Setup ended at that page.
@MainActor @Test func theRestOfSetupCanBeDoneWithoutAModel() async {
    let store = scratchStore()
    store.value.setupStep = .model
    let m = setupModel(store, lister: FakeLister(names: nil))
    #expect(!m.canSkip, "nobody knows yet")
    await m.loadModels()
    m.next()
    #expect(m.step == .model && m.canSkip)
    m.skip()
    #expect(m.step == .accessibility && !m.canSkip && m.missing.map(\.step) == [.model], "the last page says so")
    m.skip()
    #expect(m.step == .accessibility)

    store.value.setupStep = .brain
    let c = setupModel(store)
    c.use(cloud: true)
    #expect(!c.canContinue && c.canSkip)
    c.skip()
    #expect(c.step == .model)

    store.value.setupDone = true
    let visit = setupModel(store, lister: FakeLister(names: []))
    visit.open(.model)
    await visit.loadModels()
    #expect(!visit.canContinue && !visit.canSkip, "the old choice stays when the window is closed")
}

/// Every faint word can be read: at least 4.5 to 1, in both appearances.
@MainActor @Test func faintTextHasEnoughContrast() throws {
    func light(_ c: Color, on back: Color?, _ scheme: ColorScheme) throws -> Double {
        var e = EnvironmentValues()
        e.colorScheme = scheme
        let c = c.resolve(in: e), b = (back ?? .black).resolve(in: e), a = Double(c.opacity)
        func part(_ x: Float, _ y: Float) -> Double { let v = Double(x) * a + Double(y) * (1 - a); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(c.red, b.red) + 0.7152 * part(c.green, b.green) + 0.0722 * part(c.blue, b.blue)
    }
    for scheme in [ColorScheme.light, .dark] { for more in [false, true] {
        let p = Paper(scheme, contrast: more)
        for back in [p.raised, p.ground] { for (name, ink) in [("example", p.example), ("quiet", p.quiet)] {
            let a = try light(ink, on: back, scheme), b = try light(back, on: nil, scheme)
            #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= 4.5, "\(name), \(scheme), more contrast: \(more)")
        } }
    } }
}

/// The Continue button stayed grey after the key was found to be good: nobody told it to look again.
@MainActor @Test func theButtonHearsAboutTheKey() async {
    let store = scratchStore(), keys = FakeKeys()
    store.value.setupStep = .brain
    let m = setupModel(store, keys: keys)
    m.use(cloud: true)
    await m.paste(goodKey)
    m.key.forget()
    let told = Log()
    withObservationTracking { _ = m.canContinue } onChange: { told.add("yes") }
    await m.checkKey()
    #expect(!told.all.isEmpty && m.canContinue)
}

/// The end of the message was cut off, and with it what to do.
@MainActor @Test func aLongKeyMessageIsShownWhole() async {
    let keys = FakeKeys(), desk = KeyDesk(keys)
    func height() -> CGFloat { NSHostingView(rootView: KeyRow(key: desk, service: .cloud) { _ in }.frame(width: 524)).fittingSize.height }
    let short = height()
    keys.refuse = true
    guard let b = desk.save(goodKey, for: .cloud) else { Issue.record("not saved"); return }
    await desk.check(b)
    // "OpenRouter did not accept this key. Copy it again, then press Paste." needs three lines beside the two buttons.
    #expect(height() - short > 1.9 * Type.body.line)
}

// MARK: acknowledgements

@MainActor @Test func theAcknowledgementsNeedTheirText() throws {
    func height(_ notice: String?) throws -> CGFloat {
        let m = setupModel(notice: notice)
        m.aside = .privacy
        // Never shown. A scroll view gets its real size only inside a window.
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: SetupView.size), styleMask: .borderless, backing: .buffered, defer: true)
        w.contentView = NSHostingView(rootView: SetupView(model: m, pill: PillModel(session: FakeSession()), listen: {}, type: {}))
        w.contentView?.layoutSubtreeIfNeeded()
        func scroller(_ v: NSView) -> NSScrollView? { v as? NSScrollView ?? v.subviews.lazy.compactMap(scroller).first }
        return try #require(w.contentView.flatMap(scroller)?.documentView).frame.height
    }
    let without = try height(nil)
    #expect(try height("") == without && height("Made with care.") > without + 30, "without the file there is no line that leads nowhere")

    let m = setupModel(notice: "Made with care.")
    m.showNotice?()
    #expect(m.aside == .notice && setupModel().showNotice == nil)
}

// MARK: shortcuts

@MainActor @Test func doneEndsTheRecording() {
    let m = setupModel()
    var offs: [Bool] = []
    m.keysChanged = { [unowned m] in offs.append(m.recording != nil) }
    m.aside = .shortcuts
    m.record(.type)
    m.aside = nil
    #expect(m.recording == nil && offs == [true, false], "the shortcuts work again")
}

// MARK: from an error to its page

@Test func everyErrorKnowsItsPage() {
    let known: [(String, SetupStep?)] = [
        ("The microphone is not allowed yet. Open Setup from the menu bar.", .microphone),
        ("The screen is not allowed yet. Open Setup from the menu bar.", .screenRecording),
        ("Screen Recording is not allowed yet. Open Setup from the menu bar.", .screenRecording),
        ("Accessibility is not allowed yet. Open Setup from the menu bar.", .accessibility),
        ("Input Monitoring is not allowed yet. Open Setup from the menu bar.", .inputMonitoring),
        ("Input Monitoring permission is missing.", .inputMonitoring),
        ("Accessibility permission is not granted.", .accessibility),
        ("Choose how to listen first. Open Setup from the menu bar.", .ears),
        ("OpenRouter did not accept the key. Open Setup and paste it again.", .brain),
        ("Add your key in Setup first.", .brain),
        ("This server address cannot be used. In Setup, use an https address, or http for a server on this Mac.", .brain),
        ("Today's limit of $1.00 is reached. You can change it in Setup.", .limits),
        ("This model has no known price, so the money limit cannot be checked. Choose another model in Setup.", .model),
        ("No service for this model promises to keep nothing. Choose another model, or turn that off in Setup.", .model),
        ("There is no money left on this key. Add some at the service, or choose a free model in Setup.", .model),
        ("German is not on this Mac yet. Open Setup and download it.", .ears),
        ("The speech service did not accept the key. Check it in Setup.", .ears),
        ("This is not a complete address. Open Setup and enter one such as http://localhost:8080/v1.", .ears),
        ("There is no safe connection to OpenRouter. Check the address in Setup.", .ears),
        ("OpenRouter cannot be reached. Check the internet connection and the address in Setup.", .ears),
        ("No service for this model promises to keep nothing. Choose another model in Setup.", .ears),
        ("This model was not found. Choose another model in Setup.", .model),
        ("This task reached its limit of $0.10. You can change it in Setup.", .limits),
        ("There is no internet connection. Connect and try again.", nil),
        ("Ollama is not running. Open Ollama and try again.", nil),
        ("Stuck. Stopped.", nil),
    ]
    for (words, page) in known { #expect(SetupStep.fixing(words) == page, "\(words)") }
}

@Test func insideSetupNobodyIsSentToSetup() {
    for (words, here) in [
        ("The microphone is not allowed yet. Open Setup from the menu bar.", "The microphone is not allowed yet."),
        ("The speech service cannot use this model. Choose another one in Setup.", "The speech service cannot use this model. Choose another one."),
        ("German is not on this Mac yet. Open Setup and download it.", "German is not on this Mac yet. Download it."),
        ("There is no internet connection. Connect, then try again.", "There is no internet connection. Connect, then try again."),
    ] { #expect(SetupStep.here(words) == here) }
}

@MainActor @Test func aClickOnAProblemOpensItsPage() throws {
    let store = scratchStore(), pill = PillModel(session: FakeSession()), w = PillWindow(model: pill, store: store), m = setupModel(store)
    var opened: [String] = []
    pill.fix = { opened.append($0) }
    let words = "The microphone is not allowed yet. Open Setup from the menu bar."
    pill.apply(.init(phase: .failed, problem: words))
    #expect(pill.state.controls == [.grip, .start, .fix])
    #expect(try #require(w.hits[.fix]?.contentView).accessibilityPerformPress() && opened == [words])
    pill.apply(.init(phase: .failed, problem: "There is no internet connection."))
    #expect(!pill.state.controls.contains(.fix), "Setup cannot help here")

    store.value.setupDone = true
    m.open(m.page(for: words))
    #expect(m.step == .microphone && m.steps == [.microphone] && m.isLast)
    m.leave()
    m.ears.pick(.service)
    #expect(m.page(for: "Add your key in Setup first.") == .ears, "the brain is on this Mac, so it is the other key")
}

@Test func aProblemIsShownWhole() {
    for words in ["No service for this model promises to keep nothing. Choose another model, or turn that off in Setup.",
                  "Today's spending record cannot be read, so nothing was sent. Delete spend.json in the app's folder, then try again."] {
        let s = PillState(.init(phase: .failed, problem: words)), width = PillLayout.wide - PillLayout.row - PillLayout.trailing(s)
        #expect(PillLayout.lines(s) == Type.body.lines(s.line, width: width, .regular) && PillLayout.lines(s) > 1)
        for (i, a) in s.controls.enumerated() { for b in s.controls[(i + 1)...] { #expect(!PillLayout.rect(a, in: s).intersects(PillLayout.rect(b, in: s))) } }
    }
    let talk = PillState(.init(phase: .acting, caption: String(repeating: "Opening the next page ", count: 20), startedAt: 1))
    #expect(PillLayout.lines(talk) == 2)
}

// MARK: a question without a microphone

@MainActor @Test func aClosedMicrophoneIsNotAskedToListen() {
    let q = SessionSnapshot.Question(text: "Send it?", say: "yes, send", expires: Mono.now + 60)
    var s = SessionSnapshot(phase: .confirming, question: q, startedAt: 1)
    #expect(PillState(s).line == "Say “yes, send” or click Yes" && PillState(s).spoken == "Send it? Say “yes, send” or click Yes. No answer means no.")
    s.deaf = true
    #expect(PillState(s).line == "Click Yes or No" && PillState(s).spoken == "Send it? Click Yes or No. No answer means no.")
}

@MainActor @Test func theKeyboardAnswersOnlyWhenThePillHasIt() {
    func ask() -> (FakeSession, PillModel) {
        let s = FakeSession(), m = PillModel(session: s)
        m.apply(asking(expires: Mono.now + 60), now: Mono.now - 1)
        return (s, m)
    }
    let (a, m) = ask()
    #expect(!m.focusedKey(36, isReal: true) && a.answers.isEmpty, "Return went to the app in front")
    m.focusQuestion()
    #expect(m.focused == .no)
    #expect(m.focusedKey(36, isReal: true) && a.answers.map(\.yes) == [false], "Return alone never agrees")
    #expect(m.focused == nil)

    let (b, n) = ask()
    n.focusQuestion(); n.focusedKey(48, isReal: true)
    #expect(n.focused == .yes)
    #expect(!n.focusedKey(36, isReal: false) && b.answers.isEmpty, "a key pressed by a program cannot agree")
    #expect(n.focusedKey(36, isReal: true) && b.answers.map(\.yes) == [true])

    let (c, o) = ask()
    o.focusQuestion(); o.focusedKey(124, isReal: true); o.focusedKey(53, isReal: true)
    #expect(c.answers.map(\.yes) == [false], "Esc is no wherever the ring is")
}
