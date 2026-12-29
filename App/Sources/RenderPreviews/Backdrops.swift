import SwiftUI

enum Backdrop: String, CaseIterable {
    case light, dark, busy

    @MainActor func view(_ size: CGSize) -> some View {
        Canvas { g, s in
            switch self {
            case .light: page(g, s, paper: .white, ink: Color(white: 0.18), quiet: Color(white: 0.55))
            case .dark: page(g, s, paper: Color(red: 0.03, green: 0.03, blue: 0.04), ink: Color(white: 0.75), quiet: Color(white: 0.35))
            case .busy: picture(g, s)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// What the glass would show: the same picture, blurred.
    @MainActor func glass(_ size: CGSize) -> AnyView {
        let key = "\(rawValue) \(size)"
        if Self.blurred[key] == nil {
            Self.blurred[key] = draw(view(size).blur(radius: 26, opaque: true).saturation(1.4), scale: 1)
        }
        return AnyView(Image(decorative: Self.blurred[key]!, scale: 1).resizable().frame(width: size.width, height: size.height))
    }
    @MainActor private static var blurred: [String: CGImage] = [:]

    /// A document: a heading and lines of words as bars.
    private func page(_ g: GraphicsContext, _ s: CGSize, paper: Color, ink: Color, quiet: Color) {
        g.fill(Path(CGRect(origin: .zero, size: s)), with: .color(paper))
        var r = Steps(seed: 7)
        var y = 18.0
        while y < s.height {
            var x = 26.0
            while x < s.width - 40 {
                let w = 14 + r.next() * 58
                g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: 7), cornerRadius: 2), with: .color(r.next() > 0.8 ? ink : quiet))
                x += w + 7
                if r.next() > 0.94 { break }
            }
            y += 19
        }
    }

    /// A loud picture: strong colours and hard edges right behind the pill.
    private func picture(_ g: GraphicsContext, _ s: CGSize) {
        var r = Steps(seed: 21)
        let paint: [Color] = [.yellow, .cyan, .pink, .white, .orange, .green, .blue, .red, .purple, .black]
        g.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.white))
        for _ in 0..<150 {
            let w = 30 + r.next() * 120, h = 20 + r.next() * 90
            let box = CGRect(x: r.next() * (s.width + 60) - 40, y: r.next() * (s.height + 40) - 30, width: w, height: h)
            g.fill(r.next() > 0.5 ? Path(ellipseIn: box) : Path(box), with: .color(paint[Int(r.next() * 9.99)]))
        }
    }
}

/// Same "random" picture on every run.
struct Steps {
    var seed: UInt64
    mutating func next() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(1 << 31)
    }
}
