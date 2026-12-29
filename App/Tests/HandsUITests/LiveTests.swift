import Foundation
import HandsCore
import Testing
@testable import HandsUI

/// A service that opens a live model, or says why not.
private final class Door: ModelLister, @unchecked Sendable {
    struct Closed: LocalizedError { var errorDescription: String? = "Leave at least $1 on it." }
    private let lock = NSLock()
    private var tried: [String] = []
    var isClosed = false, takes = Duration.zero
    var asked: [String] { lock.withLock { tried } }
    func forget() { lock.withLock { tried = [] } }
    func models(for brain: BrainChoice) async throws -> [ModelInfo] { [ModelInfo(id: "a/one")] }
    func tryLive(_ brain: BrainChoice) async throws {
        lock.withLock { tried.append(brain.liveModel ?? "") }
        if takes > .zero { try? await Task.sleep(for: takes) }
        if isClosed { throw Closed() }
    }
}

@MainActor private func model(_ door: Door, _ store: SettingsStore? = nil) -> SetupModel {
    let m = SetupModel(store: store ?? scratchStore(), probe: FakeProbe(), lister: door, keys: FakeKeys(), ears: FakeEars(), fetcher: FakeFetcher(), programs: FakePrograms())
    m.use(cloud: true)
    return m
}

@MainActor @Test func watchingLiveIsOffUntilItIsChosen() async {
    let door = Door(), store = scratchStore(), m = model(door, store)
    #expect(m.brain.liveModel == nil && m.live == .unknown && door.asked.isEmpty && ModelWords.live(m.brain, m.live) == nil)
    // The model that does the steps comes first, and it needs nothing else.
    #expect(m.liveModels[0] == .same)
    await m.watch(with: LiveModel.same.id)
    #expect(ModelWords.live(m.brain, m.live)?.contains("Each one counts toward your limits.") == true)
    await m.watch(with: nil)
    door.forget()
    let first = m.liveModels[1].id
    await m.watch(with: first)
    #expect(m.live == .ready && store.value.brain.liveModel == first && door.asked == [first])
    #expect(ModelWords.live(m.brain, m.live)?.contains("does not cover live models") == true)
    m.brain.privateOnly = false
    #expect(ModelWords.live(m.brain, m.live)?.contains("does not cover") == false)
    await m.watch(with: nil)
    #expect(m.live == .unknown && store.value.brain.liveModel == nil && door.asked.count == 1)
}

@MainActor @Test func aClosedDoorSaysWhy() async {
    let door = Door(), m = model(door)
    door.isClosed = true
    await m.watch(with: m.liveModels[1].id)
    #expect(m.live == .trouble("Leave at least $1 on it.") && ModelWords.live(m.brain, m.live) == "Leave at least $1 on it.")
    // It can still go on: the usual model does the steps then.
    #expect(m.brain.liveModel != nil)
}

@MainActor @Test func onlyTheLastChoiceCounts() async {
    let door = Door(), m = model(door)
    door.takes = .milliseconds(60); door.isClosed = true
    let old = Task { await m.watch(with: m.liveModels[0].id) }
    while door.asked.isEmpty { await Task.yield() }
    #expect(m.live == .checking)
    await m.watch(with: nil)
    await old.value
    #expect(m.live == .unknown)
}

/// The names of live models belong to one service, and a model on this Mac has none.
@MainActor @Test func anotherServiceHasOtherLiveModels() async {
    let m = model(Door())
    await m.watch(with: m.liveModels[0].id)
    m.setAddress("https://api.openai.com/v1")
    #expect(m.brain.liveModel == nil && m.live == .unknown && m.liveModels.allSatisfy { !$0.id.contains("/") } && m.liveModels.count > 1)
    m.setAddress("https://generativelanguage.googleapis.com/v1beta/openai")
    #expect(m.liveModels.contains { $0.dialect == .google })
    await m.watch(with: m.liveModels[1].id)
    #expect(ModelWords.live(m.brain, m.live)?.contains("With a free key, Google may use") == true)
    m.setAddress("https://models.example.com/v1")
    #expect(m.liveModels == [.same])
    m.use(cloud: false)
    #expect(m.liveModels == [.same] && m.brain.liveModel == nil)
    await m.watch(with: LiveModel.same.id)
    #expect(ModelWords.live(m.brain, m.live)?.contains("A step may take a little longer.") == true)
}

@MainActor @Test func aModelWithoutEyesDoesNotWatch() async {
    let m = model(Door())
    m.choose(ModelInfo(id: "a/sees"))
    await m.watch(with: LiveModel.same.id)
    m.choose(ModelInfo(id: "a/also-sees"))
    #expect(m.brain.liveModel == LiveModel.same.id)
    m.choose(ModelInfo(id: "a/words", seesPictures: false))
    #expect(m.brain.liveModel == nil && !m.liveModels.contains(.same))
}

@Test func thePrivacyPageSaysThatItWatches() {
    var b = BrainChoice.cloud
    b.model = "a/one"
    #expect(!PrivacyFacts(b, EarsChoice()).leaves.joined().contains("watching live"))
    b.liveModel = "live"
    let says = PrivacyFacts(b, EarsChoice()).leaves.joined()
    #expect(says.contains("up to one a second") && says.contains("does not cover live models"))
    b.privateOnly = false
    #expect(!PrivacyFacts(b, EarsChoice()).leaves.joined().contains("does not cover live models"))
    b.liveModel = LiveModel.same.id
    #expect(PrivacyFacts(b, EarsChoice()).leaves.joined().contains("up to three small pictures"))
    var here = BrainChoice()
    here.liveModel = LiveModel.same.id
    #expect(!PrivacyFacts(here, EarsChoice()).leaves.joined().contains("watching live"), "nothing leaves this Mac")
}

@Test func theReceiptStandsBesideTheLastWords() {
    var s = SessionSnapshot(phase: .idle, caption: "Calculator is open.")
    s.receipt = "4.2 s · $0.0002"
    #expect(PillState(s, ready: true).receipt == s.receipt)
    #expect(PillState(s, read: true, ready: true).receipt.isEmpty, "gone with the words")
    s.caption = "The five files from the folder Downloads are now in the folder Holiday, sorted by date."
    #expect(PillState(s, ready: true).receipt.isEmpty, "the words come first")
    s.phase = .acting
    #expect(PillState(s, ready: true).receipt.isEmpty)
}

/// Settings of an older version have no word about it.
@Test func olderSettingsStillOpen() throws {
    var text = String(decoding: try JSONEncoder().encode(BrainChoice.cloud), as: UTF8.self)
    #expect(!text.contains("liveModel"))
    text = try String(decoding: JSONEncoder().encode(JSONDecoder().decode(BrainChoice.self, from: Data(text.utf8))), as: UTF8.self)
    #expect(!text.contains("liveModel"))
}

@Test func thePillShowsItOnlyWhileItWorks() {
    var s = SessionSnapshot(phase: .acting, caption: "Opening Notes", startedAt: 1)
    #expect(!PillState(s).watched)
    s.watching = true
    #expect(PillState(s).watched)
    s.phase = .paused
    #expect(!PillState(s).watched)
    // It never hides, not even while the pointer keeps the pill small.
    s.phase = .thinking; s.startedAt = nil
    #expect(!PillState(s, held: false).isCompact)
}
