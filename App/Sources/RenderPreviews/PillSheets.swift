import HandsCore
import HandsUI
import SwiftUI

private let moment = 100.0

private func live(_ s: SessionSnapshot) -> SessionSnapshot { var s = s; s.watching = true; return s }
private func paid(_ words: String, _ receipt: String) -> SessionSnapshot { var s = SessionSnapshot(phase: .idle, caption: words); s.receipt = receipt; return s }
private func known(_ words: String, _ receipt: String) -> SessionSnapshot { var s = paid(words, receipt); s.canRemember = true; return s }
private func question(_ text: String, left: Double) -> SessionSnapshot.Question {
    .init(text: text, expires: moment + left)
}

struct Shot {
    var name: String
    var snapshot: SessionSnapshot
}

private let shots: [(String, [SessionSnapshot])] = [
    // Nobody speaks yet, then a voice.
    ("0-getting-ready", [{ var s = SessionSnapshot(phase: .idle, level: 0.004); s.opening = true; return s }(),
                         { var s = SessionSnapshot(phase: .idle, level: 0.06); s.opening = true; return s }(),
                         .init(phase: .idle, caption: "Listening. Say what to do.")]),
    ("0-small", [.init(), .init(phase: .idle), .init(phase: .hearing, level: 0.1, unsure: true), .init(phase: .thinking, unsure: true)]),
    ("8-note", [.init(phase: .idle, note: .init(.answer, "Three people: Arun, Meena and Ravi.", heard: "how many people are in this list")),
                .init(phase: .idle, note: .init(.question, "எந்த ஃபைலை அழிக்கணும்? ரெண்டு இருக்கு: budget.xlsx, budget-old.xlsx", heard: "antha budget file ah delete pannu")),
                .init(phase: .hearing, heard: "the old one", level: 0.05, note: .init(.question, "Which file? There are two: budget.xlsx and budget-old.xlsx.", heard: "delete the budget file")),
                .init(phase: .idle, note: .init(.answer, "இந்தப் பக்கம் மின்கட்டணம் பற்றியது. கடைசி தேதி ஜனவரி 5. மொத்தம் 1,240 ரூபாய். ஆன்லைனில் கட்டினால் கூடுதல் கட்டணம் இல்லை. தாமதமானால் நாளொன்றுக்குப் பத்து ரூபாய் சேரும்.", heard: "இந்தப் பேஜ்ல என்ன எழுதி இருக்கு"))]),
    ("1-rest", [.init(phase: .idle), .init(phase: .idle, caption: "முடிந்தது. சஃபாரி திறக்கப்பட்டது.")]),
    ("1-receipt", [paid("Calculator is open.", "0.4 s"), paid("The three files are in the folder Holiday.", "12 s · $0.0002")]),
    ("1-bookmark", [known("A new note is open.", "4.2 s · $0.0002"), known("The three files are in the folder Holiday.", "12 s · $0.0002"), paid("A new note is open.", "0.4 s · from memory")]),
    ("2-hearing", [.init(phase: .hearing, heard: "Open my notes and add milk to the shopping list", level: 0.1),
                   .init(phase: .hearing, heard: "ப்ரியாவுக்கு நாளைக்குக் காலையில் பத்து மணிக்குச் சந்திக்கலாம் என்று ஒரு செய்தி அனுப்பிவிட்டு அப்புறம் நாட்காட்டியில் சேர்த்துவிடு", level: 0.02),
                   .init(phase: .hearing),
                   .init(phase: .hearing, heard: "மின்னஞ்சல்களிலிருந்துபதிவிறக்கம்செய்யப்பட்டவற்றையெல்லாம்ஒழுங்குபடுத்திக்கொண்டிருக்கிறேன் பார்", level: 0.25)]),
    ("3-thinking", [.init(phase: .thinking, heard: "Open my notes and add milk to the shopping list", startedAt: 1),
                    .init(phase: .thinking, heard: "சஃபாரியில் வானிலை பார்", startedAt: 1)]),
    ("4-acting", [.init(phase: .acting, caption: "Opening Notes", startedAt: 1),
                  .init(phase: .acting, caption: "குறிப்புகளில் பால் சேர்க்கிறேன்", startedAt: 1)]),
    ("4-live", [live(.init(phase: .acting, caption: "Opening Notes", startedAt: 1)),
                live(.init(phase: .thinking, caption: "Reading the page about the night trains to the coast", startedAt: 1))]),
    ("5-asking", [.init(phase: .confirming, question: question("Send “Running ten minutes late” to Priya?", left: 13), startedAt: 1),
                  .init(phase: .confirming, question: question("“பத்து நிமிடம் தாமதமாகும்” என்று ப்ரியாவுக்கு அனுப்பவா?", left: 6), startedAt: 1)]),
    ("6-paused", [.init(phase: .paused, caption: "You took over. Say “continue”.", startedAt: 1),
                  .init(phase: .paused, caption: "You moved the mouse. Going on soon.", startedAt: 1),
                  { var s = SessionSnapshot(phase: .paused, caption: "You took over. Click play to go on.", startedAt: 1); s.deaf = true; return s }()]),
    ("5-asking-words", [.init(phase: .confirming, question: .init(text: "Send “Running ten minutes late” to Priya?", say: "yes, send", expires: moment + 13), startedAt: 1),
                        { var s = SessionSnapshot(phase: .confirming, question: question("Send “Running ten minutes late” to Priya?", left: 13), startedAt: 1); s.deaf = true; return s }()]),
    ("6-stopped", [{ var s = SessionSnapshot(phase: .idle, caption: "Stopped"); s.canGoOn = true; return s }(),
                   { var s = SessionSnapshot(phase: .idle, caption: "Nothing is changing. Stopped.", problem: "Nothing is changing. Stopped."); s.canGoOn = true; return s }()]),
    ("6-silent", [{ var s = SessionSnapshot(phase: .paused, caption: "You took over. Click play to go on.", startedAt: 1); s.silent = true; return s }(),
                  { var s = SessionSnapshot(phase: .paused, caption: "You moved the mouse. Going on soon.", startedAt: 1); s.silent = true; return s }(),
                  { var s = SessionSnapshot(phase: .idle, note: .init(.question, "Which file? There are two: budget.xlsx and budget-old.xlsx.")); s.silent = true; return s }(),
                  { var s = SessionSnapshot(phase: .confirming, question: question("Send “Running ten minutes late” to Priya?", left: 13), startedAt: 1); s.silent = true; return s }()]),
    ("7-problem", [.init(phase: .failed, problem: "The model is still downloading, 35%."),
                   .init(phase: .failed, problem: "Accessibility is not allowed yet. Open Setup from the menu bar."),
                   .init(phase: .failed, problem: "No service for this model promises to keep nothing. Choose another model, or turn that off in Setup."),
                   .init(phase: .failed, problem: "Today's spending record cannot be read, so nothing was sent. Delete spend.json in the app's folder, then try again."),
                   .init(phase: .failed, problem: "இணைய இணைப்பு இல்லை. மீண்டும் முயற்சி செய்யவும்.")]),
]

