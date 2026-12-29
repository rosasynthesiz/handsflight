import AppKit
import HandsCore
import HandsEars

/// Names that the person may say now: apps, the title of the window and what its buttons, links, tabs and menus say.
/// They come from the lists that the loop makes anyway. Nothing is read from the screen for them.
final class ScreenNames: Sendable {
    typealias App = (name: String, bundleID: String)
    private static let roles: Set<String> = ["button", "popup", "link", "tab", "menu", "menuitem"]

    let expected: ExpectedWords
    private let gate: any Gate, isCommand: @Sendable (String) -> Bool
    private let queue = DispatchQueue(label: "hands.names", qos: .utility)
    // Touched only on `queue`.
    nonisolated(unsafe) private var seen: [String] = [], running: [String] = [], others: [String] = []
    /// Which texts of the last list are names, so that only new ones have to be looked at.
    nonisolated(unsafe) private var known: [String: Bool] = [:]

    /// Nobody but the recognition of macOS gets names from the screen. For all others the list is not even made.
    static func make(for choice: EarsChoice, gate: any Gate, reflex: any Reflex, apps: @escaping @Sendable () -> (running: [App], others: [App])) -> ScreenNames? {
        choice.kind == .builtIn ? ScreenNames(gate: gate, reflex: reflex, apps: apps) : nil
    }

    /// - Parameter apps: the running ones, and then the others.
    init(gate: any Gate, reflex: any Reflex, apps: @escaping @Sendable () -> (running: [App], others: [App])) {
        self.gate = gate
        isCommand = { Self.isCommand($0, gate, reflex) }
        expected = ExpectedWords(isCommand: isCommand) {
            // A "stop" at the end of a sentence must not wait either.
            if reflex.urgentStop($0, isFinal: true) { return true }
            return switch reflex.match($0, isFinal: true, map: nil) { case .control, .act: true; default: false }
        }
        queue.async { [self] in
            let all = apps(), names = { (list: [App]) in list.filter { gate.mayLook(bundleID: $0.bundleID, windowTitle: $0.name) }.map(\.name).filter(self.isName) }
            running = names(all.running); others = names(all.others)
            tell([])
        }
    }

    /// Returns at once. Of a window that must not be looked at, nothing is used.
    func saw(_ map: ScreenMap) {
        queue.async { [self] in
            let mayLook = gate.mayLook(bundleID: map.bundleID, windowTitle: map.windowTitle)
            let labels = map.elements.filter { Self.roles.contains($0.role) && !$0.secure }.map(\.label)
            let new = mayLook ? map.windowTitle.split(separator: #/\s[-–—|·•]\s|:\s/#).map(String.init) + labels : []
            guard new != seen else { return }
            seen = new
            known = Dictionary(new.map { ($0, known[$0] ?? isName($0)) }) { first, _ in first }
            tell(new.filter { known[$0] == true })
        }
    }

    private func tell(_ names: [String]) {
        var told: Set<String> = []
        expected.set((running + names + others).filter { told.insert($0.lowercased()).inserted })
    }

    /// For tests.
    func waitUntilTold() { queue.sync {} }

    // MARK: what counts as a name

    func isName(_ text: String) -> Bool { Self.isPlain(text) && !isCommand(text) }

    /// A few words with nothing but letters: no number, no address, and nothing that looks like a code.
    static func isPlain(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        return (1...4).contains(words.count) && text.count <= 40 && text.utf8.count > 2 && words.allSatisfy { word in
            let parts = word.split(separator: "-", omittingEmptySubsequences: false), letters = word.filter(\.isLetter)
            return word.count <= 20 && parts.count <= 2 && parts.allSatisfy { $0.first?.isLetter == true } && word.allSatisfy { $0.isLetter || "-'’".contains($0) }
                && zip(word, word.dropFirst()).filter { $0.isLowercase && $1.isUppercase }.count <= 1
                && (letters.count < 6 || letters.contains(where: \.isLowercase) || !letters.contains(where: \.isUppercase))
                && (letters.count < 5 || !letters.allSatisfy(\.isASCII) || letters.contains { "aeiouyAEIOUY".contains($0) })
        }
    }

    /// Something in it stops, answers, or does what the gate asks about, in any language that the rules know. Our own name belongs here too:
    /// with it on the list "Hans's flight is late" was heard as "HandsFlight is late".
    private static func isCommand(_ text: String, _ gate: any Gate, _ reflex: any Reflex) -> Bool {
        guard OurName.joined(text).range(of: OurName.word, options: .caseInsensitive) == nil else { return true }
        let whole = text.lowercased(), words = whole.split { !$0.isLetter && !"'’".contains($0) }.map(String.init)
        return !askedElsewhere.isDisjoint(with: words) || Set([whole] + words).contains { said in
            if reflex.match(said, isFinal: true, map: nil) != .none || reflex.urgentStop(said, isFinal: true) || reflex.closes(said) { return true }
            if reflex.answer(said, to: "Go?") != .other || reflex.address(said) != .unsure { return true }
            // At a checkout "Next" and "Done" are a yes as well.
            let button = UIElement(id: 1, role: "button", label: said, frame: .zero)
            return gate.review(.click(.element(1)), GateContext(goal: "", windowTitle: "Checkout", element: button)) != .allow
        }
    }

    /// What the gate asks about only in some windows, words that make a command larger, and forms of "stop" and "yes" that nobody says to the app but that stand on buttons.
    private static let askedElsewhere: Set<String> = ["all", "apply", "block", "checkout", "commit", "dismiss", "everyone", "everything", "listen", "lock", "report", "shutdown", "sleep",
                                                      "arrêter", "detener", "ferma", "interrompi", "joo", "nyet"]

    /// Without the apps that come with macOS and do not run: they have ordinary names, which are heard well.
    @Sendable static func macApps() -> (running: [App], others: [App]) {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map { ($0.localizedName ?? "", $0.bundleIdentifier ?? "") }
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(filePath: "/Applications"), includingPropertiesForKeys: nil)) ?? []
        let others = files.filter { $0.pathExtension == "app" }.map { ($0.deletingPathExtension().lastPathComponent, Bundle(url: $0)?.bundleIdentifier ?? "") }
        return (running, others.sorted { $0.0 < $1.0 })
    }
}

/// The map as the loop uses it. Each list that it makes is also shown to `seen`.
final class SeenMap: MapSource {
    private let map: any MapSource, seen: @Sendable (ScreenMap) -> Void
    init(_ map: any MapSource, _ seen: @escaping @Sendable (ScreenMap) -> Void) { self.map = map; self.seen = seen }

    func snapshot(budgetMs: Int) async throws -> ScreenMap {
        let made = try await map.snapshot(budgetMs: budgetMs)
        seen(made)
        return made
    }
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? { await self.map.refresh(id, in: map) }
    func press(_ id: Int, in map: ScreenMap) async -> Bool { await self.map.press(id, in: map) }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { await self.map.focus(id, in: map) }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool { await self.map.setValue(id, text, in: map) }
    func element(at point: CGPoint) async -> UIElement? { await map.element(at: point) }
    func front() async -> Front? { await map.front() }
}
