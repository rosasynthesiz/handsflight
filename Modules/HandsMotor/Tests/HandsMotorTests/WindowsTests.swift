import Foundation
import HandsCore
import Testing
@testable import HandsMotor

private func codes(_ combo: String, _ rig: Rig = Rig(.windows)) async -> [UInt16] {
    #expect(await rig.motor.perform(.key(combo), map: nil).isOK, "\(combo)")
    #expect(rig.poster.nothingHeld)
    return rig.poster.events.compactMap { if case .key(let code, true) = $0.kind { code } else { nil } }
}

/// "cmd" is our own name for the main key, which is Ctrl on Windows. Ctrl+Tab keeps its name.
@Test func shortcutsPressTheKeysOfWindows() async {
    let layout: [Character: KeyStroke] = ["s": .init(code: 0x53), "r": .init(code: 0x52), "?": .init(code: 0xBF, shift: true), "+": .init(code: 0xBB)]
    for (combo, expected) in [("cmd+s", [0x11, 0x53]), ("cmd+shift+s", [0x11, 0x10, 0x53]), ("ctrl+tab", [0x11, 0x09]), ("alt+f4", [0x12, 0x73]), ("option+f4", [0x12, 0x73]),
                              ("win+r", [0x5B, 0x52]), ("win", [0x5B]), ("cmd+?", [0x11, 0x10, 0xBF]), ("cmd+plus", [0x11, 0xBB]), ("cmd+ctrl+s", [0x11, 0x53]),
                              ("delete", [0x2E]), ("backspace", [0x08]), ("return", [0x0D]), ("esc", [0x1B]), ("f12", [0x7B]), ("shift+left", [0x10, 0x25])] as [(String, [UInt16])] {
        let rig = Rig(.windows)
        rig.poster.layout = layout
        #expect(await codes(combo, rig) == expected, "\(combo)")
    }
    #expect(KeyCombo.parse("fn+f1", .windows) == nil && KeyCombo.parse("win") == nil, "each system has its own keys")
}

@Test func selectAndPasteWorkWithoutAReadableLayoutOnWindows() async {
    let rig = Rig(.windows)
    rig.poster.layout = [:]
    #expect(await rig.motor.perform(.fill(.point(.zero), String(repeating: "x", count: 300)), map: nil).isOK)
    let keys = rig.poster.events.compactMap { if case .key(let code, true) = $0.kind { code } else { nil } }
    #expect(keys == [0x11, 0x41, 0x11, 0x56])
    let empty = Rig(.windows)
    #expect(await empty.motor.perform(.fill(.point(.zero), ""), map: nil).isOK)
    #expect(empty.poster.events.contains { $0.kind == .key(code: 0x08, down: true) })
}

@Test func nothingIsPressedWhereTheSystemForbidsIt() async {
    let rig = Rig()
    rig.poster.refusal = "This program runs as administrator."
    for action: Action in [.click(.point(.zero)), .hover(.point(.zero)), .drag(from: .point(.zero), to: .point(.zero)), .scroll(.down, amount: 1, at: nil), .key("cmd+s")] {
        #expect(await rig.motor.perform(action, map: nil).outcome == .failed("This program runs as administrator."), "\(action)")
    }
    #expect(rig.poster.events.isEmpty)
}

/// The old content of the clipboard is somebody's own. It must never be pasted in place of our text.
@Test func aCopyThatDidNotArriveIsNotPasted() async {
    let rig = Rig()
    let before = rig.board.content
    rig.board.arrives = false
    #expect(await rig.motor.perform(.type(String(repeating: "x", count: 300)), map: nil).outcome == .failed("could not use the clipboard"))
    #expect(rig.poster.events.isEmpty && rig.board.content == before)
}

/// The other side stops by itself and tells us. A resume that was on its way carries the old number.
@Test func aStopIsCountedOnlyWhenItIsKnown() async {
    let rig = Rig()
    rig.motor.resume()
    rig.motor.halt(); rig.motor.countStop()
    rig.motor.resume()
    #expect(rig.log.all == ["resumed 0", "halted", "resumed 1"])
    // Resumed between the two steps, by somebody who knew.
    rig.motor.halt(); rig.motor.resume(); rig.motor.countStop()
    #expect(rig.log.all.suffix(3) == ["halted", "resumed 1", "resumed 2"])
}
