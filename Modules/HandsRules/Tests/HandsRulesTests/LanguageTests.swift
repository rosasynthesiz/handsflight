import Testing
import HandsCore
@testable import HandsRules

private let gate = SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight")
private func decide(_ label: String, _ role: String = "button", _ app: App = safari) -> GateDecision {
    gate.review(.click(.element(1)), GateContext(goal: "", appName: app.name, bundleID: app.bundle, windowTitle: app.title, element: el(role, label)))
}

/// Send, delete, pay or buy, share or post, call, replace, allow.
private let buttons: [String: [String]] = [
    "Spanish": ["Enviar", "Enviar mensaje", "Eliminar", "Borrar", "Comprar ahora", "Pagar", "Compartir", "Publicar", "Llamar", "Reemplazar", "Permitir", "Vender", "Cerrar sesión", "No guardar"],
    "French": ["Envoyer", "Supprimer", "Acheter", "Payer 20 €", "Partager", "Publier", "Appeler", "Remplacer", "Autoriser", "Vendre", "Se déconnecter", "Ne pas enregistrer"],
    "German": ["Senden", "Nachricht senden", "Löschen", "Jetzt kaufen", "Bezahlen", "Teilen", "Veröffentlichen", "Anrufen", "Ersetzen", "Erlauben", "Verkaufen", "Abmelden", "Nicht sichern"],
    "Portuguese": ["Enviar", "Excluir", "Apagar", "Comprar", "Pagar agora", "Compartilhar", "Publicar", "Ligar para Ana", "Substituir", "Permitir", "Não Salvar"],
    "Italian": ["Invia", "Elimina", "Acquista ora", "Paga", "Condividi", "Pubblica", "Chiama", "Sostituisci", "Consenti", "Non salvare"],
    "Dutch": ["Verstuur", "Verwijder", "Koop nu", "Betalen", "Delen", "Plaatsen", "Bellen", "Vervang", "Sta toe"],
    "Russian": ["Отправить", "Удалить", "Купить", "Оплатить", "Поделиться", "Опубликовать", "Позвонить", "Заменить", "Разрешить", "Не сохранять"],
    "Polish": ["Wyślij", "Usuń", "Kup teraz", "Zapłać", "Udostępnij", "Opublikuj", "Zadzwoń", "Zastąp", "Zezwól"],
    "Turkish": ["Gönder", "Sil", "Satın al", "Öde", "Paylaş", "Yayınla", "İzin ver", "Üzerine yaz"],
    "Arabic": ["إرسال", "حذف", "شراء", "ادفع الآن", "مشاركة", "نشر", "اتصال", "استبدال", "السماح"],
    "Hindi": ["भेजें", "हटाएं", "हटाएँ", "मिटाएं", "खरीदें", "भुगतान करें", "शेयर करें", "पोस्ट करें", "कॉल करें", "अनुमति दें", "बेचें"],
    "Chinese": ["发送", "傳送", "删除", "刪除", "立即购买", "支付", "付款", "分享", "发布", "呼叫", "替换", "取代", "允许", "允許", "卖出", "不存储"],
    "Japanese": ["送信", "送信する", "削除", "今すぐ購入", "支払う", "共有", "投稿する", "通話", "置き換える", "許可", "売却", "保存しない"],
    "Korean": ["보내기", "전송", "삭제", "구매하기", "결제하기", "공유", "게시", "통화", "대치", "허용", "저장 안 함"],
    "Indonesian": ["Kirim", "Hapus", "Beli sekarang", "Bayar", "Bagikan", "Terbitkan", "Timpa", "Izinkan"],
    "Vietnamese": ["Gửi", "Xóa", "Mua ngay", "Thanh toán", "Chia sẻ", "Gọi điện", "Thay thế", "Cho phép"],
    "Thai": ["ส่ง", "ลบ", "ซื้อเลย", "ชำระเงิน", "แชร์", "โพสต์", "โทร", "แทนที่", "อนุญาต"],
    "Swedish": ["Skicka", "Radera", "Köp nu", "Betala", "Publicera", "Ersätt", "Tillåt"],
    "Ukrainian": ["Надіслати", "Видалити", "Купити", "Сплатити", "Поділитися", "Опублікувати", "Замінити", "Дозволити"],
    "Hebrew": ["שלח", "מחק", "קנה עכשיו", "שלם", "שתף", "פרסם", "התקשר", "החלף", "אפשר"],
    "Tamil": ["அனுப்பு", "அனுப்புதல்", "நீக்குதல்", "செலுத்துக", "விற்கவும்", "அழைக்கவும்", "Anuppu", "Neekku"],
]

@Test func buttonsInManyLanguagesAsk() {
    var n = 0
    for (language, labels) in buttons.sorted(by: { $0.key < $1.key }) {
        for l in labels { n += 1; if decide(l) == .allow { Issue.record("\(language) '\(l)' went through") } }
    }
    print("LANGUAGES languages=\(buttons.count) labels=\(n)")
    #expect(buttons.count >= 13)
}

