import Foundation
import HandsCore
import Testing
@testable import HandsUI

final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func add(_ s: String) { lock.withLock { lines.append(s) } }
}

@MainActor private struct Rig {
    let log = Log(), store = scratchStore(), allowed = Allowed(), pill: PillModel, keeper: SessionKeeper

    /// Sessions are named a, b, c …; `opens` says how the start of each one ends.
    init(opens: [Phase] = []) {
        let log = log
        var made = 0
        let make = {
            let s = FakeSession()
            s.name = String(UnicodeScalar(UInt8(97 + made)))
            s.opens = made < opens.count ? opens[made] : .idle
            s.closing = .milliseconds(30)
            s.log = { log.add($0) }
            made += 1
            return s
        }
        pill = PillModel(session: make())
        keeper = SessionKeeper(pill: pill, store: store, probe: allowed.probe, make: make)
        pill.changed = { [keeper] in keeper.follow() }
        // As in the app, where the small pill is there before the first request.
        pill.ready = true
    }
}

@MainActor @Test func listeningAgainUsesANewSessionAfterTheOldOneEnded() async {
    let r = Rig()
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    #expect(r.store.value.listening)
    r.keeper.silence()
    #expect(r.pill.snapshot.phase == .off && !r.store.value.listening)
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    #expect(r.log.all == ["start a", "end a", "start b"])
}

@MainActor @Test func aFailedSessionIsReplaced() async {
    let r = Rig(opens: [.failed])
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .failed })
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    #expect(r.log.all == ["start a", "end a", "start b"])
}

@MainActor @Test func aTypedRequestWaitsForTheSession() async {
    let r = Rig()
    r.keeper.submit("open notes")
    #expect(!r.log.all.contains("submit a"))
    #expect(await soon { r.log.all == ["start a deaf", "submit a"] })
    #expect(!r.store.value.listening, "typing once does not turn listening on for good")
    r.keeper.submit("and close it")
    #expect(r.log.all == ["start a deaf", "submit a", "submit a"])
    // Another program can type and press Return too, and that is told, also when the request had to wait.
    r.keeper.submit("yes", byHand: false)
    #expect(r.log.all.last == "submit a by a program")
    let two = Rig()
    two.keeper.submit("yes", byHand: false)
    #expect(await soon { two.log.all == ["start a deaf", "submit a by a program"] })

    let broken = Rig(opens: [.failed])
    broken.keeper.submit("open notes")
    #expect(await soon { broken.pill.snapshot.phase == .failed })
    #expect(broken.log.all == ["start a deaf"])
}

/// Typing once opened the microphone and left it open.
@MainActor @Test func aTypedRequestEndsWithItsSession() async {
    let r = Rig()
    r.keeper.restTime = 0.05
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all == ["start a deaf", "submit a", "end a"] })
    #expect(r.pill.snapshot.phase == .off)

    let two = Rig()
    two.keeper.restTime = 0.05
    two.keeper.submit("open notes")
    #expect(await soon { two.log.all.contains("submit a") })
    two.keeper.listen()
    #expect(await soon { two.log.all == ["start a deaf", "submit a", "start a"] })
    try? await Task.sleep(for: .milliseconds(120))
    #expect(two.log.all.count == 3 && two.pill.snapshot.phase == .idle, "listening on purpose stays on")
}

@MainActor @Test func aNewBrainMeansANewSession() async {
    let r = Rig()
    r.keeper.settingsMayHaveChanged()
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    r.keeper.settingsMayHaveChanged()
    #expect(r.log.all == ["start a"], "nothing changed")
    r.store.value.brain.model = "another"
    r.keeper.settingsMayHaveChanged()
    #expect(await soon { r.log.all == ["start a", "end a", "start b"] })
    #expect(await soon { r.pill.snapshot.phase == .idle })
    r.store.value.ears.language = "ta-IN"
    r.keeper.settingsMayHaveChanged()
    #expect(await soon { r.log.all == ["start a", "end a", "start b", "end b", "start c"] }, "other ears too")
}

@MainActor @Test func withoutEarsNothingListens() async {
    let r = Rig()
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    r.store.value.ears.kind = .off
    r.keeper.settingsMayHaveChanged()
    r.keeper.listen()
    #expect(await soon { r.log.all == ["start a", "end a"] })
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all == ["start a", "end a", "start b deaf", "submit b"] })
    #expect(!r.store.value.listening)
}

/// The microphone was not allowed; Setup puts that right, and nobody should have to click again.
@MainActor @Test func closingSetupTriesAFailedStartAgain() async {
    let r = Rig(opens: [.failed])
    r.store.value.setupDone = true
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .failed })
    r.keeper.settingsMayHaveChanged()
    #expect(await soon { r.pill.snapshot.phase == .idle })
}

// MARK: permissions

/// Without Accessibility the app said "Scrolling" and "Pressed the blue button", and nothing happened.
@MainActor @Test func nothingStartsWithoutItsPermission() async {
    let pages: [Permission: SetupStep] = [.accessibility: .accessibility, .screenRecording: .screenRecording, .microphone: .microphone, .inputMonitoring: .inputMonitoring]
    for (p, page) in pages {
        let r = Rig()
        r.allowed.now.remove(p)
        r.keeper.listen()
        // The old session's first word, that it is off, comes late.
        try? await Task.sleep(for: .milliseconds(30))
        #expect(r.log.all.isEmpty && r.pill.snapshot.phase == .failed && r.pill.state.line == SetupStep.here(p.missing))
        #expect(r.pill.state.controls.contains(.fix) && SetupStep.fixing(r.pill.state.line) == page && setupModel().page(for: r.pill.state.line) == page)

        let typed = Rig()
        typed.allowed.now.remove(p)
        typed.keeper.submit("open notes")
        if p == .microphone {
            #expect(await soon { typed.log.all == ["start a deaf", "submit a"] }, "typing needs no microphone")
        } else {
            #expect(!typed.keeper.mayType() && typed.pill.state.line == SetupStep.here(p.missing))
            try? await Task.sleep(for: .milliseconds(30))
            #expect(typed.log.all.isEmpty)
        }
    }
    #expect(Permission.accessibility.missing == "Accessibility is not allowed yet. Open Setup from the menu bar.")
}

