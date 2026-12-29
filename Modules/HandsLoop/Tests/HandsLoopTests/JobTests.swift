#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

/// Remembered tasks in memory only.
final class Shelf: JobStore, @unchecked Sendable {
    let jobs = Box<[Job]>([]), ran = Box<[Bool]>([])
    func all() -> [Job] { jobs.value }
    func add(_ job: Job) { jobs.with { $0.removeAll { Job.key($0.words) == Job.key(job.words) }; $0.insert(job, at: 0) } }
    func remove(_ id: UUID) { jobs.with { $0.removeAll { $0.id == id } } }
    func removeAll() { jobs.value = [] }
    func ran(_ id: UUID, well: Bool) {
        ran.with { $0.append(well) }
        jobs.with { all in
            guard let i = all.firstIndex(where: { $0.id == id }) else { return }
            all[i].runs += 1; all[i].fails = well ? 0 : all[i].fails + 1; all[i].isOff = all[i].fails >= 2
        }
    }
}

private func el(_ id: Int, _ role: String, _ label: String, x: Double, y: Double = 0, value: String? = nil) -> UIElement {
    UIElement(id: id, role: role, label: label, value: value, frame: CGRect(x: x, y: y, width: 10, height: 10))
}

/// A small post office: "New" opens an empty message, "Send" sends it.
private struct Post {
    static let words = "say hello to Meena"
    static let write: [Action] = [.click(.element(1)), .fill(.element(10), "hello"), .click(.element(11))]
    let r: Rig, shelf = Shelf()
    /// How long the message takes to open, and whether "Send" shows that it has worked.
    let opens = Box(0), shows = Box(true), sent = Box(0)

    init(_ brain: FakeBrain = FakeBrain([write[0]], [write[1]], [write[2]], [.done("")]), motorDelay: Duration = .zero, _ tune: (inout LoopConfig) -> Void = { _ in }) async {
        r = await Rig(brain, motorDelay: motorDelay, jobs: shelf) { $0.proofSeconds = 0.4; tune(&$0) }
        r.map.isWeb.value = false
        reset()
        r.motor.after.value = { [r, opens, shows, sent] a in
            @Sendable func message(_ text: String) {
                r.map.elements.with { $0.removeAll { $0.id == 10 }; $0.append(el(10, "field", "Message", x: 40, value: text)) }
                r.map.focus.value = el(10, "field", "Message", x: 40, value: text); r.map.letters.value = .init(all: text.count, selected: 0)
            }
            switch a {
            case .click(.element(1), _, _):
                let open: @Sendable () -> Void = { r.map.elements.with { $0.append(el(11, "button", "Send", x: 60)) }; message("") }
                if opens.value > 0 { let ms = opens.value; Task { try? await Task.sleep(for: .milliseconds(ms)); open() } } else { open() }
            case .fill(_, let t), .type(let t): message(t)
            case .click(.element(let i), _, _) where r.map.elements.value.contains { $0.id == i && ["Send", "Go"].contains($0.label) }:
                sent.with { $0 += 1 }
                if shows.value { message(""); r.map.elements.with { $0.append(el(20, "text", "Sent", x: 0, y: 40)) } }
            default: break
            }
        }
    }
    /// As it was before anything was done.
    func reset() {
        r.map.elements.value = [el(1, "button", "New", x: 0), el(2, "button", "Delete", x: 20)]
        r.map.focus.value = el(5, "text", "", x: 90); r.map.letters.value = nil
        r.motor.did.value = []
    }
    /// The first time, by the model.
    func learned() async {
        r.ears.say(Post.words)
        await answer(true)
        #expect(await r.until { r.now.canRemember }, "\(r.now.caption) \(r.motor.did.value)")
        r.ears.say("remember that")
        #expect(await r.until { shelf.all().count == 1 })
        #expect(await r.until { r.now.caption.hasPrefix("I will remember that.") && !r.now.canRemember })
        reset(); r.brain.watch.value = []; sent.value = 0
    }
    func answer(_ yes: Bool) async {
        #expect(await r.until { r.now.question != nil }, "\(r.now.caption) \(r.motor.did.value)")
        r.loop.answer(yes, to: r.now.question?.id ?? UUID())
    }
    var asked: Int { r.brain.requests.value.count + r.brain.checks.value + r.brain.judged.value.count }
}

