import Foundation
import HandsCore
import HandsEyes
import HandsMotor
import Testing
@testable import HandsWire

/// A pipe in memory. It gives at most `step` bytes at once.
final class Tube: @unchecked Sendable {
    private let lock = NSCondition(), step: Int
    private var bytes: [UInt8] = [], isClosed = false
    init(step: Int = .max) { self.step = step }
    func put(_ b: some Sequence<UInt8>) { lock.lock(); bytes += b; lock.broadcast(); lock.unlock() }
    func close() { lock.lock(); isClosed = true; lock.broadcast(); lock.unlock() }
    func read(_ to: UnsafeMutableRawBufferPointer) -> Int {
        lock.lock(); defer { lock.unlock() }
        while bytes.isEmpty { if isClosed { return 0 }; lock.wait() }
        let n = min(to.count, bytes.count, step)
        to.copyBytes(from: bytes.prefix(n)); bytes.removeFirst(n)
        return n
    }
}

/// Two wires that talk to each other.
func pair(step: Int = .max) -> (a: Wire, b: Wire, toA: Tube, toB: Tube) {
    let toA = Tube(step: step), toB = Tube(step: step)
    return (Wire(read: toA.read, write: { toB.put($0); return true }), Wire(read: toB.read, write: { toA.put($0); return true }), toA, toB)
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { lock.withLock { v } }
    func change(_ f: (inout T) -> Void) { lock.withLock { f(&v) } }
}

func until(_ seconds: Double = 5, _ done: () -> Bool) async -> Bool {
    let end = Mono.now + seconds
    while !done() { if Mono.now > end { return false }; try? await Task.sleep(for: .milliseconds(2)) }
    return true
}

private func bytes(_ fields: [String: Any], _ more: [UInt8] = []) throws -> [UInt8] { try Packet.front(fields, bytes: more.count) + more }

@Test func aMessageMayComeInManyPieces() throws {
    let tube = Tube(step: 3), picture = [UInt8](0...255)
    tube.put(try bytes(["k": "frame", "seq": 7, "word": "café"], picture)); tube.put(try bytes(["k": "still"])); tube.close()
    let a = try #require(try Packet.next(tube.read))
    #expect(a.kind == "frame" && a.fields.int("seq") == 7 && a.fields.string("word") == "café" && a.bytes == picture)
    #expect(try Packet.next(tube.read)?.kind == "still")
    #expect(try Packet.next(tube.read) == nil, "closed between two messages is a clean end")
}

@Test func aWrongHeadEndsTheReading() throws {
    func read(_ b: [UInt8]) throws -> Packet? { let t = Tube(); t.put(b); t.close(); return try Packet.next(t.read) }
    #expect(throws: WireError.badHead) { try read([1, 0, 128, 0, 0, 0, 0, 0]) }       // 8 MB and one byte of JSON
    #expect(throws: WireError.badHead) { try read([2, 0, 0, 0, 1, 0, 0, 4]) }         // 64 MB and one byte behind it
    #expect(throws: WireError.badHead) { try read(Array("Hello, world".utf8)) }
    #expect(throws: WireError.cutShort) { try read([5, 0, 0]) }
    #expect(throws: WireError.cutShort) { try read([9, 0, 0, 0, 0, 0, 0, 0] + Array("{\"k\"".utf8)) }
    #expect(throws: WireError.badMessage) { try read([2, 0, 0, 0, 0, 0, 0, 0] + Array("[]".utf8)) }
    #expect(throws: WireError.badMessage) { try read([2, 0, 0, 0, 0, 0, 0, 0] + Array("{]".utf8)) }
}

@Test func whatIsMissingOrOfAnotherKindIsNoError() {
    let f = Fields(["n": 3, "half": 1.5, "s": "x", "area": [1, 2, 3, 4], "bad": [1, "2"], "thin": [1, 2, -3, 4], "on": true])
    #expect(f.int("n") == 3 && f.int("half") == nil && f.int("s") == nil && f.string("n") == nil && f.string("none") == nil)
    #expect(f.area("area") == CGRect(x: 1, y: 2, width: 3, height: 4) && f.area("bad") == nil && f.area("thin") == nil && f.point("area") == nil)
    #expect(f.isOn("on") && !f.isOn("off") && !f.isOn("s"))
    let sent = Fields.filled(["zero": 0, "no": false, "yes": true, "empty": "", "none": String?.none, "list": [Int](), "word": "a"])
    #expect(Set(sent.keys) == ["zero", "yes", "word"])
}

