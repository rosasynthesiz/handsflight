import HandsCore
import SwiftUI
import UniformTypeIdentifiers

struct EarsPage: View {
    @Bindable var model: EarsModel
    var why: String?
    var typeKey: HotKey
    @State private var picksFile = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    private var paper: Paper { Paper(scheme, contrast: comfort.moreContrast) }

    var body: some View {
        Page(title: "How should it listen?", reason: why ?? model.choice.whatLeaves) {
            HStack(spacing: 8) { ForEach(EarsChoice.Kind.allCases, id: \.self, content: tile) }
            switch model.choice.kind {
            case .builtIn: thisMac
            case .own: own
            case .service: service
            case .off: Note(text: "Press \(typeKey.symbols) anywhere and type what you want done.")
            }
        }
        .task(id: model.choice.kind) { if model.choice.kind == .builtIn { await model.loadLanguages() } }
        // Again for each new address, a moment after the last letter.
        .task(id: [model.choice.kind.rawValue, model.choice.address]) {
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            await model.look()
        }
    }

    private func tile(_ kind: EarsChoice.Kind) -> some View {
        let chosen = model.choice.kind == kind
        return Button { model.pick(kind) } label: {
            Card {
                Text(kind.title).type(.body, .semibold).fixedSize()
                    .foregroundStyle(chosen ? paper.ink : paper.quiet)
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 48)
            }
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? paper.accent : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: this Mac

    @ViewBuilder private var thisMac: some View {
        Card {
            Row(label: "Language", last: true) {
                if let all = model.languages, !all.isEmpty {
                    Picker("Language", selection: Binding(get: { model.choice.language }, set: { model.choose($0) })) {
                        if model.language == nil { Text("Choose a language").tag(model.choice.language) }
                        ForEach(all) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden().pickerStyle(.menu).fixedSize().disabled(model.download != nil)
                    Spacer(minLength: 8)
                    if let done = model.download {
                        Text("Downloading, \(done.formatted(.percent.precision(.fractionLength(0))))").type(.body).monospacedDigit().foregroundStyle(paper.quiet)
                    } else if model.language?.isReady == true {
                        Text("Ready").type(.body).foregroundStyle(paper.quiet)
                    } else if model.language != nil {
                        Button("Download") { Task { await model.getLanguage() } }.buttonStyle(QuietButton(underlined: true))
                    }
                } else {
                    Text(model.languages == nil ? "Asking macOS" : "macOS has no languages to offer right now.").type(.body).foregroundStyle(paper.quiet)
                    Spacer(minLength: 0)
                }
            }
        }
        Note(text: model.downloadFailed
             ?? (model.language?.isReady == false ? "macOS downloads this language once. After that it works without the internet."
                 : model.unknownLanguage.map { "macOS does not listen in \($0) yet. Your own model or a service may know it." }
                 ?? "Is your language missing? Your own model or a service may know it."))
    }

    // MARK: a server or a program

    @ViewBuilder private var own: some View {
        Card {
            VStack(spacing: 0) {
                if model.usesProgram { program } else { address }
                if model.showsKey { key(empty: model.wantsKey ? "Your server asks for one" : "If your server needs one") }
                if !model.usesProgram, !model.key.state.isBad { name(example: "If your server needs one") }
            }
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.item]) { if case .success(let file) = $0 { model.choose(program: file) } }
        if !model.key.state.isBad { trial(hint: ownHint) }
    }

    private var ownHint: String {
        if model.wantsKey {
            return model.takesKey ? "Copy the key of your server, then press Paste." : "Your server asks for a key. That is safe only with an https:// address."
        }
        if model.isReady { return "Press Test to see if it answers." }
        if model.usesProgram {
            return model.choice.program.isEmpty ? "It turns sound into words. EARS.md in the project shows how to make one." : "This file is not a program that can be started."
        }
        return model.choice.address.isEmpty ? "For example whisper.cpp, Speaches or LocalAI. EARS.md in the project shows how."
            : "Use http:// for this Mac and your home network, and https:// for all others."
    }

    @ViewBuilder private var service: some View {
        Card {
            VStack(spacing: 0) {
                address
                key(empty: "Not added yet")
                // First the key: without a good one no model can be used.
                if !model.key.state.isBad { name(example: "Choose one, or type its name") }
            }
        }
        if !model.key.state.isBad { trial(hint: serviceHint) }
    }

    private var serviceHint: String {
        if model.choice.url == nil { return "The address must start with https://." }
        if model.choice.keyFile.isEmpty, model.wantsKey || model.choice.service.needsKey { return KeyRow.help }
        guard !model.choice.model.isEmpty else { return "Choose a model to see what it costs." }
        return model.choice.usdPerMinute.map { SpeechWords.price($0) + "." } ?? "The service gives no price for this model."
    }

    private var address: some View {
        Row(label: "Address") {
            Field(label: "Address", example: "http://localhost:8000/v1", text: Binding(get: { model.choice.address }, set: { model.setAddress($0) }))
            if model.choice.kind == .own { Button("Use a program") { model.use(program: true) }.buttonStyle(QuietButton(underlined: true)).fixedSize() }
        }
    }

    private var program: some View {
        Row(label: "Program", last: true) {
            Text(model.choice.program.isEmpty ? "Not chosen yet" : (model.choice.program as NSString).lastPathComponent).type(.body)
                .foregroundStyle(model.choice.program.isEmpty ? paper.quiet : paper.ink).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading).help(model.choice.program)
            Button("Choose…") { picksFile = true }.buttonStyle(QuietButton(underlined: true)).fixedSize()
            Button("Use a server") { model.use(program: false) }.buttonStyle(QuietButton(underlined: true)).fixedSize()
        }
    }