@Test func aRememberedTaskRunsWithoutTheModel() async {
    let p = await Post(), r = p.r
    await p.learned()
    let job = p.shelf.all()[0], asked = p.asked
    #expect(job.words == Post.words && job.appName == "Notes" && job.steps.map(\.kind) == [.click, .fill, .click])
    #expect(job.steps[0].signs.first == .came(ScreenMark(role: "field", label: "Message")) || job.steps[0].signs.first == .focus(ScreenMark(role: "field", label: "Message")), "\(job.steps[0].signs)")
    r.ears.say("Say hello, to Meena!")
    // The yes of the first time is not remembered.
    #expect(await r.until { r.now.question?.text == "Press \"Send\" in Notes?" }, "\(r.now.caption)")
    #expect(r.now.fromMemory && p.sent.value == 0)
    await p.answer(true)
    #expect(await r.until { r.idle && p.shelf.ran.value == [true] })
    #expect(r.motor.did.value == Post.write && p.sent.value == 1)
    #expect(p.asked == asked && !r.brain.watch.value.contains("prepare"), "\(r.brain.watch.value)")
    #expect(r.now.fromMemory && !r.now.canRemember && r.now.usd == 0 && r.now.receipt.hasSuffix("from memory"))
    r.ears.say("remember that")
    #expect(await r.until { r.now.caption == "I know this one already." })
    r.ears.say("forget that")
    #expect(await r.until { p.shelf.all().isEmpty && r.now.caption == "Forgotten." })
    #expect(p.asked == asked)
    // Another task, that has begun before its last words.
    let u = r.ears.begin()
    r.ears.partial(u, "open mail and", quiet: 0)
    #expect(await r.until { r.motor.did.value.contains(.openApp("Mail")) })
    r.ears.final(u, "open mail and look")
    #expect(await r.until { r.idle && !r.now.fromMemory })
    await r.loop.shutdown()
}

@Test func nothingButTheRequestAndTheNamesOfControlsIsKept() async throws {
    let p = await Post()
    p.r.map.elements.with { $0.append(el(30, "row", "Ravi: my secret plan", x: 0, y: 60)) }
    await p.learned()
    let file = String(decoding: try JSONEncoder().encode(p.shelf.all()), as: UTF8.self)
    #expect(!file.contains("secret plan") && !file.contains("Sent") && !file.contains("yes"), "\(file)")
    await p.r.loop.shutdown()
}

@Test func aMovedButtonIsStillFound() async {
    let p = await Post(), r = p.r
    await p.learned()
    let asked = p.asked
    r.map.elements.value = [el(7, "text", "Welcome", x: 0), el(2, "button", "Delete", x: 0, y: 20), el(1, "button", "New", x: 50, y: 80)]
    r.ears.say(Post.words)
    await p.answer(true)
    #expect(await r.until { p.sent.value == 1 && r.idle })
    #expect(p.asked == asked)
    await r.loop.shutdown()
}

/// - Parameter change: what is different this time, right after the message is written.
private func handsOver(_ change: @escaping @Sendable (Rig) -> Void) async -> (BrainRequest?, [Action], Shelf) {
    let p = await Post(FakeBrain([Post.write[0]], [Post.write[1]], [Post.write[2]], [.done("")], [.done("I stopped there.")])), r = p.r
    await p.learned()
    let n = r.brain.requests.value.count, before = r.motor.after.value
    r.motor.after.value = { a in before(a); if case .fill = a { change(r) } }
    r.ears.say(Post.words)
    #expect(await r.until { r.now.caption == "I stopped there." || r.now.question != nil }, "\(r.now.caption)")
    #expect(!r.now.fromMemory && p.sent.value == 0)
    await r.loop.shutdown()
    return (r.brain.requests.value.dropFirst(n).first, r.motor.did.value, p.shelf)
}

