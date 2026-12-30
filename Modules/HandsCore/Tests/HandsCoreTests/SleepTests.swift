import Foundation
import Testing
@testable import HandsCore

extension OneByOne {
    /// On Windows, Swift's own sleep comes back up to a second too late about once a second when others sleep too.
    @Test func aSleepIsNeverMuchTooLong() async throws {
        FineTimer.start()
        let others = (0..<40).map { k in Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2 + k % 7)) } } }
        defer { others.forEach { $0.cancel() } }
        let end = Mono.now + 4
        var last = Mono.now, worst = 0.0
        while last < end {
            try await Task.sleep(for: .milliseconds(2))
            let now = Mono.now
            #expect(now - last >= 0.002)
            worst = max(worst, now - last); last = now
        }
        // ROOM=3 is for a slow, shared computer.
        #expect(worst < 0.25 * (Double(ProcessInfo.processInfo.environment["ROOM"] ?? "") ?? 1))
    }
}

@Test func aSleepEndsWhenItsTaskIsCancelled() async {
    let began = Mono.now, long = Task { try await Task.sleep(for: .seconds(20)) }
    let before = Task { while !Task.isCancelled { await Task.yield() }; try await Task.sleep(for: .seconds(20)) }
    try? await Task.sleep(for: .milliseconds(30))
    long.cancel(); before.cancel()
    await #expect(throws: CancellationError.self) { try await long.value }
    await #expect(throws: CancellationError.self) { try await before.value }
    #expect(Mono.now - began < 5)
}
