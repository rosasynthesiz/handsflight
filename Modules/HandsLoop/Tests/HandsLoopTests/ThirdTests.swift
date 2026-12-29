#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// The third round of real use: apps that belong to a later step, old tasks that came back, a person who reads on, and words that a slow
// brain judges while others talk.

private let save = Action.click(.element(1)), send = Action.click(.element(2)), copy = Action.key("cmd+c")
private let nothing = "Nothing is waiting. What should I do?", shorter = "she wants it shorter"

/// A task that has done one thing and still has much to do.
private func busy(_ next: [Action]..., tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let slow = [Action.type("once")] + (1...80).map { .wait(milliseconds: $0) }
    let r = await Rig(FakeBrain(([slow] + next).map { $0.map { .action($0) } }, gap: .milliseconds(60)), tune)
    r.loop.submit("write a story")
    #expect(await r.until { r.motor.did.value.first == .type("once") })
    // The clicks right after typing a request are no takeover, and events come in their order.
    await r.rest(60)
    return r
}
private func stopped(_ next: [Action]..., tune: (inout LoopConfig) -> Void = { _ in }) async -> Rig {
    let r = await busy(next.first ?? [.done("ok")], tune: tune)
    r.ears.say("stop")
    #expect(await r.until { r.idle && r.now.caption == "Stopped" && r.now.canGoOn })
    return r
}
/// What the person said, as the brain read it last.
private func said(_ r: Rig) -> [String] { r.brain.requests.value.last.map { q in [q.goal] + q.history.filter { $0.who == .user }.map(\.text) } ?? [] }
private func heard(_ r: Rig, _ words: String) -> Bool { r.brain.requests.value.contains { q in ([q.goal] + q.history.map(\.text)).contains { $0.contains(words) } } }

// MARK: an app that opens later

/// The right copy was refused with "write: open Notes", and what was copied then came from the wrong app.
@Test(arguments: [("copy this and open TextEdit", [copy, .openApp("TextEdit")], true), ("copy this and put it into TextEdit", [copy], true), ("write hello and open TextEdit", [.type("hello"), .openApp("TextEdit")], true),
                  ("write hello in TextEdit", [.type("hello")], false), ("copy all in TextEdit", [copy], false), ("copy this and put it into TextEdit", [.key("cmd+v")], false),
                  ("open TextEdit and write hello", [.type("hello")], false)])
