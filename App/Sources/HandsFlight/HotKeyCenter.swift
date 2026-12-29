import Carbon.HIToolbox
import HandsUI

/// Global shortcuts through Carbon, which needs no permission and keeps the key from reaching the app in front.
@MainActor final class HotKeyCenter {
    enum Slot: UInt32 { case type = 1, stop, no, listen }

    private var active: [UInt32: (ref: EventHotKeyRef, act: () -> Void)] = [:]
    private static let mark: OSType = 0x5248_4E44 // "RHND"

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            let got = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard got == noErr, let me else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(me).takeUnretainedValue()
            // Carbon delivers these on the main thread.
            return MainActor.assumeIsolated {
                guard id.signature == HotKeyCenter.mark, let hit = center.active[id.id] else { return OSStatus(eventNotHandledErr) }
                hit.act()
                return noErr
            }
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    func set(_ slot: Slot, keyCode: UInt32, modifiers: UInt32, act: @escaping () -> Void) {
        clear(slot)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.mark, id: slot.rawValue), GetApplicationEventTarget(), 0, &ref)
        if let ref { active[slot.rawValue] = (ref, act) }
    }

    func has(_ slot: Slot) -> Bool { active[slot.rawValue] != nil }

    func clear(_ slot: Slot) {
        if let old = active.removeValue(forKey: slot.rawValue) { UnregisterEventHotKey(old.ref) }
    }

    /// True when macOS uses the same shortcut itself, for example ⌃⌥Space for switching the keyboard language.
    static func usedByMacOS(_ k: HotKey) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return all.contains { h in
            (h[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && (h[kHISymbolicHotKeyCode as String] as? Int) == Int(k.keyCode)
                && (h[kHISymbolicHotKeyModifiers as String] as? Int) == Int(k.carbonModifiers)
        }
    }
}
