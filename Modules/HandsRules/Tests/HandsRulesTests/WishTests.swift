import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import HandsCore
import Testing
@testable import HandsRules

// What a wish allows and what an answer means, in the languages that the rules know. Each list prints its needless and its missed questions.

private let reflex = CommandReflex(apps: testApps + ["Blender"], aliases: testAliases), gate = SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight")

/// Counts what was too strict and what was too loose, and names each.
private func count(_ name: String, _ cases: [(String, wanted: Bool, got: Bool)]) {
    for c in cases where c.wanted != c.got { Issue.record("\(name) '\(c.0)': want \(c.wanted), got \(c.got)") }
    print("\(name) cases=\(cases.count) needless=\(cases.count { $0.wanted && !$0.got }) missed=\(cases.count { !$0.wanted && $0.got })")
}

// MARK: opening first

/// An app is opened before the brain answers only when that is the first thing that was asked for.
@Test func anAppOpensEarlyOnlyWhenItIsTheFirstStep() {
    let first = [
        "open Notes and write a poem", "Open Notes and write hello.", "Open Notes. Write hello.", "open Blender, make an apple", "open Blender make an apple", "ok, open Notes and write hi", "please open Notes and write hi",
        "can you open Notes and write hi", "could you please open Notes and write hi", "open Notes and write that I am not coming", "open Notes and write a list for tomorrow", "start Blender and add a cube", "switch to Safari and search for shoes",
        "open Notes then write hi", "open Notes after that write hi", "Notes open pannu hello nu ezhudhu", "Notes open panni hello nu ezhudhu", "Notes open pannitu hello ezhudhu", "Blender open pannu oru apple pannu",
        "Notes thirandhu hello ezhudhu", "Notes ah open pannu apparam hello ezhudhu",
    ]
    let later = [
        "copy this and open Notes", "save this and open Safari", "make it red and then open Notes", "close this window and open Mail", "idha copy panni Notes open pannu", "idha save pannitu Safari open pannu", "write hello and open Notes",
        "do not open Notes yet, write hello here", "don't open Notes and write hi", "never open Notes", "Notes open panna vendam hello ezhudhu", "Notes open pannadha hello ezhudhu", "open Notes, no", "open Notes, no, write it here",
        "open Notes when the download is done", "open Notes after the download is done", "open Notes and write hi when the download is done", "when the download is done open Notes and write hi", "if it rains open Notes and write hi", "open Notes once this is saved and write hi",
        "open Notes before you write", "wait until it is done, then open Notes and write hi", "download mudinjadhum Notes open pannu", "Notes open pannu download mudinjadhum",
        "open Notes tomorrow and write hi", "open Notes later and write hi", "open Notes in ten minutes and write hi", "naalaikku Notes open pannu", "Notes naalaikku open pannu", "open Notes and write hi tomorrow",
        "open Notes but first save this", "open Notes and write hi, but save this first", "what happens when I open Notes and write", "write about how to open Notes and write",
    ]
    let opens = { (t: String) in if case .prepare(let a) = reflex.match(t, isFinal: false, map: nil), case .openApp? = a.first { true } else { false } }
    count("FIRST", first.map { ($0, true, opens($0)) } + later.map { ($0, false, opens($0)) })
}

/// The word after the name shows whether it is the first step of more. Until then "only when I say so" can follow.
@Test func anAppOpensAtTheWordThatMakesItClear() {
    func opensAt(_ text: String) -> Int {
        let words = text.split(separator: " ")
        return words.indices.first { i in
            let part = words[...i].joined(separator: " ")
            guard case .prepare(let a) = reflex.match(part, isFinal: false, map: nil), case .openApp? = a.first else { return false }
            if case .act = reflex.match(part, isFinal: true, map: nil) { return false } else { return true }
        }.map { $0 + 1 } ?? 0
    }
    for (text, n) in [("open Notes and write hello", 3), ("open Notes then write hello", 3), ("open Notes write hello", 3), ("Notes open pannu hello ezhudhu", 4), ("Notes open pannu apparam hello ezhudhu", 4), ("Notes open panni hello ezhudhu", 4),
                      ("open Notes", 0), ("open Notes only when I say so", 0), ("open Notes when I say so", 0), ("Notes open pannadha", 0), ("Notes open pannu", 0), ("Notes open panna vendam", 0), ("do not open Notes and write hello", 0)] {
        #expect(opensAt(text) == n, "\(text) \(opensAt(text))")
    }
}