@Test func answersComeInAnyOrder() async throws {
    let (a, b, _, _) = pair(step: 5), waiting = Box<[Packet]>([])
    a.start({ _ in }, end: { _ in })
    b.start({ p in
        waiting.change { $0.append(p) }
        // Answers the last question first.
        if waiting.value.count == 3 { for p in waiting.value.reversed() { b.reply(p, ["double": p.fields.int("n")! * 2]) } }
    }, end: { _ in })
    let got = try await withThrowingTaskGroup(of: Int?.self) { g in
        for n in 1...3 { g.addTask { try await a.ask("double", ["n": n], within: 5).fields.int("double").map { $0 - 2 * n } } }
        return try await g.reduce(into: []) { $0.append($1) }
    }
    #expect(got == [0, 0, 0])
}

@Test func anAnswerThatNeverComesHasALimit() async throws {
    let (a, b, _, _) = pair(), asked = Box<[Packet]>([])
    a.start({ _ in }, end: { _ in }); b.start({ p in asked.change { $0.append(p) } }, end: { _ in })
    let start = Mono.now
    await #expect(throws: WireError.noAnswer("map")) { try await a.ask("map", within: 0.15) }
    #expect((0.14..<0.6).contains(Mono.now - start))
    // The late answer belongs to nobody, and the next question gets its own.
    b.reply(asked.value[0], ["n": 1])
    async let second = a.ask("map", within: 5)
    #expect(await until { asked.value.count == 2 })
    b.reply(asked.value[1], ["n": 2])
    let got = try await second.fields.int("n")
    #expect(got == 2)
}

@Test func aRefusalIsASentence() async {
    let (a, b, _, _) = pair()
    a.start({ _ in }, end: { _ in }); b.start({ b.refuse($0, "The screen is locked.") }, end: { _ in })
    await #expect(throws: WireError.refused("The screen is locked.")) { try await a.ask("eyes", within: 5) }
}

@Test func whoStopsWaitingIsNotHeldUp() async {
    let (a, b, _, _) = pair()
    a.start({ _ in }, end: { _ in }); b.start({ _ in }, end: { _ in })
    let task = Task { try await a.ask("front", within: 30) }
    try? await Task.sleep(for: .milliseconds(30))
    let start = Mono.now
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(Mono.now - start < 0.5)
}

@Test func theEndOfThePipeAnswersEveryQuestion() async {
    let (a, b, toA, _) = pair(), ends = Box<[WireError?]>([])
    a.start({ _ in }, end: { e in ends.change { $0.append(e) } }); b.start({ _ in }, end: { _ in })
    let open = Task { try await a.ask("map", within: 30) }
    try? await Task.sleep(for: .milliseconds(30))
    toA.close()
    await #expect(throws: WireError.ended) { try await open.value }
    await #expect(throws: WireError.ended) { try await a.ask("map", within: 30) }
    #expect(await until { ends.value.count == 1 } && ends.value[0] == nil)
}

@Test func everythingArrivesInOrder() async {
    let (a, b, _, _) = pair(step: 700), got = Box<[Int]>([])
    a.start({ _ in }, end: { _ in }); b.start({ p in got.change { $0.append(p.fields.int("i")!) } }, end: { _ in })
    for i in 0..<500 { a.send("input", ["i": i], bytes: [UInt8](repeating: 1, count: i)) }
    #expect(await until { got.value.count == 500 } && got.value == Array(0..<500))
}

// MARK: what the parts make of it

@Test func aPasswordNeverComesIn() {
    let e = WireMap.control(Fields(["n": 4, "role": "field", "label": "Password", "value": "test-only", "area": [0, 0, 10, 10], "secure": true]))
    #expect(e?.secure == true && e?.value == nil)
    // A code in a plain field is as secret. A button that only names it hides nothing.
    func named(_ label: String, _ role: String) -> UIElement? { WireMap.control(Fields(["n": 4, "role": role, "label": label, "value": "test-only", "area": [0, 0, 10, 10]])) }
    #expect(named("One-time code", "field")?.secure == true && named("One-time code", "field")?.value == nil)
    #expect(named("City", "field")?.value == "test-only" && named("Forgot password?", "link")?.secure == false)
}

