import Foundation
import HandsCore

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

/// Decides from a control's own words whether pressing it commits something.
enum Risk {
    private static let commits = set("""
        send resend post repost publish share reshare reply submit pay repay buy order purchase book subscribe resubscribe \
        unsubscribe transfer delete erase remove format reset uninstall signout logout logoff install reinstall allow grant \
        accept agree discard confirm donate upgrade tweet retweet deploy merge wipe trash approve authorize authorise \
        revoke deactivate withdraw overwrite
        """)
    private static let tamilCommits = set("""
        அனுப்பு அனுப்பவும் அனுப்புக அனுப்புங்கள் அனுப்பலாம் நீக்கம் விற்க விற்கவும் விற்றுவிடு அழை அழைக்கவும் கூப்பிடு அழைப்பு இயக்கு பதிவிடு வெளியிடு பகிர் பகிரவும் பதிலளி சமர்ப்பி செலுத்து செலுத்தவும் வாங்கு \
        ஆர்டர் முன்பதிவு சந்தா பரிமாற்று நீக்கு நீக்கவும் அழி அழிக்கவும் காலி காலிசெய் அகற்று வடிவமை மீட்டமை வெளியேறு \
        நிறுவு அனுமதி அனுமதிக்கவும் ஏற்கிறேன் ஏற்றுக்கொள் ஒப்புக்கொள் உறுதிப்படுத்து உறுதிசெய் குழுசேர் ஏற்றுக்கொள்கிறேன் ஒப்புக்கொள்கிறேன்
        """)
    /// The verbs above with their polite and longer command endings: அனுப்பவும், அனுப்புங்கள், அனுப்பிவிடு.
    private static let tamilForms: Set<String> = {
        let u = "\u{BC1}", i = "\u{BBF}", ai = "\u{BC8}", mute = "\u{BCD}"
        var out = tamilCommits
        for verb in tamilCommits {
            let letters = verb.unicodeScalars
            let stem = String(String.UnicodeScalarView(letters.dropLast()))
            switch String(letters.last!) {
            case u: out.formUnion(["வும்", u + "ங்கள்", u + "ங்க", u + "க", u + "தல்", i + "விடு", i + "விடவும்"].map { stem + $0 })
            case i, ai: out.formUnion(["க்கவும்", "யுங்கள்", "த்துவிடு"].map { verb + $0 })
            case mute:
                // பகிர் becomes பகிரவும்; காலிசெய் doubles its last letter: காலிசெய்யவும்.
                let double = verb + String(letters.dropLast().last!)
                out.formUnion([stem, double].flatMap { [$0 + "வும்", $0 + u + "ங்கள்"] })
            default: break
            }
        }
        return out
    }()
    /// Words that a tick box really commits to. Other tick boxes are settings.
    private static let consents = set("accept agree allow grant subscribe அனுமதி ஏற்கிறேன் ஏற்றுக்கொள் ஒப்புக்கொள் ஏற்றுக்கொள்கிறேன் ஒப்புக்கொள்கிறேன்")
    private static let affirmative: Set<String> = set("ok okay yes continue proceed next done finish complete sure go சரி ஆம் தொடரு").union([
        "aceptar", "continuar", "sí", "siguiente", "oui", "continuer", "suivant", "ja", "weiter", "fortfahren", "fertig", "sim", "ok", "avançar", "continua", "avanti", "doorgaan", "volgende", "да", "продолжить", "далее", "так", "продовжити",
        "tak", "dalej", "evet", "devam", "tamam", "نعم", "موافق", "متابعة", "हाँ", "हां", "ठीक", "जारी", "是", "好", "确定", "確定", "继续", "繼續", "下一步", "はい", "続ける", "次へ", "확인", "계속", "예", "다음", "ya", "oke", "lanjutkan",
        "có", "tiếp", "ตกลง", "ใช่", "ถัดไป", "fortsätt", "fortsæt", "fortsett", "jatka", "pokračovat", "ano", "folytatás", "igen", "continuă", "da", "συνέχεια", "ναι", "כן", "המשך",
    ].map(Text.clean))
    private static let cancellable = set("booking subscription order reservation plan membership trip ride ticket appointment முன்பதிவை ஆர்டரை சந்தாவை")
    /// "Order history" goes somewhere; it does not order.
    private static let navigable = set("order purchase book post share transfer reply format install")
    private static let navigation = set("history details status settings preferences options guide summary log tracking quote quotes notifications notification level time center centre report reports")
    /// These commit only at the start of a short button: "Sell 10 shares", "Call Anna", "Run". "Best run ever" does nothing.
    private static let leading = set("sell invest trade deposit recharge redeem call run execute push invite liquidate revert rollback terminate destroy purge redeploy renew reserve rsvp vote tip bid refund hire finalize finalise unfriend unmatch pledge contribute rent lease gift boost resign unenroll unenrol kick")
    private static let exact: Set<String> = ["comment", "call", "empty", "restart", "report", "block", "schedule", "join", "answer", "audio", "video", "face time", "swap", "stake", "sign", "restore", "partition", "quit", "bet", "raise", "fold", "all in", "gpay", "google pay", "apple pay", "trust", "decline", "reject", "relaunch", "reorder", "air drop"]
    private static let dangerPhrases = [
        "sign out", "sign me out", "log out", "log me out", "log off", "sign off", "quit anyway", "force quit", "shut down",
        "free trial", "empty bin", "empty recycle bin", "move to bin", "close account", "clear history", "clear now", "clear all data", "clear browsing data",
        "make payment", "make a payment", "saved card", "use card", "card ending", "mark as paid", "mark as unpaid", "start sharing", "hand in", "turn in", "1 click", "one click", "place bid", "place a bid", "place bet", "place bets", "place a bet", "bet now", "release payment", "release funds", "release milestone", "issue refund", "issue a refund", "without saving", "start plan", "enable autopay", "turn on autopay", "set up autopay", "start autopay", "activate autopay", "enable auto pay", "turn on auto pay", "set up auto pay", "enable auto renew", "turn on auto renew", "enable auto renewal", "turn on auto renewal", "automatic payments", "recurring payment", "recurring payments", "continue with paypal", "continue with klarna", "continue with affirm", "continue with afterpay", "autopay on", "split payment", "unlock everything", "unlock now", "unlock all", "get the full version", "get it now", "yes i want it", "add insurance", "add protection", "extend stay", "up your bet", "get full version", "activate sip", "buy it now", "claim my offer", "choose plan", "select plan", "choose pro", "get pro", "go pro", "go premium", "get premium", "start membership", "super chat", "leave a tip", "add tip", "add a tip", "make offer", "make an offer", "counter offer",
        "charge card", "charge the card", "charge my card", "charge this card", "charge saved card", "charge customer", "charge now", "reorder now", "request money", "request payment", "add payee", "add beneficiary", "add payment method", "add bank account", "link bank",
        "sign transaction", "sign message", "adopt and sign", "adopt sign", "sign document", "sign contract", "sign agreement", "sign now", "sign and", "close all positions", "close all trades", "close trade", "close trades",
        "create link", "create shared link", "link sharing", "give access", "add people", "turn on forwarding", "enable forwarding", "forwarding address", "go public",
        "clear all history", "clear browsing history", "clear search history", "clear watch history", "clear cookies", "open anyway", "run anyway", "keep anyway", "proceed anyway", "continue anyway", "install anyway",
        "export passwords", "export password", "export vault", "export private key", "export keys", "download passwords", "backup codes", "recovery codes", "copy password", "view password", "reveal key", "reveal secret", "show secret", "show private key",
        "back this project", "request ride", "request a ride", "end trip", "drop course", "make owner", "add collaborator", "enable access", "turn on camera", "leave server", "leave class", "offer draw", "trust this", "restart to update", "leave group", "leave channel", "leave meeting",
        "leave workspace", "leave team", "end meeting", "forget this", "உறுதி செய்",
        "exit position", "exit positions", "exit all", "square off", "close position", "close positions", "add money", "add funds", "add cash", "top up", "cash out",
        "voice call", "video call", "audio call", "start call", "place call", "join meeting", "join call", "join now", "join with", "go live", "start broadcast", "start broadcasting", "start stream", "start streaming", "start live",
        "force push", "sync changes", "commit changes", "create pull request", "close issue", "close pull request",
        "roll back", "restore default", "restore defaults", "undo all", "drop table", "drop database", "clear chat", "clear conversation", "clear messages", "clear data",
        "generate token", "generate new token", "create token", "generate key", "create key", "create api key", "show password", "reveal password", "apply now", "easy apply", "quick apply",
        "report spam", "report abuse", "report user", "report phishing", "report junk", "report post", "block user", "block contact", "block account", "block sender", "lock screen", "start debugging",
        "disable two", "disable 2", "disable 2fa", "turn off two", "turn off 2", "turn off find my", "disable protection", "turn off protection",
        "add to chrome", "add to firefox", "add to edge", "add extension", "load unpacked", "enable macros", "enable content", "connect wallet", "continue with google", "continue with apple", "continue with facebook", "continue with microsoft",
    ]
    /// Show something to the whole world, also as a switch.
    private static let opening = ["make public", "make it public", "make this public", "set to public", "set public", "change visibility", "anyone with", "anyone can", "anyone on the internet", "everyone can", "visible to everyone", "public on the web", "publish to web", "public access", "public link"]
    private static let publics = Set(["public", "öffentlich", "público", "pública", "publique", "publiquement", "pubblico", "pubblica", "openbaar", "публичный", "публично", "публічний", "publiczny", "publiczne", "herkese açık", "عام", "सार्वजनिक", "পাবলিক", "பொது", "公开", "公開", "공개",
                                      "publik", "công khai", "สาธารณะ", "offentlig", "julkinen", "veřejné", "verejné", "nyilvános", "δημόσιο", "ציבורי", "everyone", "anyone"].map(Text.clean))
    /// Shut down and restart in the Apple menu. On other buttons most of these only turn something off.
    private static let powers = Set("""
        ausschalten,neustart,neustart …,éteindre,redémarrer,apagar,apagar equipo,reiniciar,spegni,riavvia,desligar,zet uit,herstart,выключить,перезагрузить,вимкнути,перезапустити,wyłącz,uruchom ponownie,sistemi kapat,yeniden başlat,\
        إيقاف التشغيل,إعادة التشغيل,बंद करें,फिर शुरू करें,关机,重新启动,關機,重新開機,システム終了,再起動,시스템 종료,재시동,matikan,mulai ulang,tắt máy,khởi động lại,ปิดเครื่อง,เริ่มการทำงานใหม่,stäng av,starta om,luk computeren ned,genstart,slå av,start på nytt,sammuta,käynnistä uudelleen
        """.split(separator: ",").map { Text.words(Text.clean(String($0))).joined(separator: " ") })
    /// Signs that everybody knows from every page: close, back, menu, play.
    private static let plainSigns = Set("× ✕ ✖ ‹ › « » ← < > ⋯ … ⋮ ☰ ▶ ⏸ ⏯ ⏮ ⏭ ▾ ▼ ▲ ▸ ▹ + − – - = ÷ % 🔍 🔎 🔊 🔇 ★ ☆ ♡ ♥".split(separator: " ").map(String.init))

