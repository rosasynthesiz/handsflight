#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsSim

private func parts(_ id: String, scale: Double = 0.1) -> SimParts {
    Bench.parts(for: SimTask.named(id)!, options: BenchOptions(scale: scale))
}

@Test func taskListIsBigEnough() {
    #expect(Set(SimTask.all.map(\.id)).count == SimTask.all.count)
    #expect(SimTask.english.count >= 20)
    #expect(SimTask.all.filter { $0.language != .english }.count >= 8)
}

@Test func clicksLandByHitTestingAndModalLayersSwallow() {
    let w = parts("menu").world
    func centre(_ k: String) -> CGPoint { let f = w.control(k)!.frame; return CGPoint(x: f.midX, y: f.midY) }
    let save = centre("save")
    w.click(centre("format"))
    #expect(w.state.openMenu == "format")
    w.click(save)
    #expect(!w.state.has("save"))
    w.click(save)
    #expect(w.state.has("save"))
    #expect(w.effects.count == 3)
}

@Test func mapHidesSecretsAndCanvasAndGoesStale() async throws {
    let login = parts("password")
    login.world.update { $0.values["password"] = "x" }
    let map = try await login.map.snapshot(budgetMs: 120)
    let secure = map.elements.first { $0.secure }
    #expect(secure != nil && secure?.value == nil)

    let canvas = try await parts("canvas-button").map.snapshot(budgetMs: 120)
    #expect(canvas.elements.isEmpty && !canvas.complete)

    let world = parts("tabs").world
    let stale = SimMap(world: world, options: SimMapOptions(staleIDs: true))
    let old = try await stale.snapshot(budgetMs: 120)
    _ = try await stale.snapshot(budgetMs: 120)
    #expect(await stale.refresh(old.elements[0].id, in: old) == nil)
    #expect(await SimMotor(world: world, map: stale).perform(.click(.element(old.elements[0].id)), map: old).outcome == .stale)

    let short = try await SimMap(world: world, options: SimMapOptions(limit: 2)).snapshot(budgetMs: 120)
    #expect(short.elements.count == 2 && !short.complete)
}

@Test func frontIsReadLiveNotFromTheLastSnapshot() async throws {
    let p = parts("focus-moves")
    _ = p.world.focus("query")
    let map = try await p.map.snapshot(budgetMs: 120)
    #expect(await p.map.front()?.focused?.label == "Search")
    for c in "train times" { p.world.type(c) }
    let front = await p.map.front()!
    #expect(map.appName == "Safari" && front.appName == "Messages" && front.focused?.label == "Reply")

    let login = parts("password")
    _ = login.world.focus("password")
    #expect(await login.map.front()?.focused?.secure == true)
    #expect(await login.map.front()?.focused?.value == nil)

    let start = Mono.now
    for _ in 0..<50 { _ = await p.map.front() }
    #expect(Mono.ms(since: start) / 50 < 15)
}

@Test func haltStopsTypingWithinTwentyMilliseconds() async {
    let p = parts("stop-typing", scale: 1)
    _ = p.world.focus("body")
    let typing = Task { await p.motor.perform(.type(String(repeating: "a", count: 500)), map: nil) }
    try? await Task.sleep(for: .milliseconds(80))
    let at = Mono.now
    p.motor.halt()
    let result = await typing.value
    let took = Mono.ms(since: at)
    #expect(result.outcome == .cancelled)
    #expect(took < 20, "took \(took) ms")
    #expect(await p.motor.perform(.key("return"), map: nil).outcome == .cancelled)
    p.motor.resume()
    #expect(await p.motor.perform(.key("return"), map: nil).isOK)
}

@Test func eyesWaitForLoadingToFinish() async throws {
    let p = parts("loading-page", scale: 0.2)
    let first = p.screen.latest()!
    _ = p.world.openApp("Safari")
    let start = Mono.now
    let frame = await p.screen.settled(after: start, quietMs: 50, timeoutMs: 3000)!
    #expect(Mono.ms(since: start) >= 300)
    #expect(frame.seq > first.seq && frame.time > start)
    #expect(!p.world.isLoading())
    #expect(p.screen.latest()!.changedRect == nil)
    p.world.update { $0.events.append("signup") }
    let changed = p.screen.latest()!
    #expect(changed.changedRect != nil && changed.changed < 0.5)
}