@Test func notKnownIsNotTheSameAsNo() async throws {
    let base: [String: Any] = ["n": 1, "role": "row", "area": [0, 0, 10, 10]]
    let unknown = WireMap.control(Fields(base)), no = WireMap.control(Fields(base.merging(["selected": false, "expanded": true]) { $1 }))
    #expect(unknown?.selected == nil && unknown?.expanded == nil && no?.selected == false && no?.expanded == true)
    let (a, b, _, _) = pair(), secret = Box(false)
    a.start({ _ in }, end: { _ in })
    b.start({ p in
        if p.kind == "map" { return b.reply(p, ["seq": 1, "app": "Browser", "program": "b.exe", "web": true]) }
        b.reply(p, ["program": "b.exe", "letters": [0, 0], "focused": ["role": "field", "area": [0, 0, 9, 9], "secure": secret.value]])
    }, end: { _ in })
    let map = WireMap(a)
    #expect(try await map.snapshot(budgetMs: 100).isWeb)
    #expect(await map.front()?.letters?.all == 0)
    secret.change { $0 = true }
    let hidden = await map.front()
    #expect(hidden?.focused?.secure == true && hidden?.letters == nil, "the length of a password is a secret too")
}

@Test func aControlIsReadWithTheNamesInside() throws {
    let f = Fields(["n": 12, "role": "treeitem", "label": "Close", "value": String(repeating: "a", count: 100), "area": [200, 100, 80, 40], "off": true, "menuKey": "ctrl+shift+w",
                    "place": ["app": "Mail", "program": "olk.exe", "title": "Inbox"]])
    let e = try #require(OS.$here.withValue(.windows) { WireMap.control(f) })
    #expect(e.id == 12 && e.role == "other" && e.value?.count == 80 && !e.enabled && !e.focused && e.menuKey == "cmd+shift+w")
    #expect(e.place == Place(appName: "Mail", bundleID: "olk.exe", windowTitle: "Inbox"))
    #expect(WireMap.control(Fields(["n": 1, "role": "button"])) == nil, "nobody knows where it is")
}

@Test func thePillSpeaksOfTheKeysOfWindows() {
    var s = SessionSnapshot(phase: .confirming, caption: "Pressing cmd+s", question: .init(text: "Press cmd+w in Notes?", say: "yes, close", expires: 5), usd: .nan)
    s.deaf = true
    let f = OS.$here.withValue(.windows) { Fields(s.fields) }
    #expect(f.string("caption") == "Pressing ctrl+s" && f.inner("question")?.string("text") == "Press ctrl+w in Notes?" && f.inner("question")?.string("say") == "yes, close")
    #expect(f.string("phase") == "confirming" && f.isOn("deaf") && f.all["silent"] == nil && f.all["problem"] == nil && f.number("usd") == 0)
    #expect(JSONSerialization.isValidJSONObject(f.all))
}

@Test func aModelComesBackAsItWasListed() throws {
    let m = ModelInfo(id: "maker/one", name: "One", seesPictures: false, thinking: .always, lowestEffort: "low", usdIn: 0, usdOut: 0)
    #expect(ModelInfo(Fields(m.fields)) == m && m.fields["free"] as? Bool == true)
    let p = try #require(Settings.config(Fields(["name": "Mine", "baseURL": "https://example.com/v1", "model": "maker/one", "keyName": "MY_KEY", "info": m.fields])))
    #expect(p.key?.name == "MY_KEY" && p.key?.file == "" && p.coordinates == .controlsOnly && p.taskLimitUSD == 0.05 && p.dailyLimitUSD == 0.5)
}

