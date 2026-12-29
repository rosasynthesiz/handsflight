import Foundation

/// Turns the microphone level into a height from 0 to 1. Rises at once, falls softly to the last level heard.
public struct LevelMeter: Sendable {
    private var from = 0.0, level = 0.0, at = 0.0
    public init() {}

    public mutating func push(_ amplitude: Float, at t: Double) {
        let now = value(at: t)
        level = Self.loudness(amplitude)
        from = max(level, now)
        at = t
    }

    public func value(at t: Double) -> Double { level + (from - level) * exp(-max(0, t - at) / 0.11) }

    /// The session sends linear amplitude, where speech is only about 0.01 to 0.2. People hear in decibels:
    /// -50 dB is a quiet room, -12 dB a voice close to the microphone.
    static func loudness(_ amplitude: Float) -> Double {
        guard amplitude.isFinite, amplitude > 0 else { return 0 }
        return min(max((20 * log10(Double(amplitude)) + 50) / 38, 0), 1)
    }
}
