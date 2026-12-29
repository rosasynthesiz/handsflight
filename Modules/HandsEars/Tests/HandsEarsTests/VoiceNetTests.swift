#if canImport(Accelerate)
import Accelerate
#endif
import Foundation
import HandsCore
import HandsPretendVoice
import Testing
@testable import HandsEars

@Suite struct VoiceNetTests {
    private func likelihoods(_ sound: [Float], _ net: VoiceNet) -> [Float] {
        stride(from: 0, through: sound.count - VoiceNet.frame, by: VoiceNet.frame).map { net.probability(sound[$0..<$0 + VoiceNet.frame]) }
    }

    /// What the original network says to every fifth frame of the same sound.
    private static let original: [Float] = [
        0.010, 0.010, 0.008, 0.071, 0.994, 0.994, 0.997, 0.998, 0.994, 0.995, 0.997, 0.992, 1.000, 0.988, 0.985, 0.997, 0.998, 0.995,
        0.996, 0.993, 0.998, 0.998, 0.993, 0.881, 0.992, 0.998, 0.988, 0.984, 0.975, 0.346, 0.058, 0.033, 0.993, 0.996, 0.998,
    ]

    @Test func saysTheSameAsTheOriginal() throws {
        let net = try #require(VoiceNet())
        let mine = likelihoods(Sound.silence(0.5) + Sound.voice(4) + Sound.silence(0.5) + Sound.television(0.6, level: -28), net)
        for (i, original) in Self.original.enumerated() { #expect(abs(mine[i * 5] - original) < 0.02, "frame \(i * 5)") }
    }

    @Test func eachStreamBeginsNew() throws {
        let net = try #require(VoiceNet()), sound = Sound.voice(0.5)
        let first = likelihoods(sound, net)
        net.reset()
        #expect(likelihoods(sound, net) == first)
    }

    @Test func damagedWeightsAreNoNetwork() {
        #expect(VoiceNet(weights: "") == nil && VoiceNet(weights: "AAAA") == nil)
        #expect(VoiceNet(weights: String(VoiceWeights.base64.dropLast(8))) == nil)
    }

    #if canImport(Accelerate)
    /// Windows has the plain sums. Here they are held against those of Accelerate, with sizes as the network has them and with odd ones.
    @Test func plainSumsAreTheSame() {
        var dice = Sound.Dice(3)
        func some(_ n: Int) -> [Float] { (0..<n).map { _ in 4 * (dice.next() - 0.5) } }
        func same(_ a: [Float], _ b: [Float], _ what: String, within: Float = 1e-5) {
            #expect(a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= within * max(1, abs($1)) }, "\(what)")
        }
        for n in [1, 15, 16, 17, 128, 387] {
            let a = some(n), b = some(n), x = some(3 * n), m = some(7 * n)
            same(Plain.add(a, b), vDSP.add(a, b), "add")
            same(Plain.add(0.5, a), vDSP.add(0.5, a), "add one")
            same(Plain.multiply(a, x[n..<2 * n]), vDSP.multiply(a, x[n..<2 * n]), "multiply")
            same(Plain.multiply(0.5, a), vDSP.multiply(0.5, a), "multiply one")
            same(Plain.hypot(a, b), vDSP.hypot(a, b), "hypot")
            same(Plain.tanh(a), vForce.tanh(a), "tanh")
            same(Plain.threshold(a, to: 0, with: .clampToThreshold), vDSP.threshold(a, to: 0, with: .clampToThreshold), "threshold")
            same([Plain.dot(a, b), Plain.meanSquare(a)], [vDSP.dot(a, b), vDSP.meanSquare(a)], "dot", within: 1e-4)
            var product = [Float](repeating: 0, count: 7)
            x.withUnsafeBufferPointer { vDSP_mmul(m, 1, $0.baseAddress! + n, 1, &product, 1, 7, 1, vDSP_Length(n)) }
            same(Plain.product(m, x, from: n, count: n), product, "product", within: 1e-4)
        }
        for sound in [some(512), Array(Sound.voice(0.032)), Sound.beep(0.032, level: -20)] {
            let plain = Plain.power(sound), real = NetFinder.power(sound), most = real.max()!
            #expect(zip(plain, real).allSatisfy { abs($0 - $1) <= 1e-4 * most })
        }
    }
    #endif

    @Test func numbersOf16BitsAreRead() {
        for (half, full) in [(0x0000, 0), (0x3C00, 1), (0xC000, -2), (0x7BFF, 65504), (0x0001, 0x1p-24), (0x8400, -0x1p-14), (0x3555, 0.333251953125)] as [(UInt16, Float)] { #expect(VoiceNet.float(half) == full) }
        #expect(VoiceNet.float(0x7C00) == .infinity && VoiceNet.float(0xFE00).isNaN)
    }

    @Test func isQuick() throws {
        let net = try #require(VoiceNet()), sound = Sound.voice(5)
        let ms = (0..<3).map { _ in
            let began = Mono.now
            _ = likelihoods(sound, net)
            return Mono.ms(since: began) / 5
        }.min()!
        // It takes 1 to 2 ms. The rest is room for a busy Mac; more than this would hold up the listening.
        #expect(ms < 40 * slower, "\(ms) ms for a second of sound")
    }

    private func kinds(_ sound: [Float]) -> [VoiceFrame] {
        let finder = NetFinder.make()
        finder.reset()
        return stride(from: 0, through: sound.count - VoiceNet.frame, by: VoiceNet.frame).map { finder.look(at: sound[$0..<$0 + VoiceNet.frame]) }
    }

    @Test func tellsAVoiceFromOtherSounds() {
        #expect(kinds(Sound.voice(3)).filter { $0 != .none }.count > 80)
        #expect(!kinds(Sound.noise(5, level: -30)).contains(.voice))
        #expect(!kinds(Sound.keys(5, level: -15)).contains(.voice))
        #expect(!kinds(Sound.silence(1) + Sound.beep(1, level: -20) + Sound.silence(1)).contains(.voice))
    }

    /// Off by default: the likelihood of each frame of every WAV file in a folder, to compare with the original network.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOICE_COMPARE"] != nil))
    func writesLikelihoods() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["VOICE_COMPARE"]!)
        let net = try #require(VoiceNet())
        var seconds = 0.0, spent = 0.0
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "raw" {
            let samples = try Data(contentsOf: file).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            net.reset()
            let began = Mono.now
            let p = stride(from: 0, through: samples.count - VoiceNet.frame, by: VoiceNet.frame).map { net.probability(samples[$0..<$0 + VoiceNet.frame]) }
            spent += Mono.now - began
            seconds += Double(samples.count) / 16_000
            try p.withUnsafeBytes { Data($0) }.write(to: file.deletingPathExtension().appendingPathExtension("swift"))
        }
        print(String(format: "%.0f s of sound, %.3f ms per second of sound", seconds, spent * 1000 / seconds))
    }
}