func theFirstStepsBelongHere(_ goal: String, _ steps: [Action], _ isRight: Bool) async {
    let r = await Rig(FakeBrain(steps + [.done("ok")], [.done("ok")]))
    // Opening it is refused by nobody, so the wrong app stays in front.
    r.loop.submit(goal)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    let refused = r.brain.requests.value.last!.history.contains { $0.text.contains("If the task is for TextEdit") }
    #expect(refused != isRight || goal.hasPrefix("open"), "\(goal)")
    if isRight { #expect(r.motor.did.value == steps) }
    await r.loop.shutdown()
}

// MARK: a newer wish ends the old one

/// A yes to words after a stop, or a simple command, ends the stopped task. Nothing leaves the Mac before the words are final.
@Test(arguments: ["draw a cat in Notes", "open mail", "she wants a cat"]) func aNewerWishEndsTheStoppedTask(_ words: String) async {
    let r = await stopped([.done("new")])
    r.brain.forUs.value = true; r.brain.judging.value = .milliseconds(120)
    let u = r.ears.begin(), n = r.brain.requests.value.count
    r.ears.partial(u, words)
    // "Open mail" can still go on with "when I say so", so nothing begins before the end.
    await r.rest(150)
    #expect(r.brain.requests.value.count == n)
    r.ears.final(u, words)
    #expect(await r.until { !r.now.canGoOn && r.idle }, "\(r.now)")
    await r.rest(100)
    r.ears.say("continue")
    #expect(await r.until { r.now.caption == nothing }, "\(r.now)")
    r.loop.resume()
    await r.rest(200)
    #expect(r.idle && r.brain.requests.value.dropFirst().allSatisfy { $0.goal == words })
    await r.loop.shutdown()
}

// MARK: a person who reads on

private func line(_ id: Int, _ name: String, _ y: CGFloat) -> [UIElement] {
    [UIElement(id: id, role: "button", label: "Buy", frame: CGRect(x: 60, y: y, width: 20, height: 10)), UIElement(id: id + 10, role: "text", label: name, frame: CGRect(x: 0, y: y, width: 40, height: 10))]
}
/// `after`: what the scroll did. The answer to the old picture counts only when what it aims at is surely still there.
@Test(arguments: [
    ("nothing", Action.click(.element(1)), true), ("moved", .click(.element(1)), true), ("hidden", .click(.element(1)), false), ("other name", .click(.element(1)), false), ("other line", .click(.element(1)), false),
    ("other window", .click(.element(1)), false), ("moved", .type("hello"), true), ("other window", .type("hello"), false), ("nothing", .click(.point(CGPoint(x: 70, y: 5))), true), ("moved", .click(.point(CGPoint(x: 70, y: 5))), false),
    ("other line", .click(.point(CGPoint(x: 70, y: 5))), false), ("nothing", .scroll(.down, amount: 3, at: nil), false), ("nothing", .fill(.element(4), "red"), true),
])
func afterAScrollTheAnswerCountsWhenItsAimIsStillThere(_ after: String, _ a: Action, _ counts: Bool) async {
    let r = await Rig(FakeBrain([a], [.done("ok")], first: .milliseconds(200))) { $0.restSeconds = 0.2 }
    let field = UIElement(id: 4, role: "field", label: "Colour", frame: CGRect(x: 0, y: 90, width: 40, height: 10))
    r.map.elements.value = line(1, "Milk", 0) + line(2, "Bread", 20) + [field]
    r.loop.submit("make it red")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(80)
    switch after {
    case "moved": r.map.elements.value = line(2, "Bread", 0) + line(1, "Milk", 40) + [field]
    // Something else lies over it.
    case "hidden": r.map.elements.value = [UIElement(id: 9, role: "text", label: "Menu", frame: CGRect(x: 0, y: 0, width: 200, height: 200))] + line(1, "Milk", 0) + line(2, "Bread", 20) + [field]
    case "other name": r.map.elements.value = [UIElement(id: 1, role: "button", label: "Sell", frame: CGRect(x: 60, y: 0, width: 20, height: 10)), field]
    // A list can use one control for each line in turn, also when only one shows.
    case "other line": r.map.elements.value = line(1, "Wine", 0) + [field]
    case "other window": r.map.title.value = "Other"
    default: break
    }
    r.person.out.send(.touched(.scroll))
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value == (counts ? [a] : []), "\(r.motor.did.value)")
    #expect(r.brain.requests.value.last!.history.contains { $0.text.contains("the person used the Mac") } != counts)
    await r.loop.shutdown()
}

@Test func whoScrollsAgainAndAgainDoesNotKeepItWaiting() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(300))) { $0.restSeconds = 0.15 }
    r.loop.submit("make it red")
    await r.rest(80)
    for _ in 1...4 where !r.idle { r.person.out.send(.touched(.scroll)); await r.rest(250) }
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value == [save] && r.brain.requests.value.count == 1)
    await r.loop.shutdown()
}

/// The next command was spoken in another app, and it stopped with "You took over" and nothing done.
@Test func aScrollDuringOneTaskIsForgottenInTheNext() async {
    let r = await Rig(FakeBrain([save, .done("ok")], first: .milliseconds(150))) { $0.restSeconds = 0.05 }
    r.loop.submit("make it red")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    await r.rest(80)
    r.person.out.send(.touched(.scroll))
    await r.rest(20)
    r.loop.stopNow()
    #expect(await r.until { r.idle })
    r.map.bundle.value = "app.other"
    r.ears.say("scroll down")
    #expect(await r.until { !r.motor.did.value.isEmpty || r.now.phase == .paused }, "\(r.now)")
    #expect(r.motor.did.value == [.scroll(.down, amount: 3, at: nil)] && r.now.phase != .paused, "\(r.now)")
    await r.loop.shutdown()
}