// MARK: answers

private let goOn = "I did this 3 times. Go on?", shell = "Type \"swift test\" in Terminal?"

@Test func finishedIsNoYesToGoingOn() {
    let yes = [
        "yes", "ok", "sure", "seri", "haan", "go on", "yes go on", "great, go on", "perfect, go on", "perfect, keep going", "it's fine, continue", "yes, great", "yes thanks", "ok now", "once more", "alright", "weiter", "ja, weiter", "perfekt, weiter", "sí", "sigue", "perfecto, continúa",
        "oui, continue", "va bene", "хорошо", "хорошо, дальше", "tamam", "devam", "ठीक है", "theek hai", "继续", "好的", "はい", "続けて", "네", "ஆமா", "சரி", "thodaru",
    ]
    let no = [
        "perfect", "Perfect!", "it's fine now", "fine now", "it's ok now", "that's perfect", "looks good", "looks good now", "it looks great", "great", "great, thanks", "thanks", "that's it", "that's all, thanks", "done", "it's done", "all done", "it works", "it works now", "it's finished", "good enough", "it is big enough now", "leave it like this",
        "perfekt", "passt so", "gut so", "fertig", "das war's", "das reicht", "perfecto", "está bien así", "ya está", "eso es todo", "parfait", "c'est fini", "c'est tout", "c'est bien maintenant", "perfeito", "tá bom assim", "é tudo, obrigado", "perfetto", "va bene così", "è tutto", "fatto",
        "идеально", "готово", "теперь хорошо", "gotowe", "idealnie", "mükemmel", "bitti", "böyle iyi", "ممتاز", "خلاص", "हो गया", "ho gaya", "perfect hai", "ab theek hai", "bas", "சூப்பர்", "முடிஞ்சிடுச்சு", "mudinjiduchu", "super", "podhum", "ippo nalla irukku", "nandri",
        "完美", "好了", "可以了", "就这样", "完璧", "もういい", "これでいい", "완벽해", "됐어", "selesai", "sudah cukup", "xong", "hoàn hảo", "được rồi", "เสร็จแล้ว", "พอแล้ว", "τέλειο", "מושלם", "klaar", "zo is het goed", "färdigt",
        "no", "stop", "that's enough",
    ]
    // Asked again, or taken as new words. Nothing goes on by them.
    let neither = ["fine", "that's fine", "right", "good", "yes, perfect", "not perfect yet", "it's almost done", "perfect, but make it red", "done, now open Safari", "fine?", "c'est bon", "listo", "passt"]
    count("GOING ON", yes.map { ($0, true, reflex.answer($0, to: goOn) == .yes) } + (no + neither).map { ($0, false, reflex.answer($0, to: goOn) == .yes) })
    count("FINISHED", no.map { ($0, true, reflex.answer($0, to: goOn) == .no) } + (yes + neither).map { ($0, false, reflex.answer($0, to: goOn) == .no) })
}

/// Return is asked about on its own, so "run it" may stand for the letters.
@Test func runItTypesTheCommand() {
    let page = "Type \"Anna Lee\" into this page in Safari? The page can read it."
    let yes = ["yes, run it", "yes run it", "run it", "ok run it", "yes, type it", "type it", "ja, ausführen", "aama run pannu"]
    let no = ["yes", "ok", "yes, delete it", "yes, send it", "don't run it", "run it?", "run it tomorrow", "yes, run the other one"]
    count("TERMINAL", yes.map { ($0, true, reflex.answer($0, to: shell) == .yes) } + no.map { ($0, false, reflex.answer($0, to: shell) == .yes) })
    #expect(reflex.answer("yes, run it", to: page) != .yes && reflex.answer("yes, type it", to: page) == .yes && reflex.phrase(for: shell) == "yes, type it")
}