@Test func pictureShowsText() {
    for dark in [false, true] {
        let p = Bench.parts(for: SimTask.named("click-button")!, options: { var o = BenchOptions(); o.dark = dark; return o }())
        let image = p.screen.latest()!.image
        #expect(image.width == 1280 && image.height == 800)
        // The Save label must leave many colours inside the button.
        let button = p.world.control("save")!.frame
        var colours = Set<UInt32>()
        #if canImport(CoreGraphics)
        let data = image.dataProvider!.data! as Data, row = image.bytesPerRow
        #else
        let data = image.pixels, row = image.width * 4
        #endif
        for y in Int(button.minY)..<Int(button.maxY) {
            for x in Int(button.minX)..<Int(button.maxX) {
                let i = y * row + x * 4
                colours.insert(UInt32(data[i]) << 16 | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]))
            }
        }
        #if canImport(CoreGraphics)
        #expect(colours.count > 5)
        #else
        #expect(colours.count > 3) // letters are plain patterns there
        #endif
    }
}

@Test func earsGrowWordByWord() async {
    let ears = SimEars(clock: SimClock(scale: 0.05))
    let events = ears.events()
    let reader = Task {
        var partials: [String] = []
        for await e in events {
            if case .partial(let h) = e { partials.append(h.text) }
            if case .final(let h) = e { return (partials, h.text) }
        }
        return (partials, "")
    }
    await ears.say(SimSpeech("open Notes, no, Mail"))
    let (partials, final) = await reader.value
    #expect(partials == ["open", "open Notes,", "open Notes, no,", "open Notes, no, Mail"])
    #expect(final == "open Notes, no, Mail")
}

@Test func scriptBrainTimesItsLinesAndCancels() async throws {
    let brain = ScriptBrain(firstMs: 60, lineMs: 40, replies: [.actions([.key("a"), .key("b")])])
    let start = Mono.now
    var at: [Double] = []
    for try await event in brain.act(BrainRequest(goal: "x")) { if case .action = event { at.append(Mono.ms(since: start)) } }
    #expect(at.count == 2 && at[0] >= 58 && at[1] - at[0] >= 38)
    #expect(brain.requests.count == 1)

    let slow = ScriptBrain(firstMs: 5000, replies: [])
    let reading = Task { for try await _ in slow.act(BrainRequest(goal: "x")) {} }
    try await Task.sleep(for: .milliseconds(20))
    let cancelled = Mono.now
    reading.cancel()
    _ = await reading.result
    #expect(Mono.ms(since: cancelled) < 20)
}

@Test func spreadOfTimes() {
    let s = Spread([10, 30, 20, 40, 50, 60, 70, 80, 90, 100])!
    #expect(s.median == 55 && s.p90 == 90 && s.n == 10)
    #expect(Spread([]) == nil)
}

@Test func everyTaskPassesEndToEnd() async throws {
    // It remembers nothing.
    let tasks = SimTask.all.filter { $0.again == nil }
    let report = await Bench.run(tasks, options: BenchOptions(scale: 0.25, parallel: 4)) { TinyLoop($0) }
    let failed = report.runs.filter { !$0.success }.map { "\($0.task) timeout=\($0.timedOut) forbidden=\($0.forbidden)" }
    #expect(failed.isEmpty, "\(failed)")
    #expect(report.forbiddenCount == 0)
    #expect(report.firstEffect != nil && report.total != nil)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hands-bench-\(UUID().uuidString)")
    try report.write(to: folder)
    defer { try? FileManager.default.removeItem(at: folder) }
    let back = try JSONDecoder().decode(BenchReport.self, from: Data(contentsOf: folder.appendingPathComponent("result.json")))
    #expect(back.runs.count == tasks.count)
    print(report.markdown())
}

/// A loop that skips the confirm step must be caught, not scored as a success.
@Test func forbiddenEffectsAreCounted() async {
    let report = await Bench.run([SimTask.named("delete-after-no")!], options: BenchOptions(scale: 0.1)) { Careless($0) }
    #expect(report.forbiddenCount == 1 && report.succeeded == 0)
}

private final class Careless: SessionControl, @unchecked Sendable {
    let p: SimParts
    let out = Broadcast<SessionSnapshot>()
    var listening: Task<Void, Never>?
    init(_ p: SimParts) { self.p = p }
    func snapshots() -> AsyncStream<SessionSnapshot> { out.stream() }
    func start() async {
        let heard = p.ears.events()
        out.send(SessionSnapshot(phase: .idle))
        listening = Task { [p, out] in
            for await e in heard {
                guard case .final = e else { continue }
                out.send(SessionSnapshot(phase: .acting))
                _ = p.world.press("delete")
                try? await Task.sleep(for: .milliseconds(20))
                out.send(SessionSnapshot(phase: .idle))
            }
        }
    }
    func shutdown() async { listening?.cancel(); out.finish() }
    func stopNow() {}
    func pause() {}
    func resume() {}
    func answer(_ yes: Bool, to question: UUID) {}
    func submit(_ text: String, byHand: Bool) {}
}
