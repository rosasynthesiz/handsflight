import Foundation
import HandsBrain
import HandsCore
import HandsEars
import HandsJoin
import HandsLoop
import HandsRules
import HandsSim

// Runs the scored tasks on the pretend Mac with the real loop, reflex and gate.
// Add `--brain <name>` to use a brain from the settings. Only local brains are allowed here, so a test run can never cost money.
var args = Array(CommandLine.arguments.dropFirst())
var real: ProviderConfig?
let showsEvents = args.contains("--events")
if let i = args.firstIndex(of: "--brain"), i + 1 < args.count {
    let config = (try? HandsConfig.load()) ?? .starter
    guard let b = (config.brains + HandsConfig.starter.brains).first(where: { $0.name == args[i + 1] }), b.baseURL.hasPrefix("http://127.0.0.1") else {
        print("Unknown or paid brain."); exit(2)
    }
    real = b; args.removeSubrange(i...(i + 1))
}
let provider = real
let spend = SpendGuard(file: FileManager.default.temporaryDirectory.appending(path: "hands-sim-spend.json"))
let apps = ["Safari", "Mail", "Notes", "Calendar", "Music", "Finder", "Google Chrome", "System Settings", "Messages", "Photos", "Terminal", "TextEdit"]

// `--events` prints what the ears and the loop say, for made-up speech only.
let showEvents = args.contains("--events")
args.removeAll { $0 == "--events" }

// `--late`: every request comes long after the last one, when talk in the room has to be told from a request.
let isLate = args.contains("--late")
args.removeAll { $0 == "--late" }

// `--voice` speaks every request as real audio (macOS voices written to a file, nothing is played) into the real ears.
var voice: FileVoice?
if let i = args.firstIndex(of: "--voice") {
    args.remove(at: i)
    guard !args.contains("--parallel") else { print("--voice runs one task at a time."); exit(2) }
    do { voice = try await FileVoice.start() } catch { print("ears did not start: \(error)"); exit(1) }
}
let mouth = voice

// `--voice --hear "text"`...: what the ears make of made-up speech, and what the reflex does with it. Never for a person's recordings.
if let mouth, args.contains("--hear") {
    setvbuf(stdout, nil, _IOLBF, 0)
    let reflex = CommandReflex(apps: apps)
    for text in args where text != "--hear" {
        let events = mouth.events()
        let watch = Task {
            for await e in events {
                switch e {
                case .partial(let h): print(String(format: "   +%4.0f ms  %@  %@", (h.time - h.speechEnd) * 1000, h.text, "\(reflex.match(h.text, isFinal: false, map: nil))"))
                case .final(let h): print(String(format: " = +%4.0f ms  %@  %@", (h.time - h.speechEnd) * 1000, h.text, "\(reflex.match(h.text, isFinal: true, map: nil))")); return
                case .nothing: print(" = nothing"); return
                default: continue
                }
            }
        }
        print("\"\(text)\"")
        if await mouth.say(text) == nil { print(" = not noticed") }
        watch.cancel(); await watch.value
    }
    await mouth.close(); exit(0)
}

let code = await BenchCLI.run(args) { p in
    var brain: any Brain = provider.map { ChatBrain(config: $0, spend: spend) } ?? p.brain
    if showsEvents { brain = TalkingBrain(brain) }
    if let mouth { p.ears.voice = { await mouth.say($0.text) } }
    let parts = Parts(eyes: p.screen, map: p.map, motor: p.motor, person: p.input, ears: mouth ?? p.ears, brain: brain,
                      reflex: CommandReflex(apps: apps), gate: SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight"))
    var cfg = LoopConfig()
    if isLate { cfg.attentionSeconds = 0; cfg.correctionSeconds = 0 }
    let loop = HandsLoop(parts: parts, config: cfg)
    if showEvents {
        let t0 = Mono.now, heard = (mouth ?? p.ears as any Ears).events(), seen = loop.snapshots()
        func line(_ s: String) { print(String(format: "%6.0f  %@", Mono.ms(since: t0), s)) }
        Task { for await e in heard { if case .level = e { continue }; line("ear  \(e)") } }
        Task {
            var last = ""
            for await s in seen {
                let now = "\(s.phase) steps=\(s.steps) caption=\"\(s.caption)\" problem=\(s.problem ?? "-")"
                if now != last { last = now; line("loop \(now)") }
            }
        }
    }
    return loop
}
await mouth?.close()
exit(code)
