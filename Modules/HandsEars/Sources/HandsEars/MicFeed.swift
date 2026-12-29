#if canImport(AVFoundation)
import AVFoundation
import CoreAudio
#endif
import Foundation
import HandsCore

/// The sound device, as the feed sees it. Used from one queue.
public protocol MicDevice: AnyObject {
    /// `deliver` gets mono samples at `rate`, on any thread. `changed`: the device is another one now, or is gone.
    func open(deliver: @escaping @Sendable ([Float]) -> Void, changed: @escaping @Sendable () -> Void) throws -> Double
    func close()
    func check() throws
    /// Which one it is, or would be now. Nil when that is not known.
    var microphone: UInt32? { get }
}
public extension MicDevice { var microphone: UInt32? { nil } }

/// The default input device. Follows the device when it changes, and waits for it when it goes away.
public final class MicFeed: AudioFeed, @unchecked Sendable {
    /// Seconds until the next try. A device that has just appeared can need a moment before it has a format.
    private static let pauses = [0.2, 0.2, 0.2, 0.3, 0.4, 0.7, 1, 2, 3]
    /// Seconds without a device until the person is told.
    private static let patience = 1.9
    /// An open microphone always sends something, also silence. After this many seconds without it, it is opened again.
    private static let silence = 4.0

    private let queue = DispatchQueue(label: "hands.ears.mic", qos: .userInteractive)
    private let device: MicDevice
    /// Below 1 only in tests.
    private let pace: Double
    // Only touched on `queue`.
    private var chunker: Chunker?
    private var onChunk: (@Sendable ([Float]) -> Void)?
    private var onChange: (@Sendable (FeedChange) -> Void)?
    /// Goes up with each opening and closing, so that what an older one still wanted is dropped.
    private var round = 0
    /// When sound last came, as a Mono time. That clock stands still while the Mac sleeps, as the pauses do.
    private var lastSound = 0.0
    /// Tries to open it since then.
    private var tries = 0
    private var isLost = false

    #if canImport(AVFoundation)
    public convenience init() { self.init(device: EngineMic()) }
    #endif
    public init(device: MicDevice, pace: Double = 1) {
        self.device = device
        self.pace = pace
    }

    public func check() throws { try device.check() }

    public var microphone: UInt32? { device.microphone }

    public func onChange(_ handler: @escaping @Sendable (FeedChange) -> Void) { queue.sync { onChange = handler } }

    public func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws {
        try check()
        try queue.sync {
            self.onChunk = onChunk
            isLost = false
            tries = 0
            lastSound = Mono.now
            do { try open() } catch {
                end()
                throw error
            }
        }
    }

    public func stop() { queue.sync { end() } }

    private func end() {
        onChunk = nil
        round += 1
        device.close()
    }

    private func open() throws {
        round += 1
        let mine = round
        let rate = try device.open(deliver: { [weak self] samples in
            guard let self else { return }
            self.queue.async { if self.round == mine { self.deliver(samples) } }
        }, changed: { [weak self] in
            guard let self else { return }
            self.queue.async { if self.round == mine { self.reopen() } }
        })
        chunker = try Chunker(rate: rate)
        watch(mine)
    }

    private func reopen() {
        device.close()
        round += 1
        let mine = round, pause = Self.pauses[min(tries, Self.pauses.count - 1)]
        tries += 1
        if !isLost, Mono.now - lastSound >= Self.patience * pace {
            isLost = true
            onChange?(.lost)
        }
        queue.asyncAfter(deadline: .now() + pause * pace) { [weak self] in
            guard let self, self.round == mine, self.onChunk != nil else { return }
            do { try self.device.check() } catch {
                self.end()
                self.onChange?(.failed(error as? EarsError ?? EarsError("The microphone cannot be used now. Open Setup from the \(OS.here.bar).")))
                return
            }
            do { try self.open() } catch { self.reopen() }
        }
    }

    /// After sleep a device can look open and send nothing.
    private func watch(_ mine: Int) {
        queue.asyncAfter(deadline: .now() + Self.silence / 2 * pace) { [weak self] in
            guard let self, self.round == mine, self.onChunk != nil else { return }
            if Mono.now - self.lastSound > Self.silence * self.pace { self.reopen() } else { self.watch(mine) }
        }
    }

    private func deliver(_ samples: [Float]) {
        guard let onChunk, let chunker else { return }
        lastSound = Mono.now
        if tries > 0 {
            tries = 0
            isLost = false
            onChange?(.reopened)
        }
        for chunk in chunker.add(samples) { onChunk(chunk) }
    }
}

#if canImport(AVFoundation)
private final class EngineMic: MicDevice {
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?

    var microphone: UInt32? {
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var which = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &which, 0, nil, &size, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    func check() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw EarsError("The microphone is not allowed yet. Open Setup from the menu bar.")
        }
    }

    func open(deliver: @escaping @Sendable ([Float]) -> Void, changed: @escaping @Sendable () -> Void) throws -> Double {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw EarsError("There is no microphone. Connect one and try again.") }
        // A sink node gets every hardware buffer (about 10 ms); a tap only delivers about 100 ms at a time.
        let sink = AVAudioSinkNode { _, frames, list in
            guard let data = list.pointee.mBuffers.mData else { return noErr }
            deliver(Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(frames))))
            return noErr
        }
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
        self.engine = engine
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in changed() }
        do { try engine.start() } catch {
            close()
            throw EarsError("The microphone cannot be used now. Close other apps that use it and try again.", mayPass: true)
        }
        return format.sampleRate
    }

    func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.stop()
        engine = nil
    }
}
#endif
