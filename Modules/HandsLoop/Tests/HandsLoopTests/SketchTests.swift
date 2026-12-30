#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// The screen of these tests is 100 points wide and high. The photo is on the left and the page on the right.
private let photo = CGRect(x: 0, y: 20, width: 40, height: 80), page = CGRect(x: 20, y: 20, width: 80, height: 80)
private let trace = Action.trace(photo, onto: page)

private func strokes(_ r: Rig) -> [[CGPoint]] { r.motor.did.value.compactMap { if case .draw(let p) = $0 { p } else { nil } } }

/// Lines that the eyes are said to see, in the unit of the photo's longer side.
private func rig(_ lines: [[CGPoint]], delay: Duration = .zero) async -> Rig {
    let r = await Rig(FakeBrain([trace], [.done("ok")]), motorDelay: delay, deaf: true) { $0.restSeconds = 0.2; $0.takeoverGrace = 0 }
    r.map.elements.value = []
    r.eyes.seen.value = lines
    return r
}
private let rows = (0..<12).map { i in [CGPoint(x: 0.05, y: 0.05 + 0.07 * CGFloat(i)), CGPoint(x: 0.25, y: 0.08 + 0.07 * CGFloat(i)), CGPoint(x: 0.45, y: 0.05 + 0.07 * CGFloat(i))] }

@Test func aPhotoIsTracedLineByLine() async {
    let r = await rig(rows)
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle })
    let all = strokes(r)
    #expect(all.count == rows.count && r.eyes.asked.value == [photo])
    #expect(all.joined().allSatisfy(page.contains), "nothing beside the page")
    // Not out of shape: twice as high as wide stays so, and it lies in the middle.
    #expect(abs((all[0][2].x - all[0][0].x) - 0.4 * 80 * 0.96) < 0.01 && abs(all[0][1].x - page.midX - (0.25 - 0.25) * 80) < 0.01)
    #expect(r.gate.seen.value.filter { $0.action == trace }.count >= 1, "the rules see it once as a whole")
    let told = r.brain.requests.value.last?.history.map(\.text).joined(separator: "\n") ?? ""
    #expect(told.contains("The drawing is there: 12 lines") && told.contains("trace point 0,20 onto point 20,20"))
}

@Test func noLineBeginsOnAButton() async {
    let r = await rig(rows)
    r.map.elements.value = [UIElement(id: 5, role: "button", label: "Delete", frame: CGRect(x: 40, y: 20, width: 10, height: 20))]
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle })
    let taken = CGRect(x: 37, y: 17, width: 16, height: 26), all = strokes(r)
    #expect(!all.isEmpty && all.count < rows.count && all.allSatisfy { !taken.contains($0[0]) && !taken.contains($0[$0.count - 1]) })
}

@Test func aPictureWithoutLinesIsSaidToBeNone() async {
    let r = await rig([])
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle })
    #expect(strokes(r).isEmpty && r.brain.requests.value.last?.history.contains { $0.text.contains("no clear lines") } == true)
}

@Test func aStopEndsTheDrawing() async {
    let r = await rig((0..<200).map { _ in rows[3] }, delay: .milliseconds(5))
    r.loop.submit("draw this photo")
    #expect(await r.until { strokes(r).count > 3 })
    r.loop.stopNow()
    #expect(await r.until { r.idle })
    let n = strokes(r).count
    await r.rest(60)
    #expect(n < 100 && strokes(r).count == n)
}

/// The page may be somewhere else after that. The model looks first and never hears that the drawing is whole.
/// The hand comes with the fourth line itself, however fast the computer is. Right after a request it would not count, so `rig` has no grace.
@Test func aHandOnTheMouseEndsTheDrawing() async {
    let r = await rig((0..<200).map { _ in rows[3] }, delay: .milliseconds(5))
    r.motor.after.value = { [person = r.person, did = r.motor.did] _ in if did.value.count == 4 { person.out.send(.touched(.move(200))) } }
    r.loop.submit("draw this photo")
    #expect(await r.until(6000) { r.brain.requests.value.count > 1 }, "\(r.now)")
    let told = r.brain.requests.value.last?.history.map(\.text).joined(separator: "\n") ?? ""
    #expect(strokes(r).count < 100 && told.contains("a part of it may be there") && !told.contains("The drawing is there"), "\(told)")
}

