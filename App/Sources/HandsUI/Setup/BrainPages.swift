import HandsCore
import SwiftUI

/// One of the two big answers.
private struct Choice: View {
    var title: String, detail: String, chosen: Bool
    var pick: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        Button(action: pick) {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title).type(.body, .semibold).foregroundStyle(paper.ink)
                        Spacer(minLength: 8)
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(chosen ? paper.accent : paper.quiet)
                    }
                    Text(detail).type(.small).foregroundStyle(paper.quiet).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(16).frame(height: 92)
            }
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? paper.accent : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct BrainPage: View {
    @Bindable var model: SetupModel

    var body: some View {
        Page(title: "Where should it think?",
             reason: model.brain.url == nil ? "The address must start with https://. For this Mac, http:// is fine too."
                 : model.brain.needsKey && model.brain.keyFile.isEmpty ? KeyRow.help : "You can change this at any time.") {
            HStack(spacing: 14) {
                Choice(title: "On this Mac", detail: "Free. What it sees stays on this Mac. Needs a free app: Ollama or LM Studio.", chosen: !model.usesCloud) { model.use(cloud: false) }
                Choice(title: "In the cloud", detail: "Quicker and smarter. You pay a company online, up to your limit.", chosen: model.usesCloud) { model.use(cloud: true) }
            }
            Card {
                VStack(spacing: 0) {
                    Row(label: model.usesCloud ? "Service" : "App", last: !model.usesCloud && !model.showsAddress) {
                        Tabs(options: places.map { ($0, $0) } + [(Self.other, Self.other)], chosen: model.showsAddress ? Self.other : model.brain.program?.name ?? model.brain.name, pick: pick)
                        Spacer(minLength: 0)
                    }
                    if model.showsAddress {
                        Row(label: "Address", last: !model.usesCloud) {
                            Field(label: "Address", text: Binding(get: { model.brain.address }, set: { model.setAddress($0) }))
                        }
                    }
                    if model.usesCloud { KeyRow(key: model.key, service: model.brain, last: true) { await model.paste($0) } }
                }
            }
        }
        // Again for each new address, a moment after the last letter.
        .task(id: model.brain.address) {
            guard model.usesCloud, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            await model.checkKey()
        }
    }

    private static let other = "Other"
    private var places: [String] { model.usesCloud ? [BrainChoice.cloud.name] : BrainChoice.LocalProgram.all.map(\.name) }
    private func pick(_ name: String) {
        if name == Self.other { model.useOther() }
        else if let p = BrainChoice.LocalProgram.all.first(where: { $0.name == name }) { model.use(p) }
        else { model.useOpenRouter() }
    }
}

