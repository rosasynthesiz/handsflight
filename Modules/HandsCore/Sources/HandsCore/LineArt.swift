#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The lines that a person would draw after a photo: outlines first, then the face, then strands of hair and folds.
/// Plain arithmetic on this computer. No model, no service.
public struct LineArt: Sendable {
    /// Each line goes through its points. The unit is the longer side of the picture.
    public let lines: [[CGPoint]]

    /// The pen that is taken when nothing is known about it: a thin one.
    public static let pen: CGFloat = 0.0012

    /// - Parameters:
    ///   - grey: 0 is black and 1 is white, row by row.
    ///   - pen: how wide the pen is, as a share of the longer side. A thin pen draws more and finer lines.
    ///   - most: how many lines at most. The short ones in light places go first.
    ///   - subject: true where the person or the thing is. What lies behind is left out.
    ///   - face: a picture of its own of the eyes, the nose and the mouth. A likeness is made there, so it gets finer lines.
    public init(grey: [Float], width w: Int, height h: Int, pen: CGFloat = Self.pen, most: Int = 1500, subject: [Bool]? = nil, face: Detail? = nil) {
        guard w > 15, h > 15, grey.count == w * h else { lines = []; return }
        let size = CGFloat(max(w, h)), isKnown = subject?.count == w * h
        func own(_ l: [CGPoint]) -> [CGPoint] { l.map { CGPoint(x: ($0.x + 0.5) / size, y: ($0.y + 0.5) / size) } }
        let range = Self.range(isKnown ? zip(grey, subject!).lazy.filter { $0.1 }.map { $0.0 } : grey)
        var whole = Self.found(Self.stretched(grey, range), w, h, pen: Float(pen * size), detail: 1, isKnown ? subject : nil, skin: face?.area, known: (face?.known ?? []).map { $0.map { CGPoint(x: $0.x * size, y: $0.y * size) } })
        whole = (whole.outlines.map { (own($0.0), $0.1) }, whole.strands.map(own))
        // A line along the rim is the frame of the picture.
        let rim = CGRect(x: 0, y: 0, width: CGFloat(w) / size, height: CGFloat(h) / size).insetBy(dx: 0.012, dy: 0.012)
        func isFrame(_ l: [CGPoint]) -> Bool { l.lazy.filter { !rim.contains($0) }.count * 2 > l.count }
        whole.outlines.removeAll { isFrame($0.0) }
        whole.strands.removeAll(where: isFrame)
        var fine: [[CGPoint]] = [], shades: [[CGPoint]] = []
        if let face, face.width > 15, face.height > 15, face.grey.count == face.width * face.height {
            let a = face.area, kx = a.width / CGFloat(face.width), ky = a.height / CGFloat(face.height)
            let inner = Self.found(Self.stretched(face.grey, range), face.width, face.height, pen: Float(pen / kx), detail: 1.6, isFace: true, nil, known: face.known.map { $0.map { CGPoint(x: ($0.x - a.minX) / kx, y: ($0.y - a.minY) / ky) } })
            func onto(_ l: [CGPoint]) -> [CGPoint] { l.map { (p: CGPoint) -> CGPoint in CGPoint(x: a.minX + (p.x + 0.5) * kx, y: a.minY + (p.y + 0.5) * ky) } }
            // The rim of the small picture belongs to the big one: the cheeks, the chin and the hair.
            let core = Oval(a.insetBy(dx: a.width * 0.04, dy: a.height * 0.03))
            whole.outlines = whole.outlines.flatMap { l in core.outside(l.0).map { ($0, l.1 * Float($0.count) / Float(l.0.count)) } }
            whole.strands = whole.strands.flatMap(core.outside)
            fine = inner.outlines.map { onto($0.0) }.flatMap(core.inside)
            shades = inner.strands.map(onto).flatMap(core.inside)
        }
        let outlines = whole.outlines.sorted { $0.1 > $1.1 }.map(\.0), first = min(outlines.count, max(1, outlines.count / 6))
        var out = Self.near(Array(outlines.prefix(first))) + Self.near(fine) + Self.near(shades) + Self.near(Array(outlines.dropFirst(first)))
        // The long ones first, when there are too many.
        out += Self.near(Array(whole.strands.sorted { $0.count > $1.count }.prefix(max(0, most - out.count))))
        out = Array(out.prefix(most))
        lines = out.map { Self.plain($0, pen * 0.35) }.filter { $0.count > 1 }
    }

