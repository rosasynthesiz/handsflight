import Foundation
import HandsCore

/// A word as it was heard, without its accents, and with its Tanglish spelling evened out.
struct Heard: Hashable {
    let exact: String, raw: String, even: String
    init(_ word: String) { exact = word; raw = Text.heard(word); even = Text.fold(raw) }
    var hasAccents: Bool { exact != raw }
    /// The same word as this one of ours. Some recognizers leave the accents out, but none puts one where it does not belong.
    func isWritten(like own: Heard) -> Bool { exact == own.exact || (even == own.even && !hasAccents) }
}

/// Words of one list. Tamil and Hindi in Latin letters are spelled in many ways and compared evened out.
/// All others must be as written here: evened out, "Donna" would be "dona" and "see" would be "sí".
struct Vocabulary {
    private let exact: Set<String>, raw: Set<String>, even: Set<String>, isLoose: Bool
    /// - Parameter loose: a wrong accent does not matter. Only for words that stop something.
    init(_ words: String, spelled: String = "", loose: Bool = false) {
        let all = words.split(separator: " ").map { Heard(Text.spoken(String($0))) }
        exact = Set(all.map(\.exact)); raw = Set(all.map(\.raw))
        even = Set(spelled.split(separator: " ").map { Heard(String($0)).even })
        isLoose = loose
    }
    func contains(_ w: Heard) -> Bool { exact.contains(w.exact) || ((isLoose || !w.hasAccents) && (raw.contains(w.raw) || even.contains(w.even))) }
}

extension CommandReflex {
    /// Only words that belong to an answer count. One word too many, and it is talk or a new wish. A refusal wins over all else.
    public func answer(_ text: String, to question: String) -> Answer {
        let asked = Asked(question)
        guard text.utf8.count <= 300, Text.clean(text) != Text.clean(question) else { return .unclear }
        let all = Answers.words(text), asks = text.contains { "?？؟".contains($0) }
        // "No problem" and "why not" are weak ways to agree.
        if ["no problem", "why not", "no worries", "not a problem", "no issue"].contains(all.map(\.raw).joined(separator: " ")) { return asked.isRisky ? .unclear : .yes }
        let plain = all.map(\.raw).filter { !["oh", "um", "uh", "well", "please", "ok", "okay"].contains($0) }.joined(separator: " ")
        if Answers.waves.contains(plain), !Text.clean(question).contains(plain) { return .no }
        if asked.isGoOn { return goOn(all, asked, asks: asks) }

        let allowed = zip(all, all.dropFirst()).contains { $0.raw == "you" && Answers.may.contains($1.raw) }
        // "Send it to Amma", "yes, call Dale": there a word is somebody, also when it sounds like a yes or like a small word.
        let people = Answers.people(text, all, isAct: asked.isAct)
        let isYes = { (i: Int) in !people.contains(i) && (Answers.yes.contains(all[i]) || (i == 0 && Answers.yesInFront.contains(all[i])) || (allowed && Answers.may.contains(all[i].raw))) }
        // Everything but the small words and the yes.
        let agrees = all.indices.contains(where: isYes), kept = all.indices.filter { people.contains($0) || (!Answers.filler.contains(all[$0]) && !isYes($0)) }

        // "I send it" tells something, and "send me the photo" is said to somebody else.
        let isTalk = !asked.speaks && all.indices.dropFirst().contains { i in
            let before = all[i - 1].raw
            if asked.isAct(all[i]) { return Answers.speakers.contains(before) || (before == "you" && !(i > 1 && ["thank", "thanks"].contains(all[i - 2].raw))) }
            // "Sign me in" is what the button says.
            return all[i].raw == "me" && (before == "to" || asked.isAct(all[i - 1])) && !(i + 1 < all.count && asked.isOnLabel(all[i - 1]) && asked.isOnLabel(all[i + 1]))
        }
        let isNews = Answers.isNews(all)
        // "The post", "my order" and "the lunch order" are things, not acts.
        let isNoun = { (i: Int) in
            i > 0 && Answers.beforeThings.contains(all[i - 1].raw) || (i > 1 && Answers.beforeThings.contains(all[i - 2].raw) && asked.isObject(all[i - 1]) && !(i + 1 < all.count && Answers.pointed.contains(all[i + 1].raw)))
        }

        // "Yes, cancel booking" and "yes, don't save" repeat the name on the button, word for word.
        let spoken = all.indices.filter { !Answers.filler.contains(all[$0]) || isYes($0) }
        for name in [asked.label, asked.otherName] where !name.isEmpty && !asks && !isTalk && !isNews {
            let front = spoken.dropLast(name.count)
            if !front.isEmpty, front.allSatisfy(isYes), spoken.count > front.count, !isNoun(spoken[front.count]), zip(spoken.suffix(name.count), name).allSatisfy({ all[$0].isWritten(like: $1) }) { return .yes }
        }

        let refused = all.indices.filter { Answers.refuses(all, $0) }
        if !refused.isEmpty {
            return kept.allSatisfy { refused.contains($0) || Answers.withNo.contains(all[$0]) || asked.fits(all[$0]) || asked.touches(all[$0]) } ? .no : .other
        }
        if asks || isTalk || isNews || all.contains(where: Answers.doubts) { return .unclear }
        if kept.contains(where: { Answers.corrects.contains(all[$0]) || asked.isAnotherAct(all[$0]) || asked.wasAnotherAct(all[$0]) }) { return .other }

        // "Yes, sent" is how the ears write "yes, send"; "yes, paid" may just as well be news.
        let isDone = { (i: Int) in
            asked.wasAct(all[i]) && (!asked.isRisky || all[i].raw == "sent") && (0..<i).contains(where: isYes) && (0..<i).allSatisfy { isYes($0) || ["please", "just", "now", "and"].contains(all[$0].raw) }
        }
        let act = kept.first { (asked.isAct(all[$0]) && !isNoun($0)) || isDone($0) }
        // "To him", and names that the question shows, only say again what is asked.
        let repeats = { (i: Int) in
            if people.contains(i), !asked.shows(all[i]) { return asked.names(all[i]) }
            if let act, i > act { return (Answers.receivers.contains(all[i].raw) && asked.takesPeople(all[act])) || ["all", "with", "off"].contains(all[i].raw) || asked.shows(all[i]) }
            return asked.names(all[i]) || (asked.shows(all[i]) && i + 1 < all.count && Answers.toward.contains(all[i + 1].even)) || (i > 0 && Answers.toward.contains(all[i].even) && asked.shows(all[i - 1]))
        }
        let left = kept.filter { !asked.fits(all[$0]) && !isDone($0) && !repeats($0) }.map { all[$0] }
        if agrees, asked.isRisky, Answers.receiver(text, all, left, isAct: asked.isAct).map(asked.showsSomebodyElse) == true { return .no }
        if !left.isEmpty { return agrees || left.contains { asked.touches($0) || asked.wasAct($0) } || left.allSatisfy({ Words.noise.contains($0.even) }) ? .unclear : .other }

        guard asked.isRisky else { return agrees || act != nil || ["do it", "do that"].contains(all.map(\.raw).joined(separator: " ")) ? .yes : .unclear }
        // Two signs: the act by its name, and a yes or what it is done to.
        guard let act else { return .unclear }
        let points = all.indices.contains { Answers.object.contains(all[$0]) || ($0 > act && (Answers.pointed.contains(all[$0].raw) || asked.isObject(all[$0], of: all[act]))) }
        return agrees || (points && !isDone(act)) ? .yes : .unclear
    }