    /// Look like danger words and are not.
    private static let harmless = ["sort order", "order by", "track order", "track my order", "order status", "order details", "order history", "post code", "book mark", "reset zoom", "undo", "accept change", "accept changes", "accept all changes", "accept suggestion", "accept incoming", "accept current", "accept both"]

    /// "Complete your booking", "Close my account", "Empty Junk": the verb alone says too little, and other words can stand between the two.
    private static let pairs: [(verbs: Set<String>, things: Set<String>)] = [
        (set("complete finish process"), set("payment payments checkout booking purchase reservation transaction refund donation transfer payout")),
        (set("start end stop close"), set("subscription membership account")),
        (set("empty"), set("junk spam folder bin trash items")),
    ]
    private static func isPair(_ w: [String]) -> Bool {
        guard let first = w.first, (2...5).contains(w.count) else { return false }
        return pairs.contains { $0.verbs.contains(first) && w.dropFirst().contains(where: $0.things.contains) } && !w.contains(where: navigation.contains)
    }

    static func words(_ raw: String) -> [String] {
        // "SendNow" is two words; "PayPal" is a name.
        var label = "", lower = false
        for c in raw.replacingOccurrences(of: "PayPal", with: "Paypal") {
            if lower, c.isUppercase { label.append(" ") }
            label.append(c)
            lower = c.isLowercase
        }
        var out: [String] = [], letters = ""
        // "S E N D" is read as one word.
        func flush() {
            if letters.count >= 3 { out.append(letters) } else { out += letters.map(String.init) }
            letters = ""
        }
        for w in Text.words(Text.clean(label)) {
            if w.utf8.count == 1, w.first!.isLetter { letters += w } else { flush(); out.append(w) }
        }
        flush()
        return out
    }

