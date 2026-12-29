import AppKit
import Foundation
import HandsCore
import HandsJoin
import SwiftUI
import Testing
@testable import HandsUI

private let quick = ModelInfo(id: "a/quick", name: "Maker: Quick One", thinking: .canBeOff, usdIn: 0.1, usdOut: 0.5)
private let slow = ModelInfo(id: "b/slow", name: "Slow", thinking: .always, usdIn: 5, usdOut: 25)
private let blind = ModelInfo(id: "c/blind:free", name: "Blind", seesPictures: false, usdIn: 0, usdOut: 0)

@MainActor private func model(_ keys: FakeKeys = FakeKeys(), store: SettingsStore? = nil) -> SetupModel {
    setupModel(store, lister: FakeLister(infos: [quick, slow, blind]), keys: keys)
}

@MainActor @Test func aPastedKeyIsSavedAndChecked() async {
    let store = scratchStore(), m = model(store: store)
    store.value.setupStep = .brain
    m.use(cloud: true)
    for bad in [nil, "", "hello", "sk-or-", "sk-proj-0123456789abcdef", goodKey + " x", goodKey + "\nB=1"] {
        await m.paste(bad)
        #expect(m.key.state.isBad && m.brain.keyFile.isEmpty, "\(bad ?? "nothing")")
    }
    await m.paste("  \(goodKey)\n")
    #expect(!m.key.state.isBad && m.key.state.line == "Ends in cdef, $1.00 left" && m.brain.keyFile == "own")
    let saved = String(decoding: (try? JSONEncoder().encode(store.value)) ?? Data(), as: UTF8.self)
    #expect(!saved.contains("0123456789"), "the settings never hold the key")
}

@MainActor @Test func aRefusedKeySaysSo() async {
    let keys = FakeKeys(), store = scratchStore()
    store.value.setupStep = .brain
    let m = model(keys, store: store)
    keys.refuse = true
    m.use(cloud: true)
    await m.paste(goodKey)
    #expect(m.key.state.isBad && m.key.state.line.hasPrefix("OpenRouter did not accept this key.") && !m.canContinue)
    keys.refuse = false; keys.left = nil
    await m.checkKey()
    #expect(!m.key.state.isBad && m.key.state.line == "Ends in cdef" && m.canContinue)
}

/// A key counted as good before the service had answered.
@MainActor @Test func continueWaitsForTheKey() async {
    let keys = FakeKeys(), store = scratchStore()
    store.value.setupStep = .brain
    let m = model(keys, store: store)
    m.use(cloud: true)
    keys.delay = .milliseconds(60)
    let paste = Task { await m.paste(goodKey) }
    #expect(await soon { m.key.state == .checking("Ends in cdef. Checking it.") })
    #expect(!m.canContinue)
    await paste.value
    #expect(m.canContinue)
}

@MainActor @Test func noNetworkIsNotAWrongKey() async {
    let keys = FakeKeys(), store = scratchStore()
    store.value.setupStep = .brain
    let m = model(keys, store: store)
    keys.offline = true
    m.use(cloud: true)
    await m.paste(goodKey)
    #expect(m.key.state == .unsure("Ends in cdef. There is no internet connection."))
    #expect(m.canContinue, "the key may be fine")
}

@MainActor @Test func aKeyNeverGoesToAnotherService() async {
    let m = model()
    m.use(cloud: true)
    await m.paste(goodKey)
    m.brain.address = "https://api.example.com/v1"; m.addressChanged()
    #expect(m.brain.keyFile.isEmpty && m.key.state.line.isEmpty && m.brain.name == "api.example.com")
    m.brain.address = "https://openrouter.ai/api/v1"; m.addressChanged()
    #expect(m.brain.keyFile == "own")
}

@MainActor @Test func aSavedKeyIsFoundAtLaunch() async throws {
    let keys = FakeKeys(), store = scratchStore()
    _ = try keys.save(goodKey, for: .cloud)
    store.value.brain = .cloud
    store.value.brain.keyFile = "~/old/place.env"
    store.value.setupStep = .brain
    let m = model(keys, store: store)
    #expect(m.brain.keyFile == "own" && store.value.brain.keyFile == "own")
    await m.checkKey()
    #expect(m.canContinue)
    #expect(!model(FakeKeys(), store: scratchStore()).usesCloud)
}