@MainActor func pillCell(_ s: SessionSnapshot, on b: Backdrop?, comfort: Comfort = Comfort(), hovered: PillControl? = nil, focused: PillControl? = nil,
                         typesOnly: Bool = false, read: Bool = false, at t: Double = moment) -> some View {
    let size = PillLayout.panel
    let state = PillState(s, read: read, ready: true, typesOnly: typesOnly)
    let height: CGFloat = state.isCompact ? 130 : state.question == nil && state.note == nil ? 80 + PillLayout.height(state) + (state.mode == .problem ? 15 : 0) : size.height
    var motion = MarkMotion(state.mode), meter = LevelMeter()
    motion.beat = t - 0.28
    meter.push(s.level, at: t)
    return ZStack {
        b?.view(size)
        PillView(state: state, motion: motion, level: meter.value, hovered: hovered, focused: focused, frozenAt: t)
            .environment(\.previewBackdrop, (b ?? .light).glass(size))
            .environment(\.comfort, comfort)
    }
    .frame(width: size.width, height: height, alignment: .bottom).clipped()
}

@MainActor func pillSheets() {
    run("pill-9-extra") {
        let problem = SessionSnapshot(phase: .failed, problem: "The microphone is not allowed yet. Open Setup from the menu bar.")
        var closed = SessionSnapshot(phase: .confirming, question: question("Delete 3 files from Downloads?", left: 13), startedAt: 1)
        closed.deaf = true
        return draw(VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(problem, on: $0, hovered: .fix) } }
            HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(problem, on: $0, read: true) } }
            HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(.init(), on: $0, typesOnly: true) } }
            HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(closed, on: $0, focused: .no) } }
        })
    }
    for (name, rows) in shots {
        run("pill-" + name) {
            draw(VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack(spacing: 0) { ForEach(Backdrop.allCases, id: \.self) { pillCell(rows[i], on: $0) } }
                }
            })
        }
    }
}
