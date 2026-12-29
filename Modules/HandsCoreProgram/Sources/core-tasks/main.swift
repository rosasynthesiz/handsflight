import Foundation
import HandsCore
import HandsSim
import PretendShell

// The practice tasks through the real program and its pipes. The options are those of hands-bench, --looks: how often a second the shell looks
// at the screen, --live: with a model that watches, --log: what the pill showed and the core wrote down, and --measure: only the times of the pipe.
var args = Array(CommandLine.arguments.dropFirst())
var options = PretendShell.Options()
if let i = args.firstIndex(of: "--looks"), i + 1 < args.count { options.looksPerSecond = Double(args[i + 1]) ?? 15; args.removeSubrange(i...(i + 1)) }
if let i = args.firstIndex(of: "--live") { options.live = true; args.remove(at: i) }
if let i = args.firstIndex(of: "--log") { options.talks = true; args.remove(at: i) }
FineTimer.start()
if args.contains("--measure") { try await Measure.run(); exit(0) }
exit(await BenchCLI.run(args) { [options] in try PretendShell($0, options: options) })
