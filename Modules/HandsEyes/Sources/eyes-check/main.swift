import Foundation
import HandsCore
import HandsEyes

// Real screen capture, so it does nothing unless asked. Prints numbers only, never content.
//   swift run eyes-check --run
guard CommandLine.arguments.contains("--run") else {
    print("eyes-check captures the real screen. Pass --run to do it.")
    exit(0)
}

let eyes = DisplayEyes()
do { try await eyes.start() } catch { print("start failed: \(error)"); exit(1) }

let watcher = Task {
    var ages: [Double] = []
    var share = 0.0
    for await f in eyes.frames() {
        ages.append(Mono.ms(since: f.time))
        share = max(share, f.changed)
        if ages.count % 30 == 0 {
            let s = ages.sorted()
            print(String(format: "frames %d  delivery age ms median %.1f p90 %.1f  largest changed share %.2f",
                         s.count, s[s.count / 2], s[s.count * 9 / 10], share))
        }
    }
}
try await Task.sleep(for: .seconds(2))
if let f = eyes.latest() { print(String(format: "image %d x %d", f.image.width, f.image.height)) }
for i in 1...10 {
    let t = Mono.now
    let f = await eyes.settled(after: t, quietMs: 150, timeoutMs: 2000)
    let age = f.map { Mono.ms(since: $0.time) } ?? -1
    print(String(format: "settle %d: took %.1f ms  frame age %.1f ms", i, Mono.ms(since: t), age))
    try await Task.sleep(for: .milliseconds(300))
}
watcher.cancel()
await eyes.stop()