/// Off by default: what the ears do with WAV files. `VOICE_LIST` has lines of: name <tab> file <tab> seconds where the voice begins <tab> where it ends.
@Suite struct VoiceMeasure {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOICE_LIST"] != nil), arguments: [true, false])
    func table(isLive: Bool) async throws {
        for line in try String(contentsOfFile: ProcessInfo.processInfo.environment["VOICE_LIST"]!, encoding: .utf8).split(separator: "\n") {
            let part = line.split(separator: "\t").map(String.init), sound = try FileFeed.read(URL(filePath: part[1]))
            let begin = Double(part[2])!, end = Double(part[3])!
            let ears = VirtualEars(ScriptedModel(isLive: isLive))
            await ears.hear(sound)
            // The final words that belong to the person: the first after the voice ended.
            let finals = ears.finals.map(\.at), mine = finals.first { $0 >= end - 0.3 }
            let sent = ears.last.compactMap { place(of: $0.audio, in: sound) }
            let start = ears.starts.min { abs($0 - begin) < abs($1 - begin) }
            print(isLive ? "live" : "once", part[0], "finals", finals.count, "nothing", ears.nothings, "notices", ears.notices.count,
                  "| start off by", start.map { String(format: "%.2f", $0 - begin) } ?? "-",
                  "| final after voice", mine.map { String(format: "%.2f", $0 - end) } ?? "-",
                  "| sent", sent.map { String(format: "%.2f-%.2f", $0.lowerBound, $0.upperBound) }.joined(separator: " "), "voice", String(format: "%.2f-%.2f", begin, end))
        }
    }

    /// Off by default: everything the ears say to longer scenes. `VOICE_SCENES` has lines of: name <tab> file.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOICE_SCENES"] != nil))
    func scenes() async throws {
        for line in try String(contentsOfFile: ProcessInfo.processInfo.environment["VOICE_SCENES"]!, encoding: .utf8).split(separator: "\n") {
            let part = line.split(separator: "\t").map(String.init), ears = VirtualEars(ScriptedModel())
            await ears.hear(try FileFeed.read(URL(filePath: part[1])))
            print("scene", part[0], ears.log.compactMap { event, at in
                switch event {
                case .speechStarted(_, let t): String(format: "[%.1f", t)
                case .final: String(format: "final %.1f]", at)
                case .nothing: String(format: "nothing %.1f]", at)
                case .notice: String(format: "NOTICE %.1f", at)
                default: nil
                }
            }.joined(separator: " "))
        }
    }
}