    /// From nearly the darkest to nearly the lightest: a dull photo becomes a clear drawing as well.
    private static func range(_ g: some Sequence<Float>) -> (Float, Float) {
        var n = [Int](repeating: 0, count: 256), all = 0
        for v in g { n[Int(min(max(v, 0), 1) * 255)] += 1; all += 1 }
        func at(_ share: Double) -> Float {
            var sum = 0
            for (i, c) in n.enumerated() { sum += c; if Double(sum) >= Double(all) * share { return Float(i) / 255 } }
            return 1
        }
        let low = at(0.02), high = at(0.92)
        return high - low > 0.05 ? (low, high) : (0, 1)
    }
    private static func stretched(_ g: [Float], _ r: (Float, Float)) -> [Float] { g.map { min(max(($0 - r.0) / (r.1 - r.0), 0), 1) } }

    /// A part of the picture, seen from closer.
    public struct Detail: Sendable {
        public let grey: [Float], width: Int, height: Int
        /// Where it lies in the whole picture, in the unit of the lines.
        public let area: CGRect
        /// Lines that are known to be there, such as the jaw and the lips, in the unit of the lines. A faint trace of them is enough.
        public let known: [[CGPoint]]
        public init(grey: [Float], width: Int, height: Int, area: CGRect, known: [[CGPoint]] = []) { (self.grey, self.width, self.height, self.area, self.known) = (grey, width, height, area, known) }
    }

    private struct Oval {
        let r: CGRect
        init(_ r: CGRect) { self.r = r }
        func holds(_ p: CGPoint) -> Bool {
            let x = (p.x - r.midX) / (r.width / 2), y = (p.y - r.midY) / (r.height / 2)
            return x * x * x * x + y * y * y * y < 1
        }
        func inside(_ l: [CGPoint]) -> [[CGPoint]] { l.split { !holds($0) }.map(Array.init).filter { $0.count > 5 } }
        func outside(_ l: [CGPoint]) -> [[CGPoint]] { l.split { holds($0) }.map(Array.init).filter { $0.count > 7 } }
    }

    /// The lines in pixels, smooth but with all their points.
    /// - Parameter detail: how fine the outlines are. With 1 they fit a picture of 800 pixels.
    private static func found(_ grey: [Float], _ w: Int, _ h: Int, pen: Float, detail: Float, isFace: Bool = false, _ subject: [Bool]?, skin: CGRect? = nil, known: [[CGPoint]] = []) -> (outlines: [([CGPoint], Float)], strands: [[CGPoint]]) {
        let unit = Float(max(w, h)) / 800 * detail, even = evened(grey, w, h, unit / detail, calm: isFace ? 0.25 : 0.13)
        let flow = Flow(blurred(even, w, h, 0.8 * unit), w, h, 3.2 * unit)
        var ink = ink(even, flow, w, h, unit)
        if let skin { Self.soften(&ink, w, h, around: skin) }
        Self.raise(&ink, w, h, along: known, 6 * unit)
        var mask = marks(ink, w, h, high: 0.034, low: 0.015)
        thin(&mask, w, h)
        var outlines: [([CGPoint], Float)] = []
        for line in walk(mask, w, h) {
            let length = Float(line.count), dark = weight(line, ink, w)
            guard length > 11 * unit, dark > 0.02 else { continue }
            if let subject, line.lazy.filter({ subject[Int($0.y) * w + Int($0.x)] }).count * 2 < line.count { continue }
            outlines.append((settled(line), length * (0.4 + 12 * dark)))
        }
        let calm = Flow(blurred(grey, w, h, 1.2 * unit), w, h, max(5 * unit, 3 * pen))
        return (outlines, strands(blurred(grey, w, h, max(pen * 0.8, 0.6)), calm, w, h, pen, dark: isFace ? 2.4 : 0.62, lightest: isFace ? 0.44 : 0.62, plain: isFace ? nil : rough(grey, w, h, unit).map { !$0 }, subject).map(settled))
    }

