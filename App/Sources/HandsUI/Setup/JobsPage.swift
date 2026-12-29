import HandsCore
import SwiftUI

/// The tasks that run again without a model.
struct JobsPage: View {
    var model: SetupModel
    /// Room for the shadow of the card, which a scrolling view would cut off.
    private static let shade: CGFloat = 28
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        Page(title: "Tasks it knows by heart.",
             reason: model.jobs.isEmpty ? "When a task has worked, click the bookmark beside it, or say “remember that”." : "Say or type one of these again, and it runs at once, without a model.") {
            if model.jobs.isEmpty {
                Card {
                    Text("The next time you ask for the same, it runs at once, without a model.").type(.body).foregroundStyle(paper.quiet).padding(20)
                }
            } else {
                ScrollView {
                    Card {
                        VStack(spacing: 0) {
                            ForEach(model.jobs) { job in
                                row(job, paper).overlay(alignment: .bottom) {
                                    if job.id != model.jobs.last?.id { Rectangle().fill(paper.line).frame(height: 1).padding(.leading, 20) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Self.shade).padding(.top, 12).padding(.bottom, 24)
                }
                .scrollIndicators(.automatic)
                .fadingAtTheEnd()
                .padding(.horizontal, -Self.shade).padding(.top, -12)
            }
            if let note = model.jobNote { Note(text: note) }
        }
    }

    private func row(_ job: Job, _ paper: Paper) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(job.words).type(.body).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(job.about).type(.small).foregroundStyle(paper.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { model.forget(job) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(paper.quiet).frame(width: 32, height: 32).contentShape(.rect)
            }
            .buttonStyle(.plain).help("Remove").accessibilityLabel("Remove “\(job.words)”")
        }
        .padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 10)
    }
}

extension Job {
    /// Where it works and how often it did.
    var about: String {
        if isOff { return "\(appName) looks different now. Do it once more, then remember it again." }
        return "\(appName) · " + (runs == 0 ? "not used yet" : runs == 1 ? "used once" : "used \(runs) times")
    }
}