    /// "I did this 3 times. Go on?" does no harm, so its own words answer it.
    private func goOn(_ all: [Heard], _ asked: Asked, asks: Bool) -> Answer {
        // "Keep going", but not "keep it".
        let keeps = { (i: Int) in all[i].raw == "keep" && i + 1 < all.count && ["going", "on", "at", "doing"].contains(all[i + 1].raw) }
        let refused = all.indices.filter { Answers.refuses(all, $0) && !keeps($0) }
        let finished = Finished(all), goesOn = { (i: Int) in Answers.goes.contains(all[i]) || keeps(i) }
        let isPraise = { (i: Int) in finished?.words.contains(i) ?? false || Finished.weak.contains(all[i]) }
        let isYes = { (i: Int) in goesOn(i) || (!isPraise(i) && (Answers.yes.contains(all[i]) || (i == 0 && Answers.yesInFront.contains(all[i])))) }
        let left = all.indices.filter { !refused.contains($0) && !isYes($0) && !isPraise($0) && !Answers.filler.contains(all[$0]) && !asked.shows(all[$0]) }
        if !refused.isEmpty {
            if finished != nil || all.contains(where: Finished.weak.contains), refused.contains(where: { Finished.isNotQuite(all[$0]) }) { return .unclear }
            return left.allSatisfy { Answers.withNo.contains(all[$0]) } ? .no : .other
        }
        if asks { return .unclear }
        if left.contains(where: { Answers.corrects.contains(all[$0]) }) { return .other }
        let agrees = all.indices.contains(where: isYes) || all.map(\.raw).joined(separator: " ") == "do it"
        if let finished, !all.indices.contains(where: goesOn), !(agrees && finished.isPraise) {
            guard left.isEmpty else { return agrees ? .unclear : .other }
            return agrees || Answers.isUnsure(all) ? .unclear : .no
        }
        if all.contains(where: Answers.doubts) { return .unclear }
        if left.isEmpty { return agrees ? .yes : .unclear }
        return agrees || all.indices.contains(where: isPraise) || left.allSatisfy { Words.noise.contains(all[$0].even) } ? .unclear : .other
    }

    public func phrase(for question: String) -> String {
        let asked = Asked(question)
        return asked.isRisky ? "yes, " + asked.say : "yes"
    }
}

/// What a question of the gate is about. It is read from its first words, which are ours; names from the screen stand in quotes.
struct Asked {
    /// Verbs that answer it, in English, as `Answers.verb` gives them.
    private var verbs: Set<String> = []
    /// The words on the button, without small ones.
    private(set) var label: [Heard] = []
    private(set) var otherName: [Heard] = []
    /// All words of the question, also those from the screen.
    private let words: Set<String>
    private(set) var say = "do it"
    private(set) var isRisky = true
    /// The button itself says "me" or "I": "Send me a code".
    private(set) var speaks = false
    private(set) var isGoOn = false
    /// The name that stands next to the button: “Priya Kumar”.
    private let nextTo: [String]

    init(_ question: String) {
        words = Set(Answers.words(question).map(\.even))
        let name = question.range(of: "Next to “").flatMap { r in question[r.upperBound...].firstIndex(of: "”").map { question[r.upperBound..<$0] } } ?? ""
        let isName = !name.contains(where: \.isNumber) && name.split(separator: " ").allSatisfy { $0.first!.isUppercase }
        nextTo = isName ? Answers.words(String(name)).map(\.even) : []
        let first = question.firstIndex(of: "\""), last = question.lastIndex(of: "\"")
        let quoted = first.flatMap { f in last.flatMap { l in f < l ? String(question[question.index(after: f)..<l]) : nil } } ?? ""
        let starts = { (s: String) in question.hasPrefix(s) }
        // Text from the screen stands in quotes and has no say in what is asked.
        let ours = first.flatMap { f in last.map { l in question[..<f] + question[l...] } } ?? question[...]
        if starts("Press \"") { button(quoted) }
        else if starts("Press ") {
            verbs = ["press"]
            if ours.contains("It could run") || ours.contains("to run what") { verbs.insert("run") }
            if ours.contains("may send") { verbs.formUnion(["send", "reply", "post"]) }
            if ours.contains("or delete") { verbs.insert("delete") }
            if ours.contains("or submit") { verbs.insert("submit") }
            say = ours.contains("It may send \"") ? "send" : ours.contains("to run what") ? "run it" : "press it"
        }
        else if starts("Close without saving") { label = Answers.words("don't save"); otherName = Answers.words("close without saving"); say = "don't save" }
        else if starts("Close ") { verbs = ["close"]; isRisky = false }
        else if starts("Quit ") { verbs = ["quit"]; say = "quit"; isRisky = ours.contains("unsaved"); if !isRisky { verbs.insert("close") } }
        else if starts("Start a mail") { verbs = ["mail", "open", "send"]; isRisky = false }
        else if starts("Keep clicking ") || starts("Click ") { verbs = ["press"]; say = "click it" }
        // In a terminal people say "yes, run it" to the letters too. Return is asked about on its own.
        else if starts("Type ") { verbs = ours.contains("into this page") ? ["type"] : ["type", "run"]; say = question.hasSuffix("run it?") ? "run it" : "type it" }
        else if starts("Run ") { verbs = ["run"]; say = "run it" }
        else if starts("Open ") { verbs = ["open"]; say = "open it" }
        else if starts("Paste ") { verbs = ["paste"]; say = "paste it" }
        else if starts("Drag ") { verbs = ["drag", "delete"]; say = "drag it" }
        else if starts("Replace ") { verbs = ["replace"]; say = "replace it" }
        else if starts("Lock ") { verbs = ["lock"]; say = "lock it" }
        else if starts("Log out") { verbs = ["log"]; say = "log out"; label = Answers.words("log out") }
        else if starts("I did this "), question.hasSuffix(" Go on?") { isGoOn = true; isRisky = false }
        else {
            // Asked by another part of the app.
            isRisky = Risk.commits(Risk.words(question), role: "button", on: Surface(bundleID: "", appName: "", windowTitle: ""), finding: false)
            if let act = Answers.words(question).lazy.compactMap(Answers.verb).first { verbs = [act]; say = act }
        }
    }

