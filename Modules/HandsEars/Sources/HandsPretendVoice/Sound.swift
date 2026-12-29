import Foundation

/// Sounds made by code, the same in each run. Only for tests.
public enum Sound {
    /// Never quite nothing, so that a piece can be found again.
    public static func silence(_ seconds: Double) -> [Float] {
        var dice = Dice(UInt32(seconds * 1000) + 11)
        return (0..<Int(seconds * 16_000)).map { _ in 0.0002 * (dice.next() - 0.5) }
    }

    /// The person, who talks without a pause. `from`: seconds into the talk, to get another sentence. `level`: dB below full scale.
    public static func voice(_ seconds: Double, level: Float = -28, from: Double = 0) -> [Float] { piece(of: person, seconds, level, from) }
    /// Somebody else.
    public static func television(_ seconds: Double, level: Float, from: Double = 0) -> [Float] { piece(of: other, seconds, level, from) }

    // With these two the network never doubts for long. With other numbers many voices are too odd for it.
    private static let person = talk(24, seed: 27, pitch: 105)
    private static let other = talk(24, seed: 41, pitch: 125)

    private static func piece(of talk: [Float], _ seconds: Double, _ level: Float, _ from: Double) -> [Float] {
        let count = Int(seconds * 16_000), first = Int(from * 16_000)
        return at(level, (0..<count).map { talk[(first + $0) % talk.count] * min(1, Float($0) / 160, Float(count - $0) / 160) })
    }

    /// Says nothing, but has what makes a voice: a pitch that moves, vowels, and soft noise between them.
    private static func talk(_ seconds: Double, seed: UInt32, pitch: Float) -> [Float] {
        let vowels: [[Float]] = [[730, 1090, 2440], [270, 2290, 3010], [300, 870, 2240], [530, 1840, 2480], [570, 840, 2410], [660, 1720, 2410]]
        var dice = Dice(seed), out = [Float](), state = [[Float]](repeating: [0, 0], count: 3), phase: Float = 0
        var from = vowels[0]
        while out.count < Int(seconds * 16_000) {
            let to = vowels[Int(dice.next() * 6)], length = Int(16_000 * (0.16 + 0.12 * dice.next())), soft = length / 4
            let rise = pitch * (0.85 + 0.35 * dice.next()), loud = -4 * dice.next()
            var syllable = [Float]()
            for n in 0..<length {
                let part = Float(n) / Float(length), isSoft = n < soft
                phase += (rise * (1.08 - 0.16 * part)) / 16_000
                var sound = isSoft ? 0.03 * (dice.next() - 0.5) : 0.002 * (dice.next() - 0.5)
                if phase >= 1 { phase -= 1; sound += isSoft ? 0.1 : 1 }
                for f in 0..<3 {
                    let hertz = from[f] + (to[f] - from[f]) * min(1, part * 2), r = exp(-Float.pi * (60 + 40 * Float(f)) / 16_000)
                    let next = sound * (1 - r) + 2 * r * cos(2 * .pi * hertz / 16_000) * state[f][0] - r * r * state[f][1]
                    state[f] = [next, state[f][0]]
                    sound = next * 4
                }
                syllable.append(sound * min(1, 6 * part, 6 * (1 - part)))
            }
            out += at(loud, syllable)
            from = to
        }
        return out
    }

    /// Steady noise, as from a fan.
    public static func noise(_ seconds: Double, level: Float) -> [Float] {
        var dice = Dice(7), low: Float = 0
        return at(level, (0..<Int(seconds * 16_000)).map { _ in
            low += 0.15 * (dice.next() - 0.5 - low)
            return low
        })
    }

    /// Keys, each a short burst.
    public static func keys(_ seconds: Double, level: Float) -> [Float] {
        var dice = Dice(9), out = silence(seconds), at = 800
        while at + 400 < out.count {
            for n in 0..<300 { out[at + n] = (dice.next() - 0.5) * exp(-Float(n) / 50) * pow(10, level / 20) }
            at += Int(16_000 * (0.08 + 0.2 * dice.next()))
        }
        return out
    }

    public static func beep(_ seconds: Double, level: Float) -> [Float] { at(level, (0..<Int(seconds * 16_000)).map { sin(2 * .pi * 880 * Float($0) / 16_000) }) }

    public static func at(_ level: Float, _ sound: [Float]) -> [Float] {
        let gain = pow(10, (level - loudness(sound)) / 20)
        return sound.map { $0 * gain }
    }

    private static func loudness(_ sound: [Float]) -> Float { 10 * log10(max(sound.reduce(0) { $0 + $1 * $1 } / Float(sound.count), 1e-10)) }

    public struct Dice {
        private var state: UInt32
        public init(_ seed: UInt32) { state = seed &* 2_654_435_761 | 1 }
        public mutating func next() -> Float {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Float(state >> 8) / Float(1 << 24)
        }
    }
}

/// Both at once. The shorter one is repeated.
public func mix(_ a: [Float], _ b: [Float]) -> [Float] { a.indices.map { a[$0] + b[$0 % b.count] } }
