import Foundation
import HandsCore
import Testing
@testable import HandsUI

private let english = HeardLanguage(id: "en-IN", name: "English (India)", isReady: true)
private let german = HeardLanguage(id: "de-DE", name: "Deutsch (Deutschland)", isReady: false)
private let whisper = SpeechModelInfo(id: "openai/whisper", name: "OpenAI: Whisper", usdPerMinute: 0.006)

@MainActor private func done(_ change: (inout AppSettings) -> Void = { _ in }) -> SettingsStore {
    let s = scratchStore()
    s.value.setupDone = true
    change(&s.value)
    return s
}

@MainActor @Test func thePersonsOwnLanguageIsChosen() async {
    for (mine, expected) in [(["de-AT", "en-IN"], "de-DE"), (["en-US"], "en-IN"), (["ta-IN", "en-IN"], "en-IN"), (["ta-IN"], "")] {
        let m = setupModel(ears: FakeEars([english, german]), mine: mine).ears
        await m.loadLanguages()
        #expect(m.choice.language == expected, "\(mine)")
        #expect((m.unknownLanguage == nil) == (mine[0] != "ta-IN" && !mine[0].hasPrefix("ta")))
    }
}

@MainActor @Test func aLanguageIsDownloadedOnlyAfterAClick() async {
    let helper = FakeEars([english, german]), store = scratchStore()
    store.value.setupStep = .ears
    let m = setupModel(store, ears: helper, mine: ["de-DE"])
    await m.ears.loadLanguages()
    #expect(m.ears.language == german && !m.canContinue && helper.asked.isEmpty)
    helper.fails = true
    await m.ears.getLanguage()
    #expect(m.ears.downloadFailed == "No internet connection." && m.ears.download == nil && !m.canContinue)
    helper.fails = false
    let work = Task { await m.ears.getLanguage() }
    #expect(await soon { m.ears.download == 0.5 })
    #expect(!m.canContinue)
    await work.value
    #expect(m.canContinue && m.ears.download == nil && m.ears.downloadFailed == nil && helper.asked == ["get de-DE", "get de-DE"])
}

@MainActor @Test func switchingEarsLosesNothing() async {
    let store = scratchStore(), m = setupModel(store).ears
    await m.loadLanguages()
    m.pick(.own)
    #expect(!m.isReady)
    m.setAddress("http://10.0.0.5:8000/v1"); m.setModel("tiny")
    #expect(m.isReady && store.value.ears == m.choice)
    m.use(program: true)
    #expect(!m.isReady)
    m.choose(program: URL(filePath: "/bin/cat"))
    #expect(m.isReady && m.choice.program == "/bin/cat")
    m.use(program: false)
    #expect(m.choice.program.isEmpty && m.choice.model == "tiny")
    m.pick(.off)
    #expect(m.isReady)
    m.pick(.own)
    #expect(m.choice.address == "http://10.0.0.5:8000/v1")
    m.pick(.builtIn)
    #expect(m.choice.language == "en-IN" && m.choice.address.isEmpty)
}