    private mutating func button(_ name: String) {
        let words = Risk.words(name), named = Answers.words(name)
        speaks = named.contains { ["i", "me", "we"].contains($0.raw) }
        label = named.filter { !Answers.filler.contains($0) }
        // The label may be written with look-alike letters; what the person says is not.
        verbs = Set((label + words.map(Heard.init)).compactMap(Answers.verb))
        if let act = Acts.verb(in: words) { verbs.formUnion([Answers.verb(Heard(act)) ?? act]) }
        // "Close account" is more than closing something.
        verbs.remove("close")
        verbs.insert("press")
        let isSimple = words.count <= 3 && name.count <= 24 && words.allSatisfy { w in w.count > 1 && w.utf8.allSatisfy { (0x61...0x7A).contains($0) } }
        // "Yes, no" and "yes, stop" are no way to press a button that says so.
        let own = label.contains { !Answers.yes.contains($0) && !Answers.bareNo.contains($0.raw) }
        if let act = Acts.verb(in: words) { say = act }
        else if isSimple, own { say = Text.clean(name).filter { $0.isLetter || $0 == " " || $0 == "'" }.split(separator: " ").joined(separator: " ") }
        else if let act = label.lazy.compactMap(Answers.verb).first(where: { $0 != "close" }) { say = act }
        else { say = "press it" }
        // Said back by the person, the short words must be known.
        if say == "don't save" { label = Answers.words(say) }
        // "Don't send" and "Undo send" are not pressed by "yes, send".
        if label.indices.contains(where: { Answers.refuses(label, $0) }) { verbs = ["press"] }
        if !own { label = [] }
    }

    /// The asked verb. A word that is no verb of ours names the act only when it is one and stands on the button: "place your order".
    func isAct(_ word: Heard) -> Bool { Answers.verb(word).map(verbs.contains) ?? (Answers.labelVerbs.contains(word.raw) && label.contains(word)) }
    /// The same act, told as done: "sent".
    func wasAct(_ word: Heard) -> Bool { Answers.done[word.raw].map(verbs.contains) ?? false }
    func wasAnotherAct(_ word: Heard) -> Bool { Answers.done[word.raw] != nil && !wasAct(word) && !isOnLabel(word) }
    /// Some form of the asked verb, whatever it says: "அனுப்பினியா".
    func touches(_ word: Heard) -> Bool { Answers.stem(of: word).map { $0 == "" || verbs.contains($0) } ?? false || Answers.resembles(word, verbs) }
    func isOnLabel(_ word: Heard) -> Bool { label.contains(where: word.isWritten) }
    private func isThing(_ word: Heard) -> Bool { isOnLabel(word) && Answers.verb(word) == nil || verbs.contains { Answers.things[$0]?.contains(word.even) ?? false } }
    /// A thing that tells what is meant, not merely "all" or "him".
    func isObject(_ word: Heard, of act: Heard? = nil) -> Bool {
        if let act, !isOnLabel(word), let v = Answers.verb(act), !(Answers.things[v]?.contains(word.even) ?? false) { return false }
        return isThing(word) && !["all", "everything", "him", "her"].contains(word.raw) && !Answers.labelVerbs.contains(word.raw)
    }
    /// "Send it to him", but not "delete it to him" or "pay him", which is no button in a shop.
    func takesPeople(_ act: Heard) -> Bool { ["send", "reply", "post", "share", "call", "mail", "transfer"].contains(Answers.verb(act) ?? Answers.done[act.raw] ?? "") }
    func fits(_ word: Heard) -> Bool { isAct(word) || isThing(word) || (isOnLabel(word) && Answers.verb(word) != "close") }
    func isAnotherAct(_ word: Heard) -> Bool { Answers.verb(word) != nil && !fits(word) }
    func shows(_ word: Heard) -> Bool { words.contains(word.even) }
    /// "To Tom" beside “Priya” is somebody else. "To Preya" may be only badly heard, and nobody knows who "Subject" is.
    func showsSomebodyElse(_ said: String) -> Bool {
        (1...3).contains(nextTo.count) && nextTo.allSatisfy { !Answers.noPerson.contains($0) && $0.first != said.first && !$0.contains(said) && !said.contains($0) }
    }
    /// "Priyakku": a name from the question with the Tamil ending for "to".
    func names(_ word: Heard) -> Bool {
        let latin = Text.fold(Text.latin(word.raw))
        return ["yuku", "vuku", "uku", "ku"].contains { end in
            guard Text.ends(latin, end), latin.utf8.count >= end.utf8.count + 3 else { return false }
            let name = String(latin.dropLast(end.count)), c = Array(name)
            // Tamil cannot write "Pr" at the beginning: "பிரியா".
            return words.contains(name) || (!word.raw.utf8.allSatisfy { $0 < 0x80 } && c.count > 3 && c[1] == "i" && "rl".contains(c[2]) && words.contains(String(c[0]) + String(c[2...])))
        }
    }
}

