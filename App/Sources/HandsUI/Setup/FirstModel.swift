import AppKit
import SwiftUI

/// The first model for this Mac: what it is, how large, and how far it has come.
struct FirstModel: View {
    var model: SetupModel
    /// Beside a list the button is here. Alone it is the main button of the page.
    var hasButton = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast), it = BrainChoice.download
        Card {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(it.name).type(.body, .semibold)
                    switch model.fetch.state {
                    case .none: Text(model.firstModelWords).type(.small).foregroundStyle(paper.quiet).fixedSize(horizontal: false, vertical: true)
                    case .done: Text("Ready").type(.small).foregroundStyle(paper.quiet)
                    case .running(let p):
                        Text(model.fetch.waits ? "Waiting for the internet." : p.words).type(.small).monospacedDigit().foregroundStyle(paper.quiet)
                        Bar(share: p.share).padding(.top, 4)
                    case .failed(let why): Text(why).type(.small).foregroundStyle(paper.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.fetch.isRunning {
                    Button("Cancel") { model.cancelDownload() }.buttonStyle(QuietButton(underlined: true)).accessibilityLabel("Cancel the download")
                } else if hasButton, model.fetch.state != .done {
                    Button("Download") { model.getModel() }.buttonStyle(QuietButton(underlined: true)).accessibilityLabel("Download \(it.name), \(it.size)")
                }
            }
            .padding(20)
        }
    }
}

/// Without its program there is no model on this Mac. It is the one thing to do first.
struct ProgramPage: View {
    var program: BrainChoice.LocalProgram
    var isHere: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        Page(title: "First, \(isHere ? "open" : "get") \(program.name).", reason: "It is a free app that runs the model on this Mac.") {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text(program.name).type(.body, .semibold)
                    Text(isHere ? "Not running yet" : "Not on this Mac yet").type(.small).foregroundStyle(Paper(scheme, contrast: comfort.moreContrast).quiet)
                }
                .padding(20)
            }
            Note(text: (isHere ? "" : "Install it, then open it. ") + (program == BrainChoice.LocalProgram.all[0] ? "" : "Start the server in it. ") + "This page notices by itself.")
        }
    }
}

private struct Bar: View {
    var share: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        Capsule().fill(paper.well)
            .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(paper.accent).frame(width: max(g.size.height, g.size.width * share)) } }
            .frame(height: 6)
            .animation(comfort.fade, value: share)
            .accessibilityElement().accessibilityLabel("Download").accessibilityValue(share.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// The exact line that gets the first model, with a button that copies it.
struct DownloadLine: View {
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        HStack(spacing: 16) {
            Text(verbatim: BrainChoice.download.line).font(.system(size: Type.small.size, design: .monospaced)).textSelection(.enabled).lineLimit(1)
            Spacer(minLength: 0)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(BrainChoice.download.line, forType: .string)
            }
            .buttonStyle(QuietButton(size: .small, underlined: true)).accessibilityLabel("Copy the line")
        }
        .padding(.horizontal, 14).frame(height: 34)
        .background(Paper(scheme, contrast: comfort.moreContrast).well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