@MainActor @Test func openRouterNeedsAKey() async {
    let store = scratchStore()
    store.value.setupStep = .brain
    let m = model(store: store)
    m.use(cloud: true)
    #expect(!m.canContinue)
    await m.paste(goodKey)
    #expect(m.canContinue)
}

@MainActor @Test func theListShowsWhatFits() async {
    let m = model()
    m.use(cloud: true)
    await m.loadModels()
    #expect(m.shownModels == [quick])
    m.show = .free
    #expect(m.shownModels == [blind])
    m.show = .all
    #expect(m.shownModels.count == 3)
    m.show = .quick; m.search = "SLOW"
    #expect(m.shownModels == [slow], "a search looks through everything")
    m.choose(slow)
    #expect(m.brain.model == "b/slow" && m.brain.info == slow && m.brain.shortModel == "Slow")
    #expect(ModelWords.name(quick) == "Quick One" && ModelWords.price(quick) == "$0.04" && ModelWords.price(blind) == "Free")
    #expect(ModelWords.price(ModelInfo(id: "x")) == "Varies" && ModelWords.extra(slow) == "slower" && ModelWords.extra(blind) == "no pictures")
    #expect(ModelWords.chosen(m.brain).contains("slower"))
    m.choose(blind)
    #expect(m.brain.privateOnly && ModelWords.chosen(m.brain).contains("switch above off"))
    m.brain.privateOnly = false
    #expect(ModelWords.chosen(m.brain).contains("may keep"))
}

@MainActor @Test func newPricesReplaceOldOnes() async {
    let m = model()
    m.use(cloud: true)
    var old = quick
    old.usdIn = 9
    m.choose(old)
    await m.loadModels()
    #expect(m.brain.info == quick && m.show == .quick)
    m.choose(slow)
    await m.loadModels()
    #expect(m.show == .all && m.shownModels.contains(slow), "the chosen model is in sight")
}

@MainActor @Test func theMenuChangesOnlyTheModel() async {
    let keys = FakeKeys(), store = scratchStore(), m = model(keys, store: store)
    m.open(.model)
    #expect(!m.quick, "setup comes first")
    m.leave()
    store.value.setupDone = true
    var done = false
    m.finished = { done = true }
    m.open(.model)
    #expect(m.quick && m.step == .model && m.isLast)
    m.back()
    #expect(m.step == .brain && m.number == 1)
    m.use(cloud: true)
    await m.paste(goodKey)
    m.next()
    #expect(m.step == .model && !m.canContinue)
    m.choose(quick)
    m.next()
    #expect(m.step == .limits && !done, "it costs something for the first time")
    m.next()
    #expect(done && store.value.brain.model == "a/quick" && store.value.setupStep == .welcome)
    m.leave()
    #expect(!m.quick && m.step == .welcome && m.brain.model == "a/quick")
    m.open(.model)
    #expect(m.isLast, "the limit is known now")
    m.openLimits()
    #expect(m.step == .limits)
}

@MainActor @Test func aHalfMadeChoiceIsTakenBack() async {
    let store = scratchStore()
    store.value.setupDone = true
    let m = model(store: store), old = m.brain
    // Also when the whole Setup was opened again.
    for page in [SetupStep.model, nil] {
        m.open(page)
        m.use(cloud: true)
        m.leave()
        #expect(m.brain == old && !m.usesCloud && store.value.brain == old)
    }
}