struct ModelPage: View {
    @Bindable var model: SetupModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        // One loader for both: with one each, they would replace each other without end.
        ZStack(alignment: .topLeading) {
            switch model.need {
            case .get(let p): ProgramPage(program: p, isHere: false)
            case .open(let p): ProgramPage(program: p, isHere: true)
            case .download, nil: if model.isAboutFirstModel { first } else { choice }
            }
        }
        .task { await model.watchModels() }
    }

    private var first: some View {
        let (title, reason) = switch model.fetch.state {
        case .running: ("The model is on its way.", model.isLast ? "You can close this window. The model is used as soon as it is here." : "Go on with Setup. The download continues by itself.")
        case .done: ("The model is here.", "It does the thinking, free and only on this Mac.")
        case .none, .failed: ("May it download a model?", "The model does the thinking. It is free and stays on this Mac.")
        }
        return Page(title: title, reason: reason) {
            FirstModel(model: model)
            if model.need == .download {
                VStack(alignment: .leading, spacing: 8) {
                    Note(text: "Or copy this line into the app Terminal.")
                    DownloadLine()
                }
            }
        }
    }

    private var reason: String {
        guard model.brain.isLocal else { return (model.brain.isOpenRouter ? "The most used are at the top. " : "") + "Prices are for about 100 steps." }
        guard let p = model.brain.program else { return "The models on this Mac." }
        if case .failed = model.list { return "\(p.name) is a free app that runs models on this Mac." }
        return "The models in \(p.name) on this Mac."
    }

    /// Two or three models need no search.
    private var searches: Bool {
        if case .ready(let all) = model.list { return !model.brain.isLocal || all.count > 8 || !model.search.isEmpty }
        return false
    }

    private var choice: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), cloud = !model.brain.isLocal
        return Page(title: "Which model?", reason: reason) {
            Card {
                VStack(spacing: 0) {
                    if searches {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Field(label: "Search models", example: "Search", text: $model.search)
                            if cloud {
                                Tabs(options: SetupModel.Show.allCases.map { ($0, $0.rawValue) }, chosen: model.search.isEmpty ? model.show : nil) {
                                    model.show = $0; model.search = ""
                                }
                            }
                        }
                        .padding(.horizontal, 20).frame(height: 46)
                        .overlay(alignment: .bottom) { Rectangle().fill(paper.line).frame(height: 1) }
                    }
                    switch model.list {
                    case .loading, .closed: message("Getting the list")
                    case .empty: failed("\(model.brain.program?.name ?? model.brain.name) has no model yet." + (cloud ? " Try again later, or use another service." : " Download one there, then try again."))
                    case .failed(let why): failed(why)
                    case .ready where model.shownModels.isEmpty: message("Nothing found")
                    case .ready:
                        ScrollView {
                            LazyVStack(spacing: 0) { ForEach(model.shownModels) { row($0, paper) } }.padding(.vertical, 6)
                        }
                        .frame(minHeight: Self.least, maxHeight: .infinity)
                    }
                    if model.brain.isOpenRouter {
                        Rectangle().fill(paper.line).frame(height: 1)
                        Toggle(isOn: $model.brain.privateOnly) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Only services that keep nothing").type(.body)
                                Text("What you send is not stored there. Free models usually need this off.").type(.small).foregroundStyle(paper.quiet)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch).controlSize(.small).tint(paper.accent)
                        .padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    if !model.liveModels.isEmpty, cloud || model.canContinue { LiveRow(model: model) }
                }
            }
            if cloud { Note(text: ModelWords.live(model.brain, model.live) ?? ModelWords.chosen(model.brain)) }
            else if case .ready = model.list {
                if model.canContinue, let live = ModelWords.live(model.brain, model.live) { Note(text: live) }
                if !model.canContinue { Note(text: model.brain.isPassedOn ? "“\(model.brain.model)” runs on somebody else’s computer. Choose another one here." : "Choose a model from the list, or get this one.") }
                if model.download != nil, model.isComing || !model.canContinue { FirstModel(model: model, hasButton: true) }
                else if model.fetch.state == .done { FirstModel(model: model) }
            }
        }
    }

    /// Room for almost three models, so that it is clear there are more. It grows when the page has the room.
    private static let least: CGFloat = 104

    private func failed(_ why: String) -> some View {
        VStack(spacing: 8) {
            Text(why).type(.body).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                Button("Try again") { Task { await model.loadModels() } }.buttonStyle(QuietButton(underlined: true))
                if let p = model.brain.program { WebLink("Get \(p.name)", p.page) }
            }
        }
        .padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: Self.least, maxHeight: .infinity)
    }

    private func message(_ text: String) -> some View {
        Text(text).type(.body).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet)
            .frame(maxWidth: .infinity, minHeight: Self.least, maxHeight: .infinity)
    }

    private func row(_ m: ModelInfo, _ paper: Paper) -> some View {
        let chosen = model.brain.model == m.id
        return Button { model.choose(m) } label: {
            HStack(spacing: 12) {
                Circle().fill(paper.accent).frame(width: 8, height: 8).opacity(chosen ? 1 : 0)
                Text(ModelWords.name(m)).type(.body, chosen ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if !model.brain.isLocal {
                    if let extra = ModelWords.extra(m) { Text(extra).type(.small).foregroundStyle(paper.quiet) }
                    Text(ModelWords.price(m)).type(.body).monospacedDigit().foregroundStyle(paper.quiet).frame(width: 70, alignment: .trailing)
                }
            }
            .padding(.leading, 12).padding(.trailing, 20).frame(height: 36).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The switch for a model that watches the screen, and which one.
struct LiveRow: View {
    var model: SetupModel
    private static let says = "It also sees what happens between two steps."
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), chosen = model.brain.liveModel
        Rectangle().fill(paper.line).frame(height: 1)
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Watch the screen live").type(.body)
                Text(Self.says).type(.small).foregroundStyle(paper.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            if let chosen, model.liveModels.count > 1 || chosen != LiveModel.same.id {
                WordMenu(says: model.liveModels.first { $0.id == chosen }?.name ?? chosen, about: "Live model") {
                    ForEach(model.liveModels) { m in Button(m.name) { Task { await model.watch(with: m.id) } } }
                }
            }
            Toggle("Watch the screen live", isOn: Binding { chosen != nil } set: { on in Task { await model.watch(with: on ? model.liveModels.first?.id : nil) } })
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(paper.accent)
                .accessibilityHint(Self.says)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }
}

/// How a model is put into words.
enum ModelWords {
    /// What the live model means for the person, or why it does not work. Nil while it is off.
    static func live(_ b: BrainChoice, _ state: SetupModel.Live) -> String? {
        guard let id = b.liveModel else { return nil }
        if id == LiveModel.same.id {
            return "With each step it also gets up to three small pictures of what changed. " + (b.isLocal && !b.isPassedOn ? "A step may take a little longer." : "Each one counts toward your limits.")
        }
        return switch state {
        case .checking: "Trying the live model."
        case .trouble(let why): why
        case .ready, .unknown:
            (state == .ready ? "The live model is ready. " : "") + "It gets up to one picture a second, and each one counts toward your limits."
                + (b.isOpenRouter && b.privateOnly ? " “Only services that keep nothing” does not cover live models." : "")
                + (LiveModel.chosen(id, at: b.address)?.dialect == .google ? " With a free key, Google may use what it gets to improve its products." : "")
        }
    }

    /// "Google: Gemma 4 31B" is shown without the maker.
    static func name(_ m: ModelInfo) -> String {
        guard let r = m.name.range(of: ": "), !m.name[r.upperBound...].isEmpty else { return m.name }
        return String(m.name[r.upperBound...])
    }

    static func price(_ m: ModelInfo) -> String {
        guard let usd = m.usdPer100Steps else { return "Varies" }
        return usd == 0 ? "Free" : usd < 0.01 ? "<$0.01" : String(format: "$%.2f", usd)
    }

    static func extra(_ m: ModelInfo) -> String? {
        !m.seesPictures ? "no pictures" : m.thinking == .always ? "slower" : nil
    }

    /// One line on what the choice means.
    static func chosen(_ b: BrainChoice) -> String {
        guard !b.model.isEmpty else { return "Quick models see the screen and answer at once." }
        guard let m = b.info, m.id == b.model else { return b.model }
        var parts: [String] = []
        if m.isFree { parts.append(b.isOpenRouter && b.privateOnly ? "Free models usually need the switch above off." : "Has a daily limit, and its maker may keep what you send.") }
        if !m.seesPictures { parts.append("It cannot see the screen, only the names of buttons.") }
        if m.thinking == .always { parts.append("It thinks before every step, so it is slower.") }
        return parts.isEmpty ? "Sees the screen and answers at once." : parts.joined(separator: " ")
    }
}

struct LimitsPage: View {
    @Bindable var model: SetupModel

    var body: some View {
        // Thinking on this Mac is free; then only the hearing costs something, and that has no tasks.
        let perTask = !model.brain.isLocal
        Page(title: "How much may it spend?", reason: "It stops when a limit is reached." + (model.ears.choice.costs ? "" : " Simple commands cost nothing.")) {
            HStack(spacing: 16) {
                if perTask { amount("For one task", $model.brain.usdPerTask) }
                amount("For one day", $model.brain.usdPerDay)
            }
            Note(text: model.brain.limitsMakeSense ? "US dollars, as \(payee) charges them."
                 : perTask ? "The day limit must be at least as large as the task limit, and both above zero." : "The limit must be above zero.")
        }
    }

    private var payee: String {
        let names = Set((model.brain.isLocal ? [] : [model.brain.name]) + (model.ears.choice.costs ? [model.ears.choice.service.name] : []))
        return names.count == 1 ? names.first! : "the services"
    }

    private func amount(_ label: String, _ value: Binding<Double>) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Note(text: label)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("$").type(.large)
                    TextField("", value: value, format: .number.precision(.fractionLength(2)))
                        .textFieldStyle(.plain).font(.system(size: Type.large.size, weight: .semibold)).monospacedDigit().offset(y: Type.large.nudge)
                        .accessibilityLabel("\(label), US dollars")
                }
            }
            .padding(20)
        }
    }
}

