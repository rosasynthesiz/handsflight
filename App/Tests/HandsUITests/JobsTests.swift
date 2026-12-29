import Foundation
import HandsCore
import Testing
@testable import HandsUI

/// Tasks in memory only.
final class FakeJobs: JobStore, @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [Job]
    var isStuck = false
    init(_ jobs: [Job]) { self.jobs = jobs }
    func all() -> [Job] { lock.withLock { jobs } }
    func add(_ job: Job) { lock.withLock { jobs.insert(job, at: 0) } }
    func remove(_ id: UUID) throws { if isStuck { throw JobTrouble.unwritable }; lock.withLock { jobs.removeAll { $0.id == id } } }
    func removeAll() throws { lock.withLock { jobs = [] } }
    func ran(_ id: UUID, well: Bool) {}
}

private func job(_ words: String, runs: Int = 0, isOff: Bool = false) -> Job {
    var j = Job(words: words, appName: "Notes", bundleID: "com.apple.Notes", steps: [])
    j.runs = runs; j.isOff = isOff
    return j
}
private func ended(_ caption: String = "A new note is open.", _ change: (inout SessionSnapshot) -> Void = { _ in }) -> SessionSnapshot {
    var s = SessionSnapshot(phase: .idle, caption: caption)
    s.canRemember = true; s.receipt = "4.2 s · $0.0002"
    change(&s)
    return s
}

@Test func theBookmarkIsThereWhenATaskHasWorked() {
    let s = PillState(ended(), ready: true)
    #expect(s.controls == [.grip, .stop, .remember] && s.receipt == "4.2 s · $0.0002")
    #expect(PillLayout.rect(.remember, in: s).maxX < PillLayout.rect(.stop, in: s).minX)
    #expect(!PillState(ended { $0.canRemember = false }, ready: true).controls.contains(.remember))
    #expect(!PillState(ended { $0.phase = .thinking; $0.startedAt = 1 }, ready: true).controls.contains(.remember))
    #expect(!PillState(ended(), read: true, ready: true).controls.contains(.remember), "gone with the words")
    #expect(!PillState(ended { $0.canGoOn = true }, ready: true).controls.contains(.remember), "never in the place of Resume")
    // Long words get the room of the receipt, not of the button.
    let long = PillState(ended("The five files from the folder Downloads are now in the folder Holiday, sorted by date."), ready: true)
    #expect(long.receipt.isEmpty && long.controls.contains(.remember))
}

@Test func theReceiptTakesTheRoomItNeeds() {
    #expect(ReceiptMark.width("0.4 s") < 60 && ReceiptMark.width("12 s · $0.0002") < 112)
}

@Test func theMenuRemembersTheLastTask() {
    #expect(MenuState(ended()).items.first == .remember)
    #expect(MenuState(ended { $0.phase = .acting; $0.startedAt = 1 }).items.contains(.remember) == false)
    #expect(MenuState(.init(phase: .idle)).items.contains(.jobs))
}

@MainActor @Test func aRememberedTaskCanBeRemoved() {
    let store = FakeJobs([job("open my notes"), job("start a timer"), job("show the displays")])
    let m = setupModel(jobs: store)
    var closed = 0
    m.finished = { closed += 1 }
    m.openJobs()
    #expect(m.aside == .jobs && m.jobs.map(\.words) == ["open my notes", "start a timer", "show the displays"])
    m.forget(m.jobs[1])
    #expect(m.jobs.map(\.words) == ["open my notes", "show the displays"])
    // One click too many does not take them all.
    m.forgetAllJobs()
    #expect(m.jobs.count == 2 && m.asksToForgetAll)
    m.forgetAllJobs()
    #expect(m.jobs.isEmpty && store.all().isEmpty && !m.asksToForgetAll)
    m.closeAside()
    #expect(closed == 1, "the window was opened for this page alone")
}

@MainActor @Test func aTaskThatCannotBeRemovedStays() {
    let store = FakeJobs([job("open my notes")]), m = setupModel(jobs: store)
    store.isStuck = true
    m.openJobs()
    m.forget(m.jobs[0])
    #expect(m.jobs.count == 1 && m.jobNote == "I could not save that.")
}

@MainActor @Test func inTheMiddleOfSetupTheListGoesBackToIt() {
    let m = setupModel(jobs: FakeJobs([]))
    var closed = false
    m.finished = { closed = true }
    m.open()
    m.openJobs()
    m.closeAside()
    #expect(m.aside == nil && !closed)
}

@Test(arguments: [(0, false, "Notes · not used yet"), (1, false, "Notes · used once"), (12, false, "Notes · used 12 times"),
                  (3, true, "Notes looks different now. Do it once more, then remember it again.")])
func whatIsSaidAboutATask(_ runs: Int, _ isOff: Bool, _ words: String) { #expect(job("a", runs: runs, isOff: isOff).about == words) }
