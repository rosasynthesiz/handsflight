import Foundation

/// Actions that take a window or a whole app away. They are asked about when the person did not ask for them.
public enum Closing: Equatable, Sendable {
    case window, app

    /// How much a wish to close something means.
    public enum Reach: Comparable, Sendable { case tab, tabs, window, windows, app }

    /// One key or one menu item that takes all windows. When a `tab` was meant, a whole window is too much as well.
    public static func takesMany(_ action: Action, on element: UIElement?, tab: Bool) -> Bool {
        if case .key(let combo) = action {
            let k = combo.lowercased()
            if k.hasSuffix("f4") { return tab && !k.contains("cmd") }
            return ["opt", "alt", "⌥"].contains(where: k.contains) || (tab && ["shift", "⇧"].contains(where: k.contains))
        }
        guard let element else { return false }
        if element.closesWindow { return tab }
        if let key = element.menuKey { return takesMany(.key(key), on: nil, tab: tab) }
        let item = MenuItem(element.label)
        return item.isMany || (tab && !item.isShort)
    }

    public static func by(_ action: Action, on element: UIElement?) -> Closing? {
        switch action {
        case .click(_, let button, _) where button != .right:
            guard let element else { return nil }
            if element.closesWindow { return .window }
            guard element.role == "menuitem" else { return nil }
            // Its key says the same in every language.
            return element.menuKey.map { by(.key($0), on: nil) } ?? MenuItem(element.label).closing
        // What cannot be filled is clicked first.
        case .fill: return element?.closesWindow == true ? .window : nil
        case .key(let combo):
            let parts = combo.lowercased().replacingOccurrences(of: "⌘", with: "cmd+").replacingOccurrences(of: "⇧", with: "shift+")
                .replacingOccurrences(of: "⌥", with: "opt+").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
            // Alt+F4 is on every keyboard of Windows. In the last window it ends the program.
            if parts.last == "f4", OS.here == .windows, !parts.contains("win") { return parts.contains { ["alt", "opt", "cmd", "ctrl"].contains($0) } ? .window : nil }
            guard parts.contains(where: { ["cmd", "command", "meta", "super"].contains($0) }) else { return nil }
            return parts.last == "w" ? .window : parts.last == "q" ? .app : nil
        default: return nil
        }
    }
}

/// What a menu item without a key of its own closes, read from its words in the languages of macOS.
private struct MenuItem {
    private let words: Set<String>, first: String?, count: Int, label: String

    init(_ text: String) {
        label = text.lowercased()
        let all = label.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        words = Set(all); first = all.first; count = all.count
    }

    var closing: Closing? {
        if first == "quit" || has(Self.quits, Self.quitSigns) { return has(Self.fullScreen, Self.fullScreenSigns) ? nil : .app }
        if first == "close" { return count == 1 || !words.isDisjoint(with: Self.lost) ? .window : nil }
        guard has(Self.closes, Self.closeSigns) else { return nil }
        // One tab comes back with one key.
        return has(Self.tab, Self.tabSigns) && !isMany ? nil : .window
    }
    /// "Close" in the menu of one tab closes that tab.
    var isShort: Bool { count == 1 }
    var isMany: Bool { has(Self.many, Self.manySigns) }

    private func has(_ list: Set<String>, _ signs: [String]) -> Bool { !words.isDisjoint(with: list) || signs.contains { label.contains($0) } }
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let lost = set("window windows tabs all other others group project workspace folder document documents file files editor editors right left")
    private static let quits = set("beenden quitter salir esci sair encerrar afsluiten завершить завершити zakończ avsluta afslut slut avslutt lopeta ukončit ukončiť befejezése kilépés termină završi τερματισμός إنهاء סיום thoát keluar surt வெளியேறு बाहर")
    private static let quitSigns = ["退出", "結束", "结束", "終了", "종료", "ออกจาก", "çık"]
    private static let fullScreen = set("pantalla completa écran plein tela ecrã schermo layar toàn màn vollbild vollbildmodus")
    private static let fullScreenSigns = ["全屏", "全螢幕", "フルスクリーン", "전체", "เต็มจอ", "tam ekran"]
    private static let closes = set("schließen fermer cerrar chiudi fechar sluit sluiten закрыть закрити zamknij kapat stäng luk lukk sulje zavřít zavrieť bezárás bezárása închide zatvori κλείσιμο إغلاق סגור סגירת đóng tutup tanca மூடு बंद")
    private static let closeSigns = ["关闭", "關閉", "閉じる", "닫기", "ปิด"]
    private static let tab = set("tab onglet pestaña scheda guia aba separador tabblad вкладку kartę sekmeyi flik fane välilehti panel lap filă pestanya டேப் டேப்பை टैब")
    private static let tabSigns = ["标签页", "標籤頁", "タブ", "탭", "แท็บ"]
    private static let many = set("all other others tabs windows group right left alle andere anderen toutes tous autres todas todos otras otros outras outros demás tutte tutti altre altri все другие остальные всі інші wszystkie inne pozostałe tüm diğer alla andra andre kaikki muut všechny ostatní všetky összes toate semua lainnya எல்லா सभी अन्य")
    private static let manySigns = ["所有", "全部", "其他", "すべて", "ほか", "모두", "모든", "다른", "ทั้งหมด", "อื่น"]
}
