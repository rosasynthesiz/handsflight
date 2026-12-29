import AppKit
import HandsBrain
import HandsCore
import HandsEars
import HandsEyes
import HandsLoop
import HandsMap
import HandsMotor
import HandsRules

public enum MacSession {
    /// The remembered tasks. The window with the list may have a store of its own for the same file.
    public static let jobs = HandsConfig.folder.appending(path: "jobs.json")
}

/// The real thing: this Mac's screen, controls, mouse and keyboard.
/// - Parameter ears: how the person's voice becomes words.
/// - Parameter ownShortcuts: the shortcuts of this app, which only the person may press. Asked each time, from any thread.
/// - Parameter stepAside: makes the app's own floating buttons at these points let the pointer through, and says whether there were any. See `CGEventPoster`.
/// - Parameter usdPerDay: the person's daily limit, needed for paid speech when the brain itself costs nothing.
public func makeMacSession(_ provider: ProviderConfig, options config: HandsConfig, ears choice: EarsChoice, usdPerDay: Double? = nil,
                           bundleID: String = "io.github.handsflight.HandsFlight", ownShortcuts: @escaping @Sendable () -> [String],
                           stepAside: @escaping @MainActor @Sendable ([CGPoint]) -> Bool = { _ in false }, comeBack: @escaping @MainActor @Sendable () -> Void = {}) -> any SessionControl {
    let gate = SafetyGate(ownBundleID: bundleID, privateApps: config.privateApps, ownShortcuts: ownShortcuts)
    let map = AXMap()
    let chat = ChatBrain(config: provider, spend: sharedSpend)
    let reflex = CommandReflex(apps: MacAppControl.installedNames())
    var hearing = LocalEars.Config()
    hearing.standsAlone = { reflex.standsAlone($0) }
    let names = ScreenNames.make(for: choice, gate: gate, reflex: reflex, apps: ScreenNames.macApps)
    hearing.expected = names?.expected
    let ears: Ears = earsEngine(choice, dailyUSD: provider.dailyLimitUSD ?? usdPerDay ?? speechDailyUSD).map { LocalEars(engine: $0, config: hearing) } ?? NoEars()
    let eyes = DisplayEyes(maxSide: max(provider.pictureMaxSide, [nil, .steps].contains(provider.live?.way) ? 640 : LiveBrain.side), excluding: [bundleID]) { gate.mayLook(bundleID: $0, windowTitle: $1) }
    let live = provider.live.map { LiveBrain(chat, $0, eyes: eyes) }
    var parts = Parts(eyes: eyes,
                      map: names.map { names in SeenMap(map) { names.saw($0) } } ?? map, motor: MacMotor(map: map, poster: CGEventPoster(stepAside: stepAside, comeBack: comeBack), apps: MacAppControl()), person: PersonWatcher(), ears: ears,
                      brain: live ?? chat, reflex: reflex, gate: gate)
    parts.newTask = { chat.beginTask() }
    parts.watching = live?.watching()
    parts.spent = { try? sharedSpend.today().usd }
    parts.jobs = JobFile(file: MacSession.jobs)
    var loop = LoopConfig()
    loop.headStart = config.headStart
    loop.brainIsHere = provider.isOnThisMac
    loop.confirmSeconds = config.confirmSeconds
    loop.harmlessCopy = { count, typed in
        let board = NSPasteboard.general
        return Copied.isHarmless(count: count, typed: typed, mayRead: board.accessBehavior == .alwaysAllow,
                                 changeCount: { board.changeCount }, text: { board.string(forType: .string) })
    }
    if let limit = provider.taskLimitUSD { loop.maxUSD = limit }
    return HandsLoop(parts: parts, config: loop)
}
