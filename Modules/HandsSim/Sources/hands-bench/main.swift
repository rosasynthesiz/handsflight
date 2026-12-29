import Foundation
import HandsSim

// HandsSim cannot depend on the loop, which tests against HandsSim. The loop's own
// executable calls BenchCLI.run with its factory; this one lists and draws the tasks.
exit(await BenchCLI.run(Array(CommandLine.arguments.dropFirst()), factory: nil))