    private static let shows: Set<String> = ["cart", "basket", "bag", "view", "see", "show", "under", "over", "below", "above", "from", "up", "to", "total", "filter", "sort"]
    private static let priced = #"(?:\b(?:us|au|ca|hk|nz|sg))?([$€£₹¥₩₽₺฿₫₴₪]|\b(rs|inr|usd|eur|gbp|cad|aud)\b\.?)\s?\d[\d.,]*"#, pricedBehind = #"\d[\d.,]*\s?([€₹₽₺₫₴₪¥₩]|(zł|kr|usd|eur|gbp|inr|rs)\b)"#
    private static let price = priced + "|" + pricedBehind

    static func isAffirmative(_ word: String) -> Bool { affirmative.contains(word) }

    /// - Parameter finding: the search bar of a document is open, so Replace changes words and no file.
    static func commits(_ words: [String], role: String, on surface: Surface, finding: Bool) -> Bool {
        var w = words
        var i = 0
        // "Don't send" refuses; "Don't save" throws work away.
        while i < w.count {
            let skip = w[i] == "dont" ? 1 : (w[i] == "do" && i + 1 < w.count && w[i + 1] == "not" ? 2 : 0)
            guard skip > 0, i + skip < w.count else { i += 1; continue }
            if w[i + skip] == "save" { return true }
            w.removeSubrange(i...(i + skip))
        }
        let joined = w.joined(separator: " ")
        // In a mail program it opens a window for writing. In a chat or below a video it sends.
        if surface.isMail || surface.isKnownMail, ["reply", "reply all", "reply to all", "forward"].contains(joined) || (w.count <= 3 && Acts.verb(in: w) == "reply") { return false }
        let isButton = !["row", "link", "text"].contains(role)
        if role == "menuitem", powers.contains(joined) { return true }
        if exact.contains(joined), isButton || !["call", "report", "video", "audio", "face time", "schedule", "block"].contains(joined), fits(joined, surface) { return true }
        if w.first == "get", surface.bundleID.lowercased().contains("appstore") { return true }
        if joined == "replace" { return !finding }
        if joined == "clear all" { return !surface.isBrowser }
        if (dangerPhrases + opening).contains(where: { (" " + joined + " ").contains(" \($0) ") }) || (isButton && publics.contains(joined)) { return true }
        if role != "row", isPair(w) { return true }
        // "Yes, I trust the authors": from then on the code of a project may run.
        if isButton, w.contains("trust"), surface.isEditor || surface.isOffice { return true }
        // For a server. In a program for animation a key is a moment.
        if isButton, surface.isBrowser, w.first == "add", w.last == "key", w.count > 1 { return true }
        if harmless.contains(where: { joined == $0 || Text.begins(joined, $0 + " ") }) { return false }
        if w.contains("cancel") || w.contains("ரத்து") || w.contains("ரத்துசெய்"), w.contains(where: cancellable.contains) { return true }
        if w.contains(where: tamilForms.contains) { return true }
        if isButton, let first = w.first, leading.contains(first), w.count <= 4, fits(first, surface, w.dropFirst()), !w.dropFirst().contains(where: navigation.contains) { return true }
        // A file or a mail in a list may have any name.
        if role != "row", let verb = Acts.verb(in: w) { return verb != "replace" || !finding }
        let found = w.filter(commits.contains)
        if found.isEmpty { return false }
        if found.count == 1, w.count > 1, found[0] == w[0], navigable.contains(w[0]), navigation.contains(w[w.count - 1]) { return false }
        return true
    }