/// Words of answers, cleaned the same way as the words that are heard.
enum Answers {
    /// They do not want it any more, without a "no" to the question itself.
    static let waves: Set<String> = ["forget it", "forget about it", "forget that", "never mind", "nevermind", "skip it", "skip that", "actually no", "hmm no", "no not today", "not today", "not now", "no not now", "leave it", "no leave it", "drop it", "maybe later", "not yet", "no not yet", "better not"]
    static func words(_ text: String) -> [Heard] {
        // "N'envoie pas", "l'envoie": French ties its small words to the verb.
        let parts = Text.spoken(text).split(whereSeparator: \.isWhitespace).map { w in ["l'", "n'", "j'"].contains(String(w.prefix(2))) ? w.prefix(1) + " " + w.dropFirst(2) : String(w) }
        return Text.words(parts.joined(separator: " ")).map(Text.plainTamil).flatMap { w in split[w] ?? unspaced(w) }.map(Heard.init)
    }
    private static let endings = list("ください 下さい して 吧 给他 给她 给他们"), fronts = list("是的 好的 可以 好 是 对 行 嗯 はい うん ใช่ 네")
    /// "是的发送": Chinese, Japanese and Thai write yes and the act as one word.
    private static func unspaced(_ word: String) -> [String] {
        guard let first = word.unicodeScalars.first?.value, first >= 0x3040 || (0x0E00...0x0E7F).contains(first), !yes.contains(Heard(word)), !filler.contains(Heard(word)) else { return [word] }
        // "送ってください", "发给他".
        if let end = endings.first(where: { Text.ends(word, $0) }) { return unspaced(String(word.unicodeScalars.dropLast(end.unicodeScalars.count))) }
        guard let front = fronts.first(where: { Text.begins(word, $0) }) else { return [word] }
        return [front, String(word.unicodeScalars.dropFirst(front.unicodeScalars.count))]
    }
    private static func list(_ s: String) -> [String] { s.split(separator: " ").map { Text.heard(String($0)) } }
    /// Contracted or written as one word.
    private static let split = ["yesplease": ["yes", "please"], "sendit": ["send", "it"], "cannot": ["not"], "goahead": ["go", "ahead"]]

    static let yes = Vocabulary("""
        yes yeah yep yup yah ya ok okay okey k sure right correct confirm confirmed fine alright absolutely definitely certainly continue proceed agreed perfect course go ahead adelante dale avanti allez vas \
        ஆமா ஆமாம் ஆம் சரி ஓகே எஸ் sí sì claro vale oui ouais daccord ja jawohl klar gerne sim isso va bene certo да ага хорошо так tak dobrze evet tamam olur نعم ايوه أيوه حسنا हाँ हां जी ठीक \
        হ্যাঁ అవును ഉവ്വ് ಹೌದು 是 是的 好 好的 对 可以 行 嗯 はい うん ええ お願いします 네 예 응 그래 oke iya có vâng ใช่ ครับ ค่ะ ano igen ναι כן
        """, spelled: "aama aamaa seri sari yes yeah ok okay")
    /// Yes in other languages, written with Latin letters. Later in a sentence they are other words: "sari da", "theek hai".
    static let yesInFront = Vocabulary("da hai shi dui hao keyi aye", spelled: "haan han haanji hanji ji bilkul zaroor theek thik accha acha")
    /// "Going on" in answer to "Go on?".
    static let goes = Vocabulary("go going continue proceed carry resume again more once weiter weitermachen sigue continúa continua continuez avanti дальше продолжай devam 继续 繼續 続けて 계속 தொடரு தொடர் தொடருங்க இன்னும் கண்டினியூ", spelled: "thodaru thodarunga innum")
    /// "You can send it" gives leave. "Can you send it" asks for it.
    static let may: Set = ["can", "may"]
    /// The person that an answer names: "yes, send it to Tom", "haan, Tom ko bhejo", "yes, call Tom". Only a capital letter tells a name from
    /// "to my boss", so at the beginning of a sentence and in other scripts nobody knows.
    static func receiver(_ text: String, _ all: [Heard], _ left: [Heard], isAct: (Heard) -> Bool) -> String? {
        let capital = capitals(text)
        guard left.count <= 2 else { return nil }
        return all.indices.first { i in
            guard left.contains(all[i]), capital.contains(all[i].even), !noPerson.contains(all[i].even) else { return false }
            return (i > 0 && (forPeople.contains(all[i - 1].raw) || (isAct(all[i - 1]) && ["call", "pay", "message"].contains(verb(all[i - 1]))))) || (i + 1 < all.count && toward.contains(all[i + 1].even))
        }.map { all[$0].even }
    }
    private static func capitals(_ text: String) -> Set<String> { Set(text.split { !$0.isLetter }.dropFirst().filter { $0.first!.isUppercase }.map { Heard(Text.spoken(String($0))).even }) }
    /// Where a word names who gets it or whom the act is done to.
    static func people(_ text: String, _ all: [Heard], isAct: (Heard) -> Bool) -> Set<Int> {
        let capital = capitals(text)
        return Set(all.indices.dropFirst().filter { i in
            // "Schicken Sie es" is polite, "an An" is a person.
            guard !nobody.contains(all[i]) || (capital.contains(all[i].even) && !formal.contains(all[i].raw)) else { return false }
            return (forPeople.contains(all[i - 1].raw) && all[..<(i - 1)].contains(where: isAct)) || (isAct(all[i - 1]) && capital.contains(all[i].even)) || (i + 1 < all.count && toward.contains(all[i + 1].even))
        })
    }
    private static let formal: Set = ["sie", "ihnen", "ihr", "ihre", "ihren", "ihm", "ihn", "it", "him", "her", "them", "everyone", "all"]
    /// After "to" these are no name.
    private static let nobody = Vocabulary("""
        the a an my your him her them it us me you this that these those his their now please do be la el los las les le lo il gli der die das den dem ihn ihm ihr ihnen sie mein meine mi mio mia él ella ellos elle lui eux lei loro ele ela eles \
        उसे इसे उस इस उन ye wo us is un ye liye
        """, spelled: "usko isko avan aval avar athu ithu")
    private static let forPeople: Set = ["to", "a", "à", "para", "pra", "an", "naar", "aan", "till", "til", "к", "do", "ke", "kepada"]
    /// Capital letters that name nobody in particular.
    static let noPerson = Set(("mom mum mama mutter mami dad papa daddy vater papi amma appa boss chef chefin frau mann bruder schwester team gruppe group everyone everybody all alle work "
        + "subject betreff asunto objet oggetto draft entwurf message nachricht new inbox today yesterday online cc bcc from attach attachment edited delivered read sent seen reply "
        + "monday tuesday wednesday thursday friday saturday sunday montag dienstag mittwoch donnerstag freitag samstag sonntag").split(separator: " ").map { Heard(String($0)).even })
    static let speakers: Set = ["j", "je", "ich", "yo", "eu", "io", "i", "we", "he", "she", "they", "who"]
    static let receivers: Set = ["to", "him", "her", "them", "his", "their", "a", "para", "naar", "till", "til", "к", "для"]
    /// After these the next word is a thing, not an act: "the post", "that call".
    static let beforeThings: Set = ["the", "a", "an", "my", "your", "his", "her", "our", "their", "this", "that", "these", "those", "some", "any", "another", "every", "each", "next", "last", "first", "new", "of", "in", "for", "le", "la", "les", "el", "los", "las", "un", "una", "une", "ein", "eine", "il"]
    /// Small words after a name: "to Priya" in Hindi and Tamil.
    static let toward: Set = ["ko", "ke", "ku", "ka", "को", "के", "கு", "க்கு"]
    /// Small words that change nothing.
    static let filler = Vocabulary("""
        please pls plz just now then so uh um oh ah well i you the a an that this it them these those one do for me my kindly quickly thank thanks da di pa ma bro dei \
        செய் பண்ணு பண்ணுங்க பண்ணுங்கள் பண்ணிடு பண்ணிடுங்க பண்ணுடா அதை அத இதை இத அந்த இந்த கொஞ்சம் இப்போ இப்ப டா டி பா மா por favor lo la el los las bitte es das die der den sie le les l sil vous plaît te o per пожалуйста это его ее \
        को इसे उसे कर दो कीजिए करो करें करिए दीजिए दे जी है do hai ye wo y thats its of good great looks 吧 请 把 它 して ください を 주세요 해 해주세요 lütfen onu من فضلك tolong itu và đi and
        """, spelled: "konjam ippo ippa ippove adha adhai atha athai idha idhai antha intha andha indha pannu panu pannunga pannidu panidu pannidunga pannalam seiyi ko karo karen kariye kar kardo dijiye kijiye isko ise yeh usko bhai yaar ji")
    /// What the act is done to. In other languages it may stand before the verb; in English only after it.
    static let object = Vocabulary("அதை அத இதை இத இதையும் அதையும் lo la es le ihn sie его ее 它 इसे उसे itu onu envíalo mándalo invialo bórralo elimínalo págalo cómpralo llámalo llámala", spelled: "adha adhai atha athai idha idhai isko ise usko")
    static let pointed: Set = ["it", "that", "this", "them", "these", "those"]

