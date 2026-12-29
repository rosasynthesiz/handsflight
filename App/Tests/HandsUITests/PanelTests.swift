import AppKit
import HandsCore
import Testing
@testable import HandsUI

@MainActor @Test func panelsFloatEverywhereWithoutTakingOver() {
    let store = scratchStore(), m = PillModel(session: FakeSession()), w = PillWindow(model: m, store: store)
    let all = [w.panel, MarkerWindow().panel, RingWindow().panel] + w.hits.values
    for p in all {
        #expect(p.styleMask.contains(.nonactivatingPanel))
        #expect(!p.canBecomeKey && !p.canBecomeMain)
        #expect(p.level == .statusBar)
        #expect(p.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]))
        #expect(p.sharingType == .none)
        #expect(!p.isOpaque && !p.hasShadow && !p.hidesOnDeactivate)
    }
    #expect(w.panel.ignoresMouseEvents, "the pill itself lets clicks through")
    #expect(w.hits.values.allSatisfy { !$0.ignoresMouseEvents })
    let type = TypeWindow { _, _ in }
    #expect(type.panel.canBecomeKey && !type.panel.canBecomeMain)
    #expect(type.panel.sharingType == .none)
}

@MainActor @Test func setupWindowIsNotShared() {
    let store = scratchStore(), m = PillModel(session: FakeSession())
    let setup = setupModel(store)
    let w = SetupWindow(model: setup, pill: m, listen: {}, type: {}, closed: {})
    #expect(w.window.sharingType == .none)
    #expect(!w.window.isVisible)
}

private let left = Display(id: "left", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 70, width: 1512, height: 880))
private let right = Display(id: "right", frame: CGRect(x: 1512, y: -200, width: 2560, height: 1440), visible: CGRect(x: 1512, y: -200, width: 2560, height: 1415))

@Test func thePillStartsAtTheLowerMiddle() {
    #expect(Placement.anchor(nil, on: [left, right], width: 408, height: 75) == CGPoint(x: 756, y: 90))
    #expect(Placement.anchor(nil, on: [], width: 408, height: 75) == nil)
}

@Test func thePlaceIsRememberedPerDisplay() throws {
    let spot = CGPoint(x: 3000, y: 400)
    let place = try #require(Placement.remember(spot, on: [left, right]))
    #expect(place.display == "right")
    #expect(Placement.anchor(place, on: [left, right], width: 408, height: 75) == spot)
    // Unplugged: same offset on the main display, but never off its edge.
    let home = try #require(Placement.anchor(place, on: [left], width: 408, height: 75))
    #expect(left.visible.contains(CGRect(x: home.x - 204, y: home.y, width: 408, height: 75)))
    #expect(Placement.anchor(place, on: [left, right], width: 408, height: 75) == spot, "back when the display returns")
}

@Test func theCardAlwaysFits() {
    let top = PillPlace(display: "left", dx: 0, up: 850)
    let p = Placement.anchor(top, on: [left], width: PillLayout.wide, height: PillLayout.tallest)!
    #expect(p.y + PillLayout.tallest <= left.visible.maxY)
    #expect(Placement.remember(CGPoint(x: 1600, y: 5000), on: [left, right])?.display == "right", "dropped outside: nearest display")
}

@Test func sessionPointsBecomeWindowPoints() {
    #expect(Placement.cocoa(CGPoint(x: 10, y: 20), mainHeight: 982) == CGPoint(x: 10, y: 962))
    #expect(Placement.cocoa(CGPoint(x: 1600, y: -100), mainHeight: 982) == CGPoint(x: 1600, y: 1082))
}

@MainActor @Test func theRingGoesRoundTheControl() {
    let f = RingWindow.frame(around: CGRect(x: 100, y: 200, width: 80, height: 20), mainHeight: 982)
    #expect(f.insetBy(dx: RingView.room, dy: RingView.room) == CGRect(x: 100, y: 762, width: 80, height: 20))
}

private func about(_ place: CGRect?, _ text: String = "Send “Running ten minutes late” to Priya?") -> PillState {
    var q = SessionSnapshot.Question(text: text, expires: 1e9)
    q.place = place
    return PillState(SessionSnapshot(phase: .confirming, question: q, startedAt: 1), ready: true)
}
private func card(_ s: PillState, at p: CGPoint) -> CGRect {
    CGRect(x: p.x - PillLayout.wide / 2, y: p.y, width: PillLayout.wide, height: PillLayout.height(s))
}

