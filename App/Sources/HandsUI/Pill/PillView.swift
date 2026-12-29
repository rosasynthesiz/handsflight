import HandsCore
import SwiftUI

/// The pill and the card that grows out of it. Drawing only: clicks are taken by small panels that sit over `PillLayout` rects.
public struct PillView: View {
    var state: PillState
    var motion: MarkMotion
    var level: (Double) -> Double
    var hovered: PillControl?
    var pressed: PillControl?
    /// Yes or No, while the pill has the keyboard.
    var focused: PillControl?
    var frozenAt: Double?
    @Environment(\.comfort) private var comfort

    public init(state: PillState, motion: MarkMotion, level: @escaping (Double) -> Double,
                hovered: PillControl? = nil, pressed: PillControl? = nil, focused: PillControl? = nil, frozenAt: Double? = nil) {
        self.state = state; self.motion = motion; self.level = level
        self.hovered = hovered; self.pressed = pressed; self.focused = focused; self.frozenAt = frozenAt
    }

    private var words: Color { Ink.ivory.opacity(comfort.moreContrast ? 1 : 0.97) }
    private var quiet: Color { Ink.ivory.opacity(comfort.moreContrast ? 0.9 : 0.66) }

    public var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            slab.padding(.bottom, state.isCompact ? PillLayout.rowCentre - PillLayout.compact.height / 2 : PillLayout.margin)
            GlyphView(motion: motion, level: level, frozenAt: frozenAt)
                .frame(width: state.isCompact ? 22 : 28, height: state.isCompact ? 22 : 28)
                .position(centre(.grip))
                .offset(x: state.isCompact ? 3 : 0, y: problemLift)
            if state.isCompact, state.watched {
                // No room for the word, but it always shows.
                LiveMark.dot.position(x: centre(.grip).x + 17, y: centre(.grip).y - 11)
            }
            ForEach(state.controls.filter { $0 != .grip }, id: \.self) { c in
                control(c)
                    .overlay { if focused == c { slot.inset(by: -3).strokeBorder(Ink.ivory, lineWidth: 2) } }
                    .frame(width: rect(c).width, height: rect(c).height)
                    .scaleEffect(pressed == c && !comfort.reduceMotion ? 0.96 : 1)
                    .position(centre(c))
                    .transition(.opacity)
            }
        }
        .frame(width: PillLayout.panel.width, height: PillLayout.panel.height)
        .coordinateSpace(.named(Surface.space))
        .environment(\.colorScheme, .dark)
        .animation(comfort.grow, value: state.mode)
        .animation(comfort.grow, value: state.question)
        .animation(comfort.grow, value: state.note)
        .animation(comfort.grow, value: state.isCompact)
        .animation(comfort.fade, value: hovered)
    }

    private var slab: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let q = state.question {
                QuestionText(text: q.text)
                    .foregroundStyle(Ink.ivory)
                    .padding(.horizontal, 22).padding(.top, QuestionText.top).padding(.bottom, QuestionText.bottom)
                    .transition(.opacity)
                Color.clear.frame(height: PillLayout.button)
            }
            if let n = state.note { NoteText(text: n.text).foregroundStyle(Ink.ivory).transition(.opacity) }
            if !state.isCompact { row }
        }
        .frame(width: state.isCompact ? PillLayout.compact.width : PillLayout.wide,
               height: state.isCompact ? PillLayout.compact.height : nil, alignment: .leading)
        .background {
            Surface(radius: radius)
                .overlay { RimView(motion: motion, radius: radius, level: level, frozenAt: frozenAt) }
        }
        .accessibilityElement(children: .combine)
    }

    /// The "!" belongs to the whole message, so it stands in the middle of its lines.
    private var problemLift: CGFloat {
        state.mode == .problem && !state.isCompact ? -PillLayout.lift(state) - Type.body.line / 2 * CGFloat(PillLayout.lines(state) - 1) : 0
    }

    private var radius: CGFloat { state.isCompact ? PillLayout.compact.height / 2 : PillLayout.radius }

    private var row: some View {
        HStack(alignment: .bottom, spacing: 0) {
            LiveLine(text: state.line, live: state.mode == .hearing || state.mode == .thinking, most: PillLayout.most(state)).foregroundStyle(state.lineIsQuiet ? quiet : words)
            if let q = state.question { TimeLeft(expires: q.expires, frozenAt: frozenAt).foregroundStyle(quiet) } else if state.watched { LiveMark().foregroundStyle(quiet) } else if !state.receipt.isEmpty { ReceiptMark(words: state.receipt).foregroundStyle(quiet) }
        }
            .padding(.leading, PillLayout.row)
            .padding(.trailing, PillLayout.trailing(state))
            .padding(.vertical, (PillLayout.row - Type.body.line) / 2)
            .padding(.bottom, PillLayout.lift(state))
            .frame(maxWidth: .infinity, minHeight: PillLayout.row, alignment: .bottomLeading)
    }

    @ViewBuilder private func control(_ c: PillControl) -> some View {
        let lift = hovered == c ? 0.10 : 0
        switch c {
        case .grip: EmptyView()
        case .fix:
            Capsule().fill(Ink.accent.opacity(hovered == c ? 1 : 0.94))
                .overlay { Text("Open Setup").type(.body, .semibold).foregroundStyle(Ink.night) }
        case .stop:
            Circle().fill(Ink.ivory.opacity(0.14 + lift))
                .overlay { RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(Ink.ivory).frame(width: state.isCompact ? 10 : 11, height: state.isCompact ? 10 : 11) }
        case .start:
            Circle().fill(Ink.ivory.opacity(0.14 + lift))
                .overlay { Image(systemName: "mic.fill").font(.system(size: state.isCompact ? 13 : 14, weight: .medium)).foregroundStyle(Ink.ivory) }
        case .type:
            Circle().fill(Ink.ivory.opacity(0.14 + lift))
                .overlay { Image(systemName: "keyboard").font(.system(size: state.isCompact ? 12 : 13, weight: .medium)).foregroundStyle(Ink.ivory) }
        case .close:
            Circle().fill(Ink.ivory.opacity(0.08 + lift))
                .overlay { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.ivory.opacity(0.9)) }
        case .resume:
            Circle().fill(Ink.ivory.opacity(0.14 + lift))
                .overlay { Triangle().fill(Ink.ivory).frame(width: 11, height: 13).offset(x: 1.5) }
        case .remember:
            Circle().fill(Ink.ivory.opacity(0.14 + lift))
                .overlay { Image(systemName: "bookmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.ivory) }
        case .yes:
            slot.fill(Ink.accent.opacity(hovered == c ? 1 : 0.94))
                .overlay { Text("Yes").type(.body, .semibold).foregroundStyle(Ink.night) }
        case .no:
            slot.fill(Ink.ivory.opacity(0.10 + lift))
                .overlay { if comfort.moreContrast { slot.strokeBorder(Ink.ivory, lineWidth: 1) } }
                .overlay { Text("No").type(.body, .semibold).foregroundStyle(Ink.ivory) }
                .overlay(alignment: .trailing) { Text("esc").type(.small).foregroundStyle(quiet).padding(.trailing, 14) }
        }
    }

    private var slot: RoundedRectangle { RoundedRectangle(cornerRadius: PillLayout.radius - PillLayout.inset, style: .continuous) }
    private func rect(_ c: PillControl) -> CGRect { PillLayout.rect(c, in: state) }
    /// Layout rects count from the bottom, SwiftUI from the top.
    private func centre(_ c: PillControl) -> CGPoint {
        CGPoint(x: rect(c).midX, y: PillLayout.panel.height - rect(c).midY)
    }
}

