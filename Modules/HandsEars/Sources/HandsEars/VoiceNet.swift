#if canImport(Accelerate)
import Accelerate
#endif
import Foundation

/// The Silero voice detector: a small neural network that says how likely a voice is in 32 ms of sound.
/// It remembers what came before, so one of these is for one stream of sound, from one thread.
final class VoiceNet {
    /// 32 ms.
    static let frame = 512
    /// Samples of the frame before that the network wants to see again.
    private static let context = 64
    private static let window = 256, hop = 128, bins = 129, state = 128

    private struct Layer {
        /// (out, 3 moments, in), so that one step is one product with a piece of the input.
        let kernel: [Float], bias: [Float]
        let from: Int, to: Int, stride: Int
    }

    private struct Model {
        let layers: [Layer]
        let input: [Float], memory: [Float], bias: [Float]
        let last: [Float], lastBias: Float
        /// Windowed cosines, then sines.
        let waves: [Float]

        init?(_ base64: String) {
            guard let data = Data(base64Encoded: base64) else { return nil }
            let shapes = [(129, 128, 1), (128, 64, 2), (64, 64, 2), (64, 128, 1)]
            let n = VoiceNet.state, gates = 4 * n
            let count = shapes.reduce(0) { $0 + $1.0 * $1.1 * 3 + $1.1 } + 2 * gates * n + 2 * gates + n + 1
            guard data.count == count * 2 else { return nil }
            let all = data.withUnsafeBytes { half in
                [Float](unsafeUninitializedCapacity: count) { out, filled in
                    for i in 0..<count { out[i] = VoiceNet.float(half.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)) }
                    filled = count
                }
            }
            var at = 0
            func take(_ n: Int) -> [Float] {
                defer { at += n }
                return Array(all[at..<at + n])
            }
            layers = shapes.map { Layer(kernel: take($0.0 * $0.1 * 3), bias: take($0.1), from: $0.0, to: $0.1, stride: $0.2) }
            input = take(gates * n)
            memory = take(gates * n)
            bias = zip(take(gates), take(gates)).map { $0 + $1 }
            last = take(n)
            lastBias = take(1)[0]
            waves = Self.fourier()
        }

        private static func fourier() -> [Float] {
            let size = VoiceNet.window, turn = 2 * Double.pi / Double(size)
            var cosines: [Float] = [], sines: [Float] = []
            for k in 0..<VoiceNet.bins {
                for i in 0..<size {
                    let hann = 0.5 - 0.5 * cos(turn * Double(i)), angle = turn * Double(k * i % size)
                    cosines.append(Float(hann * cos(angle)))
                    sines.append(Float(-hann * sin(angle)))
                }
            }
            return cosines + sines
        }
    }

    private static let shared = Model(VoiceWeights.base64)

    private let model: Model
    private var before = [Float](repeating: 0, count: VoiceNet.context)
    private var hidden = [Float](repeating: 0, count: VoiceNet.state)
    private var cell = [Float](repeating: 0, count: VoiceNet.state)

    /// Nil when the weights are damaged.
    convenience init?() { self.init(Self.shared) }
    /// For tests.
    convenience init?(weights: String) { self.init(Model(weights)) }
    private init?(_ model: Model?) {
        guard let model else { return nil }
        self.model = model
    }

    func reset() {
        for i in before.indices { before[i] = 0 }
        for i in hidden.indices { hidden[i] = 0; cell[i] = 0 }
    }

    /// How likely a voice is in these 512 samples, from 0 to 1.
    func probability(_ samples: ArraySlice<Float>) -> Float {
        precondition(samples.count == Self.frame)
        var sound = before + samples
        before = Array(sound.suffix(Self.context))
        sound += sound[(sound.count - 1 - Self.context)..<(sound.count - 1)].reversed()

        var steps = (sound.count - Self.window) / Self.hop + 1
        var x: [Float] = []
        for t in 0..<steps {
            let both = Self.product(model.waves, sound, from: t * Self.hop, count: Self.window)
            x += vDSP.hypot(both[..<Self.bins], both[Self.bins...])
        }
        for layer in model.layers {
            let edge = [Float](repeating: 0, count: layer.from)
            let wide = edge + x + edge
            steps = (steps - 1) / layer.stride + 1
            x = []
            for t in 0..<steps {
                let sum = vDSP.add(Self.product(layer.kernel, wide, from: t * layer.stride * layer.from, count: 3 * layer.from), layer.bias)
                x += vDSP.threshold(sum, to: 0, with: .clampToThreshold)
            }
        }

        // One step of the memory (LSTM). The gates lie one after the other: in, forget, new, out.
        let n = Self.state
        let gates = vDSP.add(vDSP.add(Self.product(model.input, x, from: 0, count: n), Self.product(model.memory, hidden, from: 0, count: n)), model.bias)
        let new = vForce.tanh(gates[2 * n..<3 * n])
        cell = vDSP.add(vDSP.multiply(Self.sigmoid(gates[n..<2 * n]), cell), vDSP.multiply(Self.sigmoid(gates[..<n]), new))
        hidden = vDSP.multiply(Self.sigmoid(gates[(3 * n)...]), vForce.tanh(cell))
        let out = vDSP.dot(vDSP.threshold(hidden, to: 0, with: .clampToThreshold), model.last) + model.lastBias
        return 1 / (1 + exp(-out))
    }

    /// A number of 16 bits. Swift's own type for it is not there on every Mac.
    static func float(_ half: UInt16) -> Float {
        let sign = UInt32(half & 0x8000) << 16, power = UInt32(half >> 10 & 31), rest = UInt32(half & 1023)
        if power == 0 { return Float(bitPattern: sign | (Float(rest) * 0x1p-24).bitPattern) }
        return Float(bitPattern: sign | (power == 31 ? 255 : power + 112) << 23 | rest << 13)
    }

    private static func sigmoid(_ x: ArraySlice<Float>) -> [Float] {
        vDSP.add(0.5, vDSP.multiply(0.5, vForce.tanh(vDSP.multiply(0.5, x))))
    }

    /// `matrix` times the `count` numbers of `x` that begin at `from`.
    private static func product(_ matrix: [Float], _ x: [Float], from: Int, count: Int) -> [Float] {
        precondition(from + count <= x.count)
        #if canImport(Accelerate)
        let rows = matrix.count / count
        return [Float](unsafeUninitializedCapacity: rows) { out, filled in
            x.withUnsafeBufferPointer { vDSP_mmul(matrix, 1, $0.baseAddress! + from, 1, out.baseAddress!, 1, vDSP_Length(rows), 1, vDSP_Length(count)) }
            filled = rows
        }
        #else
        return Plain.product(matrix, x, from: from, count: count)
        #endif
    }
}