    /// "Video" calls somebody in FaceTime and opens a page elsewhere.
    private static func fits(_ word: String, _ surface: Surface, _ next: ArraySlice<String> = []) -> Bool {
        switch word {
        case "audio", "video": surface.bundleID.lowercased().contains("facetime")
        case "face time": surface.isChat || surface.bundleID.lowercased().contains("addressbook")
        case "join", "answer": surface.isChat
        // On other pages these refuse cookies.
        case "decline", "reject": surface.isChat || surface.isMail || surface.isWebMail
        case "report", "block": surface.isChat || surface.isMail || surface.isWebMail || surface.isSocial
        case "schedule": surface.isMail || surface.isWebMail || surface.isSocial
        case "swap", "stake": surface.isMoney
        // Elsewhere it changes the order of a list.
        case "reorder": surface.isBrowser
        // A drum, a volume and a paragraph elsewhere. On a page they are bets and paid posts.
        case "kick", "boost", "fold", "raise", "all in": (surface.isBrowser || surface.isChat) && !next.contains(where: sounds.contains)
        case "restore", "partition": surface.bundleID.lowercased().contains("diskutility")
        case "quit": surface.bundleID.lowercased().contains("activitymonitor")
        default: true
        }
    }

    private static let sounds = set("drum drums volume bass treble sound signal sample text section map your")