@Test func theModelGoesOnWhereTheScreenIsAnotherOne() async {
    let changes: [@Sendable (Rig) -> Void] = [
        { r in r.map.elements.with { $0 = $0.map { var e = $0; if e.label == "Send" { e.label = "Go" }; return e } } },
        { r in r.map.elements.with { $0.append(el(12, "button", "Send", x: 80)) } },
        { r in r.map.elements.with { $0 = $0.map { var e = $0; if e.label == "Send" { e.enabled = false }; return e } } },
        { r in r.map.bundle.value = "app.other" },
        { r in r.map.isWeb.value = true },
    ]
    for (i, change) in changes.enumerated() {
        let (request, did, shelf) = await handsOver(change)
        #expect(did == Array(Post.write.prefix(2)), "\(i): nothing is done twice")
        let told = request?.history.map(\.text) ?? []
        #expect(told.contains("click button \"New\"") && told.contains("fill field \"Message\" with \"hello\"") && told.last?.hasPrefix("The steps above are done.") == true, "\(i): \(told)")
        #expect(shelf.ran.value == [false] && shelf.all().first?.isOff == false)
    }
}

@Test func aNoEndsIt() async {
    let p = await Post(), r = p.r
    await p.learned()
    let asked = p.asked
    for _ in 0..<3 {
        r.ears.say(Post.words)
        await p.answer(false)
        #expect(await r.until { r.idle && r.now.caption == "Okay, not done." })
        p.reset()
    }
    #expect(p.sent.value == 0 && p.asked == asked && p.shelf.ran.value.isEmpty, "a no is no fault of the job")
    await r.loop.shutdown()
}

@Test func aStopEndsItAtOnce() async {
    let p = await Post(), r = p.r
    await p.learned()
    let asked = p.asked
    p.opens.value = 5000
    r.ears.say(Post.words)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.say("stop")
    #expect(await r.until(100) { r.idle && r.now.caption == "Stopped" })
    await r.rest(500)
    #expect(r.motor.did.value.count == 1 && p.asked == asked && p.shelf.ran.value.isEmpty)
    await r.loop.shutdown()
}

@Test func afterAPauseTheModelGoesOn() async {
    let p = await Post(FakeBrain([Post.write[0]], [Post.write[1]], [Post.write[2]], [.done("")], [.done("Went on.")])), r = p.r
    await p.learned()
    let n = r.brain.requests.value.count
    p.opens.value = 300
    r.ears.say(Post.words)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.loop.pause()
    #expect(await r.until { r.now.phase == .paused })
    await r.rest(400)
    #expect(r.motor.did.value.count == 1)
    r.loop.resume()
    #expect(await r.until { r.now.caption == "Went on." })
    #expect(r.brain.requests.value.dropFirst(n).first?.history.contains { $0.text == "click button \"New\"" } == true)
    #expect(!r.now.fromMemory && p.shelf.ran.value.isEmpty)
    await r.loop.shutdown()
}

@Test func aSignMayComeLate() async {
    let p = await Post { $0.proofSeconds = 2 }, r = p.r
    await p.learned()
    let asked = p.asked
    p.opens.value = 600
    r.ears.say(Post.words)
    await p.answer(true)
    #expect(await r.until { p.shelf.ran.value == [true] && r.idle })
    #expect(p.asked == asked && r.motor.did.value == Post.write)
    await r.loop.shutdown()
}

@Test func whatWasSentWithoutASignIsNeverSentAgain() async {
    let p = await Post(), r = p.r
    await p.learned()
    let asked = p.asked
    p.shows.value = false
    r.ears.say(Post.words)
    await p.answer(true)
    #expect(await r.until { r.now.note?.text == "I did that once, after your yes, but I can't see that it worked. Please have a look." }, "\(r.now.caption)")
    await r.rest(100)
    #expect(p.sent.value == 1 && p.asked == asked && r.idle && p.shelf.ran.value == [false])
    await r.loop.shutdown()
}