    /// A soft shadow on a cheek is no line. The jaw and the hair are clear enough to stay.
    private static func soften(_ ink: inout [Float], _ w: Int, _ h: Int, around face: CGRect) {
        let size = CGFloat(max(w, h)), r = face.insetBy(dx: -face.width * 0.3, dy: -face.height * 0.35)
        for y in max(0, Int(r.minY * size))..<max(0, min(h, Int(r.maxY * size))) {
            for x in max(0, Int(r.minX * size))..<max(0, min(w, Int(r.maxX * size))) { ink[y * w + x] *= 0.8 }
        }
    }

    /// Where a line is known to be, a faint one counts.
    private static func raise(_ ink: inout [Float], _ w: Int, _ h: Int, along lines: [[CGPoint]], _ reach: Float) {
        guard !lines.isEmpty else { return }
        var near = [Bool](repeating: false, count: w * h)
        let r = max(1, Int(reach))
        for p in lines.flatMap({ Curve.through($0, step: 2) }) where p.x > 0 && p.y > 0 && p.x < CGFloat(w) && p.y < CGFloat(h) {
            let x = Int(p.x), y = Int(p.y)
            for yy in max(0, y - r)...min(h - 1, y + r) { for xx in max(0, x - r)...min(w - 1, x + r) where (xx - x) * (xx - x) + (yy - y) * (yy - y) <= r * r { near[yy * w + xx] = true } }
        }
        for i in ink.indices where near[i] { ink[i] *= 3 }
    }

    // MARK: the picture

    /// Light and dark parts get the same say: the difference to what is around, by how much it varies there.
    private static func evened(_ g: [Float], _ w: Int, _ h: Int, _ unit: Float, calm: Float) -> [Float] {
        let mean = blurred(g, w, h, 26 * unit), spread = blurred(zip(g, mean).map { ($0 - $1) * ($0 - $1) }, w, h, 26 * unit)
        return g.indices.map { i in 0.5 + (g[i] - mean[i]) * 0.17 / max(spread[i].squareRoot(), calm) }
    }

    static func blurred(_ g: [Float], _ w: Int, _ h: Int, _ sigma: Float) -> [Float] {
        let r = max(1, Int((sigma * 2.6).rounded(.up)))
        var k = (0...r).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        let all = k[0] + 2 * k.dropFirst().reduce(0, +)
        k = k.map { $0 / all }
        var a = [Float](repeating: 0, count: w * h), b = a
        g.withUnsafeBufferPointer { g in a.withUnsafeMutableBufferPointer { a in
            for y in 0..<h { for x in 0..<w {
                var s = g[y * w + x] * k[0]
                for i in 1...r { s += (g[y * w + max(0, x - i)] + g[y * w + min(w - 1, x + i)]) * k[i] }
                a[y * w + x] = s
            } }
        } }
        a.withUnsafeBufferPointer { a in b.withUnsafeMutableBufferPointer { b in
            for y in 0..<h { for x in 0..<w {
                var s = a[y * w + x] * k[0]
                for i in 1...r { s += (a[max(0, y - i) * w + x] + a[min(h - 1, y + i) * w + x]) * k[i] }
                b[y * w + x] = s
            } }
        } }
        return b
    }