@MainActor @Test func ollamaAndLMStudioAreOneClickAway() async {
    let store = scratchStore()
    store.value.setupStep = .model
    let m = model(store: store)
    #expect(m.brain.program?.name == "Ollama")
    m.use(BrainChoice.LocalProgram.all[1])
    #expect(m.brain.program?.name == "LM Studio" && m.brain.url != nil && m.brain.model.isEmpty && !m.canContinue)
    m.use(BrainChoice.LocalProgram.all[0])
    #expect(m.brain == BrainChoice() && !m.canContinue, "Ollama has not answered yet")
    await m.loadModels()
    #expect(!m.canContinue, "Ollama answered, and does not have this model")
    m.choose(quick)
    #expect(m.canContinue)
}

/// With an empty Ollama the page went on, with a model that was not there.
@MainActor @Test func anEmptyOllamaGetsTheLineToCopy() async {
    let store = scratchStore()
    store.value.setupStep = .model
    let empty = setupModel(store, lister: FakeLister(names: []))
    #expect(empty.download == nil)
    await empty.loadModels()
    #expect(empty.list == .empty && !empty.canContinue && empty.download == "ollama pull gemma4:e4b-it-qat")
    #expect(HandsConfig.starter.brain?.model == BrainChoice().model && HandsConfig.starter.brain?.baseURL == BrainChoice().address, "the same first model everywhere")

    let other = setupModel(store, lister: FakeLister(names: ["qwen3.5-vl:8b"]))
    await other.loadModels()
    #expect(!other.canContinue && other.download != nil, "another model is there, but not the chosen one")
    other.choose(ModelInfo(id: "qwen3.5-vl:8b"))
    #expect(other.canContinue)

    let silent = setupModel(store, lister: FakeLister(names: nil))
    await silent.loadModels()
    #expect(silent.list == .failed("No key in the file.") && !silent.canContinue && silent.download == nil)

    let ready = setupModel(store, lister: .ollama)
    await ready.loadModels()
    #expect(ready.canContinue && ready.download == nil)
    ready.use(BrainChoice.LocalProgram.all[1])
    #expect(ready.list == .loading && ready.download == nil, "the list belonged to another program")
}

@MainActor @Test func thePageNoticesTheNewModel() async {
    final class Slow: ModelLister, @unchecked Sendable {
        let asked = Count()
        func models(for brain: BrainChoice) async throws -> [ModelInfo] { asked.up(); return asked.value > 3 ? [ModelInfo(id: BrainChoice().model)] : [] }
    }
    let store = scratchStore(), slow = Slow()
    store.value.setupStep = .model
    let m = SetupModel(store: store, probe: FakeProbe(), lister: slow, keys: FakeKeys(), ears: FakeEars(), fetcher: FakeFetcher(), programs: FakePrograms())
    await m.watchModels(every: .milliseconds(2))
    #expect(m.canContinue && slow.asked.value == 4, "and then it asks no more")
}

/// "gpt-oss:120b-cloud" was listed under "On this Mac".
@MainActor @Test func theListForThisMacHasNoModelsFromElsewhere() async {
    let store = scratchStore(), lister = FakeLister(names: ["gpt-oss:120b-cloud", "gemma4:cloud", "gemma4:e4b-it-qat"])
    store.value.setupStep = .model
    let m = setupModel(store, lister: lister)
    await m.loadModels()
    #expect(m.shownModels.map(\.id) == ["gemma4:e4b-it-qat"] && m.canContinue)
    m.search = "cloud"
    #expect(m.shownModels.isEmpty)
    m.brain.model = "gpt-oss:120b-cloud"
    #expect(!m.canContinue)
    m.search = ""
    m.use(cloud: true); m.setAddress("https://models.example/v1")
    await m.loadModels()
    #expect(m.shownModels.count == 3, "a service may name its models as it likes")
}

@MainActor @Test func anOpenServiceDoesNotTellAboutTheKey() async {
    let keys = FakeKeys(), m = setupModel(keys: keys)
    m.use(cloud: true); m.setAddress("https://models.example/v1")
    keys.untold = true
    await m.paste("0123456789abcdef")
    #expect(m.key.state == .unsure("Ends in cdef. This service does not say whether a key is right. You will see it at the first request."))
    #expect(m.key.allows(m.brain), "and Continue stays on")
}

// MARK: the first model on this Mac

