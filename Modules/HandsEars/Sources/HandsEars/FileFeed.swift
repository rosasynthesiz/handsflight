#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation

/// Plays audio files into the ears as if they were spoken, in real time or faster. Makes no sound.
public final class FileFeed: AudioFeed, @unchecked Sendable {
    private let speed: Double
    private let lock = NSLock()
    private var onChunk: (@Sendable ([Float]) -> Void)?

    public init(speed: Double = 1) { self.speed = max(speed, 0.1) }

    public func check() throws {}

    public func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws {
        lock.withLock { self.onChunk = onChunk }
    }

    public func stop() {
        lock.withLock { onChunk = nil }
    }

    /// Feeds the file, then `tail` seconds of silence so the utterance can end.
    public func play(_ url: URL, tail: Double = 1.5) async throws {
        var samples = try Self.read(url)
        samples += [Float](repeating: 0, count: Int(tail * Double(EarsAudio.rate)))
        let clock = ContinuousClock()
        let begin = clock.now
        var sent = 0
        while sent < samples.count {
            let end = min(sent + EarsAudio.chunk, samples.count)
            try await clock.sleep(until: begin + .seconds(Double(end) / Double(EarsAudio.rate) / speed), tolerance: .zero)
            guard let onChunk = lock.withLock({ self.onChunk }) else { return }
            onChunk(Array(samples[sent..<end]))
            sent = end
        }
    }

    #if canImport(AVFoundation)
    static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw EarsError("cannot read the audio file")
        }
        try file.read(into: buffer)
        var mono = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        let pad = [Float](repeating: 0, count: Int(format.sampleRate / 10))   // flushes the resampler
        mono += pad
        return try Chunker(rate: format.sampleRate).add(mono).flatMap { $0 }
    }
    #else
    /// Only the kind of file that we make ourselves: WAV, 16 kHz, one channel, 16 bits.
    static func read(_ url: URL) throws -> [Float] {
        let file = [UInt8](try Data(contentsOf: url))
        func number(_ at: Int, _ bytes: Int) -> Int { (0..<bytes).reduce(0) { $0 | Int(file[at + $1]) << (8 * $1) } }
        guard file.count >= 44, file.starts(with: Array("RIFF".utf8)), number(20, 2) == 1, number(22, 2) == 1, number(24, 4) == EarsAudio.rate, number(34, 2) == 16,
              file[36..<40].elementsEqual(Array("data".utf8)) else { throw EarsError("cannot read the audio file") }
        return stride(from: 44, to: file.count - 1, by: 2).map { Float(Int16(truncatingIfNeeded: number($0, 2))) / 32768 }
    }
    #endif
}