    // MARK: no

    /// A button that says only this is not answered with its own name.
    static let bareNo: Set = ["no", "nope", "not", "never", "dont", "wait", "stop", "cancel", "hold", "abort"]
    private static let no = Vocabulary("""
        n nah nay unsend undo without neither nor none refuse reject deny decline enough cant doesnt didnt isnt arent wasnt werent havent hasnt hadnt couldnt wouldnt shouldnt mustnt neednt aint donot dunno \
        வேண்டாம் வேணாம் வேண்டா வேணா இல்ல இல்லை இல்லே நிறுத்து நில்லு இரு இருங்க பொறு போதும் நோ கேன்சல் வெயிட் ஸ்டாப் \
        nein nicht nichts kein keine keinen keinesfalls keineswegs niemals nie noch ohne halt warte warten stopp abbrechen nee niet geen nooit wacht stoppen non ne pas jamais aucun rien sans arrête arrêtez attends attendez annuler annule não nao nunca nem sem pare espere cancela cancelar no ni jamás sin detente espera alto basta suficiente mai niente senza aspetta fermati fermo annulla assez genug \
        нет не ни нельзя никогда стой стоп подожди погоди отмена отмени хватит ні немає nie nigdy czekaj stój przestań anuluj hayır yok olmaz dur bekle iptal yapma değil لا لن لم مش مو ليس ليست بدون غير توقف انتظر الغاء إلغاء كفى نہیں مت نہ نا نه نکن \
        नहीं नही मत न रुको बंद नको नका नाही بس না নয় নাই నో వద్దు కాదు లేదు ಬೇಡ ಇಲ್ಲ വേണ്ട ഇല്ല അരുത് નહીં નહિ ના નથી ਨਹੀਂ ਨਹੀ ਨਾ ନାହିଁ ନା එපා නැහැ \
        いや だめ ダメ 駄目 キャンセル ストップ 안 못 마 마요 마세요 말고 말아 아니 싫어 멈춰 잠깐 잠깐만 취소 그만 tidak tak nggak enggak gak jangan bukan belum batal tunggu berhenti không đừng chưa khoan dừng hủy thôi nej ej nei aldrig aldri inte ikke vent ei älä ala nem όχι μη μην δεν לא אל בלי עצור חכה ne nemoj neboj nu
        """, spelled: """
        no nope nah dont not never stop cancel wait hold leave keep later abort nothing venda vendam vendaam vena venam venaam illa illai ila ile niruthu nillu iru irunga poru pothum podhum kudathu koodathu koodadhu kudadhu maaten maatten mudiyathu mudiyadhu mat nahi nahin nai nhi nahee cant shouldnt mustnt wont bas ruko rukho
        """, loose: true)
    /// Chinese, Japanese, Korean and Thai write the refusal inside the word; so does Tamil: "அனுப்பாதே", "அனுப்பக்கூடாது".
    private static let noInside = list("""
        ாத வேண்டா வேணா வேண்டாம் கூடாது கூடாத மாட்டே மாட்டோ முடியாது தேவையில்ல வில்லை 不 别 別 勿 莫 停 取消 拒 禁 甭 暂 暫 等 ない ません ぬ やめ 中止 停止 待っ いいえ まって だめ 지마 지 말 지말 지않 않 취소 그만 아니 싫 멈 못해 ไม่ อย่า ห้าม หยุด ยกเลิก ಬೇಡ ಬಾರದು വേണ്ട രുത് వద్ద కూడదు ಕೂಡದು
        """)
    /// "送るな", and Korean "안보내", Arabic "لاترسل".
    private static let noAtEnd = list("な なよ なって"), noInFront = list("안 못 لا")
    /// "Gönderme", "silme": the verb with -me or -ma.
    private static let turkish = Set(["gönder", "yolla", "at", "sil", "kaldır", "kapat", "aç", "al", "satın al", "öde", "ara", "çalıştır", "yükle", "paylaş", "bas", "tıkla", "yaz", "kaydet", "değiştir", "taşı", "yapıştır", "onayla", "sat", "et", "yap"]
        .flatMap { v in ["me", "ma", "meyin", "mayın", "mesin", "masın"].map { Text.heard(v + $0) } })
    /// Beginnings of Tamil verbs in Latin letters, evened out. "Pann" goes with every loan word: "send pannadha".
    private static let latinStems = [("anup", "send"), ("nik", "delete"), ("alik", "delete"), ("alic", "delete"), ("mud", "close"), ("tira", "open"), ("selut", "pay"), ("vang", "pay"), ("pakir", "share"), ("pagir", "share"), ("kupid", "call"), ("kupud", "call"),
                                     ("alaik", "call"), ("alut", "press"), ("amuk", "press"), ("otat", "run"), ("otad", "run"), ("elut", "type"), ("elud", "type"), ("panat", ""), ("panad", ""), ("panid", ""), ("panit", ""), ("panin", ""), ("panav", ""), ("panal", ""), ("panra", ""), ("seyat", ""), ("seyad", "")]
    private static let tamilStems = [("அனுப்", "send"), ("நீக்", "delete"), ("அழி", "delete"), ("மூட", "close"), ("திற", "open"), ("செலுத்", "pay"), ("வாங்", "pay"), ("விற்", "sell"), ("பகிர", "share"), ("அழை", "call"), ("கூப்", "call"), ("ஓட்", "run"),
                                     ("ஒட்", "paste"), ("அழுத்", "press"), ("எழுத", "type"), ("பண்ண", ""), ("செய்", "")].map { (Text.heard($0.0), $0.1) }