/// A lister whose list a test can change.
private final class Shelf: ModelLister, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String]
    init(_ names: [String] = []) { kept = names }
    func add(_ name: String) { lock.withLock { kept.append(name) } }
    func models(for brain: BrainChoice) async throws -> [ModelInfo] { lock.withLock { kept.map { ModelInfo(id: $0) } } }
}

@MainActor private func empty(_ shelf: any ModelLister, _ fetcher: FakeFetcher, done: Bool = false, store: SettingsStore? = nil) -> SetupModel {
    let store = store ?? scratchStore()
    store.value.setupStep = .model; store.value.setupDone = done
    let m = SetupModel(store: store, probe: FakeProbe(), lister: shelf, keys: FakeKeys(), ears: FakeEars(), fetcher: fetcher, programs: FakePrograms())
    if done { m.open(.model) }
    return m
}

/// Nobody should wait for 6 GB and only then find out that the Mac is too small for it.
@MainActor @Test func aSmallMacIsToldBeforeTheDownload() {
    let m = empty(Shelf(), FakeFetcher())
    m.memory = 8
    #expect(m.firstModelWords.contains("This Mac has 8 GB of memory"))
    m.memory = 16
    #expect(!m.firstModelWords.contains("memory"))
}

/// The only way to a free model was a line for the app Terminal.
@MainActor @Test func aClickGetsTheFirstModel() async {
    let shelf = Shelf(), fetcher = FakeFetcher(), m = empty(shelf, fetcher)
    m.getModel()
    #expect(fetcher.asked.isEmpty, "Ollama has not answered yet")
    await m.loadModels()
    #expect(m.download != nil && fetcher.asked.isEmpty && !m.canContinue, "nothing starts by itself")
    m.getModel(); m.getModel()
    #expect(await soon { fetcher.asked == ["gemma4:e4b-it-qat http://127.0.0.1:11434/v1"] }, "once")
    fetcher.got(2_100_000_000, of: 6_100_000_000)
    #expect(await soon { m.fetch.state == .running(.init(done: 2_100_000_000, total: 6_100_000_000)) })
    #expect(m.missing.map(\.words) == ["The model is still downloading, 34%."])
    #expect(m.canContinue, "the rest of Setup can be done meanwhile")
    m.next()
    #expect(m.step == .accessibility)
    m.leave()
    #expect(m.fetch.isRunning, "a closed window ends nothing")
    shelf.add(BrainChoice().model)
    fetcher.finish()
    #expect(await soon { !m.fetch.isRunning && m.missing.isEmpty })
    #expect(m.fetch.state == .done && m.brain.model == BrainChoice().model && fetcher.asked.count == 1)
}

@MainActor @Test func theDownloadCanBeStoppedAndMayFail() async {
    let fetcher = FakeFetcher(), m = empty(Shelf(), fetcher)
    await m.loadModels()
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 })
    m.cancelDownload()
    #expect(m.fetch.state == .none && !m.canContinue)
    #expect(await soon { fetcher.ended == 1 }, "Ollama is told")
    m.getModel()
    #expect(await soon { fetcher.asked.count == 2 })
    fetcher.finish(FakeFetcher.Broken())
    #expect(await soon { m.fetch.state == .failed("The download stopped.") })
    #expect(m.download != nil, "it can be tried again")
    m.getModel()
    #expect(m.fetch.isRunning)
}

/// A request then says how far the model is.
@MainActor @Test func aVisitDoesNotWaitForItsModel() async {
    let shelf = Shelf(["qwen3.5-vl:8b"]), fetcher = FakeFetcher(), m = empty(shelf, fetcher, done: true)
    await m.loadModels()
    m.getModel()
    #expect(m.isLast && m.canContinue && m.comingWords != nil)
    #expect(await soon { fetcher.asked.count == 1 })
    m.choose(ModelInfo(id: "qwen3.5-vl:8b"))
    #expect(m.canContinue)
    shelf.add(BrainChoice().model)
    fetcher.finish()
    #expect(await soon { !m.fetch.isRunning })
    #expect(m.brain.model == "qwen3.5-vl:8b", "what the person chose meanwhile stays")
}

