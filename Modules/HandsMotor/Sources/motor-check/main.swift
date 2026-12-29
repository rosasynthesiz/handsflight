// Real check: moves the pointer, opens TextEdit and types. Does nothing without --run. Never run by tests.
import CoreGraphics
import Foundation
import HandsCore
import HandsMotor

guard CommandLine.arguments.contains("--run") else {
    print("""
    motor-check --run
    Takes over the pointer and keyboard: opens TextEdit, makes a new document, types a Tamil and emoji line,
    then reports for 10 s whether your own input is noticed.
    Needs Accessibility and Input Monitoring for the terminal.
    """)
    exit(0)
}

final class NoMap: MapSource {
    func snapshot(budgetMs: Int) async throws -> ScreenMap { throw CancellationError() }
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? { nil }
    func press(_ id: Int, in map: ScreenMap) async -> Bool { false }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { false }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool { false }
    func element(at point: CGPoint) async -> UIElement? { nil }
}

Task {
    let motor = MacMotor(map: NoMap(), poster: CGEventPoster(), apps: MacAppControl())
    let watcher = PersonWatcher()
    do { try watcher.start() } catch { print(error.localizedDescription) }
    let events = watcher.events()
    let printer = Task { for await e in events { print("person:", e) } }

    for action: Action in [.openApp("textedit"), .wait(milliseconds: 500), .key("cmd+n"), .wait(milliseconds: 800),
                           .type("hands check: வணக்கம் 👨‍👩‍👧‍👦")] {
        let result = await motor.perform(action, map: nil)
        print(action.kind, result.outcome, result.route, String(format: "%.1f ms", result.ms))
        if !result.isOK { break }
    }
    print("Now use the mouse or keyboard (10 s).")
    try? await Task.sleep(for: .seconds(10))
    printer.cancel()
    watcher.stop()
    exit(0)
}
RunLoop.main.run()