    /// The verb whose form this is, or "" for a helper word: "அனுப்பினேன்", "pannitten". It says nothing about what the form means.
    static func stem(of word: Heard) -> String? {
        tamilStems.first { Text.begins(word.raw, $0.0) }?.1 ?? latinStems.first { Text.begins(word.even, $0.0) && word.even.utf8.count > $0.0.utf8.count + 1 }?.1
    }

    /// "Don't", in front of the verb or inside it.
    static func negates(_ w: Heard) -> Bool { negative.contains(w) || turkish.contains(w.raw) || (tamilNo.contains { Text.holds(w.raw, $0) } && !Text.begins(w.raw, "எல்ல")) || isTanglishNo(w) }
    private static let negative = Vocabulary("nicht kein keine ohne nie ne pas jamais sans não nunca sem sin non mai senza niet geen zonder не нельзя без bez لا بدون मत नहीं बिना jangan tanpa đừng không inte ikke ej வேண்டாம் வேணாம்", spelled: "dont not never without wont cant shouldnt vendam vendaam venam venaam mat nahi nahin mudiyathu koodathu koodadhu kudadhu", loose: true)
    /// These languages say no after the verb.
    static func isIndian(_ word: String) -> Bool { word.unicodeScalars.first.map { (0x0900...0x0DFF).contains($0.value) } ?? false || ["vendam", "vendaam", "venam", "venaam", "mat", "nahi", "nahin", "koodathu", "koodadhu", "kudadhu"].contains(word) || isTanglishNo(Heard(word)) }
    private static let tamilNo = list("ாத வேண்டா வேணா கூடாது கூடாத")
    /// "Anuppadha", "azhikkadhe", "pannaadheenga".
    private static func isTanglishNo(_ w: Heard) -> Bool {
        guard let stem = latinStems.first(where: { Text.begins(w.even, $0.0) })?.0 else { return false }
        let rest = String(w.even.dropFirst(stem.count - (Text.ends(stem, "at") || Text.ends(stem, "ad") ? 2 : 0)))
        return ["ate", "ade", "ata", "ada", "ati", "adi", "avenda", "avena"].contains { Text.holds(rest, $0) }
    }

    static func refuses(_ all: [Heard], _ i: Int) -> Bool {
        let w = all[i]
        // "Bhej do na" only asks nicely; "na bhejo" says no.
        if ["na", "ना"].contains(w.even) { return i == 0 || (i + 1 < all.count && verb(all[i + 1]) != nil) }
        if no.contains(w) || turkish.contains(w.raw) || noInside.contains(where: { Text.holds(w.raw, $0) }) || noAtEnd.contains(where: { Text.ends(w.raw, $0) }) { return true }
        return noInFront.contains { Text.begins(w.raw, $0) } || isTanglishNo(w)
    }

    /// Words that make a yes uncertain, or put it off. A question or a report may stand without a space: "发送了吗", "보냈어".
    static func doubts(_ word: Heard) -> Bool { unsure.contains(word) || ["na", "ना"].contains(word.even) || unsureInside.contains { Text.holds(word.raw, $0) } }
    static func isUnsure(_ all: [Heard]) -> Bool { all.contains(where: unsure.contains) }
    private static let unsureInside = list("吗 嗎 没 沒 未 了 ました ますか でしょ かな 했 냈 稍后 稍後 以后 以後 明天 后天 回头 等会 一会 あとで 後で 明日 나중 내일 이따 แล้ว ทีหลัง พรุ่งนี้ หรือ அப்புற அப்பற பிறகு நாளை")
    private static let unsure = Vocabulary("""
        tomorrow tonight morning evening afternoon night monday tuesday wednesday thursday friday saturday sunday when whenever until till unless if maybe perhaps probably possibly might soon almost already yet \
        mañana luego después más demain bientôt tard morgen später nachher gleich vielleicht domani dopo tardi amanhã depois завтра потом позже может jutro potem później yarın sonra besok nanti غدا بعدين لاحقا कल बाद αύριο מחר אחר
        """, spelled: "apram apuram apparam aprama pinnadi naalaiku naalaikku naalaki kal baad", loose: true)
    /// What may stand beside a no: "wait a minute", "never mind", "leave it open".
    static let withNo = Vocabulary("अभी abhi nada nichts rien minute moment second sec mind on yet way open there alone thing again at all want need to touch bitte danke gracias merci going envíes envíe mandes envoie envoyez borres elimines compres llames abras பண்ண அனுப்ப நீக்க அனுப்பக் பண்ணக்", spelled: "touch panna panra anuppa abhi", loose: true)
    static let corrects = Vocabulary("but instead first before after change use other another different wrong else rather only except வேற வேறு முதல்ல மாத்து pero primero cambia mais aber zuerst anders но сначала", spelled: "vera vere muthalla mudhalla maathu", loose: true)

    // MARK: news

