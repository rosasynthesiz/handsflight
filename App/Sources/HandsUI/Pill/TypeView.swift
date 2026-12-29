import SwiftUI

/// The typed request, for quiet places. Same slab as the pill.
public struct TypeView: View {
    public static let size = CGSize(width: PillLayout.panel.width, height: PillLayout.row + PillLayout.margin * 2)
    @State private var text: String
    @FocusState private var focused: Bool
    var submit: (String) -> Void
    var cancel: () -> Void

    public init(text: String = "", submit: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        _text = State(initialValue: text); self.submit = submit; self.cancel = cancel
    }

    public var body: some View {
        TextField("", text: $text, prompt: Text("Type what you want done").foregroundStyle(Ink.ivory.opacity(0.66)))
            .textFieldStyle(.plain)
            .font(.system(size: Type.body.size))
            .foregroundStyle(Ink.ivory)
            .tint(Ink.accent)
            .focused($focused)
            .onSubmit {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { cancel() } else { submit(t) }
            }
            .onExitCommand(perform: cancel)
            .padding(.horizontal, 24)
            .frame(width: PillLayout.wide, height: PillLayout.row)
            .background { Surface(radius: PillLayout.radius) }
            .frame(width: Self.size.width, height: Self.size.height)
            .coordinateSpace(.named(Surface.space))
            .environment(\.colorScheme, .dark)
            .onAppear { focused = true }
    }
}