/// What really happens while the person tries it.
enum TryState: Equatable {
    case start, opening, listening
    /// Busy with a typed request, so there are no words that were heard.
    case working(String)
    case words(String, caption: String)
    /// `on`: it still listens, so there is nothing to start again.
    case trouble(String, on: Bool)

    init(_ s: SessionSnapshot) {
        let idle = s.phase == .idle && s.startedAt == nil
        if let p = s.problem, !p.isEmpty, idle || s.phase == .failed { self = .trouble(p, on: s.phase == .idle && !s.deaf) }
        else if s.phase == .failed { self = .trouble("Something went wrong. Try again.", on: false) }
        else if s.opening { self = .opening }
        else if s.phase == .off || (s.deaf && idle && s.heard.isEmpty) { self = .start }
        else if s.heard.isEmpty { self = s.deaf || ![.idle, .hearing].contains(s.phase) ? .working(s.caption) : .listening }
        else { self = .words(s.heard, caption: s.caption) }
    }
}

struct TryPage: View {
    var model: SetupModel
    var pill: PillModel
    var listen: () -> Void
    var type: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), typing = model.ears.choice.kind == .off
        let missing = model.missing, blocked = missing.contains { $0.step.permission != nil }
        Page(title: blocked ? "Almost ready." : model.hasWorked ? "It works." : typing ? "Type “Open Calculator”." : "Say “Open Calculator”.",
             reason: blocked ? "HandsFlight can start when this is done." : model.hasWorked ? "Press \(model.shortcuts[typing ? .type : .listen]!.symbols) anywhere to ask for more." : "Or ask for anything else, in your own words.") {
            if !missing.isEmpty { still(missing, paper) }
            if !blocked { Card {
                VStack(alignment: .leading, spacing: 0) {
                    switch TryState(pill.snapshot) {
                    case .start: start(typing)
                    case .opening: Text("Speak now. Still getting ready.").type(.large, .medium).foregroundStyle(paper.quiet)
                    case .listening: Text(typing ? "Ready" : "Listening").type(.large, .medium).foregroundStyle(paper.quiet)
                    case .working(let caption): Text(caption.isEmpty ? "Working" : caption).type(.large, .medium).lineLimit(3)
                    case .words(let heard, let caption):
                        Text(heard).type(.large, .medium).lineLimit(3)
                        if !caption.isEmpty { Text(caption).type(.body).foregroundStyle(paper.quiet).padding(.top, 6) }
                    case .trouble(let what, let on):
                        // The line above says how far the download is.
                        let waits = model.comingWords != nil && SetupStep.fixing(what) == .model
                        Text(waits ? "This needs the model. “Open Calculator” works without it." : SetupStep.here(what)).type(.body).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 20) {
                            if !waits, let page = model.page(for: what), page != .welcome {
                                Button(page.action) { model.open(page) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                                Button("Try again", action: typing ? type : listen).buttonStyle(QuietButton())
                            } else if on, !typing {
                                Text("Listening. Say it again when you like.").type(.body).foregroundStyle(paper.quiet)
                            } else {
                                start(typing, again: true)
                            }
                        }
                        .padding(.top, 16)
                    }
                }
                .padding(24).frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            } }
        }
        // Is the model on this Mac still there? "Open Calculator" works without one, but not much else does.
        .task { if model.brain.isLocal { await model.watchModels() } }
        .onChange(of: pill.snapshot) { model.tried(from: $0, to: $1) }
    }

    private func still(_ missing: [SetupModel.Missing], _ paper: Paper) -> some View {
        Card {
            VStack(spacing: 0) {
                ForEach(missing, id: \.step) { m in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(m.words).type(.body).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Button(m.action) { model.open(m.step) }.buttonStyle(QuietButton(underlined: true)).fixedSize().accessibilityHint(m.words)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 13)
                    .overlay(alignment: .bottom) { if m != missing.last { Rectangle().fill(paper.line).frame(height: 1).padding(.leading, 20) } }
                }
            }
        }
    }

    /// The main button of the page until a try has worked. Then it is "Finish".
    @ViewBuilder private func start(_ typing: Bool, again: Bool = false) -> some View {
        let button = Button(typing ? "Type a request" : again ? "Try again" : "Start listening", action: typing ? type : listen)
        if model.hasWorked { button.buttonStyle(QuietButton(underlined: true)) } else { button.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
    }
}