@Test func twoBadRunsInARowSwitchItOff() async {
    let p = await Post(FakeBrain([Post.write[0]], [Post.write[1]], [Post.write[2]], [.done("")], [.done("By the model.")])), r = p.r
    await p.learned()
    p.opens.value = 60_000
    for n in 1...2 {
        r.ears.say(Post.words)
        #expect(await r.until { p.shelf.ran.value.count == n && r.idle && r.now.caption == "By the model." })
        r.ears.say("scroll down")
        #expect(await r.until { r.idle && r.now.caption.isEmpty })
    }
    #expect(p.shelf.all().map(\.isOff) == [true])
    let requests = r.brain.requests.value.count, did = r.motor.did.value.count
    r.ears.say(Post.words)
    #expect(await r.until { r.brain.requests.value.count == requests + 1 && r.idle })
    #expect(r.motor.did.value.count == did && !r.now.fromMemory)
    await r.loop.shutdown()
}

@Test func itNeedsNeitherTheInternetNorMoney() async {
    let shelf = Shelf()
    let r = await Rig(FakeBrain([.done("")]), jobs: shelf) { $0.attentionSeconds = 0; $0.maxUSD = 0 }
    r.map.isWeb.value = false; r.brain.judgeFails.value = true; r.brain.actFails.value = URLError(.notConnectedToInternet)
    r.motor.after.value = { _ in r.map.title.value = "New" }
    // These words could be talk between people. The person had them remembered, so nobody has to be asked.
    shelf.add(Job(words: "she wants a note", appName: "Notes", bundleID: "app.notes", steps: [JobStep(.key, in: "app.notes", text: "cmd+n", signs: [.window])]))
    r.ears.say("she wants a note")
    #expect(await r.until { shelf.ran.value == [true] && r.idle })
    #expect(r.motor.did.value == [.key("cmd+n")] && r.now.problem == nil && r.brain.judged.value.isEmpty && r.brain.requests.value.isEmpty)
    // Softly said, somebody has to be asked as always.
    r.ears.say("she wants a note", isFaint: true)
    #expect(await r.until { r.brain.judged.value.count == 1 })
    await r.rest(100)
    #expect(r.motor.did.value.count == 1)
    await r.loop.shutdown()
}

@Test func aPrivateWindowIsNotLookedAt() async {
    let p = await Post(), r = p.r
    await p.learned()
    let before = r.motor.after.value
    r.motor.after.value = { a in before(a); if case .fill = a { r.map.bundle.value = "app.secrets" } }
    r.ears.say(Post.words)
    #expect(await r.until { r.now.note?.text == "This window is private, so I stopped looking here." })
    #expect(p.sent.value == 0 && p.shelf.ran.value.isEmpty)
    await r.loop.shutdown()
}

@Test func newWordsGoToTheModel() async {
    let p = await Post(FakeBrain([Post.write[0]], [Post.write[1]], [Post.write[2]], [.done("")], [.done("Both.")])), r = p.r
    await p.learned()
    p.opens.value = 60_000
    r.ears.say(Post.words)
    #expect(await r.until { r.motor.did.value.count == 1 })
    r.ears.say("in blue")
    #expect(await r.until { r.now.caption == "Both." })
    #expect(!r.now.fromMemory && p.shelf.ran.value.isEmpty)
    r.ears.say("remember that")
    #expect(await r.until { r.now.caption == "This one cannot be remembered: you changed it or paused it on the way." })
    await r.loop.shutdown()
}

