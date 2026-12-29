import AppKit
import HandsUI

/// The menu bar item. Its picture shows the state; its menu is built when it opens.
@MainActor final class StatusItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: PillModel
    private let store: SettingsStore
    private let act: (MenuState.Item) -> Void
    private var shown: PillMode?

    init(model: PillModel, store: SettingsStore, act: @escaping (MenuState.Item) -> Void) {
        self.model = model; self.store = store; self.act = act
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        sync()
    }

    func sync() {
        guard shown != model.state.mode else { return }
        shown = model.state.mode
        item.button?.image = MenuIcon.image(model.state.mode)
        item.button?.setAccessibilityLabel("HandsFlight: " + MenuState(model.snapshot, typesOnly: model.typesOnly).title)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let state = MenuState(model.snapshot, typesOnly: model.typesOnly), keys = store.value
        menu.removeAllItems()
        let title = NSMenuItem(title: state.title, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        for i in state.items {
            if i == .type || i == .quit { menu.addItem(.separator()) }
            if i == .model || i == .ears || i == .jobs, !keys.setupDone { continue }
            let title = i == .model ? "Model: \(keys.brain.shortModel)…" : i == .ears ? "Ears: \(keys.ears.shortName)…" : Self.words(i)
            let line = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            line.target = self
            line.representedObject = i.rawValue
            if let k = i == .type ? keys.typeKey : i == .stop ? keys.stopKey : i == .listen || i == .silence ? keys.listenKey : nil { line.badge = NSMenuItemBadge(string: k.symbols) }
            menu.addItem(line)
        }
    }

    private static func words(_ i: MenuState.Item) -> String {
        switch i {
        case .listen: "Start listening"
        case .silence: "Stop listening"
        case .pause: "Pause"
        case .resume: "Resume"
        case .stop: "Stop this task"
        case .remember: "Remember the last task"
        case .jobs: "Remembered tasks…"
        case .type: "Type a request…"
        case .ears: "Ears…"
        case .model: "Model…"
        case .setup: "Setup…"
        case .quit: "Quit HandsFlight"
        }
    }

    @objc private func pick(_ line: NSMenuItem) {
        if let i = (line.representedObject as? String).flatMap(MenuState.Item.init) { act(i) }
    }
}
