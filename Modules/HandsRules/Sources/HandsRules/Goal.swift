import Foundation

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map { Text.clean(String($0)) }) }

/// What the person said, to compare an action with. Text from a page or a mail is never in it.
struct Goal {
    let words: [String]
    private let text: String

    init(_ goal: String) {
        text = Text.clean(goal)
        words = Text.words(text)
    }

    private static let endings = set("s es e d ed n en er r ing ly")

    /// "cat" in the goal covers "cats" elsewhere, and the other way round. Any other letters at the end could carry something.
    func has(_ word: String) -> Bool {
        // Chinese and Japanese write no spaces between the words.
        if !word.utf8.allSatisfy({ $0 < 0x80 }), Text.holds(text, word) { return true }
        return words.contains { said in
            if said == word { return true }
            if word.count >= 3, Text.begins(said, word), said.count - word.count <= 3 { return true }
            return said.count >= 3 && word.hasPrefix(said) && Self.endings.contains(String(word.dropFirst(said.count)))
        }
    }

    /// These words stand side by side in what they said, in this order. Picked one by one, their own words could spell something out.
    func saysTogether(_ picked: [String]) -> Bool {
        let own = words.filter { !Self.small.contains($0) || picked.contains($0) }
        guard picked.count > 1 else { return true }
        if picked.count > own.count { return false }
        return (0...(own.count - picked.count)).contains { i in zip(picked, own[i...]).allSatisfy { p, w in p == w || (p.count >= 3 && Text.begins(w, p)) || (w.count >= 3 && Text.begins(p, w)) } }
    }
    private func holds(_ list: [String]) -> Bool { list.contains { Text.holds(text, $0) } }

    // MARK: sites

    /// A wish to search, not only a question.
    private static let searching = set("search find look google shop buy news weather price prices directions play watch compare buscar busca suche suchen cherche chercher cerca найди поиск தேடு தேடி thedu khojo खोजो खोज ढूंढो ابحث")
    private static let joinedSearching = ["搜索", "搜尋", "検索", "검색", "ค้นหา", "找", "探し", "찾"].map(Text.clean)
    var asksToSearch: Bool { words.contains(where: Self.searching.contains) || holds(Self.joinedSearching) }
    /// They asked to search, and these are their words for it.
    func isSearch(for typed: String) -> Bool { (asksToSearch || words.contains(where: Self.finding.contains)) && covers(typed) }
    private static let finding = set("pesquisa pesquise pesquisar procura procure procurar recherche rechercher chercher cherchez busque such suchst cerco ricerca zoek zoeken ищи найти пошукай знайди szukaj wyszukaj znajdź ara bul ابحثي جد dhoondo dhundo sök leta søg søk hae etsi hledej caută cari carikan tìm αναζήτησε ψάξε βρες חפש")
    private static let looking = set("search find look google show buy news weather price prices directions play watch learn who when where how why which define convert compare best tutorial buscar busca suche suchen cherche chercher cerca найди поиск தேடு தேடி खोजो खोज ढूंढो 搜索 検索 검색 ابحث")
    var mayWantToSearch: Bool {
        // Words in another script cannot be compared with the ones in the link.
        words.isEmpty || words.contains(where: Self.looking.contains) || text.unicodeScalars.contains { $0.properties.isAlphabetic && !$0.isASCII }
    }

    /// Never "from", "with" or a plain "to": a person stands there. "Go to" names a place.
    private static let beforePlace = set("on open visit via using site website en auf sur su na in в на no"), going = set("go goto navigate switch head back")
    private static let afterPlace = set("site website com la ku open pannu app ல இல் ஓபன்")
    private static let ordinary = set("""
        page pages site web website link links mail email message messages news this that it the summary data file files photo photos video videos music document docs report search store shop today weather map maps \
        calendar note notes chat text word words book books game games online home work task tasks list help info blog post posts article image picture screen window top bottom next first last left right
        """)