@Test func onlyWhatIsDifferentIsAChange() async throws {
    let (a, b, _, _) = pair(), seen = Box<[Int]>([]), events = Box<[FeedEvent]>([])
    let feed = WireFeed(a, maxSide: 800)
    a.start({ _ = feed.take($0) }, end: { _ in })
    b.start({ p in if p.id != nil { b.reply(p) } else if let n = p.fields.int("seq") { seen.change { $0.append(n) } } }, end: { _ in })
    try await feed.start { e in events.change { $0.append(e) } }
    var pixels = [UInt8](repeating: 7, count: 40 * 20 * 4)
    func show(_ n: Int, _ more: [String: Any] = [:]) { b.send("frame", ["seq": n, "time": Double(n), "size": [40, 20], "area": [0, 0, 80, 40]].merging(more) { $1 }, bytes: pixels) }
    show(1)
    // The system says that all of it was drawn again, and one pixel is new.
    pixels[(10 * 40 + 5) * 4] = 9
    show(2, ["dirty": [[0, 0, 80, 40]]])
    show(3, ["dirty": [[0, 0, 80, 40]]])
    b.send("still", ["time": 4]); b.send("withheld"); b.send("still", ["time": 5])
    // The same picture, but in between nobody knew what the screen shows.
    show(6)
    #expect(await until { seen.value == [1, 2, 3, 6] && events.value.count == 6 })
    let told = events.value.map { e in
        switch e {
        case .picture(let p, let t, let area, let dirty): "picture \(Int(t)) \(p.width)x\(p.height) \(Int(area.width)) " + (dirty.map { $0.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }.joined(separator: " ") } ?? "all")
        case .idle(let t): "idle \(Int(t))"
        case .withheld: "withheld"
        case .failed: "failed"
        }
    }
    #expect(told == ["picture 1 40x20 80 all", "picture 2 40x20 80 10,20 2x2", "idle 3", "idle 4", "withheld", "picture 6 40x20 80 all"])
}

@Test func ofAPrivateWindowOnlyThePlaceComesIn() async throws {
    let place: [String: Any] = ["app": "Diary", "program": "diary.exe", "title": "Today"]
    let (a, b, _, _) = pair()
    a.start({ _ in }, end: { _ in })
    b.start({ p in
        switch p.kind {
        case "map": b.reply(p, place.merging(["pid": 7, "window": [0, 0, 800, 600]]) { $1 })
        case "at": b.reply(p, ["control": ["role": "other", "place": place]])
        default: b.reply(p, place)
        }
    }, end: { _ in })
    let map = WireMap(a), seen = try await map.snapshot(budgetMs: 100)
    #expect(seen.bundleID == "diary.exe" && seen.windowTitle == "Today" && seen.elements.isEmpty && !seen.complete && seen.windowFrame.width == 800)
    let front = await map.front()
    #expect(front?.bundleID == "diary.exe" && front?.windowTitle == "Today" && front?.focused == nil && front?.letters == nil && front?.pageHost == nil)
    let e = await map.element(at: CGPoint(x: 5, y: 5))
    #expect(e?.role == "other" && e?.label == "" && e?.place == Place(appName: "Diary", bundleID: "diary.exe", windowTitle: "Today"), "or a click would land there")
}

@Test func aMapThatSaysNothingIsAnError() async {
    let (a, b, _, _) = pair()
    a.start({ _ in }, end: { _ in }); b.start({ b.reply($0) }, end: { _ in })
    await #expect(throws: WireError.badMessage) { try await WireMap(a).snapshot(budgetMs: 100) }
}

@Test func theProgramIsNotTheNumberOfTheMessage() async {
    let (a, b, _, _) = pair(), got = Box<[Packet]>([])
    a.start({ _ in }, end: { _ in })
    b.start({ p in got.change { $0.append(p) }; b.reply(p, ["ok": p.fields.string("app") == "mail!1"]) }, end: { _ in })
    let apps = WireApps(a), mail = AppRef(name: "Mail", id: "mail!1")
    apps.activate(mail)
    #expect(await apps.isFrontmost(mail))
    #expect(await !apps.isFrontmost(AppRef(name: "Notes", id: "notes!1")))
    #expect(got.value.map(\.kind) == ["activate", "isFront", "isFront"] && got.value[0].fields.string("app") == "mail!1")
    #expect(got.value[0].id == nil && got.value[1].id != nil)
}

@Test func aDialogThatDoesNotNameItsButtonIsKnown() async {
    let (a, b, _, _) = pair(), more = Box<[String: Any]>([:])
    a.start({ _ in }, end: { _ in })
    b.start({ b.reply($0, more.value.merging(["app": "Paint", "program": "paintdotnet.exe", "title": "Resize"]) { $1 }) }, end: { _ in })
    let map = WireMap(a), ok: [String: Any] = ["role": "button", "label": "OK", "area": [0, 0, 80, 20]]
    for (fields, hides) in [(["dialog": true], true), (["dialog": true, "defaultButton": ok], false), (["defaultButton": ok], false), ([:], false),
                            // A button that cannot be read is as good as none.
                            (["dialog": true, "defaultButton": ["role": "button"]], true)] as [([String: Any], Bool)] {
        more.change { $0 = fields }
        #expect(await map.front()?.hidesDefault == hides, "\(fields.keys.sorted())")
    }
}
