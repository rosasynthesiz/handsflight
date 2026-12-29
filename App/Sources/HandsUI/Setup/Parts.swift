import HandsCore
import SwiftUI

/// Label on the left, value on the right, a thin line between rows. It grows with a long value.
struct Row<Value: View>: View {
    private static var height: CGFloat { 50 }
    var label: String
    var last = false
    @ViewBuilder var value: Value
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).type(.body).foregroundStyle(paper.quiet).frame(width: 110, alignment: .leading)
            value
        }
        .padding(.horizontal, 20).padding(.vertical, (Self.height - Type.body.line) / 2).frame(minHeight: Self.height)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(paper.line).frame(height: 1).padding(.leading, 20) } }
    }
}

struct Note: View {
    var text: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    var body: some View {
        Text(text).type(.small).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Field: View {
    var label: String
    /// Shown while the field is empty. The system draws its own prompt almost as dark as typed text, so this one is drawn here.
    var example = ""
    @Binding var text: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain).font(.system(size: Type.body.size)).lineLimit(1).truncationMode(.tail).autocorrectionDisabled().accessibilityLabel(label)
            .overlay(alignment: .leading) {
                if text.isEmpty {
                    Text(verbatim: example).type(.body).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).example)
                        .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .offset(y: Type.body.nudge)
    }
}

extension View {
    /// Text that goes on below fades out instead of being cut through.
    func fadingAtTheEnd() -> some View {
        mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24) } }
    }
}

/// A few short answers in one line of text.
struct Tabs<Value: Hashable>: View {
    var options: [(value: Value, name: String)]
    var chosen: Value?
    var pick: (Value) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        HStack(spacing: 16) {
            ForEach(options, id: \.value) { o in
                let on = chosen == o.value
                Button { pick(o.value) } label: {
                    Text(o.name).type(.body, on ? .semibold : .regular).foregroundStyle(on ? paper.ink : paper.quiet).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .fixedSize()
    }
}

/// A menu behind plain words, like every other button inside a sheet.
struct WordMenu<Items: View>: View {
    /// Nil shows only the arrows of a menu, when there is no room for words.
    var says: String?
    var about: String
    @ViewBuilder var items: Items
    var body: some View {
        Menu { items } label: {
            if let says { Text(says) } else { Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
        }
        .menuStyle(.button).buttonStyle(QuietButton(underlined: says != nil)).menuIndicator(.hidden).fixedSize()
        .help(about).accessibilityLabel(about).accessibilityValue(says ?? "")
    }
}

/// Opens the browser, and only when it is clicked.
struct WebLink: View {
    var title: String, to: URL
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    init(_ title: String, _ to: URL) { self.title = title; self.to = to }
    var body: some View {
        Link(destination: to) { Text(title).type(.body).underline() }
            .foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet).fixedSize().help(to.absoluteString)
    }
}

/// Takes a key from the clipboard and says what the service thinks of it.
struct KeyRow: View {
    var key: KeyDesk
    var service: BrainChoice
    var empty = "Not added yet"
    var last = false
    var paste: (String?) async -> Void
    /// For somebody who has never seen one.
    static let help = "Get a key, copy it, then press Paste. It is like a password."
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), line = service.keyFile.isEmpty || !key.state.line.isEmpty ? key.state.line : "Checking it"
        Row(label: "Key", last: last) {
            Text(line.isEmpty ? empty : line).type(.body)
                .foregroundStyle(line.isEmpty ? paper.quiet : key.state.isBad ? paper.accent : paper.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if service.isOpenRouter, line.isEmpty || key.state.isBad { WebLink("Get a key", URL(string: "https://openrouter.ai/settings/keys")!) }
            // The system's own button: macOS then needs no extra question before the clipboard is read.
            PasteButton(payloadType: String.self) { text in Task { @MainActor in await paste(text.first) } }
                .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(paper.ink)
                .accessibilityLabel("Paste your key")
        }
    }
}
