import AppKit
import HandsCore
import HandsUI
import SwiftUI

/// Special wishes, movement over time, the marker, the typing field, the menu bar pictures and the app icon.
@MainActor func otherSheets() {
    let asking = SessionSnapshot(phase: .confirming, question: .init(text: "Delete 3 files from Downloads?", expires: 109), startedAt: 1)
    let thinking = SessionSnapshot(phase: .thinking, heard: "வானிலை என்ன", startedAt: 1)
    for (name, comfort) in [("contrast", Comfort(moreContrast: true)), ("solid", Comfort(reduceTransparency: true)), ("less-motion", Comfort(reduceMotion: true))] {
        run("comfort-" + name) {
            draw(VStack(spacing: 0) {
                ForEach([thinking, asking], id: \.phase) { s in
                    HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(s, on: $0, comfort: comfort) } }
                }
            })
        }
    }
    run("question-long") {
        let texts = ["Pay ₹1,250.00 to Sri Murugan Stores from the card ending 4021, for order 88213, today?",
                     "மின்கட்டணம் ₹2,480-ஐ தமிழ்நாடு மின்உற்பத்தி மற்றும் பகிர்மானக் கழகத்துக்கு இப்போது செலுத்தவா? செலுத்திய பிறகு இதைத் திரும்பப் பெற முடியாது, ரசீது மின்னஞ்சலில் வரும்."]
        return draw(HStack(spacing: 0) {
            ForEach(texts, id: \.self) { pillCell(.init(phase: .confirming, question: .init(text: $0, expires: 118), startedAt: 1), on: .light) }
        })
    }

    run("question-place") {
        let screen = CGSize(width: 900, height: 560)
        let places = [CGRect(x: 470, y: 440, width: 110, height: 34), CGRect(x: 250, y: 380, width: 400, height: 44), CGRect(x: 60, y: 60, width: 110, height: 34)]
        return draw(HStack(spacing: 2) {
            ForEach(places.indices, id: \.self) { i in Scene(size: screen, place: places[i], backdrop: Backdrop.allCases[i]) }
        }, scale: 1.4)
    }

    // Each row is one state over time, left to right.
    run("motion") {
        let rows: [(String, PillMode, PillMode, [Double])] = [
            ("hearing", .hearing, .hearing, [0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35]),
            ("thinking", .thinking, .thinking, [0, 0.2, 0.4, 0.6, 0.8, 1.0, 1.2, 1.4]),
            ("acting", .acting, .acting, [0, 0.1, 0.2, 0.35, 0.5, 0.7, 0.9, 1.05]),
            ("hearing to thinking", .hearing, .thinking, [0, 0.04, 0.08, 0.12, 0.16, 0.2, 0.26, 0.33]),
            ("thinking to acting", .thinking, .acting, [0, 0.04, 0.08, 0.12, 0.16, 0.2, 0.26, 0.33]),
            ("acting to asking", .acting, .asking, [0, 0.04, 0.08, 0.12, 0.16, 0.2, 0.26, 0.33]),
        ]
        return draw(VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.0) { name, from, to, times in
                HStack(spacing: 10) {
                    Text(name).font(.system(size: 13)).foregroundStyle(.white).frame(width: 150, alignment: .leading)
                    ForEach(times, id: \.self) { MarksFrame(from: from, to: to, at: $0) }
                }
            }
        }
        .padding(20).background(Ink.night))
    }
    run("marker") {
        draw(VStack(spacing: 0) {
            ForEach(Backdrop.allCases, id: \.self) { b in
                HStack(spacing: 0) {
                    ForEach([0.02, 0.08, 0.16, 0.24, 0.32, 0.40], id: \.self) { MarkerView(born: 0, frozenAt: $0) }
                }
                .background { b.view(CGSize(width: 336, height: 56)) }.clipped()
            }
        }, scale: 4)
    }
    run("ring") {
        draw(HStack(spacing: 0) {
            ForEach(Backdrop.allCases, id: \.self) { b in
                VStack(spacing: 20) {
                    ForEach([CGSize(width: 90, height: 28), CGSize(width: 24, height: 24), CGSize(width: 240, height: 60)], id: \.width) { s in
                        RoundedRectangle(cornerRadius: 6).fill(.gray.opacity(0.6)).frame(width: s.width, height: s.height)
                            .padding(RingView.room).overlay { RingView(born: 0, frozenAt: s.height < 30 ? 0.7 : 9) }
                    }
                }
                .frame(width: 320, height: 240).background { b.view(CGSize(width: 320, height: 240)) }.clipped()
            }
        })
    }
    run("type-field") {
        let cells = [("", Backdrop.light), ("சஃபாரியில் நாளைய வானிலை பார்", .dark), ("Reply to Priya: running late", .busy)].compactMap { text, b in
            hosted(ZStack {
                b.view(TypeView.size)
                TypeView(text: text, submit: { _ in }, cancel: {}).environment(\.previewBackdrop, b.glass(TypeView.size))
            }, size: TypeView.size, dark: true)
        }
        return draw(HStack(spacing: 0) { ForEach(cells.indices, id: \.self) { Image(decorative: cells[$0], scale: 2) } })
    }
    run("menu-bar") {
        draw(VStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 22) {
                    ForEach(PillMode.allCases, id: \.self) { m in
                        Image(nsImage: MenuIcon.image(m)).renderingMode(.template).foregroundStyle(dark ? .white : .black)
                    }
                }
                .padding(.horizontal, 20).frame(height: 30).background(dark ? Color(white: 0.12) : Color(white: 0.93))
            }
        }, scale: 5)
    }
    run("icon") { draw(ZStack { Tile(side: 412).shadow(color: .black.opacity(0.3), radius: 10, y: 6) }.frame(width: 512, height: 512)) }
}

/// A whole screen with one button, the question about it and the ring round it.
private struct Scene: View {
    var size: CGSize
    var place: CGRect
    var backdrop: Backdrop

    var body: some View {
        var q = SessionSnapshot.Question(text: "Send “Running ten minutes late” to Priya?", say: "yes, send", expires: 113)
        q.place = place
        let s = SessionSnapshot(phase: .confirming, question: q, startedAt: 1), all = CGRect(origin: .zero, size: size)
        var stand = Standing()
        stand.settle(PillState(s), home: nil, on: [Display(id: "", frame: all, visible: all)])
        return ZStack(alignment: .topLeading) {
            backdrop.view(size)
            RoundedRectangle(cornerRadius: 7).fill(.blue).overlay { Text("Send").font(.system(size: 14, weight: .medium)).foregroundStyle(.white) }
                .frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
            RingView(born: 0, frozenAt: 9).frame(width: place.width + RingView.room * 2, height: place.height + RingView.room * 2)
                .offset(x: place.minX - RingView.room, y: place.minY - RingView.room)
            pillCell(s, on: nil)
                .offset(x: stand.anchor.x - PillLayout.panel.width / 2, y: size.height - stand.anchor.y + PillLayout.margin - PillLayout.panel.height)
        }
        .frame(width: size.width, height: size.height).clipped()
    }
}
