import SwiftUI

/// Colours of the setup window, in light and dark.
struct Paper {
    var ground, raised, well, ink, quiet, line, accent: Color
    /// Example text in an empty field: lighter than typed text, but still easy to read.
    var example: Color

    init(_ scheme: ColorScheme, contrast: Bool) {
        let dark = scheme == .dark
        ink = dark ? Ink.ivory : Ink.night
        ground = dark ? Color(red: 0.086, green: 0.082, blue: 0.075) : Ink.ivory
        raised = dark ? Color(red: 0.133, green: 0.127, blue: 0.118) : Color(red: 1.0, green: 0.992, blue: 0.976)
        well = dark ? Color(red: 0.047, green: 0.044, blue: 0.040) : Color(red: 0.902, green: 0.875, blue: 0.827)
        quiet = ink.opacity(contrast ? 0.88 : 0.66)
        example = ink.opacity(contrast ? 0.8 : 0.6)
        line = ink.opacity(contrast ? 0.6 : 0.11)
        accent = dark ? Ink.accent : Ink.accentOnIvory
    }
}

/// The one raised sheet on a setup page.
struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    @ViewBuilder var content: Content

    var body: some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(shape)
            .background {
                shape.fill(paper.raised)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.05), radius: 1, y: 1)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.09), radius: 18, y: 8)
            }
            .overlay { shape.strokeBorder(paper.line, lineWidth: 1) }
    }
}

struct MainButton: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        let dark = scheme == .dark
        c.label.type(.body, .semibold)
            .foregroundStyle(dark ? Ink.night : Ink.ivory)
            .padding(.horizontal, 20).frame(height: 38)
            .background((dark ? Ink.ivory : Ink.night).opacity(c.isPressed ? 0.8 : 1), in: Capsule(style: .circular))
            .opacity(enabled ? 1 : 0.35)
    }
}

struct QuietButton: ButtonStyle {
    var size = Type.body
    /// Inside a sheet, where plain words would not look like a button.
    var underlined = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.comfort) private var comfort
    func makeBody(configuration c: Configuration) -> some View {
        let paper = Paper(scheme, contrast: comfort.moreContrast)
        c.label.type(size).underline(underlined).foregroundStyle(c.isPressed ? paper.ink : paper.quiet)
            .padding(.vertical, underlined ? 0 : 6).contentShape(Rectangle().inset(by: underlined ? -6 : 0))
    }
}