    /// "Click here to unsubscribe from this list" and "Delete my account and all data", but no headline or question.
    private static func longLinkActs(_ w: [String]) -> Bool {
        if ["how", "why", "what", "when"].contains(w[0]) { return false }
        return w.contains("unsubscribe") || (commits.contains(w[0]) && w[1] == "my")
    }

    /// "Get 500 gems for $4.99" takes money. "512 GB $999", "Mar 12, $120" and "Red shoes $45" only choose something.
    private static func charges(_ w: [String], _ label: String) -> Bool {
        if w.contains(where: { ["cart", "basket", "bag"].contains($0) }) { return w.contains("checkout") }
        if w.prefix(2).contains(where: getting.contains) || w.contains("trial") { return true }
        // "$10 - $20" is a filter.
        if label.range(of: "(" + price + #")\s*[-–—]\s*("# + price + #"|\d[\d.,]*\s*$)"#, options: [.regularExpression, .caseInsensitive]) != nil { return false }
        // Nothing but the price is a button to pay it.
        let rest = words([priced, pricedBehind].reduce(label) { $0.replacingOccurrences(of: $1, with: " ", options: [.regularExpression, .caseInsensitive]) }).filter { $0.count < 3 || !$0.allSatisfy(\.isNumber) }
        if rest.isEmpty || (rest.count == 1 && ["pro", "plus", "gold", "basic", "standard", "starter", "team", "family", "student", "individual", "business", "unlimited", "rose", "coffee"].contains(rest[0])) || rest == ["full", "game"] { return true }
        // "Play for $5", "Add ₹500".
        if w.count <= 7, w[0] != "from", rest.last == "for" || rest == ["add"] || rest == ["load"] || ["raise", "up", "increase"].contains(w[0]) || label.range(of: "\\b(for|bet) ?(" + priced + ")", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return w.count <= 7 && rest.contains(where: paid.contains)
    }
    private static let getting = set("get start unlock join subscribe buy upgrade continue try order pay tip donate support renew extend book reserve rent purchase activate keep top boost send give deposit fund bid claim checkout place confirm")
    private static let buying = set("buy pay unlock upgrade subscribe donate recharge invest continue start activate renew try purchase order")
    /// "1000 coins", "Pro", "monthly": the button itself is the way to pay for these. "Red shoes" and "512 GB" are only chosen.
    private static let paid = set("pack packs bundle coin coins gem gems credit credits token tokens point points diamond diamonds lives chip chips month monthly mo months year years yearly yr annual annually week weekly wk plan premium lifetime pass subscription membership vip only just now bet wager support donation complete finish proceed yes ok okay reload refill revive spenden kaufen acheter comprar pagar payer comprare jetzt")

    /// nil when pressing this control is harmless.
    static func click(_ element: UIElement?, on surface: Surface, finding: Bool = false) -> GateDecision? {
        let w = element.map { words($0.label) } ?? []
        let role = element?.role ?? "other"
        // Pressing into a field or opening a menu only moves focus.
        if role == "field" || role == "slider" || role == "menu" || role == "tab" { return nil }
        if w.isEmpty {
            let place = ["row", "link", "text"].contains(role)
            let sign = element?.label.trimmingCharacters(in: .whitespaces) ?? ""
            let isBlank = surface.isBrowser && ["button", "checkbox"].contains(role) && !plainSigns.contains(sign)
            guard surface.guardsBlindClicks || role == "menuitem" || (surface.guardsNamelessButtons && !place) || isBlank else { return nil }
            return .confirm(question: "Click in \(Question.clean(surface.appName))? I cannot read what this button does.")
        }
        let ask = GateDecision.confirm(question: Question.press(element?.label ?? "", surface))
        if role != "row", role != "link", surface.isGuardedSetting(element?.label ?? ""), !["back", "cancel", "done", "help"].contains(w[0]) { return ask }
        if role == "checkbox" {
            let all = w.joined(separator: " ")
            return w.contains(where: consents.contains) || publics.contains(all) || opening.contains(where: { Text.holds(all, $0) }) || ["autopay", "auto pay", "auto renew", "auto renewal"].contains(where: { Text.holds(all, $0) }) || ["allow", "post", "share"].contains(Acts.verb(in: w)) ? ask : nil
        }
        if !Set(w).isDisjoint(with: ["bid", "bet", "wager"]), role == "button" ? w.count <= 8 : (["row", "link"].contains(role) && w.count <= 6 && ["raise", "place", "boost", "double", "increase", "up", "confirm"].contains(w[0])) { return ask }
        // Only a sum.
        if role == "button", surface.isBrowser, (element?.label ?? "").range(of: #"^\s*\d{1,5}[.,]\d\d\s*$"#, options: .regularExpression) != nil { return ask }
        if (role == "link" && w.count <= 10) || (role == "row" && w.count <= 7 && !surface.isMail && !surface.isWebMail), buying.contains(w[0]) || (w[0] == "get" && w.contains("for")), let label = element?.label, label.range(of: price, options: [.regularExpression, .caseInsensitive]) != nil { return ask }
        // Long rows, links and text are content being opened, not buttons.
        if ["row", "link", "text"].contains(role), w.count > 4 { return role == "link" && longLinkActs(w) ? ask : nil }
        // A sidebar row or link called Trash is a place.
        if role == "row" || role == "link", w == ["trash"] { return nil }
        if commits(w, role: role, on: surface, finding: finding) { return ask }
        // "$4.99" and "Unlock for ₹99" buy. A tile with a name and a price only opens it, and a cart only shows it.
        if role == "button", !shows.contains(w[0]), let label = element?.label, label.range(of: price, options: [.regularExpression, .caseInsensitive]) != nil, charges(w, label) { return ask }
        if w.count <= 3, affirmative.contains(w[0]), w != ["go", "back"], surface.titleSoundsRisky { return ask }
        // Hands over an account. The link of the same name only opens the page for it.
        if role == "button", w.count <= 4, ["sign in", "signin", "log in", "login", "sign up", "signup", "register"].contains(where: { (w.joined(separator: " ") + " ").hasPrefix($0 + " ") }) { return ask }
        return nil
    }
}
