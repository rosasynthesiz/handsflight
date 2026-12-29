import Foundation

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map { Text.clean(String($0)) }) }

/// A web page reads what is typed into it and every file that it is given, long before anybody presses Send.
enum Page {
    /// Words on the controls that take a file, in the languages of the browsers.
    private static let upload = Set("""
        upload,upload file,reupload,choose file,choose files,choose a file,choose your file,choose image,choose photo,choose photos,choose a photo,choose document,select file,select files,select a file,select image,select photo,select photos,select document,select from computer,select from your computer,\
        browse,browse files,browse file,browse computer,browse my computer,browse for,drop file,drop files,drop a file,drop your,drop here,drag and drop,drag files,drag a file,attach,attach file,attach files,add attachment,add attachments,add file,add files,add photo,add photos,add image,add images,add document,add documents,\
        insert photo,insert image,import,import file,import files,from computer,from device,from your device,from this device,\
        hochladen,datei auswählen,dateien auswählen,datei wählen,durchsuchen,anhängen,anhang hinzufügen,datei hinzufügen,dateien hinzufügen,foto hinzufügen,téléverser,importer,choisir un fichier,choisir le fichier,choisir des fichiers,sélectionner un fichier,parcourir,joindre,joindre un fichier,ajouter un fichier,ajouter une photo,charger un fichier,\
        subir,subir archivo,seleccionar archivo,seleccionar archivos,elegir archivo,elegir archivos,examinar,adjuntar,cargar archivo,cargar archivos,añadir archivo,agregar archivo,carregar,escolher arquivo,escolher arquivos,escolher ficheiro,selecionar arquivo,selecionar ficheiro,procurar,anexar,anexar arquivo,fazer upload,adicionar arquivo,adicionar ficheiro,\
        carica,carica file,scegli file,scegli il file,scegli un file,seleziona file,seleziona un file,sfoglia,allega,allega file,aggiungi file,uploaden,bestand kiezen,bestanden kiezen,kies bestand,kies een bestand,bestand selecteren,selecteer bestand,bladeren,bijvoegen,bestand toevoegen,\
        загрузить,загрузить файл,выберите файл,выбрать файл,выбор файла,обзор,прикрепить,прикрепить файл,добавить файл,завантажити файл,вибрати файл,виберіть файл,огляд,прикріпити,додати файл,wybierz plik,wybierz pliki,przeglądaj,załącz,dołącz,dodaj plik,prześlij plik,\
        yükle,dosya yükle,dosya seç,dosyayı seç,gözat,dosya ekle,اختر ملف,اختر ملفا,اختيار ملف,اختيار الملف,رفع,رفع ملف,تحميل ملف,إرفاق,إرفاق ملف,تصفح,फ़ाइल चुनें,फाइल चुनें,अपलोड,अपलोड करें,संलग्न करें,अटैच करें,ব্রাউজ করুন,ফাইল বেছে নিন,আপলোড,আপলোড করুন,ఫైల్‌ను ఎంచుకోండి,ఫైల్ ఎంచుకోండి,అప్‌లోడ్,అప్‌లోడ్ చేయండి,\
        ಅಪ್‌ಲೋಡ್,ಅಪ್‌ಲೋಡ್ ಮಾಡಿ,ಫೈಲ್ ಆಯ್ಕೆಮಾಡಿ,അപ്‌ലോഡ്,അപ്‌ലോഡ് ചെയ്യുക,ഫയൽ തിരഞ്ഞെടുക്കുക,फाइल निवडा,फाईल निवडा,અપલોડ,અપલોડ કરો,ફાઇલ પસંદ કરો,ਅੱਪਲੋਡ,ਅੱਪਲੋਡ ਕਰੋ,ਫ਼ਾਈਲ ਚੁਣੋ,பதிவேற்று,பதிவேற்றவும்,கோப்பைத் தேர்ந்தெடு,கோப்பைத் தேர்வுசெய்,கோப்பைத் தேர்வு செய்,கோப்பை இணை,இணை,இணைக்கவும்,அப்லோட்,\
        unggah,pilih file,pilih berkas,lampirkan,telusuri,tambahkan file,muat naik,pilih fail,tải lên,chọn tệp,chọn file,đính kèm,thêm tệp,ladda upp,välj fil,välj filer,bifoga,bläddra,vælg fil,vælg filer,vedhæft,gennemse,velg fil,last opp,legg ved,bla gjennom,valitse tiedosto,liitä,liitä tiedosto,selaa,\
        nahrát,vybrat soubor,zvolit soubor,přiložit,procházet,nahrať,vybrať súbor,priložiť,prehľadávať,feltöltés,fájl kiválasztása,fájl feltöltése,csatolás,tallózás,încarcă,încărcați,alege fișier,alegeți fișierul,alege fișierul,atașează,răsfoire,răsfoiește,μεταφόρτωση,επιλογή αρχείου,επισύναψη,αναζήτηση αρχείου,העלאה,העלה,בחר קובץ,בחירת קובץ,צרף
        """.split(separator: ",").map { Text.words(Text.clean(String($0))).joined(separator: " ") })
    /// Chinese, Japanese, Korean and Thai: the word can stand anywhere in the label.
    private static let joined = ["上传", "上傳", "选择文件", "選擇檔案", "选取文件", "選取檔案", "附件", "浏览文件", "瀏覽檔案", "アップロード", "ファイルを選択", "ファイルの選択", "ファイルを追加", "添付", "参照", "업로드", "파일 선택", "파일 추가", "첨부", "찾아보기", "อัปโหลด", "เลือกไฟล์", "แนบ", "เรียกดู"].map(Text.clean)
    /// "Upload date" and "Import history" tell something.
    private static let telling = set("date history speed time status limit limits progress complete completed error failed settings datum fecha data")

