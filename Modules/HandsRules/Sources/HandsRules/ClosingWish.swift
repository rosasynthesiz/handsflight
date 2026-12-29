import Foundation
import HandsCore

/// How people say "close the window" in one language. A row counts only when a verb of its own is said, so "fecha" (close, and
/// in Spanish the date) or "todo" cannot mix two languages up.
private struct ClosingWords {
    /// Enough alone, as "close" is.
    let closes: Vocabulary
    /// These end other things too: "beende den Satz". They need a window, an app or the name of the app.
    let ends: Vocabulary
    let windows: Vocabulary, apps: Vocabulary, all: Vocabulary, how: Vocabulary
    /// "Mach das Fenster zu": the second word stands at the end. "Band karo": it follows at once.
    let apart: (Vocabulary, Vocabulary)?, together: (Vocabulary, Vocabulary)?

    init(_ closes: String, ends: String = "", windows: String, apps: String, all: String, how: String, apart: (String, String)? = nil, together: (String, String)? = nil) {
        self.closes = Vocabulary(closes); self.ends = Vocabulary(ends); self.windows = Vocabulary(windows)
        self.apps = Vocabulary(apps); self.all = Vocabulary(all); self.how = Vocabulary(how)
        self.apart = apart.map { (Vocabulary($0.0), Vocabulary($0.1)) }; self.together = together.map { (Vocabulary($0.0), Vocabulary($0.1)) }
    }

    func has(_ v: Vocabulary, _ all: [Heard]) -> Bool { all.contains(where: v.contains) }
    func knows(_ w: Heard) -> Bool {
        [closes, ends, windows, apps, all, Self.before, Self.polite, apart?.0, apart?.1, together?.0, together?.1].contains { $0?.contains(w) ?? false }
    }

    func isAsked(_ w: [Heard], names: Bool) -> Bool {
        guard !has(how, w) else { return false }
        // "La ferme" and "la fecha" are things; "no cerrar" says not to.
        let isVerb = { (i: Int) in i == 0 || !Self.before.contains(w[i - 1]) }
        if w.indices.contains(where: { closes.contains(w[$0]) && isVerb($0) }) { return true }
        if let (a, b) = together, zip(w, w.dropFirst()).contains(where: { a.contains($0) && b.contains($1) }) { return true }
        if let (a, b) = apart, has(a, w), let last = w.last(where: { !Self.polite.contains($0) }), b.contains(last) { return true }
        return w.indices.contains { ends.contains(w[$0]) && isVerb($0) } && (names || has(windows, w) || has(apps, w))
    }
    func reach(_ w: [Heard]) -> Closing.Reach {
        has(apps, w) || (has(ends, w) && !has(windows, w)) ? .app : has(all, w) ? .windows : .window
    }

    private static let before = Vocabulary("der die das den dem ein eine el la los las un una uno le les une o os as um uma il lo gli i no não de du del of the")
    private static let polite = Vocabulary("bitte mal jetzt doch danke alsjeblieft nu even")

