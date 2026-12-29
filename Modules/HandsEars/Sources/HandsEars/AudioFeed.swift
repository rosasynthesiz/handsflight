#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation

public enum EarsAudio {
    public static let rate = 16_000
    /// 20 ms.
    public static let chunk = 320
}

public protocol AudioFeed: AnyObject, Sendable {
    /// Throws when this feed cannot be used. Never asks the person for anything.
    func check() throws
    /// 16 kHz mono chunks of about 20 ms, in order, on any one thread.
    func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws
    func stop()
    /// Told about the device while the feed is started. Set before `start`.
    func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void)
    /// Which microphone it uses, or would use now. Nil when that is not known.
    var microphone: UInt32? { get }
}

extension AudioFeed {
    public func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void) {}
    public var microphone: UInt32? { nil }
}

public enum FeedChange: Equatable, Sendable {
    /// No sound comes any more. The feed goes on trying.
    case lost
    /// Sound comes again, maybe from another device.
    case reopened
    /// It cannot work any more, and has closed.
    case failed(EarsError)
}

/// Says what is wrong in words for the person, and what to do about it.
public struct EarsError: LocalizedError, CustomStringConvertible, Equatable {
    public let description: String
    /// Asking again may help, as after a lost connection. False when the person has to do something first.
    public let mayPass: Bool
    public var errorDescription: String? { description }
    public init(_ description: String, mayPass: Bool = false) { self.description = description; self.mayPass = mayPass }

    public static let incompleteAddress = EarsError("This is not a complete address. Open Setup and enter one such as http://localhost:8080/v1.")
}

/// Any mono float audio to 16 kHz chunks. Keeps state between calls; use from one thread.
final class Chunker {
    private var rest: [Float] = []

    func add(_ samples: [Float]) -> [[Float]] {
        rest += convert(samples)
        var chunks: [[Float]] = []
        var from = 0
        while rest.count - from >= EarsAudio.chunk {
            chunks.append(Array(rest[from..<from + EarsAudio.chunk]))
            from += EarsAudio.chunk
        }
        rest.removeFirst(from)
        return chunks
    }

    #if canImport(AVFoundation)
    private let converter: AVAudioConverter
    private let input: AVAudioFormat
    private let output = AVAudioFormat(standardFormatWithSampleRate: Double(EarsAudio.rate), channels: 1)!

    init(rate: Double) throws {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let converter = AVAudioConverter(from: input, to: output) else { throw EarsError("unsupported audio format") }
        self.input = input
        self.converter = converter
    }

    private func convert(_ samples: [Float]) -> [Float] {
        if input.sampleRate == output.sampleRate { return samples }
        let capacity = AVAudioFrameCount(Double(samples.count) * output.sampleRate / input.sampleRate) + 64
        guard !samples.isEmpty,
              let source = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(samples.count)),
              let target = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        source.frameLength = source.frameCapacity
        samples.withUnsafeBufferPointer { source.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        var given = false
        converter.convert(to: target, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : source
        }
        return Array(UnsafeBufferPointer(start: target.floatChannelData![0], count: Int(target.frameLength)))
    }
    #else
    /// Here the shell has made 16 kHz of it already.
    init(rate: Double) throws { guard Int(rate) == EarsAudio.rate else { throw EarsError("unsupported audio format") } }
    private func convert(_ samples: [Float]) -> [Float] { samples }
    #endif
}
