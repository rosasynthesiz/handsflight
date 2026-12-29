#if canImport(Accelerate)
import Accelerate
#endif
import Foundation

/// What 32 ms of sound are.
enum VoiceFrame {
    case none
    /// Like a voice, but nearly a pure tone. A signal of a phone is that, and so is a long vowel of a clear voice.
    case tone
    case voice
}

/// Tells a voice from a fan, music or keys. Loudness cannot. Used by one stream of sound at a time.
protocol VoiceFinder: AnyObject, Sendable {
    /// A new stream begins: forget what came before.
    func reset()
    /// The next `VoiceNet.frame` samples. Only new sound is ever looked at.
    func look(at frame: ArraySlice<Float>) -> VoiceFrame
}

final class NetFinder: VoiceFinder, @unchecked Sendable {
    private static let threshold: Float = 0.5
    /// This much of the power in the five strongest steps of the spectrum is a tone.
    private static let tonal: Float = 0.95

    private let net: VoiceNet
    #if canImport(Accelerate)
    private static let fourier = vDSP.FFT(log2n: 9, radix: .radix2, ofType: DSPSplitComplex.self)
    #endif
    static let window = (0..<VoiceNet.frame).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(VoiceNet.frame)) }

    /// The best there is: without the network everything loud is a voice.
    static func make() -> VoiceFinder { VoiceNet().map(NetFinder.init) ?? LoudFinder() }

    init(_ net: VoiceNet) { self.net = net }

    func reset() { net.reset() }

    func look(at frame: ArraySlice<Float>) -> VoiceFrame {
        guard net.probability(frame) >= Self.threshold else { return .none }
        return isTone(frame) ? .tone : .voice
    }

    private func isTone(_ frame: ArraySlice<Float>) -> Bool {
        let power = Self.power(vDSP.multiply(frame, Self.window))
        return power.sorted().suffix(5).reduce(0, +) >= Self.tonal * power.reduce(0, +)
    }

    static func power(_ sound: [Float]) -> [Float] {
        #if canImport(Accelerate)
        let half = sound.count / 2
        var real = [Float](repeating: 0, count: half), imaginary = real, power = real
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                sound.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                fourier?.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }
        return power
        #else
        return Plain.power(sound)
        #endif
    }
}

/// Everything loud is a voice. For tests with made sounds, and if the network is damaged.
final class LoudFinder: VoiceFinder, @unchecked Sendable {
    var level: Float
    init(level: Float = 0.01) { self.level = level }
    func reset() {}
    func look(at frame: ArraySlice<Float>) -> VoiceFrame { frame.contains { abs($0) > level } ? .voice : .none }
}