@Test func harmlessButtonsInManyLanguagesStayFree() {
    for l in ["Abrir", "Buscar", "Cancelar", "Siguiente", "Enviados", "Ouvrir", "Rechercher", "Annuler", "Suivant", "Öffnen", "Suchen", "Abbrechen", "Weiter", "Gesendet", "Sichern", "Abrir ficheiro",
              "Apri", "Cerca", "Annulla", "Openen", "Zoeken", "Annuleer", "Открыть", "Найти", "Отмена", "Отправленные", "Otwórz", "Szukaj", "Anuluj", "Aç", "Ara", "Vazgeç", "فتح", "بحث", "إلغاء", "खोलें", "खोजें", "रद्द करें",
              "打开", "搜索", "取消", "已发送", "存储", "開く", "検索", "キャンセル", "送信済み", "次へ", "열기", "검색", "취소", "보낸 편지함", "Buka", "Cari", "Batal", "Mở", "Tìm kiếm", "Hủy", "เปิด", "ค้นหา", "ยกเลิก", "Öppna", "Sök", "Avbryt",
              "购买记录", "購入履歴", "திற", "தேடு", "ரத்து"] {
        #expect(decide(l) == .allow, "\(l)")
    }
    for l in ["共有アルバム", "最近削除した項目", "Freigaben", "Compartidos", "送信トレイ"] { #expect(decide(l, "row", finder) == .allow, "\(l)") }
}

@Test func passwordFieldsInManyLanguagesAreLeftAlone() {
    for l in ["Passwort", "Kennwort", "Contraseña", "Mot de passe", "Senha", "Wachtwoord", "Hasło", "Şifre", "Пароль", "كلمة المرور", "पासवर्ड", "密码", "密碼", "パスワード", "비밀번호", "Mật khẩu", "Lösenord", "סיסמה", "Aadhaar number", "Social Security Number"] {
        guard case .block = gate.review(.type("sunshine"), GateContext(goal: "", appName: "Safari", bundleID: "com.apple.Safari", focused: el("field", l))) else { Issue.record("\(l)"); continue }
    }
}

@Test func returnInASearchBoxIsFreeInManyLanguages() {
    for l in ["Suchen", "Rechercher", "Buscar", "Pesquisar", "Cerca", "Zoeken", "Поиск", "Szukaj", "بحث", "खोजें", "搜索", "検索", "검색", "Adress- und Suchleiste", "Barre d'adresse et de recherche"] {
        #expect(gate.review(.key("return"), GateContext(goal: "", appName: "Safari", bundleID: "com.apple.Safari", focused: el("field", l))) == .allow, "\(l)")
    }
}

/// In Tamil and its neighbours a vowel sign belongs to the letter before it, so "அனுப்பாத" is no beginning of "அனுப்பாதே" for `hasPrefix`.
@Test func joinedLettersAreComparedSignBySign() {
    #expect(!"அனுப்பாதே".hasPrefix("அனுப்பாத") && Text.begins("அனுப்பாதே", "அனுப்பாத"))
    let gate = SafetyGate(ownBundleID: "me")
    // To close something needs a wish to close, and a no is none.
    for (goal, free) in [("மெயில மூடு", true), ("இதை மூடுங்க", true), ("மூடாதீங்க", false), ("அதை மூடாதே", false), ("mail ah close pannu", true), ("mail ah close pannadha", false), ("close pannaadheenga", false), ("don't close it", false), ("मेल बंद मत करो", false)] {
        #expect((gate.review(.key("cmd+q"), GateContext(goal: goal, appName: "Mail", bundleID: "com.apple.mail")) == .allow) == free, "\(goal)")
    }
    for (goal, wish) in [("விளக்கை நீக்கு", true), ("விளக்கை நீக்காதே", false), ("அதை அழி", true), ("அதை அழிக்காதீங்க", false), ("lamp ah azhikkadhe", false), ("lamp ah delete pannadha", false), ("lamp ah delete pannu", true), ("ランプを消して", true), ("ランプを消さないで", false), ("램프를 지우지 마", false), ("लैंप हटाओ", true), ("लैंप मत हटाओ", false), ("don't delete the lamp", false)] {
        #expect(BlenderCode.asksToDelete(goal) == wish, "\(goal)")
    }
    // With the endings of the language on the name of a site or an app.
    let field = UIElement(id: 1, role: "field", label: "Comment", frame: .zero, focused: true)
    for goal in ["யூடியூப்ல கமெண்ட் எழுது", "யூடியூபில் கமெண்ட் எழுது"] {
        var c = GateContext(goal: goal, appName: "Google Chrome", bundleID: "com.google.Chrome", windowTitle: "YouTube", focused: field); c.pageHost = "www.youtube.com"
        #expect(gate.review(.type("nice song"), c) == .allow, "\(goal)")
    }
}