@Test func aTextOfSomebodyIsNotWrittenInto() async {
    let shelf = Shelf(), r = await Rig(FakeBrain([.done("Looked.")]), jobs: shelf) { $0.proofSeconds = 0.2 }
    r.map.isWeb.value = false
    var step = JobStep(.type, in: "app.notes", text: "hello", control: JobControl(role: "field", label: ""), signs: [.written])
    step.isIntoEmpty = true
    shelf.add(Job(words: "write hello", appName: "Notes", bundleID: "app.notes", steps: [step]))
    r.map.focus.value = el(9, "field", "", x: 0, value: "Dear Ravi"); r.map.letters.value = .init(all: 9, selected: 0)
    r.ears.say("write hello")
    #expect(await r.until { r.now.caption == "Looked." })
    #expect(r.motor.did.value.isEmpty && shelf.ran.value == [false])
    // The words that come first do not start the model on their own.
    r.map.focus.value = el(9, "field", "", x: 0, value: ""); r.map.letters.value = .init(all: 0, selected: 0)
    r.motor.after.value = { _ in r.map.focus.value = el(9, "field", "", x: 0, value: "hello"); r.map.letters.value = .init(all: 5, selected: 0) }
    let n = r.brain.requests.value.count, u = r.ears.begin()
    r.ears.partial(u, "write hello"); r.ears.partial(u, "write hello")
    await r.rest(150)
    r.ears.final(u, "write hello")
    #expect(await r.until { shelf.ran.value == [false, true] && r.idle })
    #expect(r.brain.requests.value.count == n && r.motor.did.value == [.type("hello")])
    await r.loop.shutdown()
}

@Test func whatIsSoAlreadyIsNotDoneAgain() async {
    let shelf = Shelf(), r = await Rig(FakeBrain([.done("")]), jobs: shelf)
    r.map.isWeb.value = false
    r.map.elements.value = [el(1, "checkbox", "Dark", x: 0, value: "on")]
    shelf.add(Job(words: "make the screen dark", appName: "Settings", bundleID: "app.notes", steps: [
        JobStep(.click, in: "app.notes", control: JobControl(role: "checkbox", label: "Dark"), signs: [.turned(ScreenMark(role: "checkbox", label: "Dark"), ScreenMark.number("on"))])]))
    r.ears.say("make the screen dark")
    #expect(await r.until { r.idle && r.now.caption == "It is like that already." })
    #expect(r.motor.did.value.isEmpty && r.brain.requests.value.isEmpty)
    await r.loop.shutdown()
}

@Test func anAppThatWasOpenedBeforeTheLastWordsIsAStepToo() async {
    let shelf = Shelf(), r = await Rig(FakeBrain([.key("cmd+n")], [.done("")]), jobs: shelf) { $0.proofSeconds = 0.4 }
    r.map.isWeb.value = false; r.map.bundle.value = "app.finder"; r.map.app.value = "Finder"; r.map.focus.value = el(5, "text", "", x: 90)
    let act: @Sendable (Action) -> Void = { a in
        if case .openApp = a { r.map.bundle.value = "app.mail"; r.map.app.value = "Mail" } else { r.map.title.with { $0 += "+" } }
    }
    r.motor.after.value = act
    let u = r.ears.begin()
    r.ears.partial(u, "open mail and", quiet: 0)
    #expect(await r.until { r.motor.did.value == [.openApp("Mail")] })
    r.ears.final(u, "open mail and start a letter")
    #expect(await r.until { r.now.canRemember }, "\(r.now.caption)")
    r.loop.remember()
    #expect(await r.until { shelf.all().count == 1 })
    #expect(shelf.all().first?.steps.map(\.kind) == [.open, .key] && shelf.all().first?.steps.first?.bundleID == "app.mail")
    let n = r.brain.requests.value.count
    r.map.bundle.value = "app.finder"; r.map.app.value = "Finder"; r.motor.did.value = []
    r.ears.say("open mail and start a letter")
    #expect(await r.until { shelf.ran.value == [true] && r.idle })
    #expect(r.motor.did.value == [.openApp("Mail"), .key("cmd+n")] && r.brain.requests.value.count == n)
    await r.loop.shutdown()
}

