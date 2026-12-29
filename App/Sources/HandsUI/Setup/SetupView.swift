import SwiftUI

/// One question per page: what it is about, one reason, one thing to do.
public struct SetupView: View {
    public static let size = CGSize(width: 620, height: 520)
    @Bindable var model: SetupModel
    var pill: PillModel
    var listen: () -> Void
    /// Opens the field for a typed request.
    var type: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    public init(model: SetupModel, pill: PillModel, listen: @escaping () -> Void, type: @escaping () -> Void) {
        self.model = model; self.pill = pill; self.listen = listen; self.type = type
    }

    private var paper: Paper { Paper(scheme, contrast: comfort.moreContrast) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch model.aside {
                case .privacy: PrivacyPage(brain: model.brain, ears: model.ears.choice, notice: model.showNotice)
                case .notice: NoticePage(text: model.notice ?? "")
                case .shortcuts: ShortcutsPage(model: model)
                case .jobs: JobsPage(model: model)
                case nil: page
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.bottom, 14)
            footer
        }
        .padding(.horizontal, 48).padding(.top, 60).padding(.bottom, 24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(paper.ground)
        .foregroundStyle(paper.ink)
        .tint(paper.accent)
    }

    @ViewBuilder private var page: some View {
        switch model.step {
        case .welcome:
            Page(title: "Say it, and your Mac does it.",
                 reason: "In your own words. HandsFlight clicks and types for you.") { Stage() }
        case .accessibility:
            permission("May it press buttons for you?", "Accessibility lets it click, type and read the names of buttons.")
        case .screenRecording:
            permission("May it see the screen?", "It looks for the thing you named. HandsFlight saves no pictures.",
                       note: "macOS may ask to reopen the app. Setup then continues here.")
        case .microphone:
            permission("May it hear you?", model.ears.choice.whatLeaves,
                       note: "macOS asks once. You can change it later in System Settings.")
        case .inputMonitoring:
            permission("May it notice your own hands?", "The moment you use the mouse or the keyboard, it lets go.")
        case .ears: EarsPage(model: model.ears, why: model.why, typeKey: model.shortcuts[.type]!)
        case .brain: BrainPage(model: model)
        case .model: ModelPage(model: model)
        case .limits: LimitsPage(model: model)
        case .tryIt: TryPage(model: model, pill: pill, listen: listen, type: type)
        }
    }

    private func permission(_ title: String, _ reason: String, note: String = "Turn on HandsFlight in the list. This page notices by itself.") -> some View {
        Page(title: title, reason: reason) {
            PermissionCard(name: model.step.title, allowed: isAllowed)
            Text(isAllowed ? " " : note).type(.small).foregroundStyle(paper.quiet)
        }
    }

    private var isAllowed: Bool { model.step.permission.map(model.allowed.contains) ?? true }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 20) {
            if model.aside != nil {
                if model.aside == .jobs, model.jobs.count > 1 {
                    Button(model.asksToForgetAll ? "Yes, remove all \(model.jobs.count)" : "Remove all") { model.forgetAllJobs() }.buttonStyle(QuietButton())
                }
                Spacer()
                Button("Done") { model.closeAside() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            } else {
                if model.step == .welcome {
                    Button("Privacy") { model.aside = .privacy }.buttonStyle(QuietButton())
                    Button("Shortcuts") { model.aside = .shortcuts }.buttonStyle(QuietButton())
                } else {
                    if model.number > 1 { Button("Back") { model.back() }.buttonStyle(QuietButton()) }
                    if model.quick, [.model, .ears].contains(model.step), model.isLast, model.somethingCosts {
                        Button("Spending limit") { model.openLimits() }.buttonStyle(QuietButton())
                    }
                }
                Spacer()
                if !model.quick { Text("\(model.number) of \(model.steps.count)").type(.small).monospacedDigit().foregroundStyle(paper.quiet) }
                if let p = model.step.permission, !isAllowed {
                    Button("Later") { model.next() }.buttonStyle(QuietButton())
                    Button(p == .microphone ? "Allow the microphone" : "Open System Settings") { model.probe.ask(p) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                } else if model.step == .tryIt, !model.hasWorked {
                    Button("Later") { model.next() }.buttonStyle(QuietButton())
                } else {
                    if model.canSkip { Button("Later") { model.skip() }.buttonStyle(QuietButton()) }
                    if let need = model.need {
                        main(need)
                    } else {
                        Button(!model.isLast ? "Continue" : model.quick ? "Done" : "Finish") { model.next() }
                            .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!model.canContinue)
                    }
                }
            }
        }
        .frame(height: 40)
    }

    @ViewBuilder private func main(_ need: SetupModel.Need) -> some View {
        let it = BrainChoice.download
        switch need {
        case .get(let p): Button("Get \(p.name)") { model.meet(need) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).help(p.page.absoluteString)
        case .open(let p): Button("Open \(p.name)") { model.meet(need) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
        // Something this large starts only from a click, never from Return.
        case .download: Button("Download") { model.meet(need) }.buttonStyle(MainButton()).accessibilityLabel("Download \(it.name), \(it.size)")
        }
    }
}

extension SetupStep {
    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .microphone: "Microphone"
        case .inputMonitoring: "Input Monitoring"
        default: ""
        }
    }
}

struct Page<Content: View>: View {
    var title: String
    var reason: String
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).type(.large, .semibold).accessibilityAddTraits(.isHeader)
            Text(reason).type(.body).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            VStack(alignment: .leading, spacing: 14) { content }.padding(.top, 28)
        }
    }
}

/// The app's own mark: the raised hand on a dark tile.
public struct Tile: View {
    var side: CGFloat
    public init(side: CGFloat) { self.side = side }
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
        shape.fill(Ink.night)
            .overlay { GlyphView(motion: MarkMotion(.asking), level: { _ in 0 }, frozenAt: 0).frame(width: side * 0.56, height: side * 0.56) }
            .overlay { shape.strokeBorder(Ink.ivory.opacity(0.16), lineWidth: max(1, side / 128)) }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

private struct PermissionCard: View {
    var name: String
    var allowed: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        Card {
            HStack(spacing: 16) {
                Tile(side: 48).shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text("HandsFlight").type(.body, .semibold)
                    Text(name).type(.body).foregroundStyle(paper.quiet)
                }
                Spacer()
                Text(allowed ? "Allowed" : "Not allowed yet").type(.body, allowed ? .semibold : .regular)
                    .foregroundStyle(allowed ? paper.ink : paper.quiet)
                ZStack {
                    Circle().strokeBorder(paper.quiet, lineWidth: 1.5).opacity(allowed ? 0 : 1)
                    Circle().fill(Ink.accent).opacity(allowed ? 1 : 0)
                    Tick().stroke(Ink.night, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 9, height: 7).opacity(allowed ? 1 : 0)
                }
                .frame(width: 20, height: 20)
            }
            .padding(20)
        }
        .animation(comfort.fade, value: allowed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(allowed ? "allowed" : "not allowed yet")")
    }
}

private struct Tick: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.width * 0.36, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        }
    }
}