    /// - Parameter isButton: a link or a text with many words is something to read: "How to upload files to your server".
    static func takesFiles(_ words: [String], isButton: Bool) -> Bool {
        guard isButton || words.count <= 4, words.last.map({ !telling.contains($0) }) ?? false else { return false }
        for i in words.indices.prefix(12) {
            for n in 1...4 where i + n <= words.count {
                let phrase = words[i..<(i + n)].joined(separator: " ")
                // Alone these verbs mean many things: "Import duties", "Browse our shop".
                if ["import", "browse", "carica", "procurar", "обзор", "огляд", "تصفح", "رفع", "selaa", "telusuri", "gozat", "bladeren", "parcourir", "sfoglia", "examinar", "drop here"].contains(phrase), words.count > 1 { continue }
                if upload.contains(phrase) { return true }
            }
        }
        let all = words.joined(separator: " ")
        return joined.contains { Text.holds(all, $0) }
    }

    /// The button that hands over a file in the panel of macOS, which is also the title of the panel.
    private static let picks = set("""
        open upload choose select öffnen hochladen auswählen wählen ouvrir choisir téléverser abrir elegir seleccionar subir escolher selecionar carregar apri scegli seleziona carica openen kies kiezen открыть выбрать загрузить відкрити вибрати otwórz wybierz \
        aç seç yükle فتح اختيار اختر खोलें चुनें திற தேர்ந்தெடு 打开 打開 选取 選取 选择 選擇 上传 上傳 開く 選択 アップロード 열기 선택 업로드 buka pilih mở chọn เปิด เลือก öppna välj åbn vælg åpne velg avaa valitse otevřít vybrat otvoriť vybrať megnyitás kiválasztás deschide alege άνοιγμα επιλογή פתח פתיחה בחר
        """)
    static func picksFile(_ label: String) -> Bool {
        let w = Text.words(Text.clean(label))
        return w.count == 1 && picks.contains(w[0])
    }