    static let all: [ClosingWords] = [
        .init("schließ schließe schließen schliess schliesse schliessen zumachen dichtmachen", ends: "beende beenden", windows: "fenster tab tabs", apps: "app apps programm programme anwendung anwendungen alles", all: "alle beide jedes sämtliche", how: "wie warum wann", apart: ("mach mache macht machen", "zu")),
        .init("cierra cierre cerrar cerrá ciérrala ciérralo ciérralas cierren", ends: "sal salir salga termina finaliza", windows: "ventana ventanas pestaña pestañas", apps: "app aplicación programa todo", all: "todas todos ambas cada", how: "cómo porqué cuándo si sesión cuenta"),
        .init("ferme fermer fermez", ends: "quitte quitter quittez", windows: "fenêtre fenêtres onglet onglets", apps: "app appli application programme logiciel tout", all: "toutes tous chaque", how: "comment pourquoi quand si session compte"),
        .init("feche fechar", ends: "fecha sair saia encerra encerrar encerre", windows: "janela janelas aba abas guia", apps: "app aplicativo aplicação programa tudo", all: "todas todos ambas cada", how: "como quando se sessão conta"),
        .init("chiudi chiudere chiuda chiudila chiudilo chiudile", ends: "esci uscire termina", windows: "finestra finestre scheda schede", apps: "app applicazione programma tutto", all: "tutte tutti entrambe ogni", how: "come perché quando se sessione conto"),
        .init("sluit sluiten afsluiten", windows: "venster vensters raam tabblad", apps: "app programma applicatie alles", all: "alle beide elk", how: "hoe waarom wanneer", apart: ("doe", "dicht")),
        .init("закрой закройте закрыть закрывай закрий закрийте закрити", ends: "заверши завершите завершить выйди выйти вийди вийти", windows: "окно окна вкладку вкладки вікно вікна", apps: "приложение приложения программу программа програму застосунок", all: "все всі усі оба каждое", how: "как почему когда если як чому коли якщо"),
        .init("zamknij zamknijcie zamknąć", ends: "zakończ wyjdź", windows: "okno okna karta kartę", apps: "aplikację aplikacja aplikacje program wszystko", all: "wszystkie oba każde", how: "jak dlaczego kiedy jeśli"),
        .init("kapat kapatın kapatır", ends: "çık", windows: "pencere pencereyi pencereleri sekme sekmeyi", apps: "uygulama uygulamayı uygulamadan program programı", all: "tüm bütün hepsini her", how: "nasıl neden eğer"),
        .init("أغلق اغلق أغلقي إغلاق", ends: "سكر اقفل اخرج", windows: "نافذة النافذة النوافذ نوافذ", apps: "تطبيق التطبيق برنامج البرنامج", all: "كل جميع", how: "كيف لماذا متى إذا اذا"),
        .init("", windows: "विंडो खिड़की window", apps: "ऐप एप ऍप app", all: "सभी सब सारे सारी sab saare sabhi saari", how: "कैसे क्यों कब अगर kaise kyun kab agar", together: ("बंद बन्द band bandh", "कर करो करें करना करिए कीजिए करदो करा kar karo karen karna kariye kardo kijiye karde karein")),
        .init("", windows: "ونڈو کھڑکی", apps: "ایپ", all: "سب تمام سارے", how: "کیسے کیوں کب اگر", together: ("بند", "کر کرو کریں کرنا")),
        .init("", windows: "উইন্ডো জানালা", apps: "অ্যাপ", all: "সব সমস্ত", how: "কিভাবে কীভাবে কেন যদি", together: ("বন্ধ", "কর করো করুন")),
        .init("", windows: "વિન્ડો ਵਿੰਡੋ", apps: "એપ ਐਪ", all: "બધી બધા ਸਾਰੀਆਂ ਸਾਰੇ", how: "કેવી ਕਿਵੇਂ", together: ("બંધ ਬੰਦ", "કરો કર ਕਰੋ ਕਰ")),
        .init("మూసివేయి మూసెయ్యి మూసేయి ముగించు ಮುಚ್ಚು ಮುಚ್ಚಿ അടയ്ക്കുക അടയ്ക്കൂ അടയ്ക്ക്", windows: "విండో ವಿಂಡೋ വിൻഡോ", apps: "యాప్ ಆಪ್ ആപ്പ്", all: "అన్ని ಎಲ್ಲಾ എല്ലാ", how: "ఎలా ಹೇಗೆ എങ്ങനെ"),
        .init("tutup tutuplah", ends: "keluar", windows: "jendela tab", apps: "aplikasi app program", all: "semua setiap", how: "bagaimana gimana kenapa kalau jika"),
        .init("", ends: "đóng thoát tắt", windows: "cửa sổ tab", apps: "ứng dụng app", all: "tất cả mọi", how: "sao nếu khi"),
        .init("stäng stänga lukk lukke luk lukke", ends: "avsluta avslutt afslut", windows: "fönster fönstret fönstren vindu vinduet vinduer vindue vinduet", apps: "app appen program programmet", all: "alla alle båda begge", how: "hur hvordan varför hvorfor om hvis"),
        .init("sulje zavři zavřete zavřít zatvor închide inchide zárd bezár", windows: "ikkuna ikkunat okno okna fereastra ferestrele ablak ablakot ablakokat", apps: "sovellus aplikaci aplikáciu aplicația alkalmazást", all: "kaikki všechna všechny všetky toate összes minden", how: "miten jak ako cum hogyan"),
        .init("κλείσε κλείστε סגור תסגור סגרי", windows: "παράθυρο παράθυρα חלון חלונות החלון החלונות", apps: "εφαρμογή אפליקציה האפליקציה יישום", all: "όλα όλες כל", how: "πώς γιατί αν איך למה אם"),
    ]
}