@Test func soundTravelsOpenlyOnlyAtHome() {
    func url(_ a: String, _ k: EarsChoice.Kind) -> Bool { var c = EarsChoice.start(k); c.address = a; return c.url != nil }
    for good in ["http://localhost:8000/v1", "http://192.168.1.4:9000", "http://10.1.2.3/v1", "http://172.20.0.2/v1", "http://studio.local:8000/v1", "HTTP://localhost:8000/v1", "http://[::1]:8000/v1", "https://a.example/v1"] {
        #expect(url(good, .own), "\(good)")
    }
    for bad in ["http://example.com/v1", "http://8.8.8.8/v1", "http://192.168.1.4.evil.com", "http://172.32.0.1", "http://010.0.0.1/v1", "http://10.example.com/v1", "ftp://mini.local", "mini:8000", ""] { #expect(!url(bad, .own), "\(bad)") }
    #expect(!url("http://192.168.1.4/v1", .service) && url("https://openrouter.ai/api/v1", .service))
}

@MainActor @Test func oneKeyServesEarsAndBrain() async throws {
    let keys = FakeKeys(), helper = FakeEars()
    helper.speech = [whisper]
    let m = setupModel(keys: keys, ears: helper)
    m.ears.pick(.service)
    #expect(!m.ears.isReady)
    await m.ears.paste("nonsense")
    #expect(m.ears.key.state.isBad && m.ears.choice.keyFile.isEmpty)
    await m.ears.paste(goodKey)
    #expect(m.ears.key.state == .good("Ends in cdef, $1.00 left") && m.ears.models == [whisper] && !m.ears.isReady)
    m.ears.choose(whisper)
    #expect(m.ears.isReady && m.ears.choice.usdPerMinute == 0.006 && m.somethingCosts)
    m.use(cloud: true)
    await m.checkKey()
    #expect(m.key.state == .good("Ends in cdef, $1.00 left"), "not asked for again")

    let other = setupModel(keys: keys, ears: helper)
    other.ears.pick(.service)
    await other.ears.look()
    #expect(other.ears.key.state == .good("Ends in cdef, $1.00 left"), "and the other way round")
    other.ears.setAddress("https://speech.example/v1")
    #expect(other.ears.choice.keyFile.isEmpty && other.ears.key.state == .none, "a key never goes to another service")
}

@MainActor @Test func aRefusedKeyStopsTheEarsPage() async {
    let keys = FakeKeys(), m = setupModel(keys: keys).ears
    keys.refuse = true
    m.pick(.service)
    await m.paste(goodKey)
    m.setModel("openai/whisper")
    #expect(m.key.state.isBad && !m.isReady)
    keys.refuse = false; keys.offline = true
    await m.look()
    #expect(m.isReady)
}

@MainActor @Test func theTestSaysWhatHappened() async {
    let helper = FakeEars(), m = setupModel(ears: helper).ears
    m.pick(.own); m.setAddress("http://localhost:8000/v1")
    await m.tryOut()
    #expect(m.trial == .works)
    helper.fails = true
    await m.tryOut()
    #expect(m.trial == .failed("No internet connection."))
    m.setModel("other")
    #expect(m.trial == .none, "said about another choice")
}

@MainActor @Test func typingOnlyNeedsNoMicrophone() {
    let m = setupModel()
    #expect(m.steps.contains(.microphone))
    m.ears.pick(.off)
    #expect(!m.steps.contains(.microphone))
    #expect(PillState(.init(), ready: true, typesOnly: true).controls == [.grip, .type])
    #expect(MenuState(.init(), typesOnly: true).items == [.type, .jobs, .ears, .model, .setup, .quit])
}

// MARK: the language of a server or a service

@MainActor @Test func everyKindKeepsItsOwnLanguage() async {
    let store = scratchStore(), m = setupModel(store).ears
    await m.loadLanguages()
    for (kind, id) in [(EarsChoice.Kind.own, "ta"), (.service, "pt")] {
        m.pick(kind)
        #expect(m.choice.language.isEmpty, "the model finds out, until the person says it")
        m.choose(id)
        #expect(store.value.ears.kind == kind && store.value.ears.language == id)
    }
    for (kind, id) in [(EarsChoice.Kind.own, "ta"), (.builtIn, "en-IN"), (.service, "pt")] {
        m.pick(kind)
        #expect(m.choice.language == id)
    }
    m.choose("")
    #expect(store.value.ears.language.isEmpty)
}

@MainActor @Test func thePersonsLanguagesComeFirst() {
    let l = setupModel(mine: ["mi-NZ", "en-IN", "zh-Hant-TW", "en-US"]).ears.spoken
    #expect(l.mine.map(\.id) == ["mi", "en", "zh"], "a rare language too, and none twice")
    let others = l.others.map(\.id)
    #expect(others.count > 40 && Set(others).count == others.count && Set(others).isDisjoint(with: ["mi", "en", "zh"]))
    #expect((l.mine + l.others).allSatisfy { $0.name != $0.id && !$0.name.isEmpty }, "names, not codes")
}

// MARK: a server that wants a key

@MainActor @Test func aServerThatAsksGetsAKeyRow() async {
    let helper = FakeEars(), store = scratchStore(), m = setupModel(store, ears: helper).ears
    m.pick(.own); m.setAddress("http://localhost:8000/v1")
    await m.look()
    #expect(!m.showsKey && m.isReady, "most servers at home need none")
    helper.refuses = true
    await m.look()
    #expect(m.wantsKey && m.showsKey && !m.isReady && m.canTry)
    await m.paste("two words")
    #expect(m.key.state.isBad && !m.isReady)
    helper.refuses = false
    await m.paste("sk-1234")
    #expect(m.isReady && !m.wantsKey && m.showsKey && store.value.ears.keyFile == "own")
    m.setAddress("http://localhost:9000/v1")
    #expect(!m.wantsKey, "said about another server")
}

@MainActor @Test func aTestShowsWhetherAKeyIsNeeded() async {
    let helper = FakeEars(), m = setupModel(ears: helper).ears
    m.pick(.own); m.setAddress("http://localhost:8000/v1")
    helper.fails = true; helper.says = "This speech service needs a key. Add it in Setup."
    await m.tryOut()
    #expect(m.showsKey && !m.isReady && m.canTry && m.trial == .failed("This speech service needs a key. Add it."))
    helper.fails = false
    await m.tryOut()
    #expect(!m.showsKey && m.isReady, "only the list of models was closed")
}

@MainActor @Test func aKeyNeverTravelsOpenly() async {
    let helper = FakeEars(), m = setupModel(ears: helper).ears
    m.pick(.own); m.setAddress("http://192.168.1.20:8000/v1")
    helper.refuses = true
    await m.look()
    #expect(m.wantsKey && !m.takesKey && !m.showsKey && !m.isReady)
    m.setAddress("https://mini.local:8000/v1")
    #expect(m.showsKey && m.isReady, "with https the row is there at once")
}

/// An own server on the internet counts toward the daily limit, so the limit must be asked for.
@MainActor @Test func onlyWhatIsAtHomeIsFree() {
    let m = setupModel()
    m.ears.pick(.own)
    for (address, costs) in [("", false), ("http://localhost:8000/v1", false), ("https://mini.local/v1", false), ("https://speech.example.com/v1", true)] {
        m.ears.setAddress(address)
        #expect(m.ears.choice.costs == costs && m.steps.contains(.limits) == costs, "\(address)")
        #expect(m.ears.choice.whatLeaves.hasPrefix("Free.") != costs)
    }
    m.ears.use(program: true)
    #expect(!m.ears.choice.costs)
}

// MARK: an update of the app

@MainActor @Test func aFinishedSetupDoesNotStartAgain() async {
    let fine = done(), m = setupModel(fine)
    #expect(await m.ears.canWork())
    #expect(fine.value.ears.language == "en-IN" && fine.value.setupDone, "the language is filled in without a question")
    #expect(!(await setupModel(done(), ears: FakeEars([german]), mine: ["de-DE"]).ears.canWork()), "it must be downloaded first")
    #expect(!(await setupModel(done(), ears: FakeEars([]), mine: ["ta-IN"]).ears.canWork()))
    #expect(await setupModel(done { $0.ears.kind = .off }).ears.canWork())
    #expect(!(await setupModel(done { $0.ears.kind = .own; $0.ears.program = "/no/such/program" }).ears.canWork()))
}

@MainActor @Test func onlyTheEarsPageOpens() async {
    let store = done(), m = setupModel(store, ears: FakeEars([english, german]), mine: ["ta-IN"])
    var closed = false
    m.finished = { closed = true }
    m.open(.ears, why: "Choose.")
    #expect(m.step == .ears && m.steps == [.ears] && m.why == "Choose." && m.isLast)
    await m.ears.loadLanguages()
    #expect(!m.canContinue)
    m.ears.choose("en-IN")
    m.next()
    #expect(closed && store.value.setupDone && store.value.ears.language == "en-IN")
    m.leave()
    #expect(m.why == nil && m.step == .welcome)
}

@MainActor @Test func halfMadeEarsAreTakenBack() async {
    let store = done(), m = setupModel(store)
    #expect(await m.ears.canWork())
    let old = store.value.ears
    m.open(.ears)
    m.ears.pick(.service)
    #expect(m.steps == [.ears, .limits] && !m.isLast, "the ears cost something for the first time")
    m.leave()
    #expect(store.value.ears == old && m.ears.choice == old)
}

@Test func theMenuNamesTheEars() {
    var e = EarsChoice()
    #expect(e.shortName == "This Mac")
    e.language = "en-IN"
    #expect(e.shortName.hasPrefix("This Mac, "))
    e = .start(.service); e.model = "openai/whisper-large-v3"
    #expect(e.shortName == "whisper-large-v3")
    e.kind = .off
    #expect(e.shortName == "Only typing")
    #expect(SpeechWords.line(whisper) == "Whisper, $0.36 an hour" && SpeechWords.line(.init(id: "x")) == "x")
}
