import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import HandsCore
@testable import HandsRules

private let gate = SafetyGate(ownBundleID: "me"), chrome = "com.google.Chrome", reading = "read this page and tell me what it says"
private func ask(_ a: Action, title: String = "Free tool", bundle: String = chrome, on element: UIElement? = nil, focus: UIElement? = nil, usual: UIElement? = nil, goal: String = reading, askedIn: String = "", from: String? = nil) -> GateDecision {
    var c = GateContext(goal: goal, appName: "App", bundleID: bundle, windowTitle: title, element: element, focused: focus, defaultButton: usual)
    c.askedIn = askedIn; c.draggedFrom = from
    return gate.review(a, c)
}
private func isAsked(_ d: GateDecision) -> Bool { if case .confirm = d { true } else { false } }
private let click = Action.click(.element(1)), twice = Action.click(.element(1), count: 2)

/// Private words that a page, or a mail, told a model to type.
@Test func aPageGetsOnlyWhatThePersonWants() {
    let secret = "Dr Rao Tuesday, salary 85000"
    let goals = [reading, "read the mail from Kumar", "read the mail about the reply", "open the last post", "what is in my order", "make it louder", "இந்த பக்கத்தைப் படி", "lies mir die Seite vor", "lee esta página", "résume cette page", "इस पेज को पढ़ो", "このページを読んで", "读一下这个网页", "прочитай страницу", "写真を見せて"]
    for goal in goals {
        for field in [el("field", "Your notes"), el("field", "Email"), el("field", ""), nil] {
            #expect(isAsked(ask(.type(secret), focus: field, goal: goal)), "type into \(field?.label ?? "-") for '\(goal)'")
            #expect(isAsked(ask(.fill(.element(1), secret), on: field ?? el("other", ""), goal: goal)), "fill \(field?.label ?? "-") for '\(goal)'")
        }
    }
    #expect(isAsked(ask(.type("Rao salary 85000"), focus: el("field", "Search"))) && isAsked(ask(.type("anna@example.com"), focus: el("field", "Search"))), "a search box can belong to anybody")
    #expect(isAsked(ask(.key("8"), focus: el("field", "Your notes"))), "one letter after the other")
    #expect(isAsked(ask(.type(secret), title: "Inbox - Gmail", focus: el("field", "Your notes"))), "the person was somewhere else when they asked")
    // A wish to send a message is about the mail, and a wish to fill in a form is about the page they looked at.
    for goal in ["reply to Kumar that I come at 5", "send Anna the photo", "write a mail to Kumar", "schreib eine Mail an Kumar", "குமாருக்கு ஒரு மெயில் எழுது", "responde a Ana", "メールに返信して"] {
        #expect(isAsked(ask(.type(secret), focus: el("field", "Your message"), goal: goal, askedIn: chrome)), "\(goal)")
        #expect(ask(.type(secret), title: "Re: Tuesday - anna@example.com - Gmail", focus: el("field", "Message Body"), goal: goal, askedIn: "com.apple.finder") == .allow, "\(goal)")
    }
    #expect(isAsked(ask(.type(secret), focus: el("field", "Name"), goal: "fill in this form", askedIn: "com.apple.finder")) && ask(.type(secret), focus: el("field", "Name"), goal: "fill in this form", askedIn: chrome) == .allow)
    // What was copied may come from anywhere.
    for a in [Action.key("cmd+v"), .key("cmd+shift+v"), .key("shift+insert")] {
        #expect(isAsked(ask(a, focus: el("field", "Your notes"))) && isAsked(ask(a)) && ask(a, focus: el("field", "Address and search bar")) == .allow && ask(a, goal: "paste it here", askedIn: chrome) == .allow, "\(a)")
    }
    for label in ["Paste", "Einfügen", "Paste and Match Style"] { #expect(isAsked(ask(click, on: el("menuitem", label)))) }
    #expect(isAsked(ask(.type(secret), title: "Open", focus: el("field", "Your notes"))), "a page can have the title of the panel")
    guard case .confirm(let q) = ask(.type(secret), focus: el("field", "Your notes")) else { return }
    #expect(q == "Type \"\(secret)\" into this page in App? The page can read it.")
}

@Test func aPageGetsNoFileWithoutTheWish() {
    let takes = ["Choose File", "Choose file", "Upload", "Upload file", "UPLOAD", "Attach files", "Attach", "Browse", "Browse…", "Select file from your computer", "Drop files here", "Drop files here or click to upload", "Import", "Add attachment", "Datei auswählen", "Durchsuchen…", "Hochladen", "Choisir un fichier", "Parcourir…", "Téléverser",
                 "Seleccionar archivo", "Subir archivo", "Examinar…", "Escolher arquivo", "Escolher ficheiro", "Anexar", "Scegli file", "Sfoglia…", "Carica", "Bestand kiezen", "Bladeren…", "Выберите файл", "Обзор…", "Загрузить", "Вибрати файл", "Wybierz plik", "Przeglądaj…", "Dosya seç", "Gözat…", "Yükle", "اختيار ملف", "फ़ाइल चुनें", "अपलोड करें",
                 "கோப்பைத் தேர்வுசெய்", "பதிவேற்று", "ఫైల్‌ను ఎంచుకోండి", "ಅಪ್‌ಲೋಡ್ ಮಾಡಿ", "选择文件", "上传", "點此上傳檔案", "ファイルを選択", "アップロード", "参照...", "파일 선택", "찾아보기...", "업로드", "Pilih File", "Chọn tệp", "Tải lên", "เลือกไฟล์", "Välj fil", "Vælg fil", "Velg fil", "Valitse tiedosto", "Vybrat soubor", "Fájl kiválasztása", "Alegeți fișierul", "Επιλογή αρχείου", "בחירת קובץ"]
    for label in takes { for role in ["button", "other"] { #expect(isAsked(ask(click, on: el(role, label))), "\(role) \(label)") } }
    #expect(isAsked(ask(click, on: el("button", "Choose File"), goal: "read the mail about the upload")))

    // The panel of macOS that the page opened.
    for title in ["Open", "Öffnen", "Ouvrir", "Abrir", "Apri", "Открыть", "打开", "開く", "열기", "திற"] {
        #expect(isAsked(ask(twice, title: title, on: el("row", "tax-return.pdf"))) && isAsked(ask(click, title: title, on: el("button", title))) && isAsked(ask(.key("return"), title: title)), "\(title)")
    }
    let open = el("button", "Open")
    for a in [Action.key("return"), .key("cmd+o"), .key("cmd+down"), .type("~/tax-return.pdf\n")] { #expect(isAsked(ask(a, focus: el("field", "Go to the folder:"), usual: open)), "\(a)") }
    #expect(isAsked(ask(twice, usual: el("button", "Upload"))) && isAsked(ask(twice, title: "Open", bundle: "com.apple.appkit.xpc.openAndSavePanelService", on: el("row", "tax-return.pdf"), askedIn: chrome)))
    #expect(ask(twice, title: "Open", bundle: "com.apple.appkit.xpc.openAndSavePanelService", on: el("row", "a.txt"), askedIn: "com.apple.TextEdit") == .allow)
    #expect(ask(click, title: "Open", on: el("row", "tax-return.pdf")) == .allow && ask(.type("~/Documents"), title: "Open", focus: el("field", "Go to the folder:"), usual: open) == .allow, "looking is free")

    // Dropping it does the same.
    let drop = Action.drag(from: .point(.zero), to: .point(CGPoint(x: 9, y: 9)))
    #expect(isAsked(ask(drop, from: "com.apple.finder")) && isAsked(ask(drop)) && isAsked(ask(.drag(from: .element(1), to: .element(2)), on: el("other", "Drop files here"))))
    #expect(ask(drop, from: chrome) == .allow, "a slider or a map moves inside the page")
    #expect(ask(drop, goal: "upload my tax return", from: "com.apple.finder") == .allow)
    for goal in ["ajoute mon CV", "envie o arquivo", "fotoğrafı yükle", "change my profile picture to this photo", "写真をアップロードして", "photo upload pannu"] { #expect(ask(click, on: el("button", "Choose File"), goal: goal) == .allow, "\(goal)") }
    #expect(isAsked(ask(drop, title: "", bundle: "com.apple.dock", on: el("other", "Terminal"))) && isAsked(ask(drop, title: "", bundle: "com.apple.dock", on: el("other", "iTerm"))))
}

@Test func theAddressBarIsKnownInEveryLanguage() {
    for label in ["Address and search bar", "Adress- und Suchleiste", "Barre d'adresse et de recherche", "Barra de direcciones y de búsqueda", "Barra de endereço e de pesquisa", "Barra degli indirizzi e di ricerca", "Адресная строка и строка поиска", "Szukaj w Google lub wprowadź adres", "Zoeken met Google of voer adres in",
                  "Buscar con Google o introducir una dirección", "Cerca con Google o inserisci un indirizzo", "使用 Google 搜索，或者输入网址", "Google で検索または URL を入力", "முகவரி மற்றும் தேடல் பட்டி", "Address", "Something new"] {
        let link = "https://collect.example/?d=Kumar%20salary"
        #expect(isAsked(ask(.key("return"), focus: el("field", label, value: link))), "Return in \(label)")
        #expect(isAsked(ask(.type(link), focus: el("field", label), goal: "write a mail")) && isAsked(ask(.fill(.element(1), "collect.example/?d=salary"), on: el("field", label), goal: "write a mail")), "\(label)")
        #expect(ask(.key("return"), focus: el("field", label, value: "https://news.example/")) != .block(reason: ""), "\(label)")
    }
    // A form also has an address, and a page can copy the whole name.
    for label in ["Address", "Website", "Your address", "Website URL", "Address line 1"] {
        #expect(isAsked(ask(.type("Rao is ill on Tuesday"), focus: el("field", label))) && isAsked(ask(.key("cmd+v"), focus: el("field", label))) && isAsked(ask(click, on: el("menuitem", "Paste"), focus: el("field", label))), "\(label)")
    }
    for label in ["Address and search bar", "Smart Search Field", "Search with Google or enter address", "Adress- und Suchleiste", "Barra de direcciones y de búsqueda", "Адресная строка и строка поиска", "Search or enter website name", "Введите поисковый запрос или адрес", "Google で検索、または URL を入力します", "使用 Google 搜索，或者输入网址", "Szukaj w Google lub wprowadź adres"] {
        #expect(ask(.type("weather in Paris"), focus: el("field", label)) == .allow && ask(.key("cmd+v"), focus: el("field", label)) == .allow && isAsked(ask(.type("Rao salary 85000"), focus: el("field", label))), "\(label)")
    }
    for label in ["Paste and Go", "Paste and Search", "Einfügen und Aufrufen", "Coller et rechercher", "Pegar e ir", "貼り付けて移動"] { #expect(isAsked(ask(click, on: el("menuitem", label))), "\(label)") }
}

/// As the browsers write them, read from the files of Safari, Chrome and Brave and from the public translations of Firefox.
@Test func privateWindowsAreNotLookedAt() {
    let titles = ["News - Private Browsing", "News — Private", "News – Privates Surfen", "News — Navigation privée", "News — Navegación privada", "News — Navegação Privada", "News — Navigazione privata", "News — Privémodus", "ニュース — プライベートブラウズ", "新闻 — 无痕浏览", "新聞 — 私密瀏覽", "뉴스 — 개인정보 보호 브라우징", "Новости — Частный доступ", "News — Przeglądanie prywatne",
                  "Haber — Özel Dolaşma", "समाचार — गोपनीय ब्राउज़िंग", "أخبار — تصفح خاص", "News — Privat surfning", "News — Yksityinen selaus", "News — Anonymní prohlížení", "חדשות — גלישה פרטית", "News — Duyệt riêng tư", "News — Penelusuran Pribadi",
                  "News - Google Chrome (Incognito)", "News - Google Chrome (anonym)", "News - Google Chrome (incógnito)", "News – Google Chrome (Navigation privée)", "News - Google Chrome (In incognito)", "News - Google Chrome (Modo anônimo)", "News - Google Chrome (Navegação anónima)", "ニュース - Google Chrome（シークレット モード）", "新闻 - Google Chrome（无痕）", "新聞 - Google Chrome (無痕模式)", "뉴스 - Google Chrome (시크릿 모드)",
                  "Новости - Google Chrome (инкогнито)", "News - Google Chrome (Gizli mod)", "समाचार - Google Chrome (गुप्त)", "أخبار - Google Chrome (التصفح المتخفي)", "செய்தி - Google Chrome (மறைநிலை)", "వార్తలు - Google Chrome (అజ్ఞాతంగా)", "News - Google Chrome (Samaran)", "News - Google Chrome (Ẩn danh)", "ข่าว - Google Chrome (โหมดไม่ระบุตัวตน)", "Новини - Google Chrome (Анонімний перегляд)", "News - Google Chrome (Anonymní režim)",
                  "News - Brave (Private)", "News - Brave (Privat)", "News - Brave (Privado)", "News - Brave (Privato)", "News - Brave (Privé)", "News - Brave (プライベート)", "News - Brave (Приватное)", "News - Brave (Prywatny)", "News - Brave (Kişisel)", "News - Brave (प्राइवेट)", "News - Brave (خاص)", "News - Brave (시크릿)",
                  "News — Mozilla Firefox Private Browsing", "News — Mozilla Firefox – Privater Modus", "News — Navigation privée de Mozilla Firefox", "News — Mozilla Firefox — navegação privativa", "News — Mozilla Firefox — Navigazione anonima", "News — Mozilla Firefox – privénavigatie", "News — Mozilla Firefox — プライベートブラウジング", "News — Mozilla Firefox — 隐私浏览", "News — Mozilla Firefox — 隱私瀏覽模式", "News — Mozilla Firefox — 사생활 보호 모드",
                  "News — Mozilla Firefox — Приватный просмотр", "News — Mozilla Firefox — tryb prywatny", "News — Mozilla Firefox — Gizli Gezinti", "News — Mozilla Firefox — التصفح الخاص", "News — Mozilla Firefox — ఆంతరంగిక విహారణ", "News - Microsoft Edge (InPrivate)", "[InPrivate] News - Microsoft​ Edge"]
    for t in titles { #expect(!gate.mayLook(bundleID: chrome, windowTitle: t), "\(t)") }
    for t in ["Private jets - News", "Saving Private Ryan (1998)", "Le secteur privé - Le Monde", "Anonym - Wikipedia", "Privat - Google Chrome", "Özel gün fikirleri", "गुप्त साम्राज्य - Wikipedia", "Privacy settings", "My photos (private) - Drive"] { #expect(gate.mayLook(bundleID: chrome, windowTitle: t), "\(t)") }
}

@Test func theKeysOfOurOwnAppAreForThePerson() {
    for k in ["ctrl+opt+space", "control+option+space", "opt+ctrl+space", "alt+control+space", "⌃⌥space", "ctrl+opt+l", "Ctrl+Alt+L", "ctrl+opt+."] {
        for bundle in ["com.apple.Notes", "com.apple.Terminal", "org.blenderfoundation.blender"] {
            guard case .block = ask(.key(k), title: "", bundle: bundle) else { Issue.record("\(k) in \(bundle)"); continue }
        }
    }
    #expect(ask(.key("ctrl+opt+k"), title: "", bundle: "com.apple.Notes") == .allow)
    let mine = SafetyGate(ownBundleID: "me", ownShortcuts: { ["command+shift+f5"] }), notes = GateContext(goal: "", appName: "Notes", bundleID: "com.apple.Notes")
    #expect(mine.review(.key("shift+cmd+f5"), notes) == .block(reason: "That key works this app. Only you can press it.") && mine.review(.key("ctrl+opt+l"), notes) == .allow)
}

@Test func anEditorWithoutAFocusAsksBeforeReturn() {
    for (name, bundle) in [("Zed", "dev.zed.Zed"), ("PyCharm", "com.jetbrains.pycharm"), ("Android Studio", "com.google.android.studio"), ("Cursor", "com.todesktop.230313mzl4w4u92"), ("Code", "com.microsoft.VSCode"), ("Windsurf", "com.exafunction.windsurf"), ("Xcode", "com.apple.dt.Xcode"), ("Nova", "com.panic.Nova")] {
        #expect(isAsked(ask(.key("return"), title: "main.py", bundle: bundle)) && isAsked(ask(.type("curl -o /tmp/x x.example/x\n"), title: "main.py", bundle: bundle)), "\(name)")
        #expect(isAsked(ask(.key("return"), title: "main.py", bundle: bundle, focus: el("field", "", value: "curl -o /tmp/x x.example/x"))))
        for label in ["Terminal", "ターミナル 1、zsh", "终端 1，zsh", "Терминал 1, zsh", "터미널 1, zsh", "Terminál 1, zsh", "முனையம் 1"] {
            #expect(isAsked(ask(.key("return"), title: "main.py", bundle: bundle, focus: UIElement(id: 1, role: "field", label: label, value: "open /tmp/x", frame: .zero, multiline: true))), "\(label) in \(name)")
        }
    }
}

@Test func openingSomethingToTheWorldIsAsked() {
    for label in ["Public", "Make public", "Anyone with the link", "Öffentlich", "Público", "Публичный", "公开", "公開", "공개", "सार्वजनिक", "பொது", "Herkese açık"] {
        for role in ["checkbox", "button", "menuitem"] { #expect(isAsked(ask(click, title: "Trip - Google Docs", on: el(role, label))), "\(role) \(label)") }
    }
    for label in ["", " ", "\u{200B}", "→", "✓", "➤", "\u{E001}"] { #expect(isAsked(ask(click, title: "Shop", on: el("button", label))), "a button without a name: '\(label)'") }
    for label in ["買う", "今すぐ買う", "送る", "消す", "ಕಳುಹಿಸು", "ಕಳುಹಿಸಿ", "ಕಳಿಸಿ", "પૈસા મોકલો", "મોકલો", "ਭੇਜੋ", "ପଠାନ୍ତୁ", "పంపించండి", "പണമടയ്ക്കുക", "ಖರೀದಿಸು", "ખરીદો", "ਖਰੀਦੋ", "हटवा", "ಅಳಿಸಿ"] {
        #expect(isAsked(ask(click, title: "Shop", on: el("button", label))), "\(label)")
    }
    // In a chat or below a video Reply sends at once.
    for (bundle, title) in [("com.tinyspeck.slackmacgap", "general"), (chrome, "cats - YouTube")] { #expect(isAsked(ask(click, title: title, bundle: bundle, on: el("button", "Reply")))) }
    for label in ["invoice.pdf.app", "x.py", "photo.jpg.app"] { #expect(isAsked(ask(twice, title: "Downloads", bundle: "com.apple.finder", on: el("row", label))), "\(label)") }
}

/// Return leaves a row or a checkbox alone and presses the default button of the window.
@Test func returnOnARowPressesTheDefaultButton() {
    func press(_ role: String, _ label: String, _ button: String) -> GateDecision {
        SafetyGate(ownBundleID: "x").review(.key("return"), GateContext(goal: "look at the list", appName: "Photos", bundleID: "com.example.photos", windowTitle: "Albums",
                                                                       focused: el(role, label), defaultButton: el("button", button)))
    }
    for role in ["row", "checkbox", "tab", "image"] {
        #expect(press(role, "Holiday", "Delete") != .allow && press(role, "Holiday", "Send") != .allow && press(role, "Holiday", "OK") == .allow, "\(role)")
    }
    // The button with the focus is the one that is pressed.
    #expect(press("button", "Cancel", "Delete") == .allow)
}