@Test func theProgressIsInPlainWords() {
    #expect(FetchProgress(done: 0, total: 0).words == "Starting" && FetchProgress(done: 0, total: 0).share == 0)
    #expect(FetchProgress(done: 2_140_000_000, total: 6_100_000_000).words == "2.1 of 6.1 GB")
    #expect(FetchProgress(done: 7, total: 7).words == "Almost done" && FetchProgress(done: 9, total: 7).share == 1)
}

/// Somebody who opens Ollama only now had to press "Try again".
@MainActor @Test func thePageNoticesThatOllamaWasOpened() async {
    final class Late: ModelLister, @unchecked Sendable {
        let asked = Count()
        func models(for brain: BrainChoice) async throws -> [ModelInfo] {
            asked.up()
            if asked.value < 4 { throw FakeLister.Broken() }
            return [ModelInfo(id: BrainChoice().model)]
        }
    }
    let store = scratchStore(), m = SetupModel(store: store, probe: FakeProbe(), lister: Late(), keys: FakeKeys(), ears: FakeEars(), fetcher: FakeFetcher(), programs: FakePrograms())
    await m.watchModels(every: .milliseconds(2))
    #expect(m.list == .ready([ModelInfo(id: BrainChoice().model)]))
}

/// Addresses are for people who have one. The others see a name.
@MainActor @Test func theAddressIsShownOnlyToWhoAsksForIt() {
    let m = setupModel()
    #expect(!m.showsAddress)
    m.useOther()
    #expect(m.showsAddress && m.brain == BrainChoice(), "nothing changes until something is typed")
    m.use(BrainChoice.LocalProgram.all[0])
    #expect(!m.showsAddress)
    m.setAddress("http://localhost:9999/v1")
    #expect(m.showsAddress, "an address of their own stays visible")
    m.use(cloud: true)
    #expect(!m.showsAddress)
    m.useOther()
    m.setAddress("https://models.example/v1")
    #expect(m.showsAddress)
    m.useOpenRouter()
    #expect(!m.showsAddress && m.brain.isOpenRouter)
}

/// Somebody with a key had to pick from a long list of names they had never seen.
@MainActor @Test func theFirstSetupSuggestsAModel() async {
    let words = ModelInfo(id: "a/words", seesPictures: false), slow = ModelInfo(id: "b/slow", thinking: .always)
    let lister = FakeLister(infos: [words, slow, ModelInfo(id: "c/quick", thinking: .canBeOff), ModelInfo(id: "d/next", thinking: .canBeOff)])
    let store = scratchStore(), m = setupModel(store, lister: lister)
    m.use(cloud: true)
    await m.loadModels()
    #expect(m.brain.model == "c/quick" && m.brain.info?.id == "c/quick", "the first one that sees the screen and is quick")
    m.choose(ModelInfo(id: "d/next"))
    await m.loadModels()
    #expect(m.brain.model == "d/next")

    store.value.setupDone = true; store.value.brain = BrainChoice()
    let later = setupModel(store, lister: lister)
    later.open(.brain)
    later.use(cloud: true)
    await later.loadModels()
    #expect(later.brain.model.isEmpty, "a look around never ends with a paid model")
}

/// macOS closes and opens the app when Screen Recording is turned on, and the download was gone.
@MainActor @Test func aDownloadGoesOnAfterTheNextLaunch() async {
    let store = scratchStore(), shelf = Shelf()
    func launch(_ fetcher: FakeFetcher) -> SetupModel { let m = empty(shelf, fetcher, store: store); m.resumeDownload(); return m }
    let first = FakeFetcher(), a = launch(first)
    await a.loadModels()
    #expect(!a.fetch.isRunning && first.asked.isEmpty, "nobody has clicked yet")
    a.getModel()
    #expect(await soon { first.asked.count == 1 })

    let second = FakeFetcher(), b = launch(second)
    #expect(await soon { second.asked == first.asked }, "by itself")
    #expect(b.missing.map(\.words) == ["The model is still downloading, 0%."])
    b.cancelDownload()
    let third = FakeFetcher(), c = launch(third)
    await c.loadModels()
    #expect(!c.fetch.isRunning && third.asked.isEmpty, "it was cancelled")
    c.getModel()
    #expect(await soon { third.asked.count == 1 })
    shelf.add(BrainChoice().model)
    third.finish()
    #expect(await soon { c.fetch.state == .done })
    let fourth = FakeFetcher()
    #expect(!launch(fourth).fetch.isRunning && fourth.asked.isEmpty, "it was finished")
}

