import Foundation

/// The few sums that the voice finder needs, in plain Swift, where there is no Accelerate. They have its names, so the code that uses them is the same.
/// They give the same numbers up to rounding, and the tests on a Mac compare the two.
enum Plain {
    static func meanSquare(_ x: some Collection<Float>) -> Float {
        x.withContiguousStorageIfAvailable { x in
            var sum: Float = 0
            for v in x { sum += v * v }
            return sum / Float(max(x.count, 1))
        }!
    }

    static func add(_ a: some Collection<Float>, _ b: some Collection<Float>) -> [Float] { both(a, b, +) }
    static func add(_ a: Float, _ b: some Collection<Float>) -> [Float] { each(b) { a + $0 } }
    static func multiply(_ a: some Collection<Float>, _ b: some Collection<Float>) -> [Float] { both(a, b, *) }
    static func multiply(_ a: Float, _ b: some Collection<Float>) -> [Float] { each(b) { a * $0 } }
    static func hypot(_ a: some Collection<Float>, _ b: some Collection<Float>) -> [Float] { both(a, b) { ($0 * $0 + $1 * $1).squareRoot() } }
    static func tanh(_ a: some Collection<Float>) -> [Float] { each(a) { Foundation.tanh($0) } }
    static func dot(_ a: [Float], _ b: [Float]) -> Float { product(a, b, from: 0, count: b.count)[0] }

    enum Threshold { case clampToThreshold }
    static func threshold(_ a: some Collection<Float>, to least: Float, with rule: Threshold) -> [Float] { each(a) { max($0, least) } }

    /// `matrix` times the `count` numbers of `x` that begin at `from`. Nearly all the time goes here, so it takes sixteen at a time.
    static func product(_ matrix: [Float], _ x: [Float], from: Int, count: Int) -> [Float] {
        typealias Many = SIMD16<Float>
        let rows = matrix.count / count, step = MemoryLayout<Float>.stride, wide = count / 16 * 16
        return [Float](unsafeUninitializedCapacity: rows) { out, filled in
            matrix.withUnsafeBytes { matrix in
                x.withUnsafeBytes { x in
                    let x = x.baseAddress! + from * step
                    for r in 0..<rows {
                        let row = matrix.baseAddress! + r * count * step
                        var sums = Many(), i = 0
                        while i < wide {
                            sums += row.loadUnaligned(fromByteOffset: i * step, as: Many.self) * x.loadUnaligned(fromByteOffset: i * step, as: Many.self)
                            i += 16
                        }
                        var sum = sums.sum()
                        while i < count {
                            sum += row.load(fromByteOffset: i * step, as: Float.self) * x.load(fromByteOffset: i * step, as: Float.self)
                            i += 1
                        }
                        out[r] = sum
                    }
                }
            }
            filled = rows
        }
    }

    /// The power in each step of the spectrum of `sound`, whose length is a power of two. As Accelerate has it: twice the size, and the last step is added to the first.
    static func power(_ sound: [Float]) -> [Float] {
        let n = sound.count, half = n / 2
        var real = sound, imaginary = [Float](repeating: 0, count: n), power = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                // Each sample goes to the place whose number has the same bits backwards.
                var j = 0
                for i in 1..<n {
                    var bit = half
                    while j & bit != 0 { j ^= bit; bit >>= 1 }
                    j |= bit
                    if i < j { re.swapAt(i, j) }
                }
                var size = 2
                while size <= n {
                    for k in 0..<size / 2 {
                        let angle = -2 * Float.pi * Float(k) / Float(size), c = cos(angle), s = sin(angle)
                        for a in stride(from: k, to: n, by: size) {
                            let b = a + size / 2, x = re[b] * c - im[b] * s, y = re[b] * s + im[b] * c
                            re[b] = re[a] - x; im[b] = im[a] - y
                            re[a] += x; im[a] += y
                        }
                    }
                    size *= 2
                }
                for k in 0..<half { power[k] = 4 * (re[k] * re[k] + im[k] * im[k]) }
                power[0] += 4 * re[half] * re[half]
            }
        }
        return power
    }

    private static func each(_ a: some Collection<Float>, _ f: (Float) -> Float) -> [Float] {
        [Float](unsafeUninitializedCapacity: a.count) { out, filled in
            filled = a.withContiguousStorageIfAvailable { a in
                for i in 0..<a.count { out[i] = f(a[i]) }
                return a.count
            }!
        }
    }

    private static func both(_ a: some Collection<Float>, _ b: some Collection<Float>, _ f: (Float, Float) -> Float) -> [Float] {
        precondition(a.count == b.count)
        return [Float](unsafeUninitializedCapacity: a.count) { out, filled in
            filled = a.withContiguousStorageIfAvailable { a in
                b.withContiguousStorageIfAvailable { b in
                    for i in 0..<a.count { out[i] = f(a[i], b[i]) }
                    return a.count
                }!
            }!
        }
    }
}

#if !canImport(Accelerate)
typealias vDSP = Plain
typealias vForce = Plain
#endif