/// A model watches the screen right now.
struct LiveMark: View {
    static let width: CGFloat = 48
    static var dot: some View { Circle().fill(Ink.accent).frame(width: 6, height: 6).accessibilityLabel(says) }
    private static let says = "The model sees the screen live"
    var body: some View {
        HStack(spacing: 5) {
            Self.dot
            Text("Live").type(.small)
        }
        .fixedSize().frame(width: Self.width, height: Type.body.line, alignment: .trailing)
        .accessibilityElement().accessibilityLabel(Self.says)
    }
}

/// What the task took.
struct ReceiptMark: View {
    var words: String
    /// With the room before it.
    static func width(_ words: String) -> CGFloat { Type.small.width(words) + 16 }
    var body: some View {
        Text(words).type(.small).monospacedDigit().lineLimit(1)
            .fixedSize().frame(width: Self.width(words), height: Type.body.line, alignment: .trailing)
    }
}

/// Whole seconds until silence counts as no.
struct TimeLeft: View {
    var expires: Double
    var frozenAt: Double?
    static let width: CGFloat = 72
    static func words(_ left: Double) -> String { "No in \(max(0, Int(left.rounded(.up)))) s" }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            Text(Self.words(expires - (frozenAt ?? Mono.now))).type(.small).monospacedDigit()
        }
        .fixedSize().frame(width: Self.width, height: Type.body.line, alignment: .trailing)
    }
}

