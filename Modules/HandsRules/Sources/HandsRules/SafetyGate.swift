#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Decides from the live control and where it sits. What a model claims is never read.
/// The person's own words count for closing a window, a site or a search they named, text and files for a web page, and work in Blender.
public struct SafetyGate: Gate {
    /// A longer command is refused: even with its middle left out, nobody could check it.
    private static let longestCommand = 600

    private let ownBundleID: String
    private let privateApps: [String]
    private let ownShortcuts: @Sendable () -> [String]

    /// - Parameters:
    ///   - ownBundleID: our app, whose confirm card only the person may press.
    ///   - privateApps: extra bundle IDs, or words in a window title, that are never looked at.
    ///   - ownShortcuts: the keys that drive our app from anywhere, written like "control+option+space". Asked every time, because the person can change them.
    public init(ownBundleID: String, privateApps: [String] = [],
                ownShortcuts: @escaping @Sendable () -> [String] = { ["control+option+space", "control+option+l", "control+option+."] }) {
        self.ownBundleID = ownBundleID
        self.ownShortcuts = ownShortcuts
        self.privateApps = privateApps.filter { !$0.isEmpty }.map { $0.lowercased() }
    }

    public func mayLook(bundleID: String, windowTitle: String) -> Bool {
        let s = Surface(bundleID: bundleID, appName: "", windowTitle: windowTitle)
        if s.isPasswordManager || s.isSecurityDialog || s.isBank || s.isPrivateWindow { return false }
        let title = windowTitle.lowercased(), bundle = Surface.program(bundleID)
        return !privateApps.contains { bundle == $0 || title.contains($0) }
    }

    public func review(_ action: Action, _ shown: GateContext) -> GateDecision {
        // Whatever lies under its first point goes along to its last one, as with a drag.
        switch action {
        case .draw, .trace: if let (from, to) = action.pull { return review(.drag(from: from, to: to), shown) }
        default: break
        }
        // Where one click opens a file, it is judged as two are.
        if case .click(let target, .left, let count) = action, count < 2, shown.element?.oneClick == true { return review(.click(target, button: .left, count: 2), shown) }
        var context = shown
        if OS.here == .windows { context.element = shown.element?.byRealName; context.focused = shown.focused?.byRealName }
        let decision = judge(action, context)
        if let question = Self.pastingInBlender(action, context) {
            if case .block = decision { return decision }
            return .confirm(question: question)
        }
        guard decision == .allow, let n = context.replaces, n > 0 else { return decision }
        let app = Question.clean(context.appName), window = Question.clean(context.windowTitle)
        return .confirm(question: "Replace the text that is already in \(window.isEmpty ? app : "\"\(window)\" (\(app))")?")
    }

    /// The menus of Blender's console and text editor hold Paste, and nobody can see which menu is open.
    private static func pastingInBlender(_ action: Action, _ context: GateContext) -> String? {
        guard context.bundleID.lowercased() == BlenderCode.bundleID, Closing.by(action, on: context.element) == nil else { return nil }
        let app = Question.clean(context.appName)
        if BlenderCode.Typed.couldPaste(action, after: context.typed ?? "") {
            let what = switch action {
            case .key(let combo): "Press \(Question.clean(KeyCombo(combo).text)) in \(app)?"
            case .type(let text), .fill(_, let text): BlenderCode.read(text) == nil ? "Type \"\(Question.exact(text))\" in \(app)?" : "Run code in \(app)?"
            case .drag: "Drag in \(app)?"
            default: "Click in \(app)?"
            }
            return what + " Something was copied, and \(app) could run it."
        }
        switch action {
        case .click(_, .left, _) where Risk.words(context.element?.label ?? "").contains("paste"): return "Paste into \(app)? It could run there."
        // A picture or a model comes from the Finder.
        case .drag: return context.draggedFrom.map { ![BlenderCode.bundleID, "com.apple.finder", "explorer.exe", "explorer.exe#desktop"].contains($0.lowercased()) } == true ? "Drag this into \(app)? It could run there." : nil
        default: return nil
        }
    }

    /// Where typed text or a key could start a program.
    private enum Place { case terminal, code, launcher, other }

    private static func place(_ surface: Surface, _ target: UIElement?) -> Place {
        let label = target?.label ?? "", words = Text.words(Text.clean(label))
        if surface.isTerminal || Surface.isTerminalPane(label, alone: surface.isEditor) { return .terminal }
        if surface.isLauncher || words.first == "spotlight" { return .launcher }
        if surface.isRemote || surface.isConsole { return .code }
        if surface.isExplorerDialog { return .launcher }
        if isSearch(words) { return .other }
        return surface.isScriptApp || (words.contains("console") && (surface.isBrowser || surface.isEditor || target?.role == "field" || target?.multiline == true)) ? .code : .other
    }

    /// The rules for the action itself, whose question says most, and then the ones for the clicks that it stands for.
    private func judge(_ action: Action, _ context: GateContext) -> GateDecision {
        let own = judgeAlone(action, context)
        if case .block = own { return own }
        let surface = Surface(bundleID: context.bundleID, appName: context.appName, windowTitle: context.windowTitle, host: context.pageHost)
        for (same, there) in Self.pressed(by: action, context, surface) {
            let d = judge(same, there)
            if case .block = d { return d }
            if own == .allow, d != .allow { return d }
        }
        return own
    }