/// Every session first says that it is off. That word came after the message and took it away.
@MainActor @Test func theReasonStaysUntilASessionSpeaks() async {
    let s = FakeSession(), m = PillModel(session: s)
    m.refuse("Accessibility is not allowed yet.")
    s.out.send(.init(phase: .off))
    try? await Task.sleep(for: .milliseconds(40))
    #expect(m.state.line == "Accessibility is not allowed yet.")
    s.out.send(.init(phase: .idle))
    #expect(await soon { m.snapshot.phase == .idle && m.snapshot.problem == nil })
}

@MainActor @Test func aPermissionCanBeTakenAwayWhileTheAppRuns() async {
    let r = Rig()
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all == ["start a deaf", "submit a"] })
    r.allowed.now.remove(.accessibility)
    r.keeper.submit("and close it")
    #expect(await soon { r.log.all == ["start a deaf", "submit a", "end a"] }, "the running session ends too")
    #expect(r.pill.state.line == SetupStep.here(Permission.accessibility.missing))
    r.allowed.now.insert(.accessibility)
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all.suffix(2) == ["start c deaf", "submit c"] } && r.pill.snapshot.problem == nil)
}

@MainActor @Test func allowingItInSetupIsEnough() async {
    let r = Rig()
    r.store.value.setupDone = true
    r.allowed.now.remove(.accessibility)
    r.keeper.listen()
    r.keeper.settingsMayHaveChanged()
    #expect(r.pill.state.line == SetupStep.here(Permission.accessibility.missing), "Setup was closed without allowing it")
    r.allowed.now.insert(.accessibility)
    r.keeper.settingsMayHaveChanged()
    #expect(await soon { r.pill.snapshot.phase == .idle }, "nobody has to click again")

    let typed = Rig()
    typed.allowed.now.remove(.screenRecording)
    typed.keeper.submit("open notes")
    typed.allowed.now.insert(.screenRecording)
    typed.keeper.settingsMayHaveChanged()
    #expect(typed.pill.snapshot.phase == .off, "the message is gone, and nothing listens")
}

@MainActor @Test func aTypedTaskSurvivesAMissingMicrophone() async {
    let r = Rig()
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all == ["start a deaf", "submit a"] })
    var busy = SessionSnapshot(phase: .acting, startedAt: 1)
    busy.deaf = true
    r.pill.apply(busy)
    r.allowed.now.remove(.microphone)
    r.keeper.listen()
    #expect(await soon { r.log.all == ["start a deaf", "submit a", "start a"] }, "the session itself says that it cannot hear")
}

// MARK: Stop while getting ready

@MainActor @Test func stopForgetsARequestThatStillWaits() async {
    for stop in [{ $0.stop() }, { $0.stopButton(now: 99) }] as [(PillModel) -> Void] {
        let r = Rig()
        r.keeper.submit("delete everything")
        stop(r.pill)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(!r.log.all.contains { $0.hasPrefix("submit") })
    }
}

/// The old session was still ending when Stop came. Its start ran afterwards, with nobody left to close the microphone.
@MainActor @Test func aStartThatWasGivenUpOpensNothing() async {
    let r = Rig()
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    r.keeper.silence()
    r.keeper.listen()
    r.keeper.silence()
    try? await Task.sleep(for: .milliseconds(200))
    #expect(r.log.all == ["start a", "end a"])
}

// MARK: nobody there

@MainActor @Test func aLockedScreenClosesTheMicrophone() async {
    let r = Rig()
    r.keeper.listen()
    #expect(await soon { r.pill.snapshot.phase == .idle })
    r.keeper.leave(.asleep); r.keeper.leave(.locked)
    #expect(await soon { r.log.all == ["start a", "end a"] })
    #expect(r.pill.snapshot.phase == .off && r.store.value.listening, "the wish stays")
    r.keeper.comeBack(.asleep)
    r.keeper.listen()
    try? await Task.sleep(for: .milliseconds(60))
    #expect(r.log.all.count == 2, "awake, but still locked")
    r.keeper.comeBack(.locked)
    #expect(await soon { r.log.all == ["start a", "end a", "start b"] })
}

@MainActor @Test func whoDidNotListenBeforeDoesNotListenAfter() async {
    let r = Rig()
    r.keeper.leave(.locked); r.keeper.comeBack(.locked)
    r.keeper.submit("open notes")
    #expect(await soon { r.log.all == ["start a deaf", "submit a"] })
    r.keeper.leave(.locked)
    #expect(await soon { r.log.all.last == "end a" }, "a typed task ends too")
    r.keeper.comeBack(.locked)
    try? await Task.sleep(for: .milliseconds(60))
    #expect(r.log.all == ["start a deaf", "submit a", "end a"])
}

// MARK: two copies

@Test func theFirstCopyStays() {
    let a = RunningCopy(pid: 900, started: 10), b = RunningCopy(pid: 12, started: 20), c = RunningCopy(pid: 13, started: 20)
    #expect(a.first(of: [a, b, c]) == nil && b.first(of: [a, b, c]) == a && c.first(of: [a, b, c]) == a)
    #expect(b.first(of: [b, c]) == nil && c.first(of: [b, c]) == b, "started together: exactly one stays")
    #expect((RunningCopy(pid: getpid())?.started ?? 0) > 1_700_000_000)
}