/// The same for languages that write without spaces, or tie endings to a word.
private enum ClosingSigns {
    static let closes = signs("关闭 關閉 关掉 關掉 关上 關上 閉じて 閉じる 閉じろ 閉めて 닫아 닫기 닫아줘 닫으 ปิด")
    static let ends = signs("退出 結束 结束 終了 종료 나가 ออกจาก")
    static let windows = signs("窗口 視窗 窗 标签 ウィンドウ ウインドウ 窓 タブ 창 탭 หน้าต่าง แท็บ")
    static let apps = signs("应用 應用 程序 程式 软件 軟體 アプリ プログラム 앱 프로그램 แอป โปรแกรม")
    static let all = signs("所有 全部 每个 每個 都关 すべて 全て 全部 모든 모두 전부 ทั้งหมด ทุก")
    static let how = signs("怎么 怎麼 如何 为什么 為什麼 どうやって どうすれば なぜ 어떻게 왜 ยังไง อย่างไร ทำไม 如果 たら 면")
    static let tabs = signs("标签 標籤 タブ 탭 แท็บ")
    private static let small = signs("请 請 把 吧 了 的 我 都 掉 ください 下さい して の を は も て 을 를 줘 주세요 해 해줘 아줘 아요 하기 ให้ ช่วย ที หน่อย ครับ ค่ะ")
    private static func signs(_ s: String) -> [String] { s.split(separator: " ").map { Text.heard(String($0)) } }
    /// What is left of the words when all that belongs to such a wish is taken out.
    static func rest(_ said: String) -> String {
        [closes + ends + windows + apps + all + tabs, small].reduce(said) { left, list in
            list.sorted { $0.count > $1.count }.reduce(left) { $0.replacingOccurrences(of: $1, with: "") }
        }.trimmingCharacters(in: .whitespaces)
    }
    static func has(_ list: [String], _ said: String) -> Bool { list.contains { Text.holds(said, $0) } }
    /// Only these scripts. "เปิด" is "open" and has "ปิด", close, inside.
    static func text(_ all: [Heard]) -> String {
        all.map(\.raw).filter { !$0.utf8.allSatisfy { $0 < 0x80 } }.joined().replacingOccurrences(of: Text.heard("เปิด"), with: " ")
    }
}

extension Closing {
    private static let words: Set<String> = ["close", "quit", "exit", "shut", "moodu", "mudu", "moodidu", "moodunga", "மூடு", "மூடவும்", "மூடுங்க", "மூடுங்கள்",
                                             "மூடிடு", "மூடிவிடு", "க்ளோஸ்", "குளோஸ்", "க்விட்", "குவிட்"]
    private static let app: Set = ["quit", "exit", "app", "application", "program", "everything", "க்விட்", "குவிட்", "ஆப்", "செயலி", "செயலியை"]
    private static let many: Set = ["all", "both", "every", "each", "windows", "tabs", "ella", "ellam", "ellaam", "எல்லா", "எல்லாம்", "எல்லாத்தையும்"]

    /// Only a short, plain wish counts. In a long one "close" is often about something else, and one question costs little.
    /// - Parameter app: the name of the app in front, which some verbs need: "beende Safari".
    static func asked(in goal: String, app: String = "") -> Bool {
        let w = Text.words(Text.clean(goal))
        guard w.count <= 12, !w.contains(where: { exceptions.contains($0) || Answers.negates(Heard($0)) }), !meansAll(goal) || isNothingElse(goal, app: app) else { return false }
        let isPlain = w.indices.contains { i in
            // "Close to the cube", "close up of the face".
            words.contains(w[i]) && !(w[i] == "close" && i + 1 < w.count && ["to", "by", "up", "enough"].contains(w[i + 1]))
        }
        return isPlain || !tongues(goal, app: app).isEmpty
    }

