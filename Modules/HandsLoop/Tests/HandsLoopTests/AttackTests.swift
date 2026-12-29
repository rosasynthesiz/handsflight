import Foundation
import HandsCore
@testable import HandsLoop
import Testing

/// On Windows many keys open a menu: F10, Alt with a letter, the menu of the window and the one of a right click. The next letter picks from it, so the gate has to know.
@Test(arguments: ["f10", "shift+f10", "alt+space", "alt+f", "alt+h"]) func lettersAfterAMenuKeyAreNoText(_ opener: String) async {
    await OS.$here.withValue(.windows) {
        let r = await Rig(FakeBrain([[.action(.key(opener))], [.action(.key("p"))], [.action(.type("p"))], [.action(.done("ok"))]]))
        r.ears.say("write a p")
        #expect(await r.until { r.gate.seen.value.contains { $0.action == .type("p") } })
        let after = r.gate.seen.value.filter { $0.action == .key("p") || $0.action == .type("p") }
        #expect(!after.isEmpty && after.allSatisfy { $0.context.focused?.role == "menuitem" }, "\(opener)")
        await r.loop.shutdown()
    }
}

/// Alt+D goes to the address bar, and Esc ends a menu.
@Test func otherKeysOpenNoMenu() async {
    for keys in [["alt+d"], ["f10", "esc"], ["alt+f", "esc"], ["alt+left"], ["alt+tab"], ["f2"]] {
        await OS.$here.withValue(.windows) {
            let r = await Rig(FakeBrain(keys.map { [.action(.key($0))] } + [[.action(.type("p"))], [.action(.done("ok"))]]))
            r.ears.say("shut nothing, write a p")
            #expect(await r.until { r.gate.seen.value.contains { $0.action == .type("p") } })
            #expect(r.gate.seen.value.last { $0.action == .type("p") }?.context.focused?.role != "menuitem", "\(keys)")
            await r.loop.shutdown()
        }
    }
}