    /// Where people write on the web, known by the name in the title.
    private static let documents = ["google docs", "google sheets", "google slides", "google keep", "google calendar", "google forms", "google документы", "google таблицы", "google ドキュメント", "google スプレッドシート", "google 文档", "google 文件", "google 表格", "google 試算表", "documentos de google", "hojas de cálculo de google",
                                    "documentos google", "planilhas google", "documenti google", "fogli google", "google tabellen", "google e-tablolar", "google dokümanlar", "google dokumenty", "arkusze google", "google 문서", "notion", "word online", "microsoft word", "microsoft excel", "powerpoint", "onenote", "evernote", "canva", "figma", "miro",
                                    "overleaf", "confluence", "dropbox paper", "trello", "asana", "airtable", "zoho writer", "coda", "clickup", "wordpress", "medium"].map(Text.clean)
    /// There Return sends.
    private static let assistants = ["chatgpt", "claude", "gemini"].map(Text.clean)
    static func isAssistant(titled title: String) -> Bool { holds(assistants, title) }
    /// There Return is a new line.
    static func isPaper(titled title: String) -> Bool { holds(documents, title) }
    private static func holds(_ names: [String], _ title: String) -> Bool {
        let t = " " + Text.words(Text.clean(title)).joined(separator: " ") + " "
        return names.contains { name in name.utf8.allSatisfy { $0 < 0x80 } ? t.contains(" " + name.replacingOccurrences(of: "-", with: " ") + " ") : Text.holds(t, name) }
    }

    private static let paste = Set(["paste", "paste and match style", "paste as plain text", "paste without formatting", "einfügen", "coller", "pegar", "colar", "incolla", "plakken", "вставить", "вставити", "wklej", "yapıştır", "لصق", "चिपकाएं", "पेस्ट करें", "ஒட்டு", "粘贴", "貼上", "貼り付け", "ペースト", "붙여넣기", "tempel", "dán", "วาง",
                                    "klistra in", "indsæt", "lim inn", "sijoita", "vložit", "vložiť", "beillesztés", "lipește", "επικόλληση", "הדבק"].map(Text.clean))
    static func pastes(_ label: String) -> Bool { paste.contains(Text.words(Text.clean(label)).joined(separator: " ")) }
    /// These menu items open whatever was copied.
    private static let pasteAndOpen = ["paste and", "paste go", "einfugen und", "einfugen los", "coller et", "pegar e ir", "pegar y", "colar e", "incolla e", "plakken en", "вставить и", "вставити й", "wklej i", "yapistir ve", "貼り付けて", "貼り付け て", "粘贴并", "貼上並", "붙여넣고", "붙여넣기 및", "لصق و", "चिपकाएं और", "पेस्ट करें और", "ஒட்டி"].map(Text.clean)
    static func opensClipboard(_ label: String) -> Bool {
        let t = Text.words(Text.clean(label)).joined(separator: " ")
        return pasteAndOpen.contains { Text.begins(t, $0) } && !t.contains("match")
    }

    /// Keys that read and play on many pages. No word and no number can be written with them.
    static let shortcuts = Set("fjklmnp")

    /// Few words without a number or an address: nothing private fits in.
    static func isLightSearch(_ text: String) -> Bool {
        text.count <= 80 && !text.contains("@") && !text.contains(where: \.isNewline) && !text.split(whereSeparator: { !$0.isNumber }).contains { $0.count >= 5 }
    }

    /// Pressed one by one these are more than three, and the person did not say them. Page 1, 2, 3, 4 of a list spells nothing.
    static func spells(_ tapped: String, besides goal: String) -> Bool {
        let all = tapped.split(separator: " "), keys = all.filter { $0 != "|" }, n = keys.compactMap { Int($0) }
        if n.count == keys.count, Goal(goal).calculates {
            // "48 times 29": each number is one they said, or one of a few that the brain needs.
            let said = goal.replacingOccurrences(of: "(?<=[0-9])[,. ](?=[0-9]{3})", with: "", options: .regularExpression).split(whereSeparator: { !$0.isNumber })
            let runs = all.split(separator: "|").map { $0.joined() }.filter { run in !said.contains { $0.hasPrefix(run) } }
            return runs.contains { $0.count > 3 } || runs.joined().count > 5
        }
        guard keys.count > 3, !goal.lowercased().filter({ $0.isLetter || $0.isNumber }).contains(keys.joined()) else { return false }
        return n.count < keys.count || !zip(n, n.dropFirst()).allSatisfy { $1 == $0 + 1 }
    }
}
