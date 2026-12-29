import HandsCore
import SwiftUI

/// The welcome picture: the real pill at work over a small desktop.
struct Stage: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    @State private var act = Self.best
    @State private var motion = MarkMotion(.acting)

    private static let acts: [(SessionSnapshot, Double)] = [
        (.init(phase: .idle), 1.2),
        (.init(phase: .hearing), 0.5),
        (.init(phase: .hearing, heard: "Open"), 0.35),
        (.init(phase: .hearing, heard: "Open Notes"), 0.9),
        (.init(phase: .thinking, heard: "Open Notes", startedAt: 0), 0.9),
        (.init(phase: .acting, caption: "Opening Notes", startedAt: 0), 2.2),
        (.init(phase: .idle, caption: "Notes is open"), 2.4),
    ]
    /// The act that tells the story by itself: first to be drawn, and the only one with Reduce Motion.
    private static let best = 5

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .bottom) {
            shape.fill(paper.well)
            page(paper).opacity(act >= 5 ? 1 : 0).offset(y: act >= 5 || comfort.reduceMotion ? 58 : 82)
            PillView(state: PillState(Self.acts[act].0), motion: motion, level: { t in
                (1...3).contains(act) && act != 1 ? 0.35 + 0.3 * abs(sin(t * 7.3) * sin(t * 3.1)) : 0
            })
            .offset(y: 22)
        }
        .frame(maxWidth: .infinity).frame(height: 232, alignment: .bottom).clipShape(shape)
        .overlay { shape.strokeBorder(paper.line, lineWidth: 1) }
        .animation(comfort.grow, value: act)
        .task { await play() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: you say Open Notes, and Notes opens.")
    }

    private func page(_ paper: Paper) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Notes").type(.body, .semibold)
            ForEach([250.0, 310, 190], id: \.self) { Capsule().fill(paper.ink.opacity(0.13)).frame(width: $0, height: 6) }
            Spacer()
        }
        .padding(20).frame(width: 380, height: 240, alignment: .topLeading)
        .background { shape.fill(paper.raised).shadow(color: .black.opacity(0.18), radius: 16, y: 6) }
        .overlay { shape.strokeBorder(paper.line, lineWidth: 1) }
    }

    private func play() async {
        guard !comfort.reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.acts[act].1))
            if Task.isCancelled { return }
            act = (act + 1) % Self.acts.count
            motion.go(PillState(Self.acts[act].0).mode, at: Mono.now)
        }
    }
}