    private func key(empty: String) -> some View {
        KeyRow(key: model.key, service: model.choice.service, empty: empty, last: model.key.state.isBad) { await model.paste($0) }
    }

    /// Typed or picked: a server may not say which models it has.
    private func name(example: String) -> some View {
        let named = !model.choice.model.isEmpty
        return Row(label: "Model", last: true) {
            Field(label: "Model", example: example, text: Binding(get: { model.choice.model }, set: { model.setModel($0) }))
            if !model.models.isEmpty {
                WordMenu(says: named ? nil : "Choose", about: "Choose a model") {
                    ForEach(model.models) { m in Button(SpeechWords.line(m)) { model.choose(m) } }
                }
            }
            // A service does nothing without a model, so that question comes first.
            if named || model.choice.kind == .own { language }
        }
    }

    /// Short requests are heard much better when the model does not have to guess the language.
    private var language: some View {
        let id = model.choice.language, now = id.isEmpty ? "Any language" : EarsChoice.name(ofLanguage: id)
        return WordMenu(says: now, about: "The language you speak") {
            Picker("The language you speak", selection: Binding(get: { id }, set: { model.choose($0) })) {
                Text("Any language").tag("")
                Divider()
                ForEach(model.spoken.mine) { Text($0.name).tag($0.id) }
                Divider()
                ForEach(model.spoken.others) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }

    private func trial(hint: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            switch model.trial {
            case .running: Note(text: "Sending one second of sound.")
            case .works: Note(text: "It answers. You can go on.")
            case .failed(let why) where !model.wantsKey: Note(text: why)
            case .none, .failed: Note(text: hint)
            }
            Spacer(minLength: 0)
            if model.canTry { Button("Test") { Task { await model.tryOut() } }.buttonStyle(QuietButton(underlined: true)).disabled(model.trial == .running) }
        }
    }
}

extension EarsChoice.Kind {
    var title: String {
        switch self {
        case .builtIn: "This Mac"
        case .own: "Your own model"
        case .service: "A service"
        case .off: "Only typing"
        }
    }
}

extension EarsChoice {
    /// One line for the page and for the microphone question.
    var whatLeaves: String {
        switch kind {
        case .builtIn: "Free. Your voice stays on this Mac."
        case .own: costs ? "Your voice goes only to the server you name here." : "Free. Your voice goes only to a speech model you run yourself."
        case .service: "A company online turns your voice into words." + (costs ? " It costs a little." : "")
        case .off: "The microphone stays closed."
        }
    }
}

enum SpeechWords {
    static func price(_ usdPerMinute: Double) -> String {
        let hour = usdPerMinute * 60
        return hour == 0 ? "Free" : hour < 0.01 ? "Less than $0.01 for an hour of talking" : String(format: "$%.2f for an hour of talking", hour)
    }
    static func line(_ m: SpeechModelInfo) -> String {
        let name = ModelWords.name(ModelInfo(id: m.id, name: m.name))
        return m.usdPerMinute.map { u in name + (u == 0 ? ", free" : u * 60 < 0.01 ? ", under $0.01 an hour" : String(format: ", $%.2f an hour", u * 60)) } ?? name
    }
}