    /// "shop.co" is not named by "open shop.com".
    private func says(_ host: String) -> Bool {
        var from = text.startIndex
        while let r = text.range(of: host, range: from..<text.endIndex) {
            let before = r.lowerBound == text.startIndex ? nil : text[text.index(before: r.lowerBound)], after = text[r.upperBound...].first, next = text[r.upperBound...].dropFirst().first
            let joins = { (c: Character?) in c.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } ?? false }
            if !joins(before), before != "@", before != "." || host.hasPrefix("www."), !joins(after), !(after == "." && joins(next)) { return true }
            from = r.upperBound
        }
        return false
    }

    /// "youtube" names www.youtube.com, but not youtube.evil.example, and "google" does not name docs.google.com.
    func names(_ host: String) -> Bool {
        if says(host) { return true }
        var labels = host.split(separator: ".").map(String.init)
        guard labels.count > 1 else { return false }
        let two = labels.count > 2 && labels[labels.count - 1].count == 2 && ["co", "com", "org", "net", "gov", "ac", "edu"].contains(labels[labels.count - 2])
        labels.removeLast(two ? 2 : 1)
        let site = labels.removeLast()
        let before = labels.filter { !["www", "m", "mobile"].contains($0) && $0.count != 2 }
        let known = Words.sites.contains { name, home in
            (home == host || home == host.replacingOccurrences(of: "www.", with: "") || (before.isEmpty && home.split(separator: ".").first.map(String.init) == site)) && says(name: name)
        }
        if known { return true }
        // Anyone can own page.example. The word alone is not the site: it must stand where a place is named.
        return words.indices.contains { i in
            guard words[i] == site, !Self.ordinary.contains(site) else { return false }
            return (i > 0 && Self.beforePlace.contains(words[i - 1])) || (i > 1 && words[i - 1] == "to" && Self.going.contains(words[i - 2])) || (i + 1 < words.count && Self.afterPlace.contains(words[i + 1]))
        } && before.allSatisfy(words.contains)
    }

    /// "Gmail" and "யூடியூப்ல": other names of a site, also with an ending.
    private func says(name: String) -> Bool {
        let folded = words.map(Text.fold), parts = name.split(separator: " ").map(String.init)
        return folded.indices.contains { i in i + parts.count <= folded.count && zip(parts, folded[i...]).allSatisfy { $1 == $0 || (!$0.utf8.allSatisfy { $0 < 0x80 } && Text.begins($1, Text.stem($0))) } }
    }

    /// "shop.example" is also the address of www.shop.example, but not of shop.example.net.
    private func says(address host: String) -> Bool {
        let labels = host.split(separator: ".")
        return labels.indices.dropLast().contains { says(labels[$0...].joined(separator: ".")) }
    }

    // MARK: writing into a page

    /// The words of the person, or a few small ones between them.
    func covers(_ typed: String) -> Bool {
        let said = Text.words(Text.clean(typed))
        return !said.isEmpty && said.allSatisfy { has($0) || Self.small.contains($0) }
    }
    private static let small = set("a an the and or of in on at for to with is are best near me de la el le les der die das und et y e o")

    /// They sent us to a site that is well known, and the page is on it. Its title counts only when the browser tells no host.
    /// Any other site counts when they said its address and want something written there: a page that is only read gets nothing.
    func names(titled title: String, on host: String?) -> Bool {
        if let host { return Words.sites.contains { says(name: $0) && Site.isHome($1, of: host, for: self) } || (asksToWriteHere && says(address: host)) }
        let t = " " + Text.words(Text.clean(title)).map(Text.fold).joined(separator: " ") + " "
        return Words.sites.keys.contains { t.contains(" \($0) ") && says(name: $0) }
    }

    /// These are also things: "read the post", "my last order". They count where a wish begins.
    private static let ambiguous = set("text answer comment post message mail email book order note add set update edit form request plan sign log")
    private static let begins = set("and then to please also now just kindly or can you will lets")
    private static let writing = set("""
        fill type write enter reply respond tweet send message ask register signup subscribe apply reserve submit complete create draft compose paste insert rename schedule publish tag invite \
        trag schreib schreibe schreiben fülle füll ausfüllen eintragen trage eingeben tippe antworte erstelle buche écris écrire écrivez remplis remplir remplissez saisis saisir tape réponds répondre crée créer réserve \
        escribe escribir escriba rellena rellenar llena llenar completa completar introduce responde responder crea crear reserva escreve escreva escrever preenche preencha preencher digite digita digitar responda cria crie \
        scrivi scrivere compila compilare inserisci inserire rispondi rispondere creare prenota schrijf schrijven typ vul invullen beantwoord maak boek \
        напиши написать заполни заполнить введи ввести ответь ответить создай создать забронируй напечатай заповни відповідь створи napisz wypełnij wpisz odpowiedz utwórz zarezerwuj \
        yaz yazın doldur doldurun gir girin yanıtla cevapla oluştur اكتب املأ أدخل ادخل رد أنشئ احجز लिखो लिखें लिखिए लिख भरो भरें भरिए टाइप जवाब बनाओ बनाएं লিখো লিখুন পূরণ টাইপ రాయి రాయండి నింపు నింపండి టైప్ ಬರೆ ಬರೆಯಿರಿ ತುಂಬು ತುಂಬಿ ಟೈಪ್ എഴുതുക എഴുതൂ പൂരിപ്പിക്കുക ടൈപ്പ് लिहा भरा લખો ભરો ટાઇપ ਲਿਖੋ ਭਰੋ لکھو لکھیں بھریں \
        likho likh bharo bhar ezhuthu ezhudhu eluthu nirappu niruppu ezhudu எழுது எழுதவும் எழுதுங்க எழுதி நிரப்பு நிரப்பவும் நிரப்புங்க நிரப்பி டைப் ஃபில் பதில் ரிப்ளை உருவாக்கு \
        tulis tuliskan isikan ketik balas buat buatkan viết điền nhập skriv fyll fyld udfyld svara svar kirjoita täytä vastaa napiš vyplň odpověz napíš vyplň írj írd töltsd válaszolj scrie completează răspunde γράψε συμπλήρωσε απάντησε כתוב מלא הקלד ענה
        """)
    /// Written without spaces between the words.
    private static let joinedWriting = ["写一", "写个", "写封", "写信", "写下", "写上", "帮我写", "寫", "填写", "填上", "填表", "填好", "填入", "输入", "輸入", "回复", "回覆", "打字", "書いて", "書く", "入力", "記入", "返信",
                                         "써줘", "써 줘", "쓰기", "입력", "작성", "답장", "채워", "เขียน", "กรอก", "พิมพ์", "ตอบ", "trả lời", "isi formulir"].map(Text.clean)

    private static let filling = set("""
        fill enter form signup register sign apply reserve book buy order complete insert füll fülle ausfüllen eintragen trage formular remplis remplir remplissez formulaire rellena rellenar llena llenar completa completar formulario preenche preencha preencher formulário compila compilare modulo \
        vul invullen formulier заполни заполнить форму анкету заповни wypełnij formularz doldur doldurun form formu املأ نموذج النموذج भरो भरें भरिए फॉर्म পূরণ ফর্ম నింపు నింపండి ఫారం ತುಂಬು ತುಂಬಿ ಫಾರ್ಮ್ പൂരിപ്പിക്കുക ഫോം भरा ભરો ફોર્મ ਭਰੋ ਫਾਰਮ بھریں فارم bharo bhar nirappu niruppu \
        நிரப்பு நிரப்பவும் நிரப்புங்க நிரப்பி ஃபார்ம் ஃபார்மை ஃபில் படிவம் படிவத்தை isikan formulir isi điền mẫu fyll fyld udfyld täytä lomake vyplň formulář töltsd completează συμπλήρωσε מלא טופס
        """)
    private static let joinedFilling = ["填", "表单", "表單", "表格", "記入", "入力", "フォーム", "입력", "작성", "양식", "채워", "กรอก"].map(Text.clean)
    private static let mail = set("mail email emails correo courriel mensaje mensagem messaggio message nachricht bericht письмо сообщение лист wiadomość mesaj رسالة मेल ईमेल मैसेज संदेश মেইল மெயில் மெயிலை மெசேஜ் pesan surat tin")

    private static let sending = set("""
        send reply respond tweet message share post forward antworte antworten antwort schick schicke sende réponds répondre répondez envoie envoyer responde responder responda envía envia manda rispondi rispondere invia beantwoord stuur ответь ответить отправь відповісти надішли odpowiedz wyślij yanıtla cevapla gönder \
        رد أرسل ارسل जवाब भेजो भेजें भेज জবাব পাঠাও సమాధానం పంపు ಉತ್ತರ ಕಳುಹಿಸು മറുപടി അയയ്ക്കൂ उत्तर पाठव જવાબ મોકલો ਜਵਾਬ ਭੇਜੋ جواب بھیجو bhejo bhej anuppu anupu anuppidu அனுப்பு அனுப்பவும் அனுப்புங்க பதில் ரிப்ளை balas kirim gửi svara svar vastaa lähetä odpověz odpověď pošli odpovedz válaszolj küldd răspunde trimite απάντησε στείλε ענה שלח
        """)
    private static let joinedSending = ["返信", "送って", "送信", "回复", "回覆", "发送", "发给", "發送", "答え", "답장", "보내", "ตอบ", "ส่ง", "trả lời"].map(Text.clean)

    /// "Fill in the form", "sign up", "book it": the text goes into fields.
    var asksToFill: Bool { wishes(Self.filling.subtracting(Self.ambiguous), Self.filling.intersection(Self.ambiguous)) || holds(Self.joinedFilling) }

    /// "Reply to Kumar", "write a mail to Anna": only a place for messages is meant to get that text, no other page.
    var asksOnlyToSend: Bool {
        !asksToFill && (words.contains { Self.mail.contains($0) || Self.sending.contains($0) } || holds(Self.joinedSending))
    }

    /// "Write a post": for a blog, though a post is also something that is sent.
    var asksForAPost: Bool { words.contains { ["post", "blog", "article"].contains($0) } && !words.contains { ["reply", "respond", "answer", "send", "mail", "email", "message", "forward"].contains($0) } }

    /// They asked to write, fill in, answer: a page is meant to get text.
    var asksToWrite: Bool {
        wishes(Self.writing, Self.ambiguous) || asksToPaste || holds(Self.joinedWriting) || (["send", "reply", "share", "post"].contains(Acts.verb(in: words.indices.filter { !isQuestioned($0) }.map { words[$0] })) && !words.contains { Answers.negates(Heard($0)) })
    }

    /// The text belongs into the page that is open, not into a note, a list or another service: "read this page and write it in my notes".
    var asksToWriteHere: Bool {
        guard asksToWrite, !asksOnlyToSend, !isForAnotherPlace else { return false }
        let fills = asksToFill
        return !words.indices.contains { i in Self.papers.contains(words[i]) && !(fills && isSource(i)) } && !words.contains { (!fills && (Self.elsewhere.contains($0) || Self.reading.contains($0))) } && !(holds(Self.joinedReading) && !fills)
    }
    /// "Fill it in from my excel sheet": the sheet is where it comes from.
    private func isSource(_ i: Int) -> Bool { words[max(0, i - 3)..<i].contains(where: Self.from.contains) }
    private static let from = set("from with using aus mit desde con avec da dal из с från fra uit z ze")
    /// "Add this to my calendar", "set a reminder for this", "write to Kumar", "ask Claude about this page".
    private var isForAnotherPlace: Bool {
        words.indices.contains { i in
            let next = i + 1 < words.count ? words[i + 1] : "", then = i + 2 < words.count ? words[i + 2] : ""
            if Self.keeping.contains(words[i]) { return !asksToFill }
            if ["about", "from"].contains(words[i]) { return ["this", "the", "that"].contains(next) && (["page", "site", "website", "article"].contains(then) || (then.isEmpty && next != "the")) && !words.contains { ["comment", "review", "feedback", "form", "question"].contains($0) } }
            return words[i] == "write" && next == "to" && !["this", "the", "that", "a", "it", "my", "here", ""].contains(then)
        }
    }
    private static let keeping = set("""
        calendar reminder reminders kalender erinnerung calendrier agenda rappel calendario recordatorio calendário lembrete promemoria herinnering календарь напоминание календар нагадування kalendarz przypomnienie takvim hatırlatıcı تقويم تذكير कैलेंडर रिमाइंडर காலண்டர் காலண்டர்ல காலண்டரில் காலண்டருக்கு காலெண்டர் காலெண்டர்ல காலெண்டரில் நாட்காட்டி நாட்காட்டியில் ரிமைண்டர் நினைவூட்டல் kalendar pengingat lịch \
        claude chatgpt gemini notion evernote
        """)
    private static let papers = set("spreadsheet spreadsheets sheet sheets excel notion docs evernote onenote")
    private static let elsewhere = set("""
        down note notes list summary report translation table document file prices says said copy extract collect notiz notizen liste zusammenfassung notas nota lista resumen résumé notes riassunto resumo appunti заметки заметку список конспект notatki listę notlar özet liste ملاحظات ملخص قائمة नोट नोट्स सूची सारांश \
        குறிப்பு குறிப்பில் பட்டியல் சுருக்கம் catatan daftar ringkasan
        """)
    private static let reading = set("""
        read reading translate translation summarise summarize summary summaries explain describe lies lese lesen vorlesen übersetze übersetzen zusammenfassen zusammenfassung erkläre lis lire traduis traduire résume résumé résumer explique lee leer traduce traducir resume resumen resumir explica \
        leggi leggere traduci tradurre riassumi riassunto spiega leia ler traduza traduzir resuma resumo lees vertaal samenvatting читай прочитай прочти переведи перевести объясни прочитать przeczytaj przetłumacz oku çevir özetle اقرأ ترجم لخص पढ़ो पढ़ें पढो अनुवाद सारांश படி வாசி மொழிபெயர் சுருக்கம் \
        padi vaasi vasi padhi padho baca terjemahkan ringkas đọc dịch läs översätt læs les
        """)
    private static let joinedReading = ["读", "讀", "翻译", "翻譯", "总结", "總結", "読", "翻訳", "要約", "읽", "번역", "요약", "อ่าน", "แปล", "สรุป"].map(Text.clean)
    private static let opening = set("""
        show check see look open view tell what says say means mean listen öffne öffnen zeig zeige ouvre ouvrir montre abre abrir muestra apri mostra abra toon открой покажи otwórz pokaż aç göster افتح खोलो दिखाओ திற காட்டு kaattu thira kholo dikhao buka mở
        """)
    private static let joinedOpening = ["看看", "打开", "打開", "開い", "열어", "เปิด"].map(Text.clean)

    /// Read, translate, sum up, show, open: no page needs text for that, not even the person's own words.
    var asksOnlyToRead: Bool { !asksToWrite && !asksToSearch && (words.contains { Self.reading.contains($0) || Self.opening.contains($0) } || holds(Self.joinedReading) || holds(Self.joinedOpening)) }

    /// "Make a poster", "shorten this": work on a document, for a page that is one.
    var asksToEdit: Bool {
        words.indices.contains { i in
            if isDenied(i) { return false }
            if ["make", "design", "build", "prepare"].contains(words[i]), i + 1 < words.count { return !words.contains { Self.reading.contains($0) || Self.elsewhere.contains($0) } }
            return (i == 0 || Self.begins.contains(words[i - 1])) && Self.editing.contains(words[i])
        }
    }
    private static let editing = set("fix correct shorten lengthen rewrite rephrase improve polish change replace continue finish expand extend format bold underline highlight capitalize capitalise number sort korrigiere kürze ändere corrige raccourcis améliore corrige acorta cambia mejora correggi accorcia исправь сократи измени மாத்து திருத்து சரிசெய்")

    /// "Put the prices into my google sheet", "copy this to notion". It counts only for a place that is named, or that was open.
    var asksToPut: Bool {
        words.indices.contains { i in
            ["put", "copy", "save", "move", "log", "record", "stick", "drop"].contains(words[i]) && !isDenied(i) && words[(i + 1)...].contains { ["in", "into", "on", "onto", "to", "here"].contains($0) }
        }
    }

    /// "Put 120 in B4".
    var namesCell: Bool {
        (asksToPut || asksToWrite) && words.indices.contains { i in
            guard words[i].range(of: "^[a-z]{1,2}[1-9][0-9]{0,3}$", options: .regularExpression) != nil, i + 1 == words.count || !Self.paper.contains(words[i + 1]) else { return false }
            return (i > 0 && Self.beforeACell.contains(words[i - 1])) || (i + 1 < words.count && Self.behindACell.contains(words[i + 1]))
        }
    }
    /// "The A4 paper" is no place in a table.
    private static let paper = set("paper size sheet sheets format page pages landscape portrait print printer papier seite papel feuille carta")
    private static let beforeACell = set("in into at cell from to en dans nella nel em w в celda cellule zelle cella célula ячейка")
    private static let behindACell = set("cell la le il ல இல் mein me में मे ko को")

    /// "What is 48 times 29", "work out 19 percent of 4820".
    var calculates: Bool { words.contains(where: Self.reckoning.contains) && words.contains { $0.contains(where: \.isNumber) } }
    private static let reckoning = set("calculate calculator calc compute plus minus times multiply multiplied divide divided percent subtract sum add rechne berechne mal geteilt prozent calcule calculer fois moins divisé pourcent calcula calcular más menos dividido porciento calcola più meno diviso percento bereken keer min gedeeld procent посчитай умножить разделить плюс минус процентов kanakku kootu kazhi perukku கூட்டு கழி பெருக்கு கணக்கு")

    /// "Tell the team I am late": a message, but not "tell me what it says".
    var asksToTell: Bool {
        words.indices.dropLast().contains { Self.telling.contains(words[$0]) && !isDenied($0) && !["me", "us", "what", "how", "why", "if", "about", "mir", "uns", "was", "moi", "me", "nous", "мне", "нам"].contains(words[$0 + 1]) }
    }
    private static let telling = set("tell say sag sage dis dites dile diles digli diga скажи powiedz söyle bilang bolo bol कहो बोलो sollu சொல்லு")

    /// They named one of the assistants and want something from it.
    var asksAssistant: Bool {
        words.contains(where: Self.asking.contains) && !words.indices.contains { Self.asking.contains(words[$0]) && isDenied($0) }
    }
    /// "Ask ChatGPT what a noun is": they named it, and the page is that one.
    func asksAssistantByName(titled title: String, on host: String?) -> Bool {
        asksAssistant && words.contains(where: ["chatgpt", "claude", "gemini", "perplexity"].contains) && names(titled: title, on: host)
    }
    private static let asking = set("ask get give plan explain translate summarise summarize find tell make create draft write what how why help suggest frag frage pregunta demande chiedi спроси கேளு kelu poochho पूछो")

    /// "Don't fill it in", "without writing", "fill pannadha". A "not" that comes later belongs to the text: "write that I am not coming".
    private func isDenied(_ i: Int) -> Bool {
        isQuestioned(i) || words[max(0, i - 3)..<i].contains { Answers.negates(Heard($0)) } || words[(i + 1)...].prefix(2).contains { w in Answers.negates(Heard(w)) && !["not", "never", "dont", "without", "cant", "wont"].contains(w) && Answers.isIndian(w) }
    }

    /// "What did he write", "how do I answer this": they want to know something. After "and" comes a new wish.
    private func isQuestioned(_ i: Int) -> Bool {
        guard let j = words[..<i].lastIndex(where: Self.questioning.contains) else { return false }
        return !words[j..<i].contains(where: Self.joining.contains)
    }
    private static let questioning = set("what who whom whose which how why did does was were wer wie warum welche welcher qui comment pourquoi quién quien cómo como porqué chi come perché quem кто что как почему என்ன யார் எப்படி ஏன் enna yaar yaaru eppadi epdi yen kya kisne kaun kaise क्या किसने कौन कैसे")
    private static let joining = set("and then und dann et puis y luego e poi и потом aur phir और फिर appuram apram அப்புறம் பிறகு")

    /// Words for a search field. On a page that nobody knows, whoever labels a field "Search" reads them too.
    func fitsSearch(_ typed: String, known: Bool) -> Bool {
        if words.isEmpty { return true }
        let said = Text.words(Text.clean(typed)), hits = said.filter { $0.count > 2 && has($0) }, others = said.filter { !has($0) && !Self.small.contains($0) }
        if known, asksToSearch || (mayWantToSearch && !asksOnlyToRead) { return true }
        // Words in another script cannot be compared.
        if asksToSearch, hits.isEmpty, text.unicodeScalars.contains(where: { $0.properties.isAlphabetic && !$0.isASCII }) { return said.count <= 3 && !typed.contains(where: \.isNumber) }
        return !hits.isEmpty && others.count <= 1 && !asksOnlyToRead
    }

    /// A thing that is named after an act is not a wish: "read the mail about the upload".
    private func wishes(_ sure: Set<String>, _ unsure: Set<String>) -> Bool {
        words.indices.contains { i in
            (sure.contains(words[i]) && !isThing(i) || (unsure.contains(words[i]) && (i == 0 || Self.begins.contains(words[i - 1])))) && !isDenied(i)
        }
    }
    private static let pointing = set("the a an this that my your his her their our its last first new latest about failed every each no any der die das mein le la les mon ma el los las mi il lo mio")
    private func isThing(_ i: Int) -> Bool { i > 0 && Self.pointing.contains(words[i - 1]) }

    // MARK: two places

    /// Something goes into this place: they want text written, sent or put somewhere, and named its address, the service or the app.
    func namesTarget(_ place: Surface) -> Bool {
        if asksAssistant, words.contains(where: ["chatgpt", "claude", "gemini", "perplexity"].contains), names(place) { return true }
        guard asksToWrite || asksToTell || asksToPut || wishes(Self.sending.subtracting(Self.ambiguous), Self.sending.intersection(Self.ambiguous)) || holds(Self.joinedSending) else { return false }
        if place.host.map({ says(address: $0) }) ?? false || names(place) { return true }
        guard place.isChat || place.host.map({ Site.belongs($0, to: Site.social) }) ?? false else { return false }
        return holds(Self.joinedSending) || words.contains { ["chat", "chats", "conversation"].contains($0) || Self.sending.contains($0) || Self.telling.contains($0) || (Self.mail.contains($0) && !Self.letters.contains($0)) }
    }
    /// Something is taken from this place: they named it, or what is kept there. "Send" names the chat that it goes to, and not the one it comes from.
    /// - Parameter wasThere: they were in this place when they asked, so "this" and "it" mean what is there.
    func namesSource(_ place: Surface, wasThere: Bool) -> Bool {
        if (wasThere && points) || place.host.map({ names($0) || says(address: $0) }) ?? false || names(place) { return true }
        let isIn = { (homes: Set<String>) in place.host.map { Site.belongs($0, to: homes) } ?? false }
        if place.isMail || isIn(Site.mail) { return words.contains(where: Self.letters.contains) }
        if place.isChat || isIn(Site.social) { return words.contains { ["chat", "chats", "conversation"].contains($0) || (Self.mail.contains($0) && !Self.letters.contains($0)) } }
        return (isIn(Site.paper) || !place.isBrowser) && words.contains { Self.papers.contains($0) || Self.keeping.contains($0) || Self.stores.contains($0) }
    }
    private func names(_ place: Surface) -> Bool {
        if let host = place.host { return Words.sites.contains { says(name: $0) && Site.isHome($1, of: host, for: self) } }
        let app = Text.words(Text.clean(place.appName)).filter { !["microsoft", "apple", "google", "adobe"].contains($0) }
        return !place.isBrowser && !app.isEmpty && app.allSatisfy(has)
    }
    private var points: Bool { words.contains(where: Self.pointers.contains) || holds(["这", "這", "これ", "この", "それ", "이거", "이걸", "이것", "นี้"]) }
    private static let pointers = set("""
        this that it these those page article dies diese dieses diesen das es esto eso esta este lo ce cette ça ceci cela le la questo questa isso isto dit deze это эту этот эти его це цю to ten tę bu bunu şu şunu هذا هذه यह ये इसे इस इसको এটা এই idhu idha itha adha ise isko yeh ye \
        இது இதை இத இந்த அதை அத ini itu này denna detta det den
        """)
    /// "Paste it here", after a wish to copy something: they know that it is on the clipboard.
    var asksToPaste: Bool { wishes(Self.pasting, []) || holds(["粘贴", "貼上", "貼り付け", "ペースト", "붙여", "วาง"]) }
    private static let pasting = set("""
        paste einfügen einfuegen füge coller colle collez pegar pega pégalo pegue colar incollare incolla plakken plak вставить вставь вставити встав wklej wkleić yapıştır الصق चिपकाओ चिपकाएं पेस्ट ஒட்டு ஒட்டவும் பேஸ்ட் ottu tempel tempelkan dán \
        klistra liitä vlož illeszd lipește
        """)
    /// The page or the app that they were in when they asked is where it goes.
    var asksForItHere: Bool { asksToFill || words.contains(where: Self.here.contains) || holds(["这里", "這裡", "ここ", "여기"]) }
    private static let here = set("here hier aquí acá ici aqui qui здесь сюда тут сюди burada buraya هنا यहाँ यहां yahan yahaan inga inge இங்க இங்கே இங்கு disini đây")
    /// Mail, and no other messages.
    private static let letters = set("""
        mail mails email emails inbox gmail outlook correo courriel письмо письма почта почты лист मेल ईमेल মেইল மெயில் மெயிலை மெயிலில் மெயிலிலிருந்து மெயில்ல surat posta posteingang bandeja
        """)
    /// Things that the person keeps, to take something out of.
    private static let stores = set("""
        note notes doc document table calendar file files contacts notiz notizen dokument tabelle datei kontakte tableau fichier notas documento tabla archivo contactos planilha arquivo contatos appunti tabella contatti rubrica notities bestand \
        заметки заметок документ таблица таблицы файл контакты notatki notatek tabela plik notlar notlarım belge tablo dosya ملاحظات مستند جدول ملف नोट नोट्स दस्तावेज़ फ़ाइल குறிப்பு குறிப்பில் குறிப்பிலிருந்து ஆவணம் ஃபைல் நோட்ஸ் catatan dokumen berkas ghi
        """)

    // MARK: files

    private static let uploading = set("""
        upload attach reupload hochladen anhängen téléverse téléverser adjunta adjuntar anexa anexar anexe allega allegare uploaden bijvoegen прикрепи прикрепить прикріпи załącz dołącz wgraj ارفع أرفق अपलोड अटैच संलग्न আপলোড అప్లోడ్ ಅಪ್ಲೋಡ್ അപ്ലോഡ് અપલોડ ਅੱਪਲੋਡ பதிவேற்று பதிவேற்றவும் இணை இணைக்கவும் அப்லோட் அட்டாச் unggah lampirkan ladda bifoga vedhæft liitä nahraj přilož feltölt csatold încarcă atașează
        """)
    private static let joinedUploading = ["上传", "上傳", "附上", "附件", "アップロード", "添付", "업로드", "첨부", "อัปโหลด", "แนบ", "tải lên", "đính kèm", "muat naik", "last opp", "legg ved"].map(Text.clean)
    private static let giving = set("send share post add import submit put insert give use lade hänge joins joindre charge sube subir suba carga cargar carrega carregar carica caricare загрузи загрузить завантаж prześlij yükle ekle change set ajoute ajouter ajoutez añade agrega adiciona adicione aggiungi füge voeg добавь додай dodaj envie enviar envía manda envoie envoyer schick sende invia отправь gönder भेजो भेजें அனுப்பு anuppu kirim gửi")
    private static let files = set("file files photo photos picture pictures image images pdf document documents video videos resume cv screenshot screenshots attachment scan datei bild foto fotos fichier archivo imagen arquivo immagine файл фото dosya ملف صورة फ़ाइल फोटो ஃபைல் கோப்பு போட்டோ படம் படத்தை berkas gambar")

    /// With their endings: "fotoğrafı", "Dateien".
    private static let fileStems = ["foto", "fotograf", "datei", "bilder", "fichier", "archivo", "arquivo", "imagen", "dosya", "resim", "файл", "фотограф", "картин", "plik", "zdjęci", "போட்டோ", "படத்த", "ஃபைல"].map(Text.clean)

    /// They want a file to go to the page.
    var asksToUpload: Bool {
        wishes(Self.uploading, []) || holds(Self.joinedUploading) || (words.contains { w in Self.files.contains(w) || Self.fileStems.contains { Text.begins(w, $0) } } && (wishes(Self.giving, []) || ["send", "share", "post"].contains(Acts.verb(in: words))))
    }
}
