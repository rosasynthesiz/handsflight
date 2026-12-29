import HandsCore
import SwiftUI

/// What leaves the Mac, and when. Plain facts that follow the chosen brain and ears.
public struct PrivacyFacts: Equatable, Sendable {
    public var leaves: [String]
    public var never: [String]
    public var stays: [String]

    public init(_ brain: BrainChoice, _ ears: EarsChoice) {
        let host = brain.url?.host() ?? brain.address, sees = brain.info?.seesPictures != false
        let thinksHere = brain.isLocal && !brain.isPassedOn
        let thinker = brain.isPassedOn ? "the online service of \(brain.program?.name ?? "your program")" : brain.name
        // Sound that goes out to become words does so for every sentence, also for the simple ones.
        let listener: String? = switch ears.kind {
        case .service: ears.service.name
        case .own where !ears.isOnThisMac: "your own model at \(ears.host)"
        default: nil
        }
        let simple = listener.map { "For simple commands like “scroll down”, only the sound is sent, to \($0)." } ?? "Simple commands like “scroll down” send nothing."
        let thinking = thinksHere ? [] : [
            brain.isPassedOn ? "The model “\(brain.model)” does not run on this Mac. It runs on somebody else’s computer." : nil,
            "To think, \(brain.isPassedOn ? thinker : "\(brain.name) (\(host))") gets what you said or typed\(sees ? ", a picture of the screen in front of you" : ""), the title of the window, and the names of its buttons and fields with up to 80 letters of what is in them. It also gets what was done so far in the same task.",
            brain.isOpenRouter ? (brain.privateOnly ? "OpenRouter passes this on only to services that keep nothing." : "OpenRouter passes this on to services that may keep it. You can change that on the page “Which model?”.") : nil,
            brain.liveModel == LiveModel.same.id ? "You turned on watching live: with each step of a task, \(thinker) also gets up to three small pictures of what changed on the screen since the step before. It stops when the task ends, pauses or asks you something."
                : brain.liveModel != nil ? "You turned on watching live: while a task runs, \(brain.name) also gets a picture whenever the screen changes, up to one a second. It stops when the task ends, pauses or asks you something."
                + (brain.isOpenRouter && brain.privateOnly ? " “Only services that keep nothing” does not cover live models." : "") : nil,
            simple + (ears.kind == .off ? "" : " Talk that might be a request goes to \(thinker) as text, to find out if it was meant for HandsFlight.\(sees ? " A picture goes with it only right after you turned the listening on or after a task. A sentence that sounds like a command for a computer, such as “check the mail”, counts as a request, whoever says it." : "") Turn the listening off when you do not want that."),
        ].compactMap { $0 }
        let hearing: [String] = switch ears.kind {
        case .service: ["To hear you, \(ears.service.name) (\(ears.host)) gets the sound, and only sound with a voice in it."]
        case .own where !ears.isOnThisMac: ["To hear you, your own model at \(ears.host) gets the sound, and only sound with a voice in it."]
        default: []
        }
        leaves = thinking + hearing
        if leaves.isEmpty { leaves = [ears.kind == .off ? "Nothing. The model you chose runs on this Mac." : "Nothing. Thinking and listening both happen on this Mac."] }
        let pictureLeaves = !thinksHere && sees
        let voice = switch ears.kind {
        case .off: "The microphone stays closed."
        case .builtIn: "Your voice. macOS turns it into words on this Mac, and no sound is kept."
        case .own where !ears.program.isEmpty: "Your voice. It goes only to the program you chose. HandsFlight keeps no sound."
        case .own where ears.isOnThisMac: "Your voice. It goes only to your own model on this Mac. HandsFlight keeps no sound."
        case .own, .service: "Sound without a voice in it. HandsFlight keeps no sound."
        }
        never = [
            "What is in fields for passwords, one-time codes and card numbers."
                + (pictureLeaves ? " A picture still shows what you can see on the screen, so hide such numbers before you ask for something." : ""),
            "Windows of password managers. They are cut out of the picture.",
            "Windows of private browsing and of banks are cut out too, when the window’s title shows it. One that does not show it is seen like any other window.",
        ]
        stays = [
            voice,
            pictureLeaves ? "No picture of the screen is saved." : "Pictures of the screen. They live in memory and are never saved.",
            brain.keyFile.isEmpty && ears.keyFile.isEmpty ? nil : "Your key. It is in a file only you can read, and it goes only to its own service.",
            "The log. It has times, the kind of each step, what it cost and the app it was in. It has no words, no typed text and no pictures.",
        ].compactMap { $0 }
    }
}

struct PrivacyPage: View {
    /// Where somebody can buy the makers a coffee. Opened only by a click, and mentioned nowhere else in the app.
    static let support = URL(string: "https://buymeacoffee.com/rosasynthesiz")!
    var brain: BrainChoice
    var ears: EarsChoice
    /// Nil when the app has no text to show.
    var notice: (() -> Void)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), facts = PrivacyFacts(brain, ears)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                part("What leaves this Mac", facts.leaves)
                part("What is never read or sent", facts.never).padding(.top, 30)
                part("What stays here", facts.stays).padding(.top, 30)
                if let notice {
                    Rectangle().fill(paper.line).frame(height: 1).padding(.top, 32)
                    HStack(spacing: 20) {
                        Button("Acknowledgements", action: notice)
                        Button("Support HandsFlight") { openURL(Self.support) }.accessibilityHint("Opens a page in your browser")
                        Spacer()
                        Text("Made by Rosa Synthesiz").type(.small).foregroundStyle(paper.quiet)
                    }
                    .buttonStyle(QuietButton(size: .small)).padding(.top, 10)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.automatic)
        .fadingAtTheEnd()
    }

    private func part(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).type(.large, .semibold).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) { ForEach(lines, id: \.self) { Text($0).type(.body) } }.padding(.top, 8)
        }
    }
}

/// Whose work is in the app, and under which licence.
struct NoticePage: View {
    var text: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Acknowledgements").type(.large, .semibold).accessibilityAddTraits(.isHeader)
            ScrollView {
                Text(text).type(.small).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 24)
            }
            .fadingAtTheEnd()
        }
    }
}

struct ShortcutsPage: View {
    var model: SetupModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        Page(title: "Three shortcuts, from anywhere.", reason: "Click one, then press the keys you want.") {
            Card {
                VStack(spacing: 0) {
                    row("Listening on or off", .listen, paper)
                    Rectangle().fill(paper.line).frame(height: 1).padding(.leading, 20)
                    row("Type a request", .type, paper)
                    Rectangle().fill(paper.line).frame(height: 1).padding(.leading, 20)
                    row("Stop the task", .stop, paper)
                }
            }
            Text(model.keyNote ?? (model.recording == nil ? " " : "Esc keeps the old one.")).type(.small).foregroundStyle(paper.quiet)
        }
    }

    private func row(_ label: String, _ slot: SetupModel.Slot, _ paper: Paper) -> some View {
        let key = model.shortcuts[slot]!
        return Button { model.record(slot) } label: {
            HStack {
                Text(label).type(.body)
                Spacer()
                Text(model.recording == slot ? "Press keys" : key.symbols).type(.body, .semibold)
                    .foregroundStyle(model.recording == slot ? paper.accent : paper.ink)
            }
            .padding(.horizontal, 20).frame(height: 54).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(key.text)")
        .accessibilityHint("Press to change")
    }
}