    /// "Lo envía", "él envía", "l'a supprimé": he does it, or it is done. As an order the small word comes last: "envíalo".
    /// "Ya lo envié" is over with, and so is "bhej di". A recognizer that leaves out the accents makes "lo envie" of it.
    static func isNews(_ all: [Heard]) -> Bool {
        all.indices.contains { i in
            let before = i > 0 ? all[i - 1] : nil
            if let before, ["di", "दी", "दिया", "diya"].contains(all[i].exact), ["bhej", "kar", "hata", "mita", "kharid", "khol", "भेज", "कर", "हटा", "मिटा", "खोल"].contains(before.raw) { return true }
            guard tells.contains(all[i].raw) else { return false }
            if let before, inFront.contains(before) || people.contains(before) { return true }
            // Behind it "el" is "él": "lo manda él".
            if all.contains(where: { already.contains($0) || people.contains($0) }) || all.last?.exact == "el" { return true }
            // "Si envía" is "if they send it"; the yes has an accent.
            if all.contains(where: { $0.exact == "si" }) { return true }
            // "Pague" is an order in Portuguese, and in Spanish too, but there "pagué" sounds nearly the same.
            return !all[i].hasAccents && maybePast.contains(all[i].raw) && !all.contains { $0.hasAccents || ["sim", "isso", "isto", "voce", "agora"].contains($0.raw) }
        }
    }
    private static func forms(_ s: String) -> Set<String> { Set(list(s)) }
    /// Orders that also tell what somebody does.
    private static let tells = forms("""
        envía envíe envío manda mande mando borra borre borro elimina elimine elimino compra compre compro paga pague pago llama llame llamo abre abra abro cierra cierre cierro publica publique comparte comparta cancela cancele acepta acepte confirma confirme guarda guarde firma firme \
        apaga apague apago exclui exclua compartilha compartilhe chama chame liga ligue fecha feche fecho aceita aceite salva salve invia invii invio cancella cancelli chiama chiami apre apra apri chiude chiuda chiudi pubblica condivide condividi rimuove rimuovi accetta conferma acquista ordina vende vendi \
        envoie supprime efface achète paie paye appelle ouvre ferme publie valide annule commande
        """)
    /// "Enví(é)", "pagu(é)", "supprim(é)" without the accent.
    private static let maybePast = forms("envie mande borre elimine compre pague llame cancele acepte confirme publique guarde firme")
    private static let inFront = Vocabulary("lo la los las le les l se me te nos vous o a os as gli li ne ha ho han he has ai as hai avete hanno abbiamo hemos ont avons avez")
    private static let people = Vocabulary("él ella ellos ellas usted yo nosotros ele ela eles elas eu nós lui lei loro io noi il elle ils elles on je j nous")
    private static let already = Vocabulary("ya já ja déjà già gia deja", loose: true)

    // MARK: acts

    /// "Cierres" for "cierra". Never enough for a yes.
    static func resembles(_ word: Heard, _ acts: Set<String>) -> Bool {
        let own = Array(word.raw.unicodeScalars), enough = own.first?.isASCII == true ? 4 : 3
        return own.count >= enough && verbs.contains { form, verb in acts.contains(verb) && zip(form.unicodeScalars, own).prefix { $0 == $1 }.count >= enough }
    }

    /// The act that a word names, and only its command forms. Unknown forms name nothing: most of them say something else.
    /// "Achete" is "achète" or "acheté", and nobody knows which.
    static func verb(_ word: Heard) -> String? {
        if word.hasAccents ? !written.contains(word.exact) : word.raw == "achete" { return nil }
        if let v = verbs[word.raw] ?? spelled[word.even] { return v }
        guard let v = Acts.verbs[Text.clean(word.raw)], !names.contains(word.raw) else { return nil }
        return groups[v] ?? v
    }
    private static let groups = ["buy": "pay", "don't save": "dont save", "log out": "log"]
    /// Label words of other languages that sound like names or small words.
    private static let names: Set = ["dona", "ban", "jaa", "azhi"]
    /// Verbs that count only when the button carries them: "Place your order", "Go live".
    static let labelVerbs: Set = ["place", "go", "make", "get", "finish", "complete", "end", "leave", "block", "report", "reset", "sign", "add", "create", "turn", "set", "reserve", "hire", "invite", "follow", "unfollow", "switch", "enable", "disable", "activate", "upgrade", "renew",
                                  "redeem", "claim", "apply", "register", "vote", "bid", "offer", "schedule", "upload", "restart", "update", "connect", "disconnect", "unlock", "reply", "forward", "decline", "cancel", "stop"]

    /// All forms with their accents: "supprime" is an order, "supprimé" is news.
    private static let written = lists.words.union(Acts.written)
    private static var verbs: [String: String] { lists.verbs }
    private static let lists: (verbs: [String: String], words: Set<String>) = {
        var out: [String: String] = [:], exact: Set<String> = []
        for (verb, words) in [
            ("send", "send resend sende schick schicke envoie envoyez envoi envía envia enviá envíe envíalo envialo envíala envíaselo envíasela manda mandá mándalo mándala mándaselo mándasela envie invia invialo отправь отправляй пошли wyślij gönder ارسلها أرسلها 发 發 भेज भेजो भेजिए 送って 送る 보내 보내줘 보내요 kirim gửi ส่ง சென்ட் செண்ட் ஸெண்ட்"), ("reply", "reply ரிப்ளை"), ("submit", "submit சப்மிட்"),
            ("post", "post publish tweet repost போஸ்ட்"), ("share", "share பகிர் பகிருங்க பகிருங்கள் பகிரவும் பகிர்ந்திடு ஷேர்"),
            ("pay", "pay buy purchase order book donate checkout subscribe bezahl bezahle kauf kaufe paie payez achète paga pagá págalo compra comprá cómpralo pague compre заплати оплати купи zapłać kup öde खरीदो 払って 買って bayar beli பே ஆர்டர்"), ("sell", "sell invest trade விற்கவும் விற்றுவிடு"),
            ("transfer", "transfer withdraw deposit"), ("delete", """
             delete remove erase trash clear empty wipe discard purge lösch lösche supprime supprimez efface borra borrá bórralo elimina eliminá elimínalo apaga elimine cancella удали удаляй usuń sil हटाओ हटा मिटा मिटाओ 消して 削除して 지워 지워줘 삭제해 hapus xóa ลบ \
             அழி அழிங்க அழிங்கள் அழியுங்கள் அழிச்சிடு அழிச்சிடுங்க அழிச்சுடு அழிச்சுடுங்க அழித்துவிடு அழித்துவிடுங்கள் அழித்திடு அழிக்கவும் அழிக்கலாம் டெலீட் டிலீட் டெலிட் டிலிட் azhi
             """), ("replace", "replace overwrite"), ("call", "call dial ring anrufen appelle llama llamá llámala llámalo ligue chiama позвони 電話して 전화해 telepon அழை அழைங்க அழையுங்கள் அழைக்கவும் கூப்பிடு கூப்பிடுங்க கூப்பிடுங்கள் கூப்பிடவும் கூப்டு கூப்டுங்க கால்"),
            ("join", "join answer ஜாயின்"), ("run", "run execute start launch ரன்"), ("allow", "allow grant accept agree approve authorize"), ("install", "install இன்ஸ்டால்"), ("merge", "merge"), ("deploy", "deploy"), ("push", "push"), ("press", "press click tap hit பிரஸ் கிளிக்"), ("type", "type write enter டைப்"),
            ("open", "open öffne abre ouvre apri открой खोलो खोल 打开 開いて 열어 திற திறங்க திறங்கள் திறக்கவும் திறக்கலாம் திறந்திடு திறந்துவிடு ஓபன் ஓப்பன்"), ("paste", "paste பேஸ்ட்"), ("drag", "drag move drop"), ("lock", "lock"), ("log", "log logout signout"), ("quit", "quit exit"),
            ("save", "save சேவ்"), ("print", "print"), ("copy", "copy"), ("undo", "undo"), ("search", "search find"),
            ("close", "close shut க்ளோஸ் குளோஸ் cerrar cierra fermer ferme schließen chiudi fechar feche закрыть закрой 关闭 關閉 閉じる 閉じて 닫기 닫아 kapat بند إغلاق tutup đóng ปิด sluit zamknij"),
        ] { for w in words.split(whereSeparator: \.isWhitespace) { out[Text.heard(String(w))] = verb; exact.insert(Text.spoken(String(w))) } }
        // Command, what is over with, what is wished: "அனுப்பு", "அனுப்பிடுங்க", "அனுப்பவும்".
        for (verb, tell, over, wish) in [("send", "அனுப்பு", "அனுப்பி", "அனுப்ப"), ("delete", "நீக்கு", "நீக்கி", "நீக்க"), ("close", "மூடு", "மூடி", "மூட"), ("pay", "செலுத்து", "செலுத்தி", "செலுத்த"), ("pay", "வாங்கு", "வாங்கி", "வாங்க"),
                                         ("run", "ஓட்டு", "ஓட்டி", "ஓட்ட"), ("paste", "ஒட்டு", "ஒட்டி", "ஒட்ட"), ("press", "அழுத்து", "அழுத்தி", "அழுத்த"), ("type", "எழுது", "எழுதி", "எழுத"), ("replace", "மாற்று", "மாற்றி", "மாற்ற")] {
            let forms = ["", "ங்க", "ங்கள்", "ங்கோ", "டா", "க"].map { tell + $0 } + ["டு", "டுங்க", "டுங்கள்", "டுடா", "ரு", "ருங்க", "விடு", "விடுங்க", "விடுங்கள்", "டலாம்"].map { over + $0 } + ["வும்", "லாம்"].map { wish + $0 }
            for f in forms { out[Text.heard(f)] = verb }
        }
        return (out, exact)
    }()