@MainActor @Test func aDownloadThatFailedNeedsAnotherClick() async {
    let store = scratchStore(), fetcher = FakeFetcher(), m = empty(Shelf(), fetcher, store: store)
    await m.loadModels()
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 })
    fetcher.finish(NotRunning("Ollama"))
    #expect(await soon { m.fetch.state == .failed("Ollama is not running. Open Ollama and try again.") })
    await m.loadModels(quietly: true)
    #expect(m.fetch.isRunning, "Ollama is back, and nobody has cancelled")
    #expect(await soon { fetcher.asked.count == 2 })
    fetcher.finish(FakeFetcher.Broken())
    #expect(await soon { m.fetch.state == .failed("The download stopped.") })
    await m.loadModels(quietly: true)
    #expect(!m.fetch.isRunning && !store.value.fetching)
}

/// Ollama was opened after the app, with Setup closed.
@MainActor @Test func aDownloadGoesOnWhenOllamaIsOpened() async {
    let store = scratchStore(), fetcher = FakeFetcher()
    store.value.fetching = true
    let m = empty(Shelf(), fetcher, done: true, store: store)
    m.leave()
    await m.opened("com.example.other", wait: .milliseconds(1))
    #expect(fetcher.asked.isEmpty)
    await m.opened(BrainChoice.LocalProgram.all[0].bundleID, wait: .milliseconds(5))
    #expect(m.fetch.isRunning && fetcher.asked.count == 1, "once")
}

/// The page ended in a grey button, and closing the window took the free model back without a word.
@MainActor @Test func aLaterChoiceOfTheFirstModelIsKeptWhileItIsComing() async {
    let store = scratchStore(), fetcher = FakeFetcher(), shelf = Shelf()
    store.value.setupDone = true
    store.value.brain = BrainChoice.cloud; store.value.brain.model = "deepseek/deepseek-v4.1-flash-1214"
    let m = SetupModel(store: store, probe: FakeProbe(), lister: shelf, keys: FakeKeys(), ears: FakeEars(), fetcher: fetcher, programs: FakePrograms())
    m.open(.brain)
    m.use(cloud: false); m.next()
    await m.loadModels()
    #expect(m.step == .model && !m.canContinue)
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 })
    #expect(m.isLast && m.canContinue)
    m.leave()
    #expect(store.value.brain == BrainChoice() && m.comingWords != nil)
    // A look at the page without a click changes nothing.
    m.cancelDownload()
    store.value.brain = BrainChoice.cloud; store.value.brain.model = "deepseek/deepseek-v4.1-flash-1214"
    let n = SetupModel(store: store, probe: FakeProbe(), lister: shelf, keys: FakeKeys(), ears: FakeEars(), fetcher: fetcher, programs: FakePrograms())
    n.open(.brain); n.use(cloud: false); n.next()
    await n.loadModels()
    n.leave()
    #expect(!store.value.brain.isLocal)
}

/// "Choose another model" was no help to somebody whose internet had gone.
@MainActor @Test func aRequestSaysThatTheDownloadStopped() async {
    let fetcher = FakeFetcher(), m = empty(Shelf(), fetcher, done: true)
    await m.loadModels()
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 } && m.notHereWords == m.comingWords)
    m.leave()
    fetcher.finish(FakeFetcher.Broken())
    #expect(await soon { m.notHereWords == "The download of the model stopped. Go on with it in Setup." })
    #expect(SetupStep.fixing(m.notHereWords!) == .model && !SetupStep.here(m.notHereWords!).contains("Setup"))
}