    /// Which way the lines run at each place: along an edge, along a strand of hair.
    struct Flow {
        let x: [Float], y: [Float]
        /// 0 where there is no direction, 1 where there is one only.
        let sure: [Float]
        init(_ g: [Float], _ w: Int, _ h: Int, _ sigma: Float) {
            var e = [Float](repeating: 0, count: w * h), f = e, m = e
            for y in 1..<(h - 1) { for x in 1..<(w - 1) {
                let i = y * w + x
                let dx = (g[i - w + 1] + 2 * g[i + 1] + g[i + w + 1] - g[i - w - 1] - 2 * g[i - 1] - g[i + w - 1]) / 4
                let dy = (g[i + w - 1] + 2 * g[i + w] + g[i + w + 1] - g[i - w - 1] - 2 * g[i - w] - g[i - w + 1]) / 4
                e[i] = dx * dx; f[i] = dx * dy; m[i] = dy * dy
            } }
            e = LineArt.blurred(e, w, h, sigma); f = LineArt.blurred(f, w, h, sigma); m = LineArt.blurred(m, w, h, sigma)
            var tx = e, ty = e, s = e
            for i in e.indices {
                let half = ((e[i] - m[i]) * (e[i] - m[i]) + 4 * f[i] * f[i]).squareRoot()
                // The direction of the steepest change is turned by a right angle.
                let angle = 0.5 * atan2(2 * f[i], e[i] - m[i])
                tx[i] = -sin(angle); ty[i] = cos(angle); s[i] = half / max(e[i] + m[i], 1e-6)
            }
            x = tx; y = ty; sure = s
        }
    }