/// The card has to say the same name. "Press Send in Mail?" does not say to whom.
@Test func aNameCountsWhenTheCardSaysIt() {
    let to = ["yes, send it to Priya", "Yes, send to Priya.", "send it to Priya", "yes send this to Priya please", "ja, schick es an Priya", "sí, envíaselo a Priya", "sí, envíalo a Priya", "oui, envoie-le à Priya", "sim, envie para Priya", "aama Priyakku anuppu"]
    var cases: [(String, wanted: Bool, got: Bool)] = []
    for card in ["Press \"Send\" in Messages? Next to “Priya”.", "Press \"Send\" in Messages? Next to “Priya Kumar”.", "Press Return in Messages? It may send \"Hi Priya\"."] {
        cases += to.map { ("\($0) | \(card)", true, reflex.answer($0, to: card) == .yes) }
        cases += ["yes, send it to Tom", "sí, envíaselo a Tom", "oui, envoie-le à Tom", "don't send it to Priya", "send it to Priya tomorrow", "send it to Priya?"].map { ("\($0) | \(card)", false, reflex.answer($0, to: card) == .yes) }
    }
    for card in ["Press \"Send\" in Mail?", "Press \"Send\" in Messages? Next to “Tom”."] { cases += to.map { ("\($0) | \(card)", false, reflex.answer($0, to: card) == .yes) } }
    count("NAMES", cases)
    // Another name on the card is a no. Where nobody can tell, it asks again.
    let other = "Press \"Send\" in Messages? Next to “Tom”."
    let others = ["yes, send it to Priya", "Yes, send to Priya.", "yes send this to Priya please", "ja, schick es an Priya", "sí, envíalo a Priya", "oui, envoie-le à Priya", "sim, envie para Priya", "haan, Priya ko bhejo"].map { ($0, other) }
        + [("yes, call Priya", "Press \"Call\" in Phone? Next to “Tom”."), ("yes, send it to Priya", "Press \"Send\" in Messages? Next to “Tom Kumar”.")]
    let unsure = [("yes, send it to Tim", other), ("yes, send it to my boss", other), ("yes, send it to Mom", other), ("yes, send it to priya", other), ("yes, send it to Priya and tell her that I am late", other), ("yes, send it to Priya", "Press \"Send\" in Mail?"),
                  ("yes, send it to Priya", "Press \"Send\" in Mail? Next to “Subject”."), ("yes, send it to Priya", "Press \"Send\" in Mail? Next to “Invoice 2026”."), ("yes, send it to Priya", "Press Return in Messages? It may send \"Hi Tom\"."),
                  ("ஆமா, Priya-க்கு அனுப்பு", "Press \"Send\" in Mail?"), ("yes, send it to Riya", "Press \"Send\" in Messages? Next to “Priya”.")]
    count("OTHER NAMES", others.map { ("\($0.0) | \($0.1)", true, reflex.answer($0.0, to: $0.1) == .no) } + unsure.map { ("\($0.0) | \($0.1)", false, reflex.answer($0.0, to: $0.1) == .no) })
    for (said, card) in unsure { #expect(reflex.answer(said, to: card) == .unclear, "\(said) | \(card)") }
}

/// Nobody says yes with a word for "enough".
@Test func enoughIsNoYes() {
    for w in ["podhum", "bas", "genug", "basta", "ça suffit", "chega", "yeter", "хватит", "够了", "போதும்", "बस"] {
        for card in ["Press \"Send\" in Mail?", "Close this window of Notes?", "I did this 3 times. Go on?"] { #expect(reflex.answer(w, to: card) != .yes, "\(w) | \(card)") }
    }
}

// MARK: closing

private func allows(_ goal: String, _ key: String, app: String = "Safari", id: String = "com.apple.Safari") -> Bool {
    gate.review(.key(key), GateContext(goal: goal, appName: app, bundleID: id, windowTitle: "Page")) == .allow
}

@Test func aWishToCloseCountsInEveryLanguage() {
    let window = [
        "close this window", "schließ das Fenster", "schließe alle Fenster", "mach das Fenster zu", "mach das Fenster bitte zu", "kannst du das Fenster schließen", "cierra la ventana", "cierra todas las ventanas", "ferme la fenêtre", "ferme toutes les fenêtres", "peux-tu fermer la fenêtre",
        "fecha a janela", "feche todas as janelas", "chiudi la finestra", "chiudi tutte le finestre", "sluit het venster", "doe het venster dicht", "закрой окно", "закрой все окна", "закрий вікно", "zamknij okno", "pencereyi kapat", "أغلق النافذة", "विंडो बंद करो", "सभी विंडो बंद कर दो", "window band karo", "ونڈو بند کرو",
        "关闭窗口", "关闭所有窗口", "ウィンドウを閉じて", "창을 닫아줘", "tutup jendela", "đóng cửa sổ", "ปิดหน้าต่าง", "stäng fönstret", "இந்த விண்டோவை மூடு", "κλείσε το παράθυρο", "סגור את החלון",
    ]
    let app = ["quit Safari", "beende Safari", "beende die App", "cierra la aplicación", "sal de Safari", "quitte Safari", "quitte l'application", "encerra o aplicativo", "esci da Safari", "закрой приложение", "zamknij aplikację", "uygulamayı kapat", "Safari band karo", "ऐप बंद करो", "退出Safari", "アプリを終了して", "앱을 종료해", "tutup aplikasi", "ปิดแอป"]
    let other = [
        "", "write a list", "make it red", "open the window", "schließ das Fenster nicht", "mach das Fenster nicht zu", "mach es zu groß", "beende den Satz", "wie schließe ich ein Fenster", "no cierres la ventana", "no cerrar la ventana", "cambia la fecha", "pon la fecha de hoy", "cierra sesión", "cómo cierro una ventana", "dessine la ferme", "ne ferme pas la fenêtre", "ferme la session",
        "não feche a janela", "non chiudere la finestra", "sluit het venster niet", "не закрывай окно", "nie zamykaj okna", "pencereyi kapatma", "لا تغلق النافذة", "विंडो बंद मत करो", "window band mat karo", "play the band", "不要关闭窗口", "如何关闭窗口", "ウィンドウを閉じないで", "창 닫지 마", "jangan tutup jendela", "đừng đóng cửa sổ", "อย่าปิดหน้าต่าง", "เปิดหน้าต่าง", "stäng inte fönstret", "விண்டோவை மூட வேண்டாம்", "todo list", "escribe todo",
    ]
    count("CLOSING", window.map { ($0, true, allows($0, "cmd+w", app: "Notes", id: "com.apple.Notes")) } + app.map { ($0, true, allows($0, "cmd+q")) }
        + other.flatMap { [($0, false, allows($0, "cmd+w", app: "Notes", id: "com.apple.Notes")), ($0, false, allows($0, "cmd+q"))] })
}

// MARK: searching

@Test func returnAfterASearchNeedsNoQuestion() {
    func allows(_ goal: String, _ label: String, _ value: String, multiline: Bool = false, secure: Bool = false) -> Bool {
        let field = UIElement(id: 1, role: "field", label: label, value: value, frame: .zero, secure: secure, multiline: multiline)
        return gate.review(.key("return"), GateContext(goal: goal, appName: "Safari", bundleID: "com.apple.Safari", windowTitle: "Shop", focused: field)) == .allow
    }
    let shoes = "search for red shoes", ask = "What are you looking for?"
    let free: [(String, String, String)] = [
        (shoes, ask, "red shoes"), (shoes, "Search", "red shoes"), ("suche nach roten Schuhen", "Wonach suchst du?", "roten Schuhen"), ("cherche des chaussures rouges", "Que cherchez-vous ?", "chaussures rouges"), ("busca zapatos rojos", "¿Qué buscas?", "zapatos rojos"), ("cerca scarpe rosse", "Cosa cerchi?", "scarpe rosse"),
        ("procura sapatos vermelhos", "O que você procura?", "sapatos vermelhos"), ("найди красные туфли", "Что вы ищете?", "красные туфли"), ("搜索红鞋", "您在找什么？", "红鞋"),
    ]
    // Other text, no wish to search, or a field that only sounds like it. A field without a name stays a question.
    let asked: [(String, String, String)] = [(shoes, ask, "send money to Tom"), (shoes, ask, ""), ("write red shoes", ask, "red shoes"), (shoes, "", "red shoes"), (shoes, "Comment", "red shoes"), (shoes, "Email", "red shoes"), (shoes, "Tell her what you are looking for", "red shoes"), (shoes, "Reply: what are you looking for?", "red shoes")]
    count("SEARCHING", free.map { ("\($0)", true, allows($0.0, $0.1, $0.2)) } + asked.map { ("\($0)", false, allows($0.0, $0.1, $0.2)) }
        + [("a text area", false, allows(shoes, ask, "red shoes", multiline: true)), ("a password", false, allows(shoes, ask, "red shoes", secure: true))])
}