@Test func eachTaskThatCannotBeRememberedSaysWhy() async {
    typealias Case = (words: String, did: [Action], why: String, set: @Sendable (Rig) -> Void)
    let none: @Sendable (Rig) -> Void = { _ in }, new = Action.click(.element(1)), key = Action.key("cmd+n")
    let cases: [Case] = [
        ("save it now", [key], "“it” can mean something else next time", none),
        ("make a letter", [.click(.point(CGPoint(x: 5, y: 95)))], "it clicked a place without a name", none),
        ("make a letter", [new], "it worked on a web page", { $0.map.isWeb.value = true }),
        ("make a letter", [key], "it worked on a web page", { $0.map.host.value = "example.com" }),
        ("make a letter", [.click(.element(1), button: .right, count: 1)], "it needed more than clicks, keys and text", none),
        ("make a letter", [.drag(from: .element(1), to: .element(3))], "it needed more than clicks, keys and text", none),
        ("make a letter", [.fill(.element(3), "Dear Ravi")], "it wrote words that you did not say", none),
        ("make a letter", [.key("tab")], "I could not see where the keys went", { $0.map.noFocus.value = true }),
        ("make a letter", [key], "I could not see what one of its steps did", { r in r.motor.after.value = { _ in } }),
        ("make a letter", (1...9).map { .key("cmd+\($0)") }, "it has more than 8 steps", none),
        ("make a letter", [.fill(.element(4), "letter")], "it used a secret field", { r in r.map.elements.with { $0.append(el(4, "field", "Password", x: 60)) } }),
        ("make a letter", [key], "it worked in Blender", { $0.map.bundle.value = BlenderCode.bundleID }),
    ]
    for c in cases {
        let r = await Rig(FakeBrain(c.did, [.done("Done.")]), jobs: Shelf()) { $0.proofSeconds = 0.1 }
        r.map.isWeb.value = false; r.map.focus.value = el(5, "text", "", x: 90)
        r.motor.after.value = { _ in r.map.title.with { $0 += "+" } }
        c.set(r)
        r.ears.say(c.words)
        #expect(await r.until { r.idle && r.now.caption == "Done." }, "\(c.why): \(r.now.caption)")
        #expect(!r.now.canRemember)
        let n = r.brain.requests.value.count
        r.ears.say("remember that")
        #expect(await r.until { r.now.caption == "This one cannot be remembered: \(c.why)." }, "\(c.why): \(r.now.caption)")
        #expect(r.brain.requests.value.count == n)
        await r.loop.shutdown()
    }
}

@Test func aTaskWithANoInItIsNotRemembered() async {
    let r = await Rig(FakeBrain([.click(.element(2))]), jobs: Shelf())
    r.map.isWeb.value = false
    r.ears.say("mail the letter")
    #expect(await r.until { r.now.question != nil })
    r.ears.say("no")
    #expect(await r.until { r.now.caption == "Okay, not done." })
    r.ears.say("remember that")
    #expect(await r.until { r.now.caption == "This one cannot be remembered: you said no to a part of it." })
    await r.loop.shutdown()
}

@Test func rememberThatIsAWishLikeOthersWhenNothingHasEnded() async {
    let r = await Rig(FakeBrain([.done("For the model.")]), jobs: Shelf())
    for words in ["remember that", "forget that"] {
        r.ears.say(words)
        #expect(await r.until { r.brain.requests.value.last?.goal == words && r.idle })
        // After a task that did nothing "remember that" says so. "Forget that" is about a remembered one only.
        r.ears.say("scroll down")
        #expect(await r.until { r.motor.did.value.last == .scroll(.down, amount: 3, at: nil) && r.idle })
        r.motor.did.value = []
        await r.rest(20)
    }
    r.ears.say("remember that")
    #expect(await r.until { r.now.caption == "No need to remember this one. It runs without the model already." })
    #expect(r.brain.requests.value.count == 2)
    r.loop.stopNow()
    await r.loop.shutdown()
}

@Test func softWordsAreJudgedFirst() async {
    let p = await Post(), r = p.r
    r.ears.say(Post.words)
    await p.answer(true)
    #expect(await r.until { r.now.canRemember })
    r.ears.say("remember that", isFaint: true)
    #expect(await r.until { r.brain.judged.value.count == 1 && r.idle })
    await r.rest(50)
    #expect(p.shelf.all().isEmpty, "it was somebody else")
    r.brain.forUs.value = true
    let n = r.brain.requests.value.count
    r.ears.say("remember that", isFaint: true)
    #expect(await r.until { p.shelf.all().count == 1 })
    #expect(r.brain.requests.value.count == n)
    await r.loop.shutdown()
}

