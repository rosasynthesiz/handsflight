import AppKit
import HandsCore
import HandsJoin
import HandsUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = SettingsStore()
    private let hotKeys = HotKeyCenter()
    private let marker = MarkerWindow()
    private let ring = RingWindow()
    private let permissions = SystemPermissions()
    private lazy var pill = PillModel(session: makeSession())
    private lazy var pillWindow = PillWindow(model: pill, store: store)
    private lazy var typeWindow = TypeWindow { [weak self] in self?.keeper.submit($0, byHand: $1) }
    private lazy var status = StatusItem(model: pill, store: store) { [weak self] in self?.menu($0) }
    private lazy var setup = SetupModel(store: store, probe: permissions, lister: LiveModels(), keys: OwnKeys(), ears: LiveEars(), fetcher: OllamaPull(),
                                         programs: MacPrograms(), jobs: JobFile(file: MacSession.jobs), notice: Self.notice, taken: HotKeyCenter.usedByMacOS)
    private lazy var setupWindow = SetupWindow(model: setup, pill: pill, listen: { [weak self] in self?.keeper.listen() },
                                               type: { [weak self] in self?.type() },
                                               closed: { [weak self] in self?.setup.leave(); self?.keeper.settingsMayHaveChanged(); self?.setUp() })
    private lazy var keeper = SessionKeeper(pill: pill, store: store, probe: permissions, make: { makeSession() })

    func applicationDidFinishLaunching(_ n: Notification) {
        Task {
            await OtherCopy.giveWay()
            begin()
        }
    }

    private func begin() {
        NSApp.mainMenu = Self.editMenu()
        try? Trace.shared.open(Self.log)
        Trace.shared.mark("app.start", tag: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        pill.changed = { [weak self] in self?.follow() }
        pill.landed = { [weak self] in self?.marker.show(at: $0) }
        pill.listen = { [weak self] in self?.keeper.listen() }
        pill.silence = { [weak self] in self?.keeper.silence() }
        pill.type = { [weak self] in self?.type() }
        pill.fix = { [weak self] in self?.openSetup(self?.setup.page(for: $0)) }
        pill.reword = { [weak self] in $0 == modelNotFound ? self?.setup.notHereWords ?? $0 : $0 }
        setup.keysChanged = { [weak self] in self?.setHotKeys() }
        setup.finished = { [weak self] in self?.setupWindow.close() }
        setHotKeys()
        setUp()
        follow()
        watchForAbsence()
        setup.resumeDownload()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier else { return }
            Task { @MainActor in await self?.setup.opened(id) }
        }
        OtherCopy.whenAskedToShow { [weak self] in self?.openSetup() }
        guard store.value.setupDone else { return openSetup() }
        Task {
            if await !setup.ears.canWork() {
                openSetup(.ears, why: "Choose how HandsFlight should hear you, then it is ready again.")
            } else if store.value.listening {
                keeper.listen()
            } else {
                // The first words are then heard at once.
                earsEngine(store.value.ears, dailyUSD: nil)?.getReady()
            }
        }
    }

    /// Nobody is there while the display sleeps, the screen is locked or another person uses the Mac.
    private func watchForAbsence() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (SessionKeeper) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self.keeper) } }
            }
        }
        let mac = NSWorkspace.shared.notificationCenter, all = DistributedNotificationCenter.default()
        on(mac, NSWorkspace.screensDidSleepNotification) { $0.leave(.asleep) }
        on(mac, NSWorkspace.screensDidWakeNotification) { $0.comeBack(.asleep) }
        on(mac, NSWorkspace.sessionDidResignActiveNotification) { $0.leave(.switched) }
        on(mac, NSWorkspace.sessionDidBecomeActiveNotification) { $0.comeBack(.switched) }
        // macOS has no public name for these two.
        on(all, .init("com.apple.screenIsLocked")) { $0.leave(.locked) }
        on(all, .init("com.apple.screenIsUnlocked")) { $0.comeBack(.locked) }
    }

    private static let notice = Bundle.main.url(forResource: "NOTICE", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    private func openSetup(_ page: SetupStep? = nil, why: String? = nil) {
        setup.open(page, why: why)
        setupWindow.show()
    }

    /// A question that nobody can answer aloud gets the keyboard; otherwise the typing field opens.
    private func type() {
        if pill.desk.question != nil, pill.snapshot.deaf, pill.focused == nil { pillWindow.takeKeys() }
        else if typeWindow.isOpen || keeper.mayType() { typeWindow.toggle(above: pillWindow) }
    }

    /// Where other apps keep theirs, so Console shows it too.
    private static let log = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Logs/HandsFlight/HandsFlight.log")

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSetup()
        return false
    }

    /// The hands let go before the app ends, but a stuck session cannot keep it open.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        let session = pill.session
        session.stopNow()
        Task {
            let ending = Task.detached { await session.shutdown() }
            let limit = Task { try await Task.sleep(for: .seconds(2)); app.reply(toApplicationShouldTerminate: true) }
            await ending.value
            limit.cancel()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Without this line a normal end looks like a crash in the log.
    func applicationWillTerminate(_ n: Notification) { Trace.shared.mark("app.quit") }

    // MARK: following the session

    /// From then on the small pill is always there, so one click starts the listening.
    private func setUp() {
        pill.ready = store.value.setupDone
        pill.typesOnly = store.value.ears.kind == .off
    }

    private func follow() {
        pillWindow.sync()
        ring.follow(pill.state)
        status.sync()
        keeper.follow()
        let asking = pill.desk.question != nil
        if asking, !hotKeys.has(.no) {
            hotKeys.set(.no, keyCode: 53, modifiers: 0) { [weak self] in self?.pill.key(53) }
        } else if !asking {
            hotKeys.clear(.no)
        }
        announce()
    }

    private var announcer = Announcer()
    private func announce() {
        guard let words = announcer.next(pill.state, keys: pill.snapshot.deaf ? store.value.typeKey.text : nil) else { return }
        NSAccessibility.post(element: NSApp!, notification: .announcementRequested,
                             userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: what the person does

    private func menu(_ i: MenuState.Item) {
        switch i {
        case .listen: keeper.listen()
        case .silence: keeper.silence()
        case .pause: pill.session.pause()
        case .resume: pill.resume()
        case .stop: pill.stop()
        case .remember: pill.remember()
        case .type: type()
        case .jobs:
            setup.openJobs()
            setupWindow.show()
        case .ears: openSetup(.ears)
        case .model: openSetup(.model)
        case .setup:
            if setup.quick { setup.leave() }
            openSetup()
        case .quit: NSApp.terminate(nil)
        }
    }

    private func setHotKeys() {
        guard setup.recording == nil else { [.type, .stop, .listen].forEach(hotKeys.clear); return }
        let s = store.value
        hotKeys.set(.type, keyCode: UInt32(s.typeKey.keyCode), modifiers: s.typeKey.carbonModifiers) { [weak self] in self?.type() }
        hotKeys.set(.stop, keyCode: UInt32(s.stopKey.keyCode), modifiers: s.stopKey.carbonModifiers) { [weak self] in self?.pill.stop() }
        hotKeys.set(.listen, keyCode: UInt32(s.listenKey.keyCode), modifiers: s.listenKey.carbonModifiers) { [weak self] in
            guard let self, store.value.setupDone else { return }
            if pill.typesOnly { return type() }
            let s = pill.snapshot
            if !s.opening, [.off, .failed].contains(s.phase) || s.deaf { keeper.listen() } else { keeper.silence() }
        }
    }

    /// Without this menu, copy and paste do not work in the text fields of a menu bar app.
    private static func editMenu() -> NSMenu {
        let bar = NSMenu(), edit = NSMenu(title: "Edit")
        for (name, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
                                    ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
            edit.addItem(withTitle: name, action: Selector((action)), keyEquivalent: key)
        }
        for menu in [NSMenu(title: "HandsFlight"), edit] {
            let i = NSMenuItem()
            i.submenu = menu
            bar.addItem(i)
        }
        return bar
    }
}