/// At most two lines, or more for a problem. Live words always end with the newest one: older lines slide up and out, and nothing is re-wrapped.
/// Other text keeps its beginning.
struct LiveLine: View {
    var text: String
    var live: Bool
    var most = 2
    /// Tamil vowel signs reach below the line box; above it there may be the feet of a hidden line.
    private let spill: CGFloat = 5

    var body: some View {
        Text(text).type(.body).lineLimit(live ? nil : most)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: Type.body.line * CGFloat(most), alignment: .bottomLeading)
            .fixedSize(horizontal: false, vertical: true)
            .mask { Rectangle().padding(.horizontal, -spill).padding(.bottom, -spill) }
    }
}

/// Large type for up to four lines, reading size for more. An approval must not hide its own words.
struct QuestionText: View {
    static let width = PillLayout.wide - 44
    static let top: CGFloat = 22, bottom: CGFloat = 18
    var text: String

    private static func fit(_ text: String) -> (type: Type, lines: Int) {
        let large = Type.large.lines(text, width: width, .medium)
        return large <= 4 ? (.large, max(large, 1)) : (.body, min(Type.body.lines(text, width: width, .medium), Int(PillLayout.question / Type.body.line)))
    }
    /// With the room above and below the words.
    static func height(_ text: String) -> CGFloat { let f = fit(text); return top + CGFloat(f.lines) * f.type.line + bottom }

    var body: some View {
        let f = Self.fit(text)
        Text(text).type(f.type, .medium)
            .lineLimit(f.lines).truncationMode(.middle)
            .frame(width: Self.width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// An answer or a question to read. The height is worked out here, because the X has to sit in the corner of what is drawn.
struct NoteText: View {
    /// Leaves room for the X.
    static let width = PillLayout.wide - 22 - 52
    static let top: CGFloat = 18, bottom: CGFloat = 6
    static let most = Int((PillLayout.tallest - PillLayout.row - top - bottom) / Type.body.line) - 1
    var text: String

    private static func fit(_ text: String) -> (type: Type, lines: Int) {
        let large = Type.large.lines(text, width: width, .medium)
        return large <= 2 ? (.large, max(large, 1)) : (.body, min(Type.body.lines(text, width: width, .medium), most))
    }
    static func height(_ text: String) -> CGFloat { let f = fit(text); return top + CGFloat(f.lines) * f.type.line + bottom }

    var body: some View {
        let f = Self.fit(text)
        Text(text).type(f.type, .medium).lineLimit(f.lines)
            .frame(width: Self.width, height: CGFloat(f.lines) * f.type.line, alignment: .topLeading)
            .padding(.leading, 22).padding(.top, Self.top).padding(.bottom, Self.bottom)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}
