#if canImport(AppKit)
import Foundation
import HandsCore
import Testing
@testable import HandsMotor

@Test func saysSoWhenMacOSDoesNotLetUsPress() {
    let map = FakeMap(), poster = FakePoster(), apps = FakeApps()
    let motor = MacMotor(map: map, poster: poster, apps: apps, isAllowed: { false })
    #expect(throws: MacMotor.NotAllowed.self) { try motor.check() }
    #expect(MacMotor.NotAllowed().localizedDescription == "Accessibility is not allowed yet. Open Setup from the menu bar.")
    #expect(PersonWatcherError.noPermission.localizedDescription == "Input Monitoring is not allowed yet. Open Setup from the menu bar.")
    #expect(throws: Never.self) { try MacMotor(map: map, poster: poster, apps: apps, isAllowed: { true }).check() }
}
#endif