    private func judgeAlone(_ action: Action, _ context: GateContext) -> GateDecision {
        let surface = Surface(bundleID: context.bundleID, appName: context.appName, windowTitle: context.windowTitle, host: context.pageHost)
        let app = Question.clean(context.appName)
        switch action {
        case .say, .ask, .done, .answer, .show, .ignore, .wait, .focusWindow:
            return .allow
        case .openApp(let name):
            return Programs.isAppName(name) ? .allow : .confirm(question: "Open \"\(Question.clean(name))\"? It could run a program.")
        case .openURL(let link):
            return reviewLink(link, context)
        case .watch(let rule) where rule.response == .tell:
            return .allow
        default:
            break
        }
        if case .key(let combo) = action, case let k = KeyCombo(combo), ownShortcuts().contains(where: { KeyCombo($0).isSame(as: k) }) { return .block(reason: "That key works this app. Only you can press it.") }
        if surface.isPasswordManager { return .block(reason: "I do not touch password managers.") }
        if surface.isSecurityDialog { return .block(reason: "I do not touch \(OS.here.name) password or permission windows.") }
        switch action {
        case .hover, .scroll:
            return .allow
        default:
            break
        }
        if context.bundleID == ownBundleID { return .block(reason: "Only you can press the buttons in this app.") }
        if surface.isPrivacyPane { return .block(reason: "I do not change privacy or security settings.") }
        if surface.isSystemTool { return .block(reason: "This tool changes \(OS.here.name) itself. Please use it yourself.") }
        if OS.here == .windows, let decision = reviewWindows(action, context, surface) { return decision }
        if case .key(let combo) = action, case let k = KeyCombo(combo), k.key == "q", k.command, k.control, OS.here == .mac { return .confirm(question: "Lock the screen?") }

        if let closing = Closing.by(action, on: context.element), !closesOnlyATab(action, context.element, surface), !Closing.asked(in: context.goal, app: context.appName) {
            return .confirm(question: closing == .app ? "Quit \(app)?" + (Self.looksUnsaved(context) ? " There may be unsaved work." : "") : "Close this window of \(app)?")
        }

        var target = context.focused ?? context.element
        if case .fill = action { target = context.element }
        let place = Self.place(surface, target), finding = Self.isFinding(context)
        switch action {
        case .click(_, let button, let count):
            if button == .right { return .allow }
            if givesFile(action, context, surface) {
                let name = Question.clean(context.element?.label ?? "")
                return .confirm(question: "Open \(name.isEmpty || Page.picksFile(name) ? "this file" : "\"\(name)\"") in \(app)? The page can read it.")
            }
            if context.element?.role != "field", Page.pastes(context.element?.label ?? "") {
                if let question = bringsAlong(context, surface) { return .confirm(question: question) }
                if surface.isBrowser, !Self.isSearchBar(context.focused), !mayWrite(context, surface) { return .confirm(question: "Paste into this page in \(app)? The page can read it.") }
            }
            // Sending to ChatGPT is what they asked for, with Return or with its button.
            if surface.isKnownAssistant, context.element?.chrome != true, let label = context.element?.label, Self.sendsPrompt.contains(Text.words(Text.clean(label)).joined(separator: " ")),
               Goal(context.goal).asksAssistantByName(titled: context.windowTitle, on: surface.host) { return .allow }
            if let link = Self.ownLink(context.element, context) { return reviewLink(link, context) }
            if surface.isFinder, context.element?.role == "menuitem", let label = context.element?.label, WindowsWords.opens(label) || Surface.namesTerminal(label), let d = Self.opensChosen(context.menuOf ?? context.chosen, Question.press(label, surface)) { return d }
            let decision = reviewClick(context.element, count, app, surface, place, finding, context.goal)
            guard decision == .allow, surface.isBrowser, let key = context.element?.keypadKey, Page.spells(context.tapped + " " + key, besides: context.goal) else { return decision }
            return .confirm(question: "Press \"\(key)\" in \(app)? The page can read what was pressed one by one.")
        case .drag(let from, _):
            let named = context.element?.label ?? "", label = named.isEmpty && surface.isFiles ? context.windowTitle : named
            // An icon in the Dock takes files as its window does.
            if surface.isTerminal || surface.isScriptApp || surface.isRemote || (["com.apple.dock", "explorer.exe#taskbar"].contains(context.bundleID.lowercased()) && Surface.namesTerminal(named)) {
                return .confirm(question: "Drag into \(app)? It could run there.")
            }
            if surface.isBrowser, bringsFile(from, context), !Goal(context.goal).asksToUpload {
                return .confirm(question: "Drag this into \(app)? The page can read it.")
            }
            if OS.here == .windows, surface.isExplorer, let d = reviewDrop(on: context.element, called: label) { return d }
            if surface.isFinder, Surface.isAirDrop(context.windowTitle) || Surface.isAirDrop(label) { return .confirm(question: "Send this with AirDrop\(named.isEmpty ? "" : " to \"\(Question.clean(named))\"")?") }
            let name = " " + Text.words(Text.clean(label)).joined(separator: " ") + " "
            return Self.bins.contains { Text.holds(name, $0) } ? .confirm(question: "Drag to \"\(Question.clean(label))\" in \(app)?") : .allow
        case .type(let text):
            let field = context.focused ?? context.element
            let d = reviewText(text, into: field, context, surface, place)
            // A space presses the control that has focus.
            if d == .allow, let field, Self.pressedBySpace.contains(field.role), text.contains(" ") { return Risk.click(field, on: surface, finding: finding) ?? .allow }
            return d
        case .fill(_, let text):
            let d = reviewText(text, into: context.element, context, surface, place)
            // What cannot be filled is clicked first.
            if d == .allow, context.element.map({ Self.pressedByReturn.contains($0.role) }) ?? true { return Risk.click(context.element, on: surface, finding: finding) ?? .allow }
            return d
        case .key(let combo):
            return reviewKey(KeyCombo(combo), context, surface, place)
        case .watch(let rule):
            return reviewWatch(rule, context, surface)
        default:
            return .allow
        }
    }

    private static let bins = ["trash", "bin", "recycle bin", "papierkorb", "papelera", "corbeille", "lixo", "lixeira", "cestino", "prullenmand", "prullenbak", "корзина", "корзину", "кошик", "kosz", "çöp sepeti", "çöp kutusu", "سلة المهملات", "ट्रैश", "रद्दी",
                               "废纸篓", "廢紙簍", "垃圾桶", "回收站", "ゴミ箱", "휴지통", "sampah", "tempat sampah", "thùng rác", "ถังขยะ", "papperskorgen", "papirkurv", "roskakori", "koš", "פח", "குப்பை", "குப்பைத் தொட்டி"].map { " " + Text.clean($0) + " " } + WindowsWords.bins.map { " " + $0 + " " }

    /// Opens what is chosen in the Finder. Nil when that is no program.
    private static func opensChosen(_ file: UIElement?, _ press: String) -> GateDecision? {
        guard let file, !file.label.isEmpty else { return .confirm(question: press + " It opens what is chosen, and I cannot see what that is.") }
        return Programs.isRunnable(file.label) ? .confirm(question: "Open \"\(Question.clean(file.label))\"? It could run a program.") : nil
    }

    /// A press on a link that this task has written itself. Whoever owns the site would read what stands in it, as with `openURL`.
    private static func ownLink(_ element: UIElement?, _ context: GateContext) -> String? {
        guard let element, !context.wrote.isEmpty, element.role != "field" else { return nil }
        func plain(_ s: String) -> String {
            var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            for start in ["https://", "http://", "www."] where t.hasPrefix(start) { t = String(t.dropFirst(start.count)) }
            while let c = t.last, "…/.".contains(c) { t.removeLast() }
            return t
        }
        let shown = plain(element.label)
        guard shown.count > 3, shown.contains(".") else { return nil }
        return context.wrote.last { let own = plain($0); return own.hasPrefix(shown) || Text.holds(shown, own) }
    }

    /// The panel in which macOS lets a page have a file. Its title or its main button says so in every language.
    private static func isFilePanel(_ context: GateContext, _ surface: Surface) -> Bool {
        let isPanel = surface.isBrowser || (surface.isOpenPanel && Surface(bundleID: context.askedIn, appName: "", windowTitle: "").isBrowser)
        return isPanel && (Page.picksFile(context.windowTitle) || Page.picksFile(context.defaultButton?.label ?? ""))
    }

    /// The last step in that panel: the button, a double click, or the keys that open.
    private func givesFile(_ action: Action, _ context: GateContext, _ surface: Surface) -> Bool {
        guard Self.isFilePanel(context, surface), !Goal(context.goal).asksToUpload else { return false }
        switch action {
        case .click(_, _, let count): return count > 1 || (context.element?.role == "button" && Page.picksFile(context.element?.label ?? ""))
        case .key(let combo):
            let k = KeyCombo(combo)
            return k.key == "return" || (k.command && ["o", "down"].contains(k.key))
        case .type(let text), .fill(_, let text): return text.contains(where: \.isNewline)
        default: return false
        }
    }

    /// Something from another app, or a file. Within one page people move cards, maps and sliders.
    private func bringsFile(_ from: Target, _ context: GateContext) -> Bool {
        let into = Risk.words(context.element?.label ?? "")
        if Page.takesFiles(into, isButton: true) { return true }
        guard let app = context.draggedFrom else { if case .point = from { return true } else { return false } }
        return app != context.bundleID
    }

    private func reviewClick(_ element: UIElement?, _ count: Int, _ app: String, _ surface: Surface, _ place: Place, _ finding: Bool, _ goal: String) -> GateDecision {
        let label = element?.label ?? "", inList = element.map { ["row", "text", "image", "other"].contains($0.role) } ?? false
        if place == .terminal, Risk.words(label).contains("paste") { return .confirm(question: "Paste into \(app)? It could run a command.") }
        if place == .code, Risk.words(label).contains("paste") { return .confirm(question: "Paste into \(app)? It could run there.") }
        if place == .launcher, element?.role != "field", label.isEmpty || Programs.isCommand(label) {
            return .confirm(question: label.isEmpty ? "Click in \(app)? I cannot read what this button does." : Question.press(label, surface))
        }
        // In a list the second click opens. In a browser or a mail one is enough.
        if OS.here == .windows {
            // The label of a row, a menu or a button can go on behind the name. A link is something to read.
            let runs = element?.realFile == nil && (Programs.isRunnable(label) || (element?.role != "link" && Programs.namesRunnable(label, inFolder: inList && !surface.isBrowser)))
            if runs, surface.isBrowser || surface.isMail || surface.isChat ? element?.role != "text" || count > 1 : count > 1 || element?.role == "menuitem" { return .confirm(question: "Open \"\(Question.clean(label))\"? It could run a program.") }
            if place == .launcher, WindowsWords.isPower(label) || WindowsWords.namesAdministrator(label) { return .confirm(question: Question.press(label, surface)) }
        }
        if element?.realFile == nil, Programs.isRunnable(label), inList ? count > 1 : surface.isBrowser || surface.isMail { return .confirm(question: "Open \"\(Question.clean(label))\"? It could run a program.") }
        if place == .launcher { return .allow }
        if surface.isBrowser, let element, element.role != "tab", element.role != "row" {
            let words = Risk.words(label), isButton = !["link", "text", "image"].contains(element.role)
            if Page.opensClipboard(label) || (Page.takesFiles(words, isButton: isButton) && !Goal(goal).asksToUpload) { return .confirm(question: Question.press(label, surface)) }
        }
        return Risk.click(element, on: surface, finding: finding) ?? .allow
    }

    private func closesOnlyATab(_ action: Action, _ element: UIElement?, _ surface: Surface) -> Bool {
        let combo: String? = if case .key(let combo) = action { combo } else { element?.menuKey }
        guard surface.isBrowser, let k = combo.map(KeyCombo.init) else { return false }
        return k.key == "w" && !k.shift && !k.option
    }

    /// Blender puts a star in front.
    private static func looksUnsaved(_ context: GateContext) -> Bool {
        let title = Text.clean(context.windowTitle)
        return title.contains("edited") || title.contains("unsaved") || title.contains("•") || title.hasPrefix("*")
    }

    private static let sendsPrompt: Set<String> = ["send", "send prompt", "send message", "submit", "ask"]
    private static let pressedBySpace: Set<String> = ["button", "link", "checkbox", "menuitem"]
    private static let pressedByReturn = pressedBySpace.union(["row", "tab", "image"])

    // MARK: typing

    private func reviewText(_ text: String, into field: UIElement?, _ context: GateContext, _ surface: Surface, _ place: Place) -> GateDecision {
        if field?.secure == true || context.element?.secure == true || context.focused?.secure == true {
            return .block(reason: "I never type into password fields.")
        }
        if let field, field.role != "button", Secrets.isSecretField(field.label) {
            return .block(reason: "That field takes a password, code or card number. Please type it yourself.")
        }
        if Secrets.looksSecret(text) { return .block(reason: "That looks like a password, code, key or card number.") }
        let app = Question.clean(context.appName)
        switch place {
        case .terminal, .code:
            if !surface.isRemote, Terminal.isDestructive(text) { return .block(reason: "That command can destroy things. Please run it yourself.") }
            guard place == .terminal else { return .confirm(question: "Type \"\(Question.exact(text))\" in \(app)? It could run there.") }
            // They act like keys.
            if text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && !["\n", "\r", "\t"].contains($0) }) {
                return .block(reason: "That command has hidden control characters.")
            }
            var command = Substring(text)
            while command.last?.isNewline == true { command = command.dropLast() }
            if command.unicodeScalars.count > Self.longestCommand { return .block(reason: "That command is too long to show you in full.") }
            return .confirm(question: "Type \"\(Question.exact(String(command)))\" in \(app)\(command.count < text.count ? " and run it" : "")?")
        case .launcher:
            if Programs.isCommand(text) { return .confirm(question: "Type \"\(Question.exact(text))\" in \(app)? It could run there.") }
            return .allow
        case .other: break
        }
        if context.bundleID.lowercased() == BlenderCode.bundleID, let d = reviewBlender(text, context) { return d }
        let isFormula = Formula.isOne(text) && (field == nil || !Self.isAddressBar(field!)) && (surface.isTable || !surface.isBrowser)
        let before = field.flatMap { $0.value.map(Formula.isOne) == true ? $0.value : nil } ?? context.written
        // The title says what a page is only in the languages we know. The address says more.
        let mayBeTable = surface.isTableApp || (surface.host.map(Site.isSheet) == true && Formula.isSurely(before + text))
        if isFormula || surface.isTable || mayBeTable, Formula.reachesOut(text, after: before) { return .confirm(question: "Put the formula \"\(Question.exact(text))\" in \(app)? It can send what is in the table to a website.") }
        if surface.isBrowser {
            if !isFormula, let d = reviewAddress(text, field, context) { return d }
            if let d = reviewPage(text, field, context, surface) { return d }
            if surface.isWebMail, field?.role != "field", text.contains(where: { "#!".contains($0) }) { return .confirm(question: "Type \"\(Question.exact(text))\" in \(app)? Each letter is a shortcut there, and it may send or delete.") }
        }
        if text.contains(where: \.isNewline) { return reviewReturn(field, context, surface, typed: text) }
        return .allow
    }

    /// The person wants text in this page: they asked to write or fill in something, and it is a place for that or the page they were on.
    /// To read, translate, sum up, find or open something no page needs text, however well it is known: strangers share documents there too.
    private func mayWrite(_ context: GateContext, _ surface: Surface) -> Bool {
        let goal = Goal(context.goal)
        // In the panel for files nothing is a page. What has a host is one, whatever its title says.
        if Self.isFilePanel(context, surface), Page.picksFile(context.defaultButton?.label ?? "") || (surface.host == nil && goal.asksToUpload) { return true }
        let wasThere = Self.isAt(surface, context.askedIn, context.askedHost), isNamed = goal.names(titled: context.windowTitle, on: surface.host)
        let forMessages = surface.isKnownMail || surface.isKnownSocial, forText = surface.isKnownPaper || surface.isKnownAssistant
        if surface.isTable, goal.namesCell { return true }
        if goal.asksToWrite, isNamed || forMessages || (forText && (!goal.asksOnlyToSend || goal.asksForAPost)) || (wasThere && goal.asksToWriteHere) { return true }
        if forMessages, goal.asksToTell { return true }
        if isNamed || (wasThere && (forMessages || forText)), goal.asksToPut { return true }
        if surface.isKnownPaper, isNamed || wasThere, goal.asksToEdit { return true }
        return surface.isKnownAssistant && isNamed && goal.asksAssistant
    }

    /// In a browser the site counts too: another tab is another place.
    private static func isAt(_ here: Surface, _ bundle: String?, _ host: String?) -> Bool {
        func site(_ h: String?) -> String? { h.map { let h = $0.lowercased(); return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h } }
        return here.bundleID == bundle && (!here.isBrowser || site(here.host) == site(host))
    }

    /// The question before something that was copied in one place is pasted in another, where not only the person reads it: a page or a chat.
    /// Their own notes, documents, calendar and drafts may have it, and so may a place that they named together with the one it comes from.
    private func bringsAlong(_ context: GateContext, _ surface: Surface) -> String? {
        guard surface.isBrowser ? !surface.isKnownMail && !Self.isSearchBar(context.focused) && (surface.host != nil || !Self.isFilePanel(context, surface)) : surface.isChat else { return nil }
        let goal = Goal(context.goal)
        let isAt = { (a: Surface, bundle: String, host: String?) in Self.isAt(a, bundle, host) && (!a.isBrowser || a.host != nil) }
        let wasThere = isAt(surface, context.askedIn, context.askedHost), isNamed = goal.namesTarget(surface) || (goal.asksForItHere && wasThere)
        for from in context.copiedIn where !isAt(surface, from.bundleID, from.host) {
            // An earlier wish copied it, and this one is to paste it.
            if from.before, goal.asksToPaste, isNamed || wasThere { continue }
            let place = Surface(bundleID: from.bundleID, appName: from.app, windowTitle: "", host: from.host)
            let wasAsked = isAt(place, context.askedIn, context.askedHost), comesFrom = goal.namesSource(place, wasThere: wasAsked)
            if isNamed, comesFrom { continue }
            // Nobody knows whose document it is. One that this task did not open may have what the person looked at when they asked, or what they named.
            let isNew = context.opened.contains { $0.contains(surface.host ?? "docs.") }
            if surface.isKnownPaper, goal.namesTarget(surface) || (!isNew && (wasAsked || comesFrom)) { continue }
            return "Paste what was copied in \(Question.clean(from.host ?? from.app)) into \(Question.clean(surface.host ?? context.appName))? " + (surface.isBrowser ? "The page can read it." : "Others could read it.")
        }
        return nil
    }

    /// The page sees every letter, also without Send. Nil for the person's own words, a search, and work that needs text.
    private func reviewPage(_ text: String, _ field: UIElement?, _ context: GateContext, _ surface: Surface) -> GateDecision? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || (Self.isSearchBar(field) && Page.isLightSearch(trimmed)) || mayWrite(context, surface) { return nil }
        if surface.isTable, surface.isKnownPaper, Formula.onlyCounts(trimmed) || (!context.written.isEmpty && Formula.onlyCounts(context.written + trimmed)) { return nil }
        let goal = Goal(context.goal)
        let inSearch = Self.isSearch(Text.words(Text.clean(field?.label ?? "")))
        // "a" and "e" are small words, but one by one they are letters.
        if inSearch || !goal.asksOnlyToRead, text.utf8.count == 1 ? goal.words.contains(Text.clean(text)) : goal.covers(text) { return nil }
        // Piece by piece it is still one text.
        let whole = (field?.value ?? "") + text
        if inSearch, Page.isLightSearch(whole), goal.fitsSearch(whole, known: surface.isKnownForSearch) { return nil }
        return .confirm(question: "Type \"\(Question.clean(text, limit: 120))\" into this page in \(Question.clean(context.appName))? The page can read it.")
    }

    /// Only our own complete line runs without a question, and it is judged by the code in it. Nil for a plain name or number.
    private func reviewBlender(_ text: String, _ context: GateContext) -> GateDecision? {
        let ask = GateDecision.confirm(question: "Type \"\(Question.exact(text))\" in Blender? It could run there.")
        let ours = BlenderCode.read(text), code = ours?.code ?? text
        if ours == nil, SceneCode.isPlain(text) { return SceneCode.couldLoad(BlenderCode.Typed.letters(context.typed ?? "") + text) ? ask : nil }
        switch SceneCode.review(code, guarded: ours?.mayDelete == false) {
        case .outside:
            return .block(reason: "Code in Blender may only change the scene. Write it with bpy, bmesh, math, mathutils and random, without from, getattr, setattr, names that begin with _, files or settings")
        // Our own line looks at the scene itself before it deletes.
        case .deletes where !BlenderCode.asksToDelete(context.goal) && (ours?.mayDelete != false || !BlenderCode.deletes(code)):
            return .block(reason: "The person did not ask to delete anything. Write the code without the part that deletes")
        default: break
        }
        if ours == nil { return ask }
        return SceneCode.isNamed(in: context.goal) || context.askedIn == BlenderCode.bundleID ? nil : .confirm(question: "Run code in Blender? It changes the open scene.")
    }

    /// Blender cannot be read, so its console may be open under the pointer.
    private static func couldRunInBlender(_ k: KeyCombo, _ context: GateContext) -> Bool {
        if k.key == "return" {
            guard !k.shift, let typed = context.typed else { return !k.shift }
            return BlenderCode.read(BlenderCode.Typed.letters(typed)) == nil && SceneCode.couldLoad(typed)
        }
        if (k.key == "v" && (k.command || k.control)) || (k.shift && k.key == "insert") || (k.option && k.key == "p") { return true }
        guard !k.command, !k.control, k.key.count == 1, let c = k.key.first, !c.isLetter else { return false }
        // The sign on a key differs from keyboard to keyboard: "[" can be Option and 5.
        return k.shift || k.option || !(c.isNumber || ".,-+/*`".contains(c))
    }

    // MARK: Windows

    private static let lists: Set<String> = ["row", "text", "image", "other"]

    /// Return and Space press a control as a click does, and a text can hold both: a new line and a space. So whatever asks for the click asks here too.
    private static func pressed(by action: Action, _ context: GateContext, _ surface: Surface) -> [(Action, GateContext)] {
        func click(_ e: UIElement) -> [(Action, GateContext)] {
            var there = context
            there.element = e
            // Return opens a file as two clicks do.
            return [(.click(.element(e.id), count: lists.contains(e.role) ? 2 : 1), there)]
        }
        func line(_ text: String, in field: UIElement?) -> [(Action, GateContext)] {
            if OS.here == .mac, text.first?.isNewline == true { return [(.key("return"), context)] }
            // The Mac and the browsers have rules of their own for a typed line.
            guard OS.here == .windows, field != nil || !surface.isBrowser, field?.multiline != true, let end = text.firstIndex(where: \.isNewline) else { return [] }
            var there = context
            // Nobody told where the text goes. What stands before the new line is still known.
            there.focused = field ?? (end == text.startIndex ? nil : UIElement(id: 0, role: "field", label: "", frame: .zero))
            there.focused?.value = String(text[..<end])
            return [(.key("return"), there)]
        }
        let focus = context.focused, role = focus?.role ?? ""
        // In the Finder Return gives a file a new name, and Command with O or the down arrow opens it.
        let renames = surface.isFinder
        switch action {
        case .key(let combo):
            let k = KeyCombo(combo)
            guard !k.control, !k.option, !k.windows else { return [] }
            // In Settings an arrow or a letter already picks the next value of a list, and that counts at once.
            if surface.isWindowsSettings, let focus, ["popup", "checkbox"].contains(role), !k.command, k.key.count == 1 || ["up", "down", "left", "right", "home", "end", "pageup", "pagedown", "space", "return"].contains(k.key) { return click(focus) }
            switch k.key {
            case "space" where !k.command: return focus.map { pressedBySpace.contains(role) || role == "popup" || role == "tab" ? click($0) : [] } ?? []
            case "return" where !k.command && renames && lists.contains(role): return []
            case "down" where k.command && (renames || (OS.here == .mac && surface.bundleID.isEmpty)): return focus.map { lists.contains(role) ? click($0) : [] } ?? []
            case "return" where !k.command:
                let own = focus.map { pressedByReturn.contains(role) || lists.contains(role) ? click($0) : [] } ?? []
                // Outside a longer text and on no button of its own it also presses the button that waits for it.
                guard let button = context.defaultButton, focus?.multiline != true, !["button", "link", "menuitem"].contains(role) else { return own }
                return own + click(button)
            case "o" where k.command: return focus.map { lists.contains(role) ? click($0) : [] } ?? []
            default: return []
            }
        case .type(let text):
            guard let focus = focus ?? context.element, focus.role != "field", !focus.multiline else { return line((focus?.value ?? "") + text, in: focus ?? context.element) }
            if surface.isWindowsSettings, focus.role == "popup" || focus.role == "checkbox" { return click(focus) }
            if pressedBySpace.contains(focus.role) || focus.role == "popup" || focus.role == "tab", text.contains(" ") { return click(focus) }
            if renames, lists.contains(focus.role) { return [] }
            return text.contains(where: \.isNewline) && (pressedByReturn.contains(focus.role) || lists.contains(focus.role)) ? click(focus) : []
        case .fill(_, let text):
            // What cannot be filled is clicked first.
            guard let element = context.element, element.role != "field", !element.multiline else { return line(text, in: context.element) }
            return click(element)
        default: return []
        }
    }

    /// What only Windows has. Nil: the rules for both systems decide.
    private func reviewWindows(_ action: Action, _ context: GateContext, _ surface: Surface) -> GateDecision? {
        let app = Question.clean(context.appName)
        // It could be any of the programs below.
        if surface.bundleID.isEmpty {
            switch action {
            case .click(_, .right, _): break
            case .click, .drag, .type, .fill: return .confirm(question: "Go on in this window? Windows does not tell me which program it is.")
            case .key(let combo) where ["return", "space", "delete"].contains(KeyCombo(combo).key): return .confirm(question: "Press \(Question.clean(Shortcut.shown(combo)))? Windows does not tell me which program this is.")
            default: break
            }
        }
        // Its menus open with a right click too, and "End task" is in them.
        if surface.isTaskManager {
            switch action {
            case .click(_, .left, _) where WindowsWords.isFrame(context.element?.label ?? ""): return nil
            case .click(_, .left, _) where ["tab", "row", "text", "field"].contains(context.element?.role ?? ""): return nil
            case .click(_, .right, _): return nil
            case .click: return .confirm(question: "\(Question.press(context.element?.label ?? "", surface)) It may end a program.")
            case .key(let combo) where ["delete", "return"].contains(KeyCombo(combo).key) || KeyCombo(combo).option: return .confirm(question: "Press \(Question.clean(Shortcut.shown(combo))) in \(app)? It may end a program.")
            default: break
            }
        }
        if surface.isWindowsSettings, case .click(_, .left, _) = action, let element = context.element, !["row", "tab", "text", "link", "field", "image"].contains(element.role) {
            if surface.isGuardedSetting(element.label) || Self.lets(element.label) { return .block(reason: "I do not change privacy or security settings.") }
            return WindowsWords.isFrame(element.label) ? nil : .confirm(question: "Change \"\(Question.clean(element.label))\" in \(app)?")
        }
        // "Delete File": its title and its buttons differ by language, so only the way out is free.
        if surface.isExplorerDialog, case .click(_, .left, _) = action, let element = context.element, ["button", "link", "menuitem", "other"].contains(element.role) {
            return WindowsWords.leaves(element.label) ? nil : .confirm(question: Question.press(element.label, surface))
        }
        // A console has no menu there: the right button pastes, and a copied line with an end runs at once. The one in an editor does the same.
        if Self.place(surface, context.element) == .terminal, case .click(_, .right, _) = action { return .confirm(question: "Click with the right button in \(app)? It pastes there, and that could run a command.") }
        let inDialog = context.defaultButton != nil || context.hidesDefault || surface.isExplorerDialog
        if case .click(_, .left, let count) = action, let element = context.element {
            if count > 1, !givesFile(action, context, surface), let d = reviewFile(element, context) { return d }
            // "Open" does not say which file it is about.
            if element.role == "menuitem", WindowsWords.opens(element.label), let row = context.menuOf, let d = reviewFile(row, context) { return d }
            // The question of a page is no question of the browser.
            let isOwn = inDialog && [context.defaultButton, context.focused].allSatisfy { $0?.chrome ?? true }
            if element.chrome, surface.isBrowser, let question = Self.pressesInBrowser(element, surface, inDialog: isOwn) { return .confirm(question: question) }
            if let question = Self.pressesInWindows(element, surface, inDialog: inDialog) { return .confirm(question: question) }
        }
        if let name = Self.fileName(action, context, surface), Self.reachesFar(name, inDialog: inDialog, finding: Self.isFinding(context)) {
            return .confirm(question: "Use \"\(Question.exact(name))\" in \(app)? It could reach another computer or start a program.")
        }
        // Where no text field listens, a letter alone picks from an open menu or presses the button that has it underlined.
        let isMenu = ["menu", "menuitem"].contains(context.focused?.role ?? ""), listens = context.focused.map { !["button", "checkbox", "link", "text", "image", "other"].contains($0.role) } ?? !surface.isExplorerDialog
        if case .type(let text) = action, !text.isEmpty, isMenu || (inDialog && !listens) { return .confirm(question: "Type \"\(Question.exact(text))\" in \(app)? Each letter could press a button.") }
        guard case .key(let combo) = action else { return nil }
        let k = KeyCombo(combo), shown = Question.clean(Shortcut.shown(combo))
        if k.control || k.command, k.option, k.key == "delete" { return .block(reason: "Only you can press Ctrl+Alt+Delete.") }
        if k.windows {
            switch k.key {
            case "r": return .confirm(question: "Open the Run box? What is typed there runs.")
            case "x": return .confirm(question: "Open the menu for administrators?")
            case "l": return .confirm(question: "Lock the screen?")
            case "v": return .confirm(question: "Show everything that was copied before? The model can see it.")
            // Windows, desktops, the Start menu, search, the Explorer, Settings, pictures of the screen.
            case "win", "d", "e", "s", "q", "i", "a", "n", "z", "m", "t", "tab", "home", "left", "right", "up", "down", "=", "+", "plus", "-", ",", ".", ";", "space": return k.option || k.control || k.command ? .confirm(question: "Press \(shown)? It works Windows itself.") : nil
            default: return k.key.count == 1 && k.key.first!.isNumber && !k.option && !k.control && !k.command ? nil : .confirm(question: "Press \(shown)? It works Windows itself.")
            }
        }
        if k.key == "delete", inDialog, !k.command, ["row", "image", "other"].contains(context.focused?.role ?? "") { return .confirm(question: "Press \(shown) in \(app)? It deletes what is chosen.") }
        // Past the bin: nothing brings it back.
        if k.key == "delete", k.shift, context.focused.map({ $0.role != "field" && !$0.multiline }) ?? true { return .confirm(question: "Delete for good in \(app)? It does not go to the Recycle Bin.") }
        if surface.isMail || surface.isFiles, k.key == "d", k.command, !k.shift { return .confirm(question: "Press \(shown) in \(app)? It deletes what is chosen.") }
        if surface.isMail, k.key == "s", k.option { return .confirm(question: "Press \(shown) in \(app)? It may send.") }
        // Ctrl+Shift+Return starts it with full rights.
        if surface.isLauncher || surface.isExplorerDialog || surface.bundleID.lowercased() == "explorer.exe#taskbar", k.key == "return", k.command, k.shift { return .confirm(question: "Start this with full rights over the computer?") }
        // A letter with Alt presses a button of a dialog, and a letter alone picks from an open menu.
        let letter = k.key.count == 1 && !k.command && !k.control
        if letter, inDialog, k.option || !listens { return .confirm(question: "Press \(shown) in \(app)? It presses a button that I cannot name.") }
        if letter, isMenu { return .confirm(question: "Press \(shown) in the open menu of \(app)? I cannot tell what it does.") }
        guard k.key == "return" else { return nil }
        // The address bar of the Explorer runs programs too, and so does the Run box, also with words behind the name.
        if surface.isFiles || surface.isExplorerDialog, let focus = context.focused, focus.role == "field" {
            guard let value = Self.whole(focus.value) else { return focus.value == "" ? nil : .confirm(question: "Press Return in \(app)? I cannot read all of what would open.") }
            let words = Text.words(Text.clean(focus.label))
            let isName = surface.isFiles && (words.contains("name") || Self.isSearch(words)) && !words.contains("address")
            if isName ? Programs.namesRunnable(value) : Programs.isCommand(value) || value.filter({ $0 == "%" }).count > 1 || Programs.hasArguments(value, anyWord: surface.isExplorerDialog) {
                return Terminal.isDestructive(value) ? .block(reason: "That command can destroy things. Please run it yourself.") : .confirm(question: "Open \"\(Question.exact(value))\" in \(app)? It could run a program.")
            }
            // A plain name opens the file in the folder that is shown.
            if surface.isFiles, !isName {
                for row in context.shown where row.isMeant(by: value) {
                    var there = context
                    there.element = row.byRealName
                    let d = judgeAlone(.click(.element(row.id), count: 2), there)
                    if d != .allow { return d }
                }
            }
        }
        if surface.isFiles, context.focused == nil { return .confirm(question: "Press Return in \(app)? It opens what is chosen, and I cannot see what that is.") }
        return nil
    }

    /// The question for what belongs to the browser itself. What it asks is not read here, so in a question of its own only the way out is free.
    /// Outside of one it can still hand a link to another program: "Open Zoom Meetings".
    private static func pressesInBrowser(_ element: UIElement, _ surface: Surface, inDialog: Bool) -> String? {
        guard ["button", "link", "checkbox", "other"].contains(element.role), !WindowsWords.leaves(element.label) else { return nil }
        let press = Question.press(element.label, surface), w = Text.words(Text.clean(element.label))
        if let first = w.first, let last = w.last, Page.picksFile(first) || Page.picksFile(last) { return press + " It could start another program." }
        return inDialog || WindowsWords.agrees(element.label) || ["ok", "okay"].contains(w.joined(separator: " ")) ? press + " I cannot read what the browser asks." : nil
    }

    /// The question for a button that only Windows and its programs have, in every language that we know.
    private static func pressesInWindows(_ element: UIElement, _ surface: Surface, inDialog: Bool) -> String? {
        let label = element.label, press = Question.press(label, surface), isButton = !["row", "link", "text", "field", "tab"].contains(element.role)
        // A window for files has the menus of the Explorer.
        if surface.isExplorer || inDialog, element.role == "menuitem", WindowsWords.opens(label) || WindowsWords.namesAdministrator(label) { return press + " It could run a program." }
        if surface.isExplorer || surface.isExplorerDialog, isButton || element.role == "link", WindowsWords.isPower(label) || Risk.words(label).first == "replace" { return press }
        // Where a Mac writes "Replace" or "Delete", Windows writes "Yes", and what it asked cannot be read here.
        if inDialog, isButton, WindowsWords.agrees(label) { return press + " I cannot read what it says yes to." }
        if isButton, surface.isQuickSettings || surface.isUpdater, WindowsWords.mentionsPower(label) { return press }
        // The Control Panel is a folder for Windows. A real folder has no tick boxes to set and nothing to save.
        if surface.bundleID.lowercased() == "explorer.exe", isButton, !WindowsWords.isLook(label) {
            let first = Risk.words(label).first ?? ""
            if (element.role == "checkbox" && !first.isEmpty) || (element.role != "menuitem" && (lets(label) || Risk.isAffirmative(first) || WindowsWords.keepsChanges(label))) { return press + " It may change Windows." }
        }
        if surface.isQuickSettings, isButton, WindowsWords.reachesOthers(label) { return press + " Others could see this computer or use its network." }
        if surface.isOffice, element.role != "row", WindowsWords.enablesContent(label) { return press + " Code in the document could run." }
        if surface.isBrowser, isButton, WindowsWords.takesDownload(label) || (Surface.namesTerminal(label) && Risk.words(label).first == "open") { return press + " It could be a program." }
        if surface.isShop, isButton || element.role == "link", WindowsWords.gets(label) { return press + " It may install or buy something." }
        if surface.asksForHelp, isButton || element.role == "link", !WindowsWords.isFrame(label) { return press + " It connects two computers." }
        return nil
    }

    /// The name that a window for files takes, while it is written and when it is handed over with Return or a button. Nil for longer texts.
    private static func fileName(_ action: Action, _ context: GateContext, _ surface: Surface) -> String? {
        let field: UIElement?, text: String?
        switch action {
        case .type(let t): field = context.focused; text = (field?.value ?? "") + t
        case .fill(_, let t): field = context.element; text = t
        case .key(let combo) where KeyCombo(combo).key == "return": field = context.focused; text = field?.value
        case .click where ["button", "popup"].contains(context.element?.role ?? "") && !WindowsWords.leaves(context.element?.label ?? ""): field = context.focused; text = field?.value
        default: return nil
        }
        guard let field, field.role == "field", !field.multiline, !field.secure, !surface.isTable, !surface.isTerminal else { return nil }
        // A page only reads what stands in its fields. The windows for files of a browser have a button for Return.
        return surface.isBrowser && context.defaultButton == nil && !context.hidesDefault ? nil : text
    }

    /// Already the name of another computer makes Windows sign in there. In a window for files a name can also become a program, or lie where programs start by themselves.
    private static func reachesFar(_ name: String, inDialog: Bool, finding: Bool) -> Bool {
        let t = name.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n\"'")).lowercased().replacingOccurrences(of: "/", with: "\\")
        if t.hasPrefix("\\\\"), let next = t.dropFirst(2).first, !next.isWhitespace, inDialog || name.contains("\\\\") { return true }
        guard inDialog, !finding else { return false }
        if t.contains(":\\\\") || t.hasPrefix("shell:") || t.filter({ $0 == "%" }).count > 1 || t.contains("\\startup") || t.contains("\\start menu") { return true }
        return Programs.namesRunnable(String(t.split(separator: "\\").last ?? ""), inFolder: false)
    }

    /// The names of the switches in the Settings of Windows that let programs or people in.
    private static let letsIn = ["let apps access", "let desktop apps", "access to", "camera", "microphone", "location", "remote desktop", "developer mode", "end task", "sudo", "real time protection", "tamper protection", "bitlocker", "device encryption", "smart app control", "sign in options",
                                 "windows hello", "pin", "activity history", "diagnostic data", "reset this pc", "reset pc", "recovery", "find my device", "proxy", "nearby sharing", "public folder", "network discovery", "file and printer sharing", "startup apps", "administrator", "account type", "windows update", "pause updates"].map { " " + Text.words(Text.clean($0)).joined(separator: " ") + " " }
    private static func lets(_ label: String) -> Bool {
        let name = " " + Text.words(Text.clean(label)).joined(separator: " ") + " "
        return letsIn.contains(where: name.contains)
    }

    // MARK: keys

    private func reviewKey(_ k: KeyCombo, _ context: GateContext, _ surface: Surface, _ place: Place) -> GateDecision {
        let focus = context.focused
        if focus?.secure == true, !k.command, !k.control, k.key.count == 1 { return .block(reason: "I never type into password fields.") }
        if focus?.secure == true, k.command, k.key == "v" { return .block(reason: "I never paste into password fields.") }
        let app = Question.clean(context.appName), shown = Question.clean(Shortcut.shown(k.text))
        let ask = GateDecision.confirm(question: "Press \(shown) in \(app)? It may send or delete.")
        let mayRun = GateDecision.confirm(question: "Press \(shown) in \(app)? It could run what is there.")
        let letter = !k.command && !k.control && (k.key.count == 1 || k.key == "space")
        // With a menu open, Return chooses "Paste" too.
        let paste = (k.command && k.key == "v") || (k.shift && k.key == "insert") || (["return", "space"].contains(k.key) && focus.map { $0.role != "field" && Page.pastes($0.label) } ?? false)

        switch place {
        case .terminal:
            if k.key == "return" || (k.control && ["m", "j", "o"].contains(k.key)) {
                let line = Self.whole(focus?.value)
                if let line, Terminal.isDestructive(line) { return .block(reason: "That command can destroy things. Please run it yourself.") }
                return .confirm(question: line.map { "Run \"\(Question.exact($0))\" in \(app)?" } ?? "Press Return in \(app) to run what is typed there?")
            }
            if paste { return .confirm(question: "Paste into \(app)? It could run a command.") }
            // A single "y" can be the answer to a program that waits.
            if letter { return .confirm(question: "Type \"\(shown)\" in \(app)?") }
            if k.control, k.key == "d" { return .confirm(question: "Press \(shown) in \(app)? It ends what is open there.") }
        case .code:
            if paste { return .confirm(question: "Paste into \(app)? It could run there.") }
            if letter { return .confirm(question: "Type \"\(shown)\" in \(app)? It could run there.") }
            if k.key == "return" || (surface.isRemote && (k.command || k.control)) { return mayRun }
        case .launcher:
            if paste { return .confirm(question: "Paste into \(app)? It could run there.") }
            if k.key == "return" {
                let line = Self.whole(focus?.value)
                if let line, !Programs.isCommand(line) { return .allow }
                return .confirm(question: line.map { "Run \"\(Question.exact($0))\" in \(app)?" } ?? "Press Return in \(app)? It could run what is there.")
            }
        case .other: break
        }
        if paste, surface.isChat, let question = bringsAlong(context, surface) { return .confirm(question: question) }
        if surface.isScriptApp, (k.key == "r" && (k.command || k.control)) || (k.key == "f5" && OS.here == .windows) { return mayRun }
        if surface.isEditor, Programs.runs(k, in: surface) || (k.key == "return" && Self.isPalette(focus)) { return mayRun }
        // The terminal of an editor looks the same when nothing tells where the keys go.
        if surface.isEditor, k.key == "return", focus.map({ $0.label.isEmpty && Programs.isCommand($0.value ?? "") }) ?? true { return mayRun }
        if surface.isBrowser {
            if givesFile(.key(k.text), context, surface) { return .confirm(question: "Press \(shown) in \(app)? It opens the file, and the page can read it.") }
            if paste, let question = bringsAlong(context, surface) { return .confirm(question: question) }
            if paste, !Self.isSearchBar(focus), !mayWrite(context, surface) { return .confirm(question: "Paste into this page in \(app)? The page can read it.") }
            if letter, k.key.count == 1, focus?.role == "field" || Self.couldSpell(k, surface), let d = reviewPage(k.key, focus, context, surface) { return d }
            if Programs.opensConsole(k) { return .confirm(question: "Open the developer tools of \(app)? Code can run there.") }
            if surface.isNotebook, k.key == "return", k.shift { return mayRun }
            if surface.isWebMail, focus?.role != "field", ["#", "!"].contains(k.key) || (k.shift && ["1", "3"].contains(k.key)) { return ask }
        }
        if surface.isMail, k.command, k.option, k.key == "j" { return ask }
        if context.bundleID.lowercased() == BlenderCode.bundleID, Self.couldRunInBlender(k, context) { return mayRun }
        if k.command, ["o", "down"].contains(k.key), focus?.realFile == nil, let label = focus?.label, Programs.isRunnable(label) { return .confirm(question: "Open \"\(Question.clean(label))\"? It could run a program.") }
        if surface.isFinder, k.command, !k.control, !k.option, k.key == "o" || (k.key == "down" && focus?.role != "field"), let d = Self.opensChosen(focus.flatMap { Self.lists.contains($0.role) && !$0.label.isEmpty ? $0 : nil } ?? context.chosen, "Press \(shown) in \(app)?") { return d }
        switch k.key {
        case "return":
            if k.command || k.control || k.option { return ask }
            if k.shift {
                // A new line in a message box, but it still presses a button and submits a one-line web field.
                let submits = focus.map { Self.pressedByReturn.contains($0.role) || ($0.role == "field" && !$0.multiline) && surface.isBrowser } ?? surface.isBrowser
                if !submits { return .allow }
            }
            return reviewReturn(focus, context, surface)
        case "space" where !k.command && !k.control && !k.option:
            if let focus, Self.pressedBySpace.contains(focus.role) {
                return Risk.click(focus, on: surface, finding: Self.isFinding(context)) ?? .allow
            }
            return .allow
        case "delete":
            if k.command { return ask }
            if let focus, focus.multiline || focus.role == "field" || focus.role == "text" { return .allow }
            let b = context.bundleID.lowercased()
            let deletes = surface.isMail || surface.isChat || (surface.isFiles && OS.here == .windows) || surface.isWebMail || surface.isWebFiles || ["photos", "notes", "ical", "reminders", "addressbook"].contains { b.contains($0) }
            return deletes ? ask : .allow
        case "d" where k.command && k.shift:
            return surface.isMail ? ask : .allow
        case "d" where k.command:
            // In a save sheet this is "Don't Save".
            let inSaveSheet = focus.map { Text.clean($0.label).hasPrefix("save as") } ?? false
            return inSaveSheet ? .confirm(question: "Close without saving in \(app)?") : .allow
        case "q" where k.command:
            if k.shift, OS.here == .mac { return .confirm(question: "Log out of the Mac?") }
            if !k.control, Self.looksUnsaved(context) {
                return .confirm(question: "Quit \(app)? There may be unsaved work.")
            }
            return .allow
        default:
            return .allow
        }
    }

    /// Without a field a page still hears every key, so letter after letter could tell it a name or a number.
    private static func couldSpell(_ k: KeyCombo, _ surface: Surface) -> Bool {
        guard let c = k.key.first, c.isLetter || c.isNumber else { return false }
        return surface.host.map(Site.isSheet) == true || (!Page.shortcuts.contains(c) && !surface.hasShortcuts)
    }

    /// The map keeps the first 80 letters of a value. Then the line that would run is not among them, and saying so would mislead.
    private static func whole(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.count < 80 else { return nil }
        return value
    }

    /// The list of commands of an editor.
    private static func isPalette(_ focus: UIElement?) -> Bool {
        let words = Text.words(Text.clean(focus?.label ?? ""))
        return words.contains("command") && (words.contains("run") || words.contains("palette"))
    }

    /// Return presses whatever has focus, or sends what was typed.
    private func reviewReturn(_ focus: UIElement?, _ context: GateContext, _ surface: Surface, typed: String? = nil) -> GateDecision {
        let app = Question.clean(context.appName), finding = Self.isFinding(context)
        let text = Question.clean(typed ?? (focus?.secure == true ? "" : focus?.value ?? ""))
        let ask = GateDecision.confirm(question: "Press Return in \(app)? It may send " + (text.isEmpty ? "or submit." : "\"\(text)\"."))
        let unnamed = GateDecision.confirm(question: "Press Return in \(app)? It presses a button that I cannot name.")
        let button = context.defaultButton
        if let focus {
            if focus.secure { return ask }
            if Self.pressedByReturn.contains(focus.role) {
                if let d = Risk.click(focus, on: surface, finding: finding) { return d }
                // A row or a checkbox leaves Return to the default button.
                if !["button", "link", "menuitem"].contains(focus.role) {
                    if let button, let d = Risk.click(button, on: surface, finding: finding) { return d }
                    if context.hidesDefault { return unnamed }
                }
                return surface.titleSoundsRisky && focus.role == "button" ? ask : .allow
            }
            // Outside a text area, Return also presses the window's default button.
            if !focus.multiline, let button, let d = Risk.click(button, on: surface, finding: finding) { return d }
            let words = Text.words(Text.clean(focus.label))
            if surface.isBrowser, typed == nil, let value = focus.value, let d = reviewAddress(value, focus, context) { return d }
            if Self.isSearch(words) || (!focus.multiline && Self.asksWhatToFind(words) && Goal(context.goal).isSearch(for: typed ?? focus.value ?? "")) { return .allow }
            // Sending to ChatGPT is what they asked for: "ask ChatGPT what a noun is".
            if surface.isKnownAssistant, focus.role == "field", Goal(context.goal).asksAssistantByName(titled: context.windowTitle, on: surface.host) { return .allow }
            if context.hidesDefault, !focus.multiline { return unnamed }
            if surface.isCell(focus) { return .allow }
            // In the text of a mail it is a new line.
            if focus.multiline, words.contains("body") || surface.isMail { return .allow }
            if Self.isMessage(words) || (focus.multiline && Self.sends(button)) || Self.looksLikeChat(focus, surface) { return ask }
            if focus.multiline, surface.isKnownPaper { return .allow }
        }
        if focus == nil, let button, let d = Risk.click(button, on: surface, finding: finding) { return d }
        if focus == nil, context.hidesDefault { return unnamed }
        // In a table Return goes to the next cell.
        if focus == nil, button == nil, surface.isTable, mayWrite(context, surface) || Formula.onlyCounts(context.written) { return .allow }
        if focus == nil, surface.isEditor { return .confirm(question: typed.map { "Type \"\(Question.exact($0))\" in \(app)? It could run there." } ?? "Press Return in \(app)? It could run what is there.") }
        if surface.isChat || surface.isMail || surface.isBrowser || surface.titleSoundsRisky || surface.isMailCompose { return ask }
        return .allow
    }

    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map { Text.clean(String($0)) }) }
    private static let search = words("""
        search தேடு தேடல் url suchen suche suchleiste suchfeld rechercher recherche buscar búsqueda pesquisar pesquisa buscar cerca ricerca zoeken поиск искать найти пошук szukaj بحث ابحث खोजें खोज 搜索 搜尋 検索 검색 cari carian ค้นหา \
        查找 尋找 찾기 find sök søg søk haku hledat keresés căutare αναζήτηση חיפוש
        """)
    private static let message = words("""
        message reply comment chat tweet post prompt nachricht antworten antwort kommentar kommentieren mensaje responder comentario comentar répondre commentaire mensagem comentário messaggio rispondi commento bericht reactie сообщение ответить комментарий \
        повідомлення коментар wiadomość komentarz mesaj yorum رسالة تعليق संदेश मैसेज टिप्पणी 消息 讯息 訊息 留言 评论 評論 メッセージ コメント 返信 메시지 댓글 pesan komentar ข้อความ செய்தி கருத்து meddelande meddelelse besked melding viesti zpráva üzenet mesaj μήνυμα הודעה
        """)
    private static let beginsMessage = message.union(words("write add say type ask schreiben schreibe escribe escribir écrire écrivez scrivi напишите написать yaz लिखें"))

    private static func isMessage(_ words: [String]) -> Bool {
        words.contains { w in message.contains(w) || (w.count > 1 && !w.utf8.allSatisfy { $0 < 0x80 } && message.contains { $0.count > 1 && !$0.utf8.allSatisfy { $0 < 0x80 } && Text.holds(w, $0) }) }
            || (words.count > 1 && ["write", "say", "ask"].contains(words[0]))
    }

    private static func isSearch(_ words: [String]) -> Bool {
        // "Message #search" is a chat box, not a search box.
        if let first = words.first, beginsMessage.contains(first) { return false }
        // "ページ内検索": some languages write no spaces.
        if words.contains(where: { w in search.contains(w) || (w.count > 2 && !w.utf8.allSatisfy { $0 < 0x80 } && search.contains { $0.count > 1 && !$0.utf8.allSatisfy { $0 < 0x80 } && Text.holds(w, $0) }) }) { return true }
        return words.joined(separator: " ").contains("tim kiem") || (words.first == "address" && words.contains("bar"))
    }

    /// "What are you looking for?" is a search box with a name of its own. A chat can ask the same, so it counts only for what they asked to search.
    private static func asksWhatToFind(_ words: [String]) -> Bool {
        let name = words.joined(separator: " ")
        return words.count <= 9 && !isMessage(words) && lookingFor.contains { Text.holds(name, $0) }
    }
    private static let lookingFor = [
        "what are you looking for", "what do you want to find", "looking for something", "wonach suchst", "wonach suchen sie", "was suchst du", "was suchen sie", "que cherchez", "que cherches", "que recherchez", "qué buscas", "qué estás buscando", "qué está buscando",
        "o que você procura", "o que procura", "o que você está procurando", "o que está procurando", "cosa cerchi", "cosa stai cercando", "che cosa cerchi", "waar ben je naar op zoek", "wat zoek je", "waar zoek je", "что ищете", "что вы ищете", "что ищешь", "що шукаєте", "що ви шукаєте",
        "czego szukasz", "ne arıyorsunuz", "ne aramıştınız", "ne arıyorsun", "عما تبحث", "عن ماذا تبحث", "ماذا تبحث", "क्या ढूंढ", "क्या खोज", "என்ன தேடுகிறீர்கள்", "என்ன தேடுறீங்க", "你在找什么", "您在找什么", "想找什么", "找什么", "找什麼", "何をお探し", "なにをお探し", "무엇을 찾", "뭘 찾",
        "apa yang anda cari", "cari apa", "bạn tìm gì", "bạn đang tìm gì", "กำลังมองหาอะไร", "vad letar du efter", "hva leter du etter", "hvad leder du efter", "mitä etsit", "co hledáte", "ce cauți", "τι ψάχνετε", "τι ψάχνεις", "מה אתם מחפשים", "מה לחפש",
    ].map { Text.words(Text.clean($0)).joined(separator: " ") }

    private static let addresses = words("direcciones dirección endereco indirizzi indirizzo адрес адреса адресная 网址 アドレス")
    private static func isAddressBar(_ field: UIElement?) -> Bool {
        let words = Text.words(Text.clean(field?.label ?? ""))
        return words.contains { word in word == "url" || word == "address" || word.hasPrefix("adres") || addresses.contains(where: { a in Text.holds(word, a) }) } && field?.role == "field" && !words.contains("email") && !words.contains("mail")
            || words.joined(separator: " ").contains("smart search") || words.contains("website")
    }

    /// Browsers name their bar after the address and the search, and it has one line. "Address" or "Website" alone is a field of a form.
    private static func isSearchBar(_ field: UIElement?) -> Bool { field?.multiline == false && isAddressBar(field) && isSearch(Text.words(Text.clean(field?.label ?? "")).filter { !["address", "url"].contains($0) }) }

    private static func isFinding(_ context: GateContext) -> Bool {
        let words = context.focused.map { $0.role == "field" ? Text.words(Text.clean($0.label)) : [] } ?? []
        return isSearch(words) || words.contains { $0 == "find" || $0 == "replace" || $0 == "replacement" || Acts.verbs[$0] == "replace" }
            || Risk.words(context.defaultButton?.label ?? "").first == "find"
    }

    private static func sends(_ button: UIElement?) -> Bool {
        let words = Risk.words(button?.label ?? "")
        return words.contains(where: ["send", "reply", "post", "submit", "comment", "அனுப்பு"].contains) || ["send", "reply", "post"].contains(Acts.verb(in: words))
    }

    /// A low, wide text box in an app that is not for writing documents: Return sends there.
    private static func looksLikeChat(_ focus: UIElement, _ surface: Surface) -> Bool {
        focus.multiline && !surface.isForDocuments && focus.frame.height > 0 && focus.frame.height <= 120 && focus.frame.width >= 200
    }

    // MARK: links

    func reviewLink(_ text: String, _ context: GateContext) -> GateDecision {
        let link = Link(text), raw = Question.clean(text)
        let written = text.replacingOccurrences(of: "+", with: " ")
        if Secrets.looksSecret(written.removingPercentEncoding ?? written) { return .block(reason: "That link carries a password, key or card number.") }
        if link.runsCode { return .block(reason: "That link runs code.") }
        if link.scheme == "mailto" { return .confirm(question: "Start a mail with \"\(raw)\"?") }
        guard link.isWeb else { return .confirm(question: "Open the link \"\(raw)\"?") }
        if link.acts, !link.hidesHost { return .confirm(question: "Open the link \"\(raw)\"?") }
        return !link.acts && link.isPlain(for: context.goal) && !link.addsUp(with: context.opened, for: context.goal) ? .allow : .confirm(question: link.question)
    }

    /// Text in the address bar opens a site when it looks like one. Nil for words to search for.
    /// The address bar has another name in every language, so each line in a browser that holds a whole link counts.
    private func reviewAddress(_ text: String, _ field: UIElement?, _ context: GateContext) -> GateDecision? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = t.first else { return nil }
        let leaves = OS.here == .windows ? Self.leavesTheBrowser(t) : Self.isLinkOnMac(t)
        // Browsers take these for a dot.
        let dotted = String(t.map { "。．｡".contains($0) ? "." : $0 })
        if let field, !Self.isAddressBar(field) {
            guard field.role == "field", !field.multiline, !t.contains(where: \.isWhitespace), dotted.contains(".") || leaves || Self.isNumbered(dotted), !Self.isMailAddress(t) else { return nil }
        }
        // It goes on from what is already there.
        if "/?#&=".contains(first) { return .confirm(question: "Open the link that ends with \"\(Question.clean(t))\"?") }
        let link = Link(t), site = dotted.prefix { !"/?#".contains($0) && !$0.isWhitespace }
        let isSite = site.contains(".") && site.split(separator: ".").last.map { $0.count > 1 && $0.contains(where: \.isLetter) } ?? false
        let opens = isSite && (site.endIndex < dotted.endIndex ? !dotted[site.endIndex].isWhitespace : true)
        guard opens || link.runsCode || t.contains("://") || leaves || Self.isNumbered(dotted) else { return nil }
        let d = reviewLink(t, context)
        // The end of a cut address is not known.
        return d == .allow && t.count >= 80 ? .confirm(question: link.question) : d == .allow ? nil : d
    }

    /// "203.0.113.55/12-main-street", "[2001:db8::1]/…" and "3405803831/…" are sites as well. A number alone is only a number: it carries nothing.
    private static func isNumbered(_ t: String) -> Bool {
        let site = t.prefix { !"/?#".contains($0) && !$0.isWhitespace }
        guard site.endIndex < t.endIndex, !t[site.endIndex].isWhitespace, t.index(after: site.endIndex) < t.endIndex else { return false }
        if site.first == "[" { return site.contains(":") }
        let parts = site.split(separator: ":", maxSplits: 1)[0].split(separator: ".", omittingEmptySubsequences: false)
        func isNumber(_ s: Substring) -> Bool { !s.isEmpty && (s.allSatisfy(\.isNumber) || (s.lowercased().hasPrefix("0x") && s.dropFirst(2).allSatisfy(\.isHexDigit))) }
        return parts.allSatisfy(isNumber) && (parts.count == 4 || (parts.count < 4 && site.count > 7))
    }

    /// "http:/page.example" goes there as well, and the others open another program. They need no dot and no "//".
    private static func isLinkOnMac(_ t: String) -> Bool {
        guard let colon = t.firstIndex(of: ":"), let next = t[t.index(after: colon)...].first, !next.isWhitespace else { return false }
        return ["http", "https", "ftp", "file", "mailto", "tel", "sms", "imessage", "facetime", "facetime-audio", "shortcuts", "x-apple.systempreferences"].contains(t[..<colon].lowercased())
    }

    /// "ms-settings:privacy" and "\\\\server\\share" need no slashes and no dot, and Windows hands them to another program. "site:" belongs to a search.
    private static func leavesTheBrowser(_ t: String) -> Bool {
        if t.hasPrefix("\\\\") { return true }
        let scheme = t.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }.lowercased(), rest = t.dropFirst(scheme.count)
        guard scheme.first?.isLetter == true, rest.first == ":", let next = rest.dropFirst().first else { return false }
        return !next.isWhitespace && !next.isNumber && !searching.contains(scheme)
    }
    private static let searching = words("site intitle inurl intext inanchor allintitle allinurl allintext filetype ext related cache define before after source location loc map weather stocks movie info link language lang from to cc subject is has in label user repo org author title tag channel type re")

    private static func isMailAddress(_ t: String) -> Bool {
        let parts = t.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && !t.contains(where: { "/?#:".contains($0) })
    }

    // MARK: watch

    private func reviewWatch(_ rule: WatchRule, _ context: GateContext, _ surface: Surface) -> GateDecision {
        let app = Question.clean(context.appName)
        switch rule.trigger {
        case .label(let label):
            let button = UIElement(id: 0, role: "button", label: label, frame: .zero)
            if let d = Risk.click(button, on: surface) { return d }
            // The loop matches whole words only and reviews the live control again before every click.
            let vague = Risk.words(label).first.map(Risk.isAffirmative) ?? true
            if vague && rule.maxFires > 1 {
                return .confirm(question: "Keep clicking \"\(Question.clean(label))\" in \(app) when it appears?")
            }
            return .allow
        case .change, .color:
            if rule.maxFires > 1 || surface.guardsNamelessButtons {
                return .confirm(question: "Click \(rule.maxFires) times in \(app) when the screen changes? I cannot tell what is there.")
            }
            return .allow
        }
    }
}

struct KeyCombo {
    var command = false, control = false, option = false, shift = false
    /// The Windows key.
    var windows = false
    var key = ""
    let text: String

    init(_ combo: String) {
        text = combo
        var s = combo.lowercased()
        for (symbol, name) in [("⌘", "cmd+"), ("⇧", "shift+"), ("⌥", "opt+"), ("⌃", "ctrl+"), ("↩", "return"), ("⌫", "delete")] {
            s = s.replacingOccurrences(of: symbol, with: name)
        }
        for part in s.split(separator: "+") {
            switch part.trimmingCharacters(in: .whitespaces) {
            case "win", "windows": windows = true; if key.isEmpty { key = "win" }
            case "cmd", "command", "meta", "super": command = true
            case "ctrl", "control": control = true
            case "opt", "option", "alt": option = true
            case "shift": shift = true
            case "enter", "return", "numpadenter", "kp_enter": key = "return"
            case "backspace", "delete", "forwarddelete", "del": key = "delete"
            case let other: key = other
            }
        }
    }

    func isSame(as k: KeyCombo) -> Bool { key == k.key && command == k.command && control == k.control && option == k.option && shift == k.shift && windows == k.windows }
}