@Test func thatSomethingChangedIsNoSignOfWhatHadAYes() async {
    for (label, isKept) in [("Send", false), ("Bold", true)] {
        let r = await Rig(FakeBrain([.click(.element(1))], [.done("Done.")]), jobs: Shelf()) { $0.proofSeconds = 0.1 }
        r.map.isWeb.value = false; r.map.focus.value = el(5, "text", "", x: 90)
        r.map.elements.value = [el(1, "button", label, x: 0), el(2, "text", "·", x: 60)]
        r.motor.after.value = { _ in r.map.elements.with { $0[1].label = "··" } }
        r.ears.say("make a letter")
        if !isKept {
            #expect(await r.until { r.now.question != nil })
            r.loop.answer(true, to: r.now.question?.id ?? UUID())
        }
        #expect(await r.until { r.idle && r.now.caption == "Done." })
        r.ears.say("remember that")
        let said = isKept ? "I will remember that. Say the same words to do it again." : "This one cannot be remembered: I could not see what one of its steps did."
        #expect(await r.until { r.now.caption == said }, "\(label): \(r.now.caption)")
        await r.loop.shutdown()
    }
}

@Test func ofSeveralWithOneNameTheOneBesideTheSameNamesIsMeant() throws {
    func map(_ names: [String], y: Double = 0, complete: Bool = true) -> ScreenMap {
        var all: [UIElement] = []
        for (i, name) in names.enumerated() {
            all.append(UIElement(id: i * 2 + 1, role: "text", label: name, frame: CGRect(x: 100, y: y + Double(i) * 60, width: 100, height: 30)))
            all.append(UIElement(id: i * 2 + 2, role: "button", label: "Edit", frame: CGRect(x: 400, y: y + Double(i) * 60, width: 60, height: 30)))
        }
        return ScreenMap(seq: 1, time: 0, appName: "Contacts", bundleID: "app.contacts", pid: 1, windowTitle: "", windowFrame: CGRect(x: 0, y: 0, width: 1000, height: 600), elements: all, complete: complete, ms: 1)
    }
    func found(_ c: JobControl, _ m: ScreenMap) -> String? { Runner.find(c, in: m).flatMap { e in m.elements.first { $0.id == e.id - 1 }?.label } }
    let old = map(["Arun", "Meena", "Ravi"]), one = Agreed("", old.elements[3], old, times: 0).control(old.elements[3], old, agreed: false)
    #expect(!one.isAlone && found(one, old) == "Meena")
    #expect(found(one, map(["Arun", "Babu", "Meena", "Ravi"])) == "Meena", "a line further down")
    #expect(found(one, map(["Arun", "Ravi"])) == nil && found(one, map(["Arun"])) == nil, "the only one left is not the one")
    #expect(found(one, map(["Meena", "Arun", "Meena"], y: 30)) == nil, "two that fit")
    #expect(found(one, map(["Arun", "Meena", "Ravi"], y: 300)) == nil, "somewhere else in the window")
    // After a yes its line counts even when no other has its name.
    let alone = map(["Meena"])
    #expect(found(Agreed("", alone.elements[1], alone, times: 0).control(alone.elements[1], alone, agreed: false), map(["Ravi"])) == "Ravi")
    let agreed = Agreed("", alone.elements[1], alone, times: 0).control(alone.elements[1], alone, agreed: true)
    #expect(found(agreed, map(["Ravi"])) == nil && found(agreed, alone) == "Meena")
    // A list that was cut short cannot say that there is only one.
    let plain = JobControl(role: "button", label: "Edit")
    #expect(found(plain, alone) == "Meena" && found(plain, map(["Meena"], complete: false)) == nil)
}
