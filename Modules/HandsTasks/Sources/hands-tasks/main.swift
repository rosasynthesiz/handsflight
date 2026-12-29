import Foundation
import HandsBrain
import HandsCore
import HandsLoop
import HandsRules
import HandsSim

// The practice tasks with the real loop, rules and gate, and nothing that needs a Mac.
var args = Array(CommandLine.arguments.dropFirst())
let isLate = args.contains("--late")
// With the rules and shortcuts of Windows, on any computer.
let os: OS = args.contains("--windows") ? .windows : args.contains("--mac") ? .mac : .here
args.removeAll { ["--late", "--windows", "--mac"].contains($0) }
let apps = ["Safari", "Mail", "Notes", "Calendar", "Music", "Finder", "Google Chrome", "System Settings", "Messages", "Photos", "Terminal", "TextEdit"]

let jobs = FileManager.default.temporaryDirectory.appendingPathComponent("hands-tasks-" + UUID().uuidString)
let code = await OS.$here.withValue(os) { await BenchCLI.run(args) { p in
    var c = LoopConfig()
    if isLate { c.attentionSeconds = 0; c.correctionSeconds = 0 }
    var parts = Parts(eyes: p.screen, map: p.map, motor: p.motor, person: p.input, ears: p.ears, brain: p.brain,
                      reflex: CommandReflex(apps: apps), gate: SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight"))
    parts.jobs = JobFile(file: jobs.appendingPathComponent(UUID().uuidString + ".json"))
    return HandsLoop(parts: parts, config: c)
} }
try? FileManager.default.removeItem(at: jobs)
exit(code)