/// "Which model?" was asked before there was anything that could have one.
@MainActor @Test func firstComesTheProgram() async {
    final class Door: ModelLister, @unchecked Sendable {
        let opened = Count()
        func models(for brain: BrainChoice) async throws -> [ModelInfo] { if opened.value == 0 { throw NotRunning("Ollama") }; return [] }
    }
    let door = Door(), programs = FakePrograms(), store = scratchStore(), ollama = BrainChoice.LocalProgram.all[0]
    store.value.setupStep = .model
    let m = SetupModel(store: store, probe: FakeProbe(), lister: door, keys: FakeKeys(), ears: FakeEars(), fetcher: FakeFetcher(), programs: programs)
    #expect(m.need == nil, "nobody knows yet")
    await m.loadModels()
    #expect(m.need == .get(ollama) && m.canSkip && !m.canContinue)
    #expect(m.missing.map(\.words) == ["Ollama is not on this Mac yet."])
    m.meet(.get(ollama))
    programs.here = true
    await m.loadModels(quietly: true)
    #expect(m.need == .open(ollama) && m.missing.map(\.words) == ["Ollama is not running."])
    m.meet(.open(ollama))
    #expect(programs.did == ["get Ollama", "open Ollama"])
    door.opened.up()
    await m.loadModels(quietly: true)
    #expect(m.need == .download && m.isAboutFirstModel)
    m.meet(.download)
    #expect(m.need == nil && m.fetch.isRunning && m.isAboutFirstModel)
}

/// At the end the page jumped to "Which model?" with a name like "gemma4:e4b-it-qat".
@MainActor @Test func theEndOfTheDownloadIsGoodNews() async {
    let shelf = Shelf(), fetcher = FakeFetcher(), m = empty(shelf, fetcher)
    await m.loadModels()
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 })
    var jumped = false
    withObservationTracking { _ = m.isAboutFirstModel } onChange: { MainActor.assumeIsolated { jumped = jumped || !m.isAboutFirstModel } }
    shelf.add(BrainChoice().model)
    fetcher.finish()
    #expect(await soon { m.fetch.state == .done })
    #expect(m.isAboutFirstModel && !jumped && m.need == nil && m.canContinue)
    m.next(); m.back()
    #expect(m.isAboutFirstModel, "also when they come back to the page")
    m.leave()
    #expect(!m.isAboutFirstModel, "later the page is for choosing")

    let others = Shelf(["qwen3.5-vl:8b"]), n = empty(others, fetcher)
    await n.loadModels()
    n.getModel()
    #expect(!n.isAboutFirstModel, "there is something to choose from")
}

@MainActor @Test func aDownloadThatStandsStillSaysSo() async {
    let fetcher = FakeFetcher(), m = empty(Shelf(), fetcher)
    m.fetch.patience = 0.05
    await m.loadModels()
    m.getModel()
    #expect(await soon { m.fetch.waits }, "also before the first byte")
    let moving = Task { var n: Int64 = 0; while !Task.isCancelled { n += 1; fetcher.got(n, of: 1_000_000); try? await Task.sleep(for: .milliseconds(5)) } }
    #expect(await soon { !m.fetch.waits }, "it moves again")
    moving.cancel()
    let again = Task { while !Task.isCancelled { fetcher.got(10, of: 100); try? await Task.sleep(for: .milliseconds(5)) } }
    #expect(await soon { m.fetch.waits }, "the same number again is no progress")
    again.cancel()
    fetcher.got(100, of: 100)
    #expect(await soon { !m.fetch.waits })
    try? await Task.sleep(for: .milliseconds(250))
    #expect(!m.fetch.waits, "checking the file needs no internet")
    m.cancelDownload()
    #expect(!m.fetch.waits)
}

