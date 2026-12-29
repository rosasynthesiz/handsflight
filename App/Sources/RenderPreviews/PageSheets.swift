import HandsCore
import HandsUI
import SwiftUI

// A picture for the page on GitHub: the real pill in front of a small, made-up window.
//   swift run --package-path App RenderPreviews docs/pictures page-

private let paper = Color(red: 0.953, green: 0.941, blue: 0.902)
private let line = Color(red: 0.86, green: 0.84, blue: 0.79)
private let ink = Color(red: 0.09, green: 0.09, blue: 0.08)
private let amber = Color(red: 0.95, green: 0.62, blue: 0.22)

private struct Window<Inside: View>: View {
    var title: String
    var size: CGSize
    @ViewBuilder var inside: Inside

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(line).frame(width: 10, height: 10) }
                Spacer()
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(0.7))
                Spacer()
                Color.clear.frame(width: 44, height: 1)
            }
            .padding(.horizontal, 16).frame(height: 40)
            Rectangle().fill(line.opacity(0.6)).frame(height: 1)
            inside.padding(26)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height)
        .background { RoundedRectangle(cornerRadius: 14).fill(.white).shadow(color: .black.opacity(0.10), radius: 22, y: 10) }
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(line, lineWidth: 1))
    }
}

private struct Message: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("To:").foregroundStyle(ink.opacity(0.5))
                Text("Priya").foregroundStyle(ink)
            }
            .font(.system(size: 15))
            Rectangle().fill(line.opacity(0.6)).frame(height: 1)
            Text("Running ten minutes late").font(.system(size: 17)).foregroundStyle(ink)
        }
    }
}

/// The pill as it is, without the page of bars that the other sheets put behind it.
@MainActor private func pill(_ s: SessionSnapshot) -> some View {
    pillCell(s, on: nil).environment(\.previewBackdrop, AnyView(paper))
}

@MainActor private func scene(_ size: CGSize, _ window: some View, _ s: SessionSnapshot, up: CGFloat) -> some View {
    ZStack(alignment: .bottom) {
        paper
        window.frame(maxHeight: .infinity, alignment: .top).padding(.top, 44)
        pill(s).padding(.bottom, up)
    }
    .frame(width: size.width, height: size.height).clipped()
}

@MainActor func pageSheets() {
    let size = CGSize(width: 960, height: 470)
    run("page-asking") {
        draw(scene(size, Window(title: "New message", size: CGSize(width: 620, height: 330)) { Message() },
                   SessionSnapshot(phase: .confirming, question: .init(text: "Send “Running ten minutes late” to Priya?", say: "yes, send", expires: 113), startedAt: 1), up: 14))
    }
}