    /// Tanglish and Hindi in Latin letters, evened out.
    private static let spelled: [String: String] = {
        var out: [String: String] = [:]
        for (verb, words) in [
            ("send", "bhejo bhej bhejdo bhejiye bhejna"), ("pay", "kharido kharid"), ("delete", "hatao hata hatado mitao mita mitado azhichidu azhichudu azhichidunga azhichudunga azhinga azhikkavum"), ("run", "chalao chala"),
            ("open", "kholo khol kholdo thira tirangal thiranga thirakkavum thirandhidu"), ("close", "bandh band"), ("call", "kooppidu kooppidunga kooppiduda kooppidavum"), ("share", "pakir pakirunga pagirunga"),
        ] { for w in words.split(separator: " ") { out[Text.fold(String(w))] = verb } }
        for (verb, tell, over, wish) in [("send", "anuppu", "anuppi", "anuppa"), ("delete", "neekku", "neekki", "neekka"), ("close", "moodu", "moodi", "mooda"), ("pay", "seluthu", "seluthi", "selutha"), ("pay", "vaangu", "vaangi", "vaanga"), ("press", "azhuthu", "azhuthi", "azhutha"), ("press", "amukku", "amukki", "amukka")] {
            let forms = ["", "nga", "ngo", "ngal", "da", "di", "du", "dunga"].map { tell + $0 } + ["du", "dunga", "dungo", "duda", "ru", "runga", "vidu", "vidunga", "dalam"].map { over + $0 } + ["vum", "lam"].map { wish + $0 }
            for f in forms { out[Text.fold(f)] = verb }
        }
        return out
    }()

    /// How the same acts sound when they are done or on their way. The speech recognizer often writes "sent" for "send".
    static let done: [String: String] = {
        var out: [String: String] = [:]
        for (verb, words) in [
            ("send", "sent sending resent gesendet geschickt envoyé enviado enviada inviato inviata отправлено отправил verzonden gönderildi"), ("reply", "replied replying"), ("submit", "submitted submitting"), ("post", "posted posting published publishing tweeted"), ("share", "shared sharing"),
            ("pay", "paid paying bought buying purchased ordered ordering booked booking donated subscribed bezahlt gekauft payé acheté pagado comprado pago pagato оплачено"), ("sell", "sold selling"), ("transfer", "transferred transferring"),
            ("delete", "deleted deleting removed removing erased trashed cleared emptied gelöscht supprimé borrado eliminado apagado eliminato cancellato удалено"), ("replace", "replaced replacing overwritten"), ("call", "called calling"), ("join", "joined joining answered"),
            ("run", "ran running executed started launched"), ("allow", "allowed allowing accepted accepting agreed approved approving authorized granted"), ("install", "installed installing"), ("merge", "merged merging"), ("deploy", "deployed deploying"), ("push", "pushed pushing"),
            ("press", "pressed pressing clicked clicking tapped"), ("type", "typed typing wrote written entered"), ("open", "opened opening geöffnet ouvert abierto aberto aperto открыто"), ("paste", "pasted pasting"), ("drag", "dragged dragging moved dropped"), ("lock", "locked locking"),
            ("quit", "quitting exited"), ("save", "saved saving"), ("print", "printed printing"), ("close", "closed closing geschlossen cerrado fechado chiuso закрыто"),
        ] { for w in words.split(separator: " ") { out[Text.heard(String(w))] = verb } }
        return out
    }()

    private static func folded(_ s: String) -> Set<String> { Set(list(s).map(Text.fold)) }
    static let things: [String: Set<String>] = [
        "submit": folded("form answers"), "send": folded("mail email message msg text letter mails emails messages reply மெயில் மெசேஜ்"), "reply": folded("mail email message"), "post": folded("tweet photo video comment"), "pay": folded("money bill amount payment rupees dollars ticket tickets"),
        "delete": folded("file files folder folders photo photos item items chat mail mails all everything ஃபைல்"), "run": folded("command script code program கோட்"), "open": folded("link site page website file app"), "type": folded("command text"),
        "close": folded("window app tab விண்டோ"), "quit": folded("app"), "replace": folded("file text"), "call": folded("him her"), "press": folded("button return enter key"), "paste": folded("text"), "install": folded("app update"), "log": folded("out"),
    ]
}
