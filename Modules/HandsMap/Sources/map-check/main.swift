import Foundation
import HandsMap

// Reads the real frontmost window, so it does nothing unless asked. Prints counts and timings only.
guard CommandLine.arguments.contains("--run") else {
    print("usage: map-check --run")
    exit(0)
}
let map = AXMap()
do {
    for pass in 1...5 {
        let m = try await map.snapshot(budgetMs: 120)
        print("pass \(pass): \(m.elements.count) controls, complete \(m.complete), \(Int(m.ms)) ms")
    }
} catch {
    print(error.localizedDescription)
    exit(1)
}