/// Setup was done, the model was not, and a request got "This model was not found."
@MainActor @Test func aRequestDuringTheDownloadSaysWhatIsMissing() async {
    let fetcher = FakeFetcher(), m = empty(Shelf(), fetcher), s = FakeSession(), pill = PillModel(session: s)
    pill.reword = { $0 == "not found" ? m.comingWords ?? $0 : $0 }
    #expect(m.comingWords == nil)
    await m.loadModels()
    m.getModel()
    #expect(await soon { fetcher.asked.count == 1 })
    fetcher.got(35, of: 100)
    #expect(await soon { m.comingWords == "The model is still downloading, 35%." })
    let failed = SessionSnapshot(phase: .idle, caption: "not found", problem: "not found")
    s.out.send(failed)
    #expect(await soon { pill.state.line == "The model is still downloading, 35%." })
    #expect(pill.snapshot.caption == pill.snapshot.problem && pill.state.controls.contains(.fix), "a button leads to the download")
    #expect(m.page(for: pill.snapshot.problem!) == .model)
    fetcher.got(60, of: 100)
    #expect(await soon { m.comingWords == "The model is still downloading, 60%." })
    pill.apply(failed)
    #expect(pill.state.line.hasSuffix("35%."), "words do not change while they are read")
    pill.apply(.init(phase: .thinking, startedAt: 1)); pill.apply(failed)
    #expect(pill.state.line.hasSuffix("60%."))
    m.choose(ModelInfo(id: "other"))
    pill.apply(.init(phase: .thinking, startedAt: 1)); pill.apply(failed)
    #expect(pill.state.line == "not found", "another model is really not there")
}

/// Two loaders on the page took turns, and the person's own models were gone again and again.
@MainActor @Test func ownModelsStayInViewDuringTheDownload() async {
    final class Counted: ModelLister, @unchecked Sendable {
        let asked = Count()
        func models(for brain: BrainChoice) async throws -> [ModelInfo] { asked.up(); return [ModelInfo(id: "qwen3.5-vl:8b"), ModelInfo(id: "llama4:scout")] }
    }
    let store = scratchStore(), lister = Counted(), fetcher = FakeFetcher()
    store.value.setupStep = .model
    let m = SetupModel(store: store, probe: FakeProbe(), lister: lister, keys: FakeKeys(), ears: FakeEars(), fetcher: fetcher, programs: FakePrograms())
    await m.loadModels()
    m.getModel()
    // Never shown.
    let w = NSWindow(contentRect: CGRect(origin: .zero, size: SetupView.size), styleMask: .borderless, backing: .buffered, defer: true)
    w.contentView = NSHostingView(rootView: SetupView(model: m, pill: PillModel(session: FakeSession()), listen: {}, type: {}))
    w.contentView?.layoutSubtreeIfNeeded()
    #expect(await soon { lister.asked.value > 1 }, "the page looks for itself")
    var gone = 0
    for _ in 0..<60 { if !m.hasList { gone += 1 }; try? await Task.sleep(for: .milliseconds(10)) }
    #expect(gone == 0 && m.fetch.isRunning, "gone \(gone) times of 60")
}

/// What is known stays in view while the page looks again, but not an old error or the list of another brain.
@MainActor @Test func anOldAnswerDoesNotStayInView() async {
    final class Asked: ModelLister, @unchecked Sendable {
        @MainActor var model: SetupModel?
        @MainActor var fails = false, seen: [SetupModel.List] = []
        func models(for brain: BrainChoice) async throws -> [ModelInfo] { try await answer() }
        @MainActor private func answer() throws -> [ModelInfo] {
            seen.append(model!.list)
            if fails { throw FakeFetcher.Broken() }
            return [ModelInfo(id: BrainChoice().model)]
        }
    }
    let lister = Asked(), m = empty(lister, FakeFetcher(), done: true), known = SetupModel.List.ready([ModelInfo(id: BrainChoice().model)])
    lister.model = m
    m.use(cloud: true)
    for fails in [false, true, false] { lister.fails = fails; await m.watchModels() }
    await m.watchModels()
    #expect(lister.seen == [.loading, known, .loading, known])
    m.leave()
    #expect(m.brain.isLocal && m.list == .loading, "the choice was taken back, and its list with it")
}