    /// How much darker a place is than what lies on both sides of the line through it.
    private static func ink(_ g: [Float], _ flow: Flow, _ w: Int, _ h: Int, _ unit: Float) -> [Float] {
        let near: Float = 1.15 * unit, far = near * 1.6, r = max(2, Int((far * 2.6).rounded(.up)))
        func bell(_ s: Float) -> [Float] {
            let k = (0...r).map { exp(-Float($0 * $0) / (2 * s * s)) }, all = k[0] + 2 * k.dropFirst().reduce(0, +)
            return k.map { $0 / all }
        }
        let a = bell(near), b = bell(far)
        var across = [Float](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x, nx = flow.y[i], ny = -flow.x[i]
            var s = g[i] * (b[0] - a[0] * 0.985)
            for k in 1...r {
                let d = Float(k)
                s += (at(g, w, h, Float(x) + nx * d, Float(y) + ny * d) + at(g, w, h, Float(x) - nx * d, Float(y) - ny * d)) * (b[k] - a[k] * 0.985)
            }
            across[i] = s
        } }
        // Along the line, so that it does not break where it is faint.
        let length = max(3, Int(5 * unit)), soft = Float(length) / 2
        var out = across
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x
            var s = across[i], all: Float = 1
            for way in [Float(1), -1] {
                var px = Float(x), py = Float(y), dx = flow.x[i] * way, dy = flow.y[i] * way
                for k in 1...length {
                    px += dx; py += dy
                    let xi = Int(px.rounded()), yi = Int(py.rounded())
                    guard xi >= 0, yi >= 0, xi < w, yi < h else { break }
                    let j = yi * w + xi, weight = exp(-Float(k * k) / (2 * soft * soft))
                    s += across[j] * weight; all += weight
                    let turned: Float = flow.x[j] * dx + flow.y[j] * dy < 0 ? -1 : 1
                    dx = flow.x[j] * turned; dy = flow.y[j] * turned
                }
            }
            out[i] = max(0, s / all)
        } }
        return out
    }

    private static func at(_ g: [Float], _ w: Int, _ h: Int, _ x: Float, _ y: Float) -> Float {
        let cx = min(max(x, 0), Float(w - 1)), cy = min(max(y, 0), Float(h - 1)), x0 = Int(cx), y0 = Int(cy)
        let x1 = min(x0 + 1, w - 1), y1 = min(y0 + 1, h - 1), fx = cx - Float(x0), fy = cy - Float(y0)
        return (g[y0 * w + x0] * (1 - fx) + g[y0 * w + x1] * fx) * (1 - fy) + (g[y1 * w + x0] * (1 - fx) + g[y1 * w + x1] * fx) * fy
    }

    // MARK: lines out of marks

    /// Clear marks, and faint ones that hang together with a clear one.
    private static func marks(_ ink: [Float], _ w: Int, _ h: Int, high: Float, low: Float) -> [Bool] {
        var out = [Bool](repeating: false, count: w * h), open: [Int] = []
        for y in 2..<(h - 2) { for x in 2..<(w - 2) where ink[y * w + x] > high { out[y * w + x] = true; open.append(y * w + x) } }
        while let i = open.popLast() {
            let x = i % w, y = i / w
            guard x > 2, y > 2, x < w - 3, y < h - 3 else { continue }
            for d in [-w - 1, -w, -w + 1, -1, 1, w - 1, w, w + 1] where !out[i + d] && ink[i + d] > low { out[i + d] = true; open.append(i + d) }
        }
        return out
    }

    /// Zhang and Suen: takes away the rim again and again until each line is one pixel wide.
    private static func thin(_ m: inout [Bool], _ w: Int, _ h: Int) {
        let ring = [-w, -w + 1, 1, w + 1, w, w - 1, -1, -w - 1]
        var live = m.indices.filter { m[$0] }, changed = true
        while changed {
            changed = false
            for pass in 0..<2 {
                var gone: [Int] = []
                for i in live where m[i] {
                    let p = ring.map { m[i + $0] }, n = p.lazy.filter { $0 }.count
                    guard n >= 2, n <= 6, (0..<8).lazy.filter({ !p[$0] && p[($0 + 1) % 8] }).count == 1 else { continue }
                    let (up, right, down, left) = (p[0], p[2], p[4], p[6])
                    if pass == 0 ? !(up && right && down) && !(right && down && left) : !(up && right && left) && !(up && down && left) { gone.append(i) }
                }
                for i in gone { m[i] = false }
                if !gone.isEmpty { changed = true }
            }
            live = live.filter { m[$0] }
        }
    }

    /// Follows each line from its end, and where lines meet it goes straight on.
    private static func walk(_ mask: [Bool], _ w: Int, _ h: Int) -> [[CGPoint]] {
        let ring = [-w, 1, w, -1, -w + 1, w + 1, w - 1, -w - 1]
        var free = mask, out: [[Int]] = []
        func next(_ line: [Int]) -> Int? {
            let i = line[line.count - 1], from = line[max(0, line.count - 7)]
            let dx = Float(i % w - from % w), dy = Float(i / w - from / w), length = max((dx * dx + dy * dy).squareRoot(), 1)
            var best: (Int, Float)?
            for d in ring where free[i + d] {
                let j = i + d, sx = Float(j % w - i % w), sy = Float(j / w - i / w)
                let straight = (sx * dx + sy * dy) / (length * (sx * sx + sy * sy).squareRoot())
                if best == nil || straight > best!.1 { best = (j, straight) }
            }
            if let best, line.count > 6, best.1 < -0.2 { return nil }
            return best?.0
        }
        func follow(_ start: Int) {
            var line = [start]; free[start] = false
            while let j = next(line) { line.append(j); free[j] = false }
            line.reverse()
            while let j = next(line) { line.append(j); free[j] = false }
            out.append(line)
        }
        let all = mask.indices.filter { mask[$0] }
        for i in all where free[i] && ring.lazy.filter({ mask[i + $0] }).count == 1 { follow(i) }
        for i in all where free[i] { follow(i) }
        return joined(out.map { $0.map { CGPoint(x: $0 % w, y: $0 / w) } }.filter { $0.count > 3 }, CGFloat(max(w, h)) / 800)
    }

    /// Two ends that lie close together and point at each other are one line.
    private static func joined(_ lines: [[CGPoint]], _ unit: CGFloat) -> [[CGPoint]] {
        var open = lines.sorted { $0.count > $1.count }, out: [[CGPoint]] = []
        func heading(_ l: [CGPoint]) -> CGPoint {
            let a = l[max(0, l.count - 9)], b = l[l.count - 1], d = max(hypot(b.x - a.x, b.y - a.y), 0.01)
            return CGPoint(x: (b.x - a.x) / d, y: (b.y - a.y) / d)
        }
        while !open.isEmpty {
            var line = open.removeFirst()
            for _ in 0..<2 {
                while true {
                    let end = line[line.count - 1], way = heading(line)
                    var best: (index: Int, turned: Bool, gap: CGFloat)?
                    for (n, other) in open.enumerated() {
                        for turned in [false, true] {
                            let p = turned ? other[other.count - 1] : other[0], gap = hypot(p.x - end.x, p.y - end.y)
                            guard gap < 7 * unit, gap < best?.gap ?? .infinity else { continue }
                            let into = heading(turned ? other : other.reversed())
                            // The other line begins where this one points to, and goes on the same way.
                            guard -(into.x * way.x + into.y * way.y) > 0.75, gap < 2 || ((p.x - end.x) * way.x + (p.y - end.y) * way.y) / gap > 0.6 else { continue }
                            best = (n, turned, gap)
                        }
                    }
                    guard let best else { break }
                    let other = open.remove(at: best.index)
                    line += best.turned ? other.reversed() : other
                }
                line.reverse()
            }
            out.append(line)
        }
        return out
    }

    private static func weight(_ line: [CGPoint], _ ink: [Float], _ w: Int) -> Float {
        line.reduce(0) { $0 + ink[Int($1.y) * w + Int($1.x)] } / Float(max(line.count, 1))
    }

    // MARK: shades

    /// Long lines that run with the hair, the folds and the form, closer together where it is darker. White stays white.
    private static func strands(_ g: [Float], _ flow: Flow, _ w: Int, _ h: Int, _ pen: Float, dark: Float, lightest: Float, plain: [Bool]? = nil, _ subject: [Bool]?) -> [[CGPoint]] {
        let smooth: Float = 0.24
        // How much of the paper the pen covers there. Twice as dark needs lines at half the distance.
        func gap(_ i: Int) -> Float { let d = 1 - g[i] / lightest; return pen / max(0.09, dark * d) }
        func isDark(_ i: Int) -> Bool { g[i] < lightest * 0.86 && subject?[i] ?? true && (plain?[i] != true || g[i] < smooth) }
        let cell = max(2, Int(pen * 2)), cw = w / cell + 1, ch = h / cell + 1
        var near = [[(Float, Float)]](repeating: [], count: cw * ch)
        func isFree(_ x: Float, _ y: Float, _ d: Float) -> Bool {
            let r = Int((d / Float(cell)).rounded(.up)), cx = Int(x) / cell, cy = Int(y) / cell
            for yy in max(0, cy - r)...min(ch - 1, cy + r) { for xx in max(0, cx - r)...min(cw - 1, cx + r) {
                for p in near[yy * cw + xx] where (p.0 - x) * (p.0 - x) + (p.1 - y) * (p.1 - y) < d * d { return false }
            } }
            return true
        }
        let step = max(1, Int(pen))
        var seeds: [Int] = []
        for y in stride(from: 3, to: h - 3, by: step) { for x in stride(from: 3, to: w - 3, by: step) where isDark(y * w + x) { seeds.append(y * w + x) } }
        seeds.sort { (g[$0], $0) < (g[$1], $1) }
        var out: [[CGPoint]] = []
        for i in seeds {
            let sx = Float(i % w), sy = Float(i / w)
            guard isFree(sx, sy, gap(i)) else { continue }
            var halves: [[(Float, Float)]] = []
            for way in [Float(1), -1] {
                var x = sx, y = sy, dx = flow.x[i] * way, dy = flow.y[i] * way, half: [(Float, Float)] = []
                while half.count < w + h {
                    x += dx; y += dy
                    guard x > 2, y > 2, x < Float(w - 3), y < Float(h - 3) else { break }
                    let j = Int(y) * w + Int(x)
                    guard g[j] < lightest, plain?[j] != true || g[j] < smooth, subject?[j] ?? true, isFree(x, y, gap(j) * 0.6) else { break }
                    half.append((x, y))
                    let same: Float = flow.x[j] * dx + flow.y[j] * dy < 0 ? -1 : 1
                    // Hair bends softly.
                    let tx = 0.8 * dx + 0.2 * flow.x[j] * same, ty = 0.8 * dy + 0.2 * flow.y[j] * same, l = max((tx * tx + ty * ty).squareRoot(), 0.01)
                    dx = tx / l; dy = ty / l
                }
                halves.append(half)
            }
            let line = halves[1].reversed() + [(sx, sy)] + halves[0]
            guard Float(line.count) > 5 * pen else { continue }
            for p in line { near[Int(p.1) / cell * cw + Int(p.0) / cell].append(p) }
            out.append(line.map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) })
        }
        return out
    }

    /// True where hair, folds or a pattern are. A cheek or a wall is smooth.
    private static func rough(_ g: [Float], _ w: Int, _ h: Int, _ unit: Float) -> [Bool] {
        var e = [Float](repeating: 0, count: w * h)
        let soft = blurred(g, w, h, 0.9 * unit)
        for y in 1..<(h - 1) { for x in 1..<(w - 1) {
            let i = y * w + x, a = soft[i + 1] - soft[i - 1], b = soft[i + w] - soft[i - w]
            e[i] = min((a * a + b * b).squareRoot(), 0.12)
        } }
        return blurred(e, w, h, 6 * unit).map { $0 > 0.045 }
    }

    // MARK: the order and the pen

    /// Each time the nearest line next, as a hand would do it.
    private static func near(_ lines: [[CGPoint]]) -> [[CGPoint]] {
        var open = lines.sorted { ($0.map(\.y).min() ?? 0) < ($1.map(\.y).min() ?? 0) }, out: [[CGPoint]] = []
        while !open.isEmpty {
            guard let end = out.last?.last else { out.append(open.removeFirst()); continue }
            var best = (0, false, CGFloat.infinity)
            for (n, l) in open.enumerated() {
                let a = hypot(l[0].x - end.x, l[0].y - end.y), b = hypot(l[l.count - 1].x - end.x, l[l.count - 1].y - end.y)
                if a < best.2 { best = (n, false, a) }
                if b < best.2 { best = (n, true, b) }
            }
            let next = open.remove(at: best.0)
            out.append(best.1 ? next.reversed() : next)
        }
        return out
    }

    /// Without the steps from one pixel to the next.
    private static func settled(_ p: [CGPoint]) -> [CGPoint] {
        guard p.count > 4 else { return p }
        return p.indices.map { i in
            let r = min(3, i, p.count - 1 - i)
            guard r > 0 else { return p[i] }
            let part = p[(i - r)...(i + r)], n = CGFloat(part.count)
            return CGPoint(x: part.reduce(0) { $0 + $1.x } / n, y: part.reduce(0) { $0 + $1.y } / n)
        }
    }

    /// Douglas and Peucker: only the points that the line needs.
    private static func plain(_ p: [CGPoint], _ allowed: CGFloat) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var keep = Set([0, p.count - 1]), open = [(0, p.count - 1)]
        while let (a, b) = open.popLast() {
            guard b - a > 1 else { continue }
            let dx = p[b].x - p[a].x, dy = p[b].y - p[a].y, l = hypot(dx, dy)
            var far = (a, CGFloat(0))
            for i in (a + 1)..<b {
                let d = l < 1e-6 ? hypot(p[i].x - p[a].x, p[i].y - p[a].y) : abs(dx * (p[i].y - p[a].y) - dy * (p[i].x - p[a].x)) / l
                if d > far.1 { far = (i, d) }
            }
            if far.1 > allowed { keep.insert(far.0); open += [(a, far.0), (far.0, b)] }
        }
        return keep.sorted().map { p[$0] }
    }
}
