#if canImport(Accelerate)
import Accelerate
#endif
import Foundation

/// Finds sound that may be speech from loudness alone, against a noise level it keeps learning. Pure.
/// It only decides when the speech model is worth asking: a fan can look like speech here, and the model knows better.
struct SpeechDetector {
    enum Step: Equatable {
        case quiet
        /// Speech began. Holds the audio kept from before the start plus what set it off.
        case started([Float])
        case speech(voiced: Bool)
        case ended
    }

    static let preRollSeconds = 0.3
    /// Loud for this long before it counts, so a click does not start an utterance.
    static let attackSeconds = 0.06
    static let startAboveNoise: Float = 10
    static let holdAboveNoise: Float = 6
    static let quietestStart: Float = -60
    static let loudestNoise: Float = -30
    private static let noiseBlock = EarsAudio.rate / 2
    private static let noiseBlocks = 6

    /// Silence that ends the utterance, in samples.
    var hangover: Int
    private(set) var speaking = false

    private var preRoll: [Float] = []
    private var loudRun = 0
    private var silentRun = 0
    private var minima: [Float] = []
    private var blockMin: Float = 0
    private var blockCount = 0

    init(hangover: Int) { self.hangover = hangover }

    #if canImport(Accelerate)
    typealias Samples = AccelerateBuffer
    #else
    typealias Samples = Collection
    #endif

    static func level<Sound: Samples>(_ sound: Sound) -> Float where Sound.Element == Float {
        10 * log10(max(vDSP.meanSquare(sound), 1e-10))
    }

    /// The quietest the room has been in the last few seconds: speech always has gaps, steady noise does not.
    var noise: Float {
        var floor = minima.min() ?? .infinity
        if blockCount > 0 { floor = min(floor, blockMin) }
        return min(floor, Self.loudestNoise)
    }

    mutating func feed(_ chunk: [Float]) -> Step {
        let level = Self.level(chunk)
        blockMin = blockCount == 0 ? level : min(blockMin, level)
        blockCount += chunk.count
        if blockCount >= Self.noiseBlock {
            minima.append(blockMin)
            if minima.count > Self.noiseBlocks { minima.removeFirst() }
            blockCount = 0
        }

        if speaking {
            let voiced = level > max(noise + Self.holdAboveNoise, Self.quietestStart - 2)
            silentRun = voiced ? 0 : silentRun + chunk.count
            if silentRun >= hangover {
                end()
                return .ended
            }
            return .speech(voiced: voiced)
        }

        preRoll += chunk
        loudRun = level > max(noise + Self.startAboveNoise, Self.quietestStart) ? loudRun + chunk.count : 0
        let attack = Int(Self.attackSeconds * Double(EarsAudio.rate))
        if loudRun >= attack {
            speaking = true
            silentRun = 0
            defer { preRoll = [] }
            return .started(preRoll)
        }
        let keep = Int(Self.preRollSeconds * Double(EarsAudio.rate)) + loudRun
        if preRoll.count > keep { preRoll.removeFirst(preRoll.count - keep) }
        return .quiet
    }

    /// Ends the utterance now; the noise level is kept. `audio` is what came after it and may start the next one.
    mutating func end(keeping audio: [Float] = []) {
        speaking = false
        preRoll = audio
        loudRun = 0
        silentRun = 0
    }
}

enum SpeechText {
    /// Where to cut a long utterance: the middle of the quietest 200 ms inside `range`.
    static func pauseCut(_ audio: [Float], in range: Range<Int>) -> Int {
        let width = EarsAudio.rate / 5
        var best = (energy: Float.infinity, at: range.upperBound)
        for start in stride(from: range.lowerBound, to: range.upperBound - width, by: EarsAudio.chunk) {
            var sum: Float = 0
            for s in audio[start..<start + width] { sum += s * s }
            if sum < best.energy { best = (sum, start + width / 2) }
        }
        return best.at
    }
}