/// The card opened over the very button that it asked about.
@Test func aQuestionStaysClearOfWhatItAsksAbout() {
    let home = CGPoint(x: 756, y: 90), long = String(repeating: "Pay ₹1,250.00 to Sri Murugan Stores? ", count: 12)
    var moved = 0
    for text in ["Send it?", long] {
        for size in [CGSize(width: 24, height: 24), CGSize(width: 180, height: 44), CGSize(width: 900, height: 60)] {
            for x in stride(from: 0, through: 1512 - size.width, by: 84) {
                for y in stride(from: 40, through: 900 - size.height, by: 47) {
                    let place = CGRect(origin: CGPoint(x: x, y: y), size: size), s = about(place, text)
                    var stand = Standing()
                    stand.settle(s, home: nil, on: [left, right])
                    let ring = RingWindow.frame(around: place, mainHeight: 982)
                    #expect(!card(s, at: stand.anchor).intersects(ring), "\(place)")
                    #expect(left.visible.contains(card(s, at: stand.anchor)), "\(place)")
                    if stand.anchor != home { moved += 1 } else { #expect(!card(s, at: home).intersects(ring)) }
                }
            }
        }
    }
    #expect(moved > 50)
}

@Test func theCardStaysAtHomeWhenNothingIsUnderIt() {
    for place in [nil, CGRect(x: 100, y: 100, width: 80, height: 30), CGRect(x: 2000, y: 850, width: 80, height: 30)] {
        var stand = Standing()
        stand.settle(about(place), home: nil, on: [left, right])
        #expect(stand.anchor == CGPoint(x: 756, y: 90))
    }
    // As large as the screen: nothing is clear of it, so the card at least stays on the screen.
    var stand = Standing()
    let all = about(CGRect(x: 0, y: 0, width: 1512, height: 982))
    stand.settle(all, home: nil, on: [left])
    #expect(left.visible.contains(card(all, at: stand.anchor)))
}

/// A card pushed aside for a moment took the pill's home with it.
@Test func aCardDraggedAsideLeavesTheHomeAlone() {
    let asking = about(nil), aside = CGPoint(x: 300, y: 500), home = CGPoint(x: 756, y: 90), resting = PillState(mode: .rest)
    var stand = Standing()
    stand.settle(asking, home: nil, on: [left])
    let nothing = stand.drop(at: aside, asking, on: [left])
    #expect(nothing == nil, "nothing to remember")
    stand.settle(asking, home: nil, on: [left])
    #expect(stand.anchor == aside, "it stays there while the card is open")
    stand.settle(resting, home: nil, on: [left])
    #expect(stand.anchor == home)
    stand.settle(about(nil), home: nil, on: [left])
    #expect(stand.anchor == home, "the next question is another card")
    let place = stand.drop(at: aside, resting, on: [left])
    stand.settle(resting, home: place, on: [left])
    #expect(stand.anchor == aside, "without a card the pill gets a new home")
}

/// A Stop that slips away under the pointer would send the click to the page below.
@MainActor @Test func aPressThatWasOnItsWayStillStops() async throws {
    let session = FakeSession(), m = PillModel(session: session), w = PillWindow(model: m, store: scratchStore())
    guard let main = NSScreen.screens.first else { return }
    w.linger = 0.3
    m.apply(SessionSnapshot(phase: .acting, startedAt: 1))
    w.place()
    let stop = try #require(w.hits[.stop]).frame
    m.hover(.stop)
    var s = asking(expires: Mono.now + 60)
    // The question is about the button that lies under Stop.
    s.question?.place = CGRect(x: stop.minX, y: main.frame.height - stop.maxY, width: stop.width, height: stop.height)
    m.apply(s)
    w.place()
    #expect(w.hits[.stop]?.frame == stop)
    #expect(try #require(w.hits[.no]).frame.intersects(stop) == false, "the card itself is clear of it at once")
    #expect(await soon { w.hits[.stop]?.frame != stop })
    #expect(!w.panel.isVisible)
}

@Test func aQuestionAndANoteSayWhatTheyAreAbout() {
    let place = CGRect(x: 1, y: 2, width: 3, height: 4), q = about(place)
    #expect(q.place == place && q.card == q.question?.id)
    let n = PillState(SessionSnapshot(phase: .idle, note: .init(.answer, "It is here.", place: place)))
    #expect(n.place == place && n.card == n.note?.id)
    #expect(PillState(mode: .rest).card == nil)
}
