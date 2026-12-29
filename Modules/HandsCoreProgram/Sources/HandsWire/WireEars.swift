import Foundation
import HandsBrain
import HandsCore
import HandsEars

/// Who makes words from the person's voice. The program is given one that fits the settings.
public protocol WireEars: Ears {
    /// Takes the messages that are for the ears. True when this was one.
    func take(_ p: Packet) -> Bool
}
public extension WireEars { func take(_ p: Packet) -> Bool { false } }

/// Typing only. Whoever wants to speak is told why that does not work.
public final class NoEars: WireEars {
    private let why: EarsError
    public init(_ why: EarsError = EarsError("Listening is not set up yet. You can type what you want.")) { self.why = why }
    public func start() async throws { throw why }
    public func stop() async {}
    public func events() -> AsyncStream<EarEvent> { AsyncStream { $0.finish() } }
}

/// The microphone of the shell, a speech service, and between them the ears of the Mac app.
final class ServiceEars: WireEars, @unchecked Sendable {
    private let mic: WireMic, ears: LocalEars
    init(_ wire: Wire, _ service: EarsService, standsAlone: @escaping @Sendable (String) -> Bool) {
        var config = LocalEars.Config()
        config.standsAlone = standsAlone
        mic = WireMic(wire)
        ears = LocalEars(feed: MicFeed(device: mic), engine: .service(service), config: config)
    }
    func start() async throws { try await ears.start() }
    func stop() async { await ears.stop() }
    func events() -> AsyncStream<EarEvent> { ears.events() }
    func take(_ p: Packet) -> Bool { mic.take(p) }
}

/// The shell has the microphone open. `MicFeed` opens it again when it changes, and says when it stays away.
final class WireMic: MicDevice, @unchecked Sendable {
    /// The shell's words when the privacy settings of Windows are the reason.
    static let forbidden = "does not allow the microphone"

    private let wire: Wire
    private let lock = NSLock()
    // Guarded by `lock`.
    private var deliver: (@Sendable ([Float]) -> Void)?, changed: (@Sendable () -> Void)?
    private var trouble: EarsError?, number: UInt32 = 0

    init(_ wire: Wire) { self.wire = wire }

    /// Which one it is we do not know, only when it is another one.
    var microphone: UInt32? { lock.withLock { number } }

    /// The shell told why it cannot go on. Asked before it is opened again, so that the person hears it.
    func check() throws {
        if let told = lock.withLock({ let t = trouble; trouble = nil; return t }) { throw told }
    }

    func open(deliver: @escaping @Sendable ([Float]) -> Void, changed: @escaping @Sendable () -> Void) throws -> Double {
        lock.withLock { (self.deliver, self.changed, trouble) = (deliver, changed, nil) }
        do { return try wire.wait(for: "mic", ["on": true], within: 10).fields.number("rate") ?? Double(EarsAudio.rate) } catch {
            close()
            let why = (error as? LocalizedError)?.errorDescription ?? "The microphone cannot be used now."
            // No further try helps before the person has changed that in Windows, so the next `check` says it.
            let lasts = why.contains(Self.forbidden)
            if lasts { lock.withLock { trouble = EarsError(why) } }
            throw EarsError(why, mayPass: !lasts)
        }
    }

    func close() {
        lock.withLock { (deliver, changed) = (nil, nil) }
        wire.send("mic")
    }

    /// Takes the messages about sound. True when this was one.
    func take(_ p: Packet) -> Bool {
        switch p.kind {
        case "sound": lock.withLock { deliver }?(Self.samples(p.bytes))
        case "micChanged": lock.withLock { number += 1; return changed }?()
        case "micFailed": lock.withLock { () -> (@Sendable () -> Void)? in
            guard let changed else { return nil }
            trouble = EarsError(p.fields.string("error") ?? "The microphone cannot be used now.")
            return changed
        }?()
        default: return false
        }
        return true
    }

    static func samples(_ bytes: [UInt8]) -> [Float] {
        let count = bytes.count / 4
        return [Float](unsafeUninitializedCapacity: count) { out, filled in
            bytes.withUnsafeBytes { UnsafeMutableRawBufferPointer(out).copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[..<(count * 4)])) }
            filled = count
        }
    }
}

extension EarsService {
    /// For a service that may charge and names no price: about twice the dearest speech model in a public list.
    private static let guessedUSDPerMinute = 0.03

    /// As the person chose it. What it costs counts toward the same day as thinking.
    init(_ f: Fields, dailyUSD: Double, spend: SpendGuard, askKey: @escaping @Sendable (String) async -> String?) throws {
        guard f.text("kind") == "service" else { throw EarsError("Choose how to listen first. Open Setup from the \(OS.here.bar).") }
        guard let base = URL(string: f.text("baseURL").trimmingCharacters(in: .whitespacesAndNewlines)), base.host() != nil else { throw EarsError.incompleteAddress }
        self.init(base: base, model: f.text("model"), language: f.string("language").flatMap { $0.isEmpty ? nil : $0 })
        if let name = f.string("keyName"), !name.isEmpty {
            self.askKey = {
                guard let key = await askKey(name), !key.isEmpty else { throw EarsError("Add your key in Setup first.") }
                return key
            }
        }
        let perMinute = isOnTheInternet ? f.number("usdPerMinute") ?? Self.guessedUSDPerMinute : 0
        let estimate = { @Sendable (seconds: Double) in seconds / 60 * perMinute }
        // What costs nothing is not held back by a limit that thinking has reached.
        allow = { seconds in
            guard estimate(seconds) > 0 else { return }
            do { try spend.allowSpeech(usd: estimate(seconds), daily: dailyUSD) } catch { throw EarsError(error.localizedDescription) }
        }
        // The estimate is counted already; a real cost takes its place.
        spent = { seconds, cost in if let cost { spend.addSpeech(usd: cost - estimate(seconds)) } }
    }
}

/// The shell sends words instead of sound.
public final class ToldEars: WireEars, @unchecked Sendable {
    private let out = Broadcast<EarEvent>(keep: 256)
    public init() {}
    public func start() async throws { out.send(.ready) }
    public func stop() async { out.finish() }
    public func events() -> AsyncStream<EarEvent> { out.stream() }

    public func take(_ p: Packet) -> Bool {
        guard p.kind == "heard" else { return false }
        let f = p.fields, n = f.int("utterance") ?? 0, now = Mono.now
        let heard = Heard(utterance: n, text: f.text("text"), speechEnd: f.number("speechEnd") ?? now, time: f.number("time") ?? now, isFaint: f.isOn("faint"))
        switch f.text("e") {
        case "started": out.send(.speechStarted(utterance: n, time: heard.time))
        case "partial": out.send(.partial(heard))
        case "final": out.send(.final(heard))
        case "nothing": out.send(.nothing(utterance: n))
        default: break
        }
        return true
    }
}