@Test func onThePhotoItselfItStaysInPlace() {
    let lines = [[CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.4, y: 0.9)]]
    #expect(Runner.placed(lines, from: photo, onto: photo.offsetBy(dx: 1, dy: 0)) == [[CGPoint(x: 9, y: 28), CGPoint(x: 33, y: 92)]])
    #expect(Runner.placed([[CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.4, y: 1.2)]], from: photo, onto: page).isEmpty, "a line that leaves the page is left out")
}

/// What the eyes see on the page: each line so far, with a pen that is this wide.
private func paper(_ r: Rig, pen: CGFloat) {
    r.eyes.page.value = { area in
        strokes(r).reduce(0) { sum, l in area.contains(l[0]) ? sum + pen * zip(l, l.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } : sum }
    }
}

@Test func theFirstLineTellsHowWideThePenIs() async {
    let r = await rig(rows)
    paper(r, pen: 1)
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle })
    // The drawing is 76.8 points high.
    #expect(r.eyes.pens.value.count == 2 && r.eyes.pens.value[0] == nil && r.eyes.pens.value[1] == 0.006, "a thick pen on a small page")
    #expect(strokes(r).count == rows.count && Set(strokes(r).map { $0[0].y }).count == rows.count, "the first line is not drawn again")

    let thin = await rig(rows)
    paper(thin, pen: 0.13)
    thin.loop.submit("draw this photo")
    #expect(await thin.until { thin.brain.requests.value.count == 2 && thin.idle })
    #expect(abs(((thin.eyes.pens.value.last ?? nil) ?? 0) - 0.13 * 1.1 / 76.8) < 0.0002)
}

/// Without a pen each line would move something, or mark it.
@Test func withoutAMarkItStopsAfterTheFirstLine() async {
    let r = await rig(rows)
    paper(r, pen: 0)
    r.loop.submit("draw this photo")
    #expect(await r.until(6000) { r.brain.requests.value.count == 2 && r.idle })
    #expect(strokes(r).count == 1 && r.brain.requests.value.last?.history.contains { $0.text.contains("left no mark") } == true)
}

@Test func theDrawingFillsTheRealPage() async {
    let real = CGRect(x: 30, y: 10, width: 70, height: 90)
    #expect(Runner.fitted(page, real) == real.insetBy(dx: 2, dy: 2), "nearly the page is the page")
    #expect(Runner.fitted(page, nil) == page)
    #expect(Runner.fitted(page, CGRect(x: 0, y: 0, width: 200, height: 200)) == page, "a place on a large page stays that place")
    let r = await rig(rows)
    r.eyes.empty.value = real
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 2 && r.idle })
    #expect(strokes(r).count == rows.count && strokes(r).joined().allSatisfy(real.contains) && strokes(r).joined().contains { $0.y < 20 })
}

/// In the first real try it added a page and traced in one breath, and the drawing came out tiny.
@Test func itLooksBeforeItTraces() async {
    let r = await Rig(FakeBrain([.click(.point(CGPoint(x: 3, y: 3))), trace], [trace], [.done("ok")]), deaf: true)
    r.map.elements.value = []
    r.eyes.seen.value = rows
    r.loop.submit("add a page and draw this photo")
    #expect(await r.until { r.brain.requests.value.count == 3 && r.idle })
    #expect(strokes(r).count == rows.count && r.eyes.asked.value.count == 1, "only the second one was done")
    #expect(r.brain.requests.value[1].history.contains { $0.text.contains("Nothing was traced yet") })
}

/// In a real try the model wanted the same portrait again, and the second one went right over the first.
@Test func itNeverDrawsOverItsOwnDrawing() async {
    let r = await Rig(FakeBrain([trace], [trace], [trace], [.done("ok")]), deaf: true)
    r.map.elements.value = []
    r.eyes.seen.value = rows
    r.loop.submit("draw this photo")
    #expect(await r.until { r.brain.requests.value.count >= 3 && r.idle })
    #expect(strokes(r).count == rows.count, "one drawing only")
    #expect(r.brain.requests.value[2].history.contains { $0.text.contains("on this page already") })
}
/// Two photos for two pages: the second page lies where the first one was, and it is empty.
@Test func aNewEmptyPageGetsItsOwnDrawing() async {
    // The model gives the boxes a little different each time.
    let r = await Rig(FakeBrain([trace], [.trace(photo, onto: page.offsetBy(dx: 4, dy: 4))], [.done("ok")]), deaf: true)
    r.map.elements.value = []
    r.eyes.seen.value = rows
    r.eyes.empty.value = page
    r.loop.submit("draw this photo on both pages")
    #expect(await r.until { r.brain.requests.value.count == 3 && r.idle })
    #expect(strokes(r).count == rows.count * 2)
}