// MARK: after a stop

@Test(arguments: ["no, make it about the sea", "she wants it about the sea"]) func theBrainKnowsWhatWasStopped(_ words: String) async {
    let r = await stopped([.done("ok")])
    r.brain.forUs.value = true
    // It does not go on by itself.
    await r.rest(200)
    #expect(r.brain.requests.value.count == 1)
    r.ears.say(words)
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    let last = r.brain.requests.value.last!
    #expect(last.goal == words && last.history.count { $0.who == .user } == 0 && last.history.contains { $0.who == .note && $0.text.contains("write a story") && $0.text.contains("a stop by the person") && $0.text.contains("type \"once\"") }, "\(last.history)")
    if words.hasPrefix("she") { #expect(r.brain.judged.value.last?.after.contains("write a story") == true) }
    await r.loop.shutdown()
}

/// People stop because somebody else talks to them. A stop does not make the next words count more.
@Test func aStopDoesNotOpenTheEar() async {
    let r = await busy([.done("ok")]) { $0.attentionSeconds = 0.4 }
    await r.rest(450)
    r.ears.say("stop")
    #expect(await r.until { r.idle && r.now.caption == "Stopped" })
    r.ears.say("open the door")
    #expect(await r.until { r.brain.judged.value.count == 1 })
    await r.rest(150)
    #expect(r.idle && !r.brain.requests.value.contains { $0.goal == "open the door" })
    await r.loop.shutdown()
}

/// Words for "enough" in many languages, each alone.
@Test func enoughEndsTheTask() async {
    let words = """
        podhum,Pothum.,podhum podhum,podhum da,idhu podhum,போதும்,இது போதும்,bas,Bas!,bas bas,bas karo,बस,बस करो,काफ़ी है,genug,Das reicht!,es reicht,Schluss jetzt,basta,Ya basta.,ok basta,suficiente,Ça suffit !,assez,c'est assez,\
        chega,já chega,basta così,abbastanza,genoeg,het is genoeg,Хватит!,довольно,достаточно,досить,вистачить,dosyć,wystarczy,stačí,det räcker,det er nok,riittää,elég,ajunge,yeter,yeterli,αρκετά,φτάνει,كفاية,يكفي,بس,کافیه,מספיק,\
        cukup,sudah cukup,đủ rồi,พอแล้ว,够了,夠了。,もう十分です,충분해요,이제 그만,যথেষ্ট,पुरे,બસ,ਬਸ,చాలు,ಸಾಕು,മതി,inatosha,tama na,that's enough,Enough.,it's enough now
        """.split(separator: ",").map(String.init)
    for w in words { #expect(Words.takesBack(w), "\(w)") }
    for w in ["is that enough space", "that is not enough", "bas ek baar aur", "bas itna likho", "podhum nu ezhudhu", "innum podhum illa", "genug Platz lassen", "reicht das", "es reicht nicht", "basta con una línea", "no basta", "assez grand", "pas assez",
              "make it big enough", "basta scrivere il titolo", "chega de vermelho no título", "够了吗", "還不夠", "बस एक और", "cukup besar", "enough about cats, write about dogs"] { #expect(!Words.takesBack(w), "\(w)") }
    for w in ["podhum", "Basta.", "genug"] {
        let r = await busy(); r.brain.judging.value = .seconds(5)
        r.ears.say(w)
        #expect(await r.until(400) { r.idle && r.now.caption == "Stopped" && r.motor.halted.value }, "\(w) \(r.now)")
        #expect(r.brain.judged.value.isEmpty)
        await r.loop.shutdown()
    }
}

@Test(arguments: ["ok basta", "podhum"]) func enoughClosesACard(_ words: String) async {
    let r = await Rig(FakeBrain([send, .done("no")]))
    r.loop.submit("send it")
    #expect(await r.until { r.now.question != nil })
    await r.rest(60)
    r.ears.say(words)
    #expect(await r.until { r.idle && r.now.question == nil && r.now.caption == "Stopped" }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

/// "Go ahead" to a guest started the task again. "Keep going" can only mean the work, also later.
@Test(arguments: [("go ahead", false, false), ("okay, go on", false, false), ("yes go on", false, false), ("weiter", false, false), ("adelante", false, false), ("you can continue", false, false),
                  ("keep working", false, true), ("thodarnthu pannu", false, true), ("Carry on.", false, false), ("keep going", false, false), ("continúa", false, true), ("keep going", true, false), ("continue", true, false)])
func onlyWordsForTheWorkStartItAgainAtOnce(_ words: String, _ isFaint: Bool, _ atOnce: Bool) async {
    for late in [false, true] {
        for isForUs in atOnce ? [false] : [false, true] {
            let r = await stopped([.done("ok")]) { if late { $0.attentionSeconds = 0; $0.correctionSeconds = 0 } }
            r.brain.forUs.value = isForUs
            let u = r.ears.begin(), n = r.brain.requests.value.count
            r.ears.partial(u, words); await r.rest(60)
            // Nothing leaves this Mac before somebody has judged it, unless we are expected to listen anyway.
            #expect(atOnce || r.brain.requests.value.count == n)
            r.ears.final(u, words, isFaint: isFaint)
            if atOnce || isForUs {
                #expect(await r.until { r.now.caption == "ok" }, "\(words) \(r.now)")
                let last = r.brain.requests.value.last!
                #expect(last.goal == "write a story" && last.history.contains(Turn(.hands, "type \"once\"")), "\(words) \(last.goal)")
            } else {
                #expect(await r.until { r.brain.judged.value.count == 1 && r.now.caption == "Not for me" }, "\(words) \(r.now)")
                #expect((n...(late || isFaint ? n : n + 1)).contains(r.brain.requests.value.count) && r.now.canGoOn && r.motor.did.value.count { $0 == .type("once") } == 1)
            }
            #expect(r.brain.judged.value.count == (atOnce ? 0 : 1), "\(words)")
            await r.loop.shutdown()
        }
    }
}

/// Much later even "continue" is judged first, and the yes takes the task up with all that was done.
@Test func aJudgedContinueTakesTheTaskUp() async {
    let r = await stopped([.done("ok")]) { $0.attentionSeconds = 0; $0.rememberSeconds = 0.1 }
    r.brain.forUs.value = true
    await r.rest(200)
    r.ears.say("keep going please")
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(r.brain.judged.value.count == 1 && r.brain.requests.value.last!.goal == "write a story" && r.brain.requests.value.last!.history.contains(Turn(.hands, "type \"once\"")))
    await r.loop.shutdown()
}

// MARK: play only where it works

@Test func playIsOfferedOnlyWhereItCanWork() async {
    let step = [BrainEvent.action(.scroll(.down, amount: 1, at: nil))]
    let poor = await Rig(FakeBrain([step + [.finished(Usage(usd: 0.03))]])) { $0.maxUSD = 0.05 }
    poor.loop.submit("find it")
    #expect(await poor.until { poor.now.problem == "Money limit for one task reached." && poor.idle }, "\(poor.now)")
    #expect(!poor.now.canGoOn)
    poor.ears.say("continue")
    #expect(await poor.until { poor.now.caption == nothing }, "\(poor.now)")
    await poor.loop.shutdown()

    let long = await Rig(FakeBrain([step])) { $0.maxSteps = 3 }
    let page = Box(1)
    long.motor.after.value = { [map = long.map] _ in page.with { $0 += 1 }; map.elements.with { $0[2].value = "page \(page.value)" } }
    long.brain.verdict.value = .notYet("more to do")
    long.loop.submit("find it")
    #expect(await long.until { long.now.problem == "Too many steps. Stopped." && long.now.canGoOn }, "\(long.now)")
    let n = long.brain.requests.value.count
    long.loop.resume()
    #expect(await long.until { long.brain.requests.value.count == 2 * n })
    await long.loop.shutdown()

    for (kind, retry, works) in [("daily money limit", false, false), ("task money limit", false, false), ("no key", false, false), ("offline", true, true), ("http 503", true, true)] {
        let r = await Rig(FakeBrain([[]]))
        r.brain.actFails.value = Hint(kind: kind, worthRetry: retry)
        r.loop.submit("find it")
        #expect(await r.until { r.idle && r.now.problem != nil })
        #expect(r.now.canGoOn == works, "\(kind)")
        await r.loop.shutdown()
    }
}
private struct Hint: Error, RetryHint { let kind: String, worthRetry: Bool }

// MARK: beside a question

/// Words from before the card came are no answer to it, and no reason to draw it again.
@Test(arguments: [true, false]) func aLateYesForOtherWordsKeepsTheCard(_ yes: Bool) async {
    let r = await Rig(FakeBrain([send, .done("no")], [.done("ok")], first: .milliseconds(200))) { $0.doubtSeconds = 0.1 }
    r.brain.judging.value = .milliseconds(700); r.brain.forUs.value = true
    r.loop.submit("write to Priya")
    #expect(await r.until { r.brain.requests.value.count == 1 })
    r.ears.say(shorter)
    #expect(await r.until { r.now.question != nil })
    let card = r.now.question?.id
    await r.rest(700)
    #expect(r.now.phase == .confirming && r.now.question?.id == card && r.motor.did.value.isEmpty && r.brain.requests.value.count == 1, "\(r.now)")
    r.ears.say(yes ? "yes" : "no")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value == (yes ? [send] : []) && said(r) == ["write to Priya", shorter])
    await r.loop.shutdown()
}
/// What is said to the card counts as before.
@Test func otherWordsSaidToTheCardStillReplaceIt() async {
    let r = await Rig(FakeBrain([send, .done("no")], [.done("ok")])) { $0.doubtSeconds = 0.1 }
    r.brain.judging.value = .milliseconds(400); r.brain.forUs.value = true
    r.loop.submit("write to Priya")
    #expect(await r.until { r.now.question != nil })
    await r.rest(60)
    r.ears.say(shorter)
    #expect(await r.until { r.now.question == nil && r.idle && r.now.caption == "ok" }, "\(r.now)")
    #expect(r.motor.did.value.isEmpty)
    await r.loop.shutdown()
}

// MARK: an app is opened when the wish is clear

@Test func aLoneOpenWaitsForTheLastWord() async {
    let r = await Rig(FakeBrain([.openApp("TextEdit"), .done("ok")], first: .milliseconds(20)))
    var u = r.ears.begin(); r.ears.partial(u, "open mail", quiet: 0.3)
    await r.rest(300)
    #expect(r.motor.did.value.isEmpty)
    r.ears.final(u, "open mail")
    #expect(await r.until { r.motor.did.value == [.openApp("Mail")] && r.idle })
    // With a next step nothing can take it back.
    u = r.ears.begin(); r.ears.partial(u, "open mail and write", quiet: 0)
    #expect(await r.until { r.motor.did.value.count == 2 })
    r.ears.final(u, "hmm")
    #expect(await r.until { r.idle })
    // Nor does the brain open it while the sentence can still say "only when I say so".
    u = r.ears.begin(); r.ears.partial(u, "open TextEdit only")
    #expect(await r.until { !r.brain.requests.value.isEmpty })
    await r.rest(150)
    #expect(r.motor.did.value.count == 2)
    r.ears.final(u, "open TextEdit only")
    #expect(await r.until { r.motor.did.value.last == .openApp("TextEdit") })
    await r.loop.shutdown()
}

// MARK: a slow judge

private let tv = ["Good evening everybody.", "The bread is in the oven.", "How much flour do we need?", "That looks wonderful.", "Five hundred grams.", "Next week we make soup."].map { "she says: " + $0 }

/// Other talk was glued to the words that already waited, and their check began again with each sentence.
@Test(arguments: [true, false]) func aTelevisionDoesNotHoldUpWhatIsJudged(_ works: Bool) async {
    let r = works ? await busy([.done("ok")]) { $0.doubtSeconds = 0.2 } : await Rig(FakeBrain([save, .done("ok")])) { $0.doubtSeconds = 0.2; $0.attentionSeconds = 0 }
    let before = r.motor.did.value.filter { $0 == save }.count
    r.brain.judging.value = .milliseconds(1000); r.brain.mine.value = [shorter]
    let t = Mono.now
    r.ears.say(shorter)
    for l in tv {
        await r.rest(130); r.ears.say(l, isFaint: true)
        if Mono.now - t < 0.9 { #expect(r.motor.did.value.filter { $0 == save }.count == before && !heard(r, shorter)) }
    }
    #expect(await r.until { heard(r, shorter) })
    #expect(Mono.now - t < 1.9)
    #expect(await r.until { r.now.caption == "ok" }, "\(r.now)")
    #expect(said(r) == (works ? ["write a story", shorter] : [shorter]))
    await r.rest(1200)
    #expect(r.brain.judged.value.filter { $0.words == shorter }.count == 1 && !r.brain.requests.value.contains { q in tv.contains { l in q.goal.contains(l) || q.history.contains { $0.who == .user && $0.text.contains(l) } } })
    await r.loop.shutdown()
}

/// The task that judged words may be stays behind the gate, whatever else is said and however long it takes.
@Test func aSlowJudgeOpensNothing() async {
    let r = await Rig(FakeBrain([save, .openApp("Mail"), .done("ok")])) { $0.doubtSeconds = 0.1; $0.attentionSeconds = 0 }
    r.brain.judging.value = .milliseconds(1200)
    for next in ["", "yes", "hmm", "continue"] {
        let n = r.brain.judged.value.count
        r.ears.say("she needs this file saved")
        #expect(await r.until { r.brain.judged.value.count == n + 1 })
        await r.rest(250)
        if !next.isEmpty { r.ears.say(next) } else { let u = r.ears.begin(); r.ears.out.send(.nothing(utterance: u)) }
        await r.rest(1300)
        #expect(r.motor.did.value.isEmpty && r.brain.requests.value.isEmpty, "\(next) \(r.motor.did.value)")
    }
    await r.loop.shutdown()
}

/// "Red", then "blue": the yes for the first came last, and the old wish won.
@Test func lateWordsKeepTheirPlaceInTime() async {
    let red = "she likes it red", blue = "use blue now", green = "she likes it green"
    let r = await busy((1...80).map { .wait(milliseconds: $0) }) { $0.doubtSeconds = 0.1 }
    r.brain.forUs.value = true; r.brain.judgeTimes.value = [red: .milliseconds(700), green: .milliseconds(900)]
    r.ears.say(red); await r.rest(200)
    r.ears.say(blue)
    #expect(await r.until { said(r) == ["write a story", blue] }, "\(said(r))")
    #expect(await r.until { said(r).contains(red) })
    #expect(said(r) == ["write a story", red, blue])
    // Newer words wait on when older ones get their yes.
    r.brain.judgeTimes.value[red] = .milliseconds(500)
    r.ears.say(red); await r.rest(200); r.ears.say(green)
    #expect(await r.until { said(r).last == red && said(r).count == 4 }, "\(said(r))")
    #expect(await r.until { said(r) == ["write a story", red, blue, red, green] }, "\(said(r))")
    await r.loop.shutdown()
}

/// A sentence that comes later must not lend its words to the wish that may stand alone.
@Test func wordsInTheMiddleKeepTheirPermissions() {
    func words(_ text: String, at: Double, alone: Bool = false) -> Sentence { Sentence(text, heard: at, mayStandAlone: alone) }
    let w = Work([words("write a story", at: 10)])
    w.hears(words("make it blue", at: 30, alone: true))
    #expect(w.aside == "make it blue")
    w.hears(words("make it red", at: 20, alone: true))
    #expect(w.aside == "make it blue" && w.asked == "write a story\nmake it red\nmake it blue")
    let order = w.history.map { $0.who == .note ? "note" : $0.text }
    #expect(order == ["note", "make it red", "note", "make it blue"])
    w.hears(words("and bold", at: 40))
    #expect(w.aside == "make it blue\nand bold" && w.words == "and bold")
    let x = Work([words("write a story", at: 10)])
    x.hears(words("and bold", at: 30)); x.hears(words("send it", at: 20, alone: true))
    #expect(x.aside == "send it\nand bold" && x.sentences == 3)
}