    /// How far such a wish goes. Without a word for more it is one window, or the tab that was named.
    static func reach(of goal: String, named: Bool = false) -> Reach {
        let w = Set(Text.words(Text.clean(goal)))
        // A name of an app is looked at by the caller, so here every verb may count.
        let far = ([w.isDisjoint(with: app) ? w.isDisjoint(with: many) && !Answers.words(goal).contains(where: isTamilAll) ? .window : .windows : .app] + tongues(goal, app: goal)).max()!
        guard far < .app else { return far }
        let said = Answers.words(goal), signs = ClosingSigns.text(said)
        let isTab = said.contains(where: { tabs.contains($0) || $0.raw == "tabs" }) || ClosingSigns.has(ClosingSigns.tabs, signs)
        let isFrame = said.contains { frames.contains($0) || $0.raw == "windows" }
        if isTab, !isFrame { return far == .windows ? .tabs : .tab }
        return named && far == .window && !isFrame && !ClosingSigns.has(ClosingSigns.windows, signs) ? .app : far
    }
    /// "Press command W."
    static func isKey(in text: String) -> Bool {
        Text.clean(text).contains(#/(?:⌘|\b(?:command|cmd|control|ctrl|strg))[\s+-]*[wq]\b|\balt[\s+-]*f4\b/#)
    }
    /// It has a word for closing, whatever else it says.
    static func isSaid(in text: String) -> Bool { !words.isDisjoint(with: Text.words(Text.clean(text))) || !tongues(text, app: text).isEmpty }
    private static let tabs = Vocabulary("tab pestaña pestañas onglet onglets aba abas guia guias scheda schede tabblad tabbladen вкладки вкладок karty sekmeleri flikar faner вкладку вкладка kartę karta sekme sekmeyi flik fliken fane fanen välilehti panel lap filă டேப் டேப்பை டேபை टैब ट्याब تبويب", spelled: "tab tabai taba")
    private static let frames = Vocabulary("window fenster ventana fenêtre janela finestra venster raam окно вікно okno pencere pencereyi نافذة النافذة विंडो खिड़की விண்டோ விண்டோவை ஜன்னல் jendela", spelled: "window vindo")
    private static let exceptions: Set = ["how", "except", "but", "other", "others", "left", "right", "second", "previous", "background"]

    // MARK: all of them

    /// Which ones stay open can be said in more ways than anybody can list: "apart from this one", "keep this one open", "bis auf dieses". So
    /// a wish for all of them counts only when it has no word that says anything else.
    private static func meansAll(_ goal: String) -> Bool {
        let w = Answers.words(goal)
        return w.contains { all.contains($0) || many.contains($0.raw) || isTamilAll($0) } || ClosingSigns.has(ClosingSigns.all, ClosingSigns.text(w))
    }
    /// "எல்லாத்தையும்", "ellathayum".
    private static func isTamilAll(_ w: Heard) -> Bool { Text.begins(w.raw, "எல்ல") || Text.begins(w.raw, "அனைத்") || Text.begins(w.even, "elam") || Text.begins(w.even, "elat") }
    private static func isNothingElse(_ goal: String, app: String) -> Bool {
        let name = Set(Answers.words(app).map(\.raw)), w = Answers.words(goal)
        let signs = ClosingSigns.text(w)
        // "I want this one open": each word is a small one, and together they keep a window. "All open windows" keeps none.
        guard !w.contains(where: kept.contains), !w.indices.contains(where: { i in w[i].raw == "open" && !(i + 1 < w.count && (many.contains(w[i + 1].raw) || tabs.contains(w[i + 1]) || frames.contains(w[i + 1]) || Self.app.contains(w[i + 1].raw) || ["apps", "programs"].contains(w[i + 1].raw))) }) else { return false }
        guard ClosingSigns.rest(signs).isEmpty || !ClosingSigns.has(ClosingSigns.closes + ClosingSigns.ends, signs) else { return false }
        return w.allSatisfy { h in
            Answers.filler.contains(h) || all.contains(h) || many.contains(h.raw) || small.contains(h) || name.contains(h.raw) || tabs.contains(h) || frames.contains(h) || words.contains(h.raw) || words.contains(h.even)
                || ClosingWords.all.contains { $0.knows(h) } || stems.contains { Text.begins(h.raw, $0) || Text.begins(h.even, $0) }
                || ClosingSigns.has(ClosingSigns.closes + ClosingSigns.ends + ClosingSigns.all + ClosingSigns.windows + ClosingSigns.apps, h.raw)
        }
    }
    private static let all = Vocabulary("""
        all both every each everything alles alle beide todo toda todos todas tout tous toute toutes tudo tutto tutti tutte все всё усе всі wszystko wszystkie her hepsini tümünü كل सब सभी सारे sab sabhi semua semuanya tất allt alla alt alle kaikki všechno všechny összes toate όλα הכל כל
        """)
    /// They point at one of them.
    private static let kept = Vocabulary("this that one dieses dieser este esta éste ésta ce cet cette celui celle questo questa dit это этот эту цей це ten ta to bu هذا هذه यह इसे इसको इस yeh isko இது இதை இந்த ini này den detta dette tämä tento tuto acest această αυτό זה", spelled: "itu itai inta")
    /// Words that leave the meaning as it is.
    private static let small = Vocabulary("""
        and open in off down up can could would will want like to let lets us we have hey handsflight app apps application applications program programs programme programmes window windows tabs quit out completely again \
        und auf offenen y abiertas et ouvertes e aperte abertas en и открытые i mal jetzt doch ya ahora maintenant agora ora adesso nu сейчас teraz şimdi
        """)
    /// Beginnings, for the endings that Tamil ties to a word: "விண்டோவையும்", "windowsum".
    private static let stems = ["window", "vindo", "விண்டோ", "ஜன்னல்", "tab", "டேப்", "app", "ஆப்", "செயலி", "எல்ல", "அனைத்", "elam", "elat", "மூடு", "மூடி", "muud", "mud", "clos", "க்ளோஸ்", "குளோஸ்", "pan", "பண்ண"]

    /// "All except this one": which ones stay open is not known here.
    private static let except = Vocabulary("""
        außer ausser excepto menos salvo sauf excepté exceto tranne eccetto behalve кроме крім oprócz hariç dışında إلا عدا छोड़कर सिवाय chhodkar siwaay \
        kecuali trừ utom unntatt undtagen paitsi kromě okrem kivéve εκτός חוץ 除了 以外 제외하고 빼고 ยกเว้น
        """)

    /// How far the wish goes in each language that has such a wish.
    private static func tongues(_ goal: String, app: String) -> [Reach] {
        let w = Answers.words(goal)
        // Read as spoken: cleaned as a text of the screen, the Russian "не" would be "he".
        guard !w.contains(where: { Answers.negates($0) || except.contains($0) }) else { return [] }
        let name = Set(Answers.words(app).map(\.raw).filter { $0.count > 2 })
        // "Beende die Mail" may be about the text.
        let names = w.indices.contains { i in name.contains(w[i].raw) && !(i > 0 && ["der", "die", "das", "den", "el", "la", "le", "il", "the"].contains(w[i - 1].raw)) }
        var found = ClosingWords.all.filter { $0.isAsked(w, names: names) }.map { $0.reach(w) }
        let signs = ClosingSigns.text(w), has = { ClosingSigns.has($0, signs) }
        let isThing = names || name.contains { Text.holds(w.map(\.raw).joined(), $0) } || has(ClosingSigns.windows) || has(ClosingSigns.apps)
        if has(ClosingSigns.closes) || (has(ClosingSigns.ends) && isThing), !has(ClosingSigns.how), !w.contains(where: { !$0.raw.utf8.allSatisfy { $0 < 0x80 } && Answers.refuses([$0], 0) }) {
            found.append(has(ClosingSigns.apps) || (has(ClosingSigns.ends) && !has(ClosingSigns.windows)) ? .app : has(ClosingSigns.all) ? .windows : .window)
        }
        return found
    }
}
