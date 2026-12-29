import Foundation

/// Has the person said everything, or are they only thinking? Judged from the last words, in any language.
/// The language is not known here, so a word that ends normal requests in another language is left out:
/// "para" (for) is also "stop", "no" (in the) is also no, and "da", "ma", "dan" and "com" end requests elsewhere.
extension SpeechText {
    enum Ending {
        case complete
        /// Such words also end normal requests ("zoom in"), so wait only a little longer.
        case doubtful
        /// Nobody stops here on purpose.
        case unfinished
    }

    static func ending(of text: String) -> Ending {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mark = trimmed.last, !"?？؟".contains(mark) else { return .complete }
        if mark == "…" || trimmed.hasSuffix("...") { return .unfinished }
        if ",،、，".contains(mark) { return .doubtful }

        let words = trimmed.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters).lowercased() }
        guard let last = words.last, !last.isEmpty else { return .complete }
        let before = words.dropLast().last
        if verbs.contains(last), before.map({ leadIns.contains($0) || links.contains($0) }) ?? true { return .unfinished }
        // "press a", "type y": a letter, not a word.
        if last.count == 1, last.first!.isLetter, let before, keyWords.contains(before) { return .complete }
        // "search for", but not "what is this for".
        if last == "for", let before, ["search", "look"].contains(before) { return .unfinished }
        if doubtful.contains(last) { return .doubtful }
        // A short answer is easily misheard as such a word, so one alone may also be the end.
        if links.contains(last) { return words.count > 1 ? .unfinished : .doubtful }
        if unspacedLinks.contains(where: last.hasSuffix) { return .unfinished }
        return .complete
    }

    private static func list(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }

    private static let doubtful = list("in on so also for at by a an search")

    /// Words that need another one after them.
    private static let links = list("""
        and or but then to the with of from into onto because if about called named titled saying my your his their our when while until \
        மற்றும் அப்புறம் பிறகு ஆனா ஆனால் அதன் அந்த இந்த ஒரு அல்லது apparam appuram aprom adhukapram oru andha indha \
        और फिर लेकिन मगर या कि को से में पर का की के aur phir lekin ko ka ke \
        മറ്റും പിന്നെ ഒരു പക്ഷേ അല്ലെങ്കിൽ మరియు తర్వాత కానీ లేదా ఒక ಮತ್ತು ನಂತರ ಆದರೆ ಅಥವಾ \
        এবং আর তারপর কিন্তু অথবা आणि मग पण किंवा અને પછી અથવા ਅਤੇ ਫਿਰ ਪਰ ਜਾਂ اور پھر لیکن یا کو سے \
        y o e pero luego entonces con de el la las una por porque mi tu \
        et ou mais puis avec du des le les une dans sur pour mon mes à \
        und oder aber dann der den dem des eine einen einem einer von für bei weil wenn mein meine meinen \
        poi però il lo gli nel nella della dello perché mas depois então dos das nos nas ao em \
        en maar met een mijn och eller sedan med ett från till på \
        i oraz lub ale potem z dla od и или но потом затем в на с к для от из й та або але потім у з \
        ve veya ama için ile atau lalu kemudian tapi dengan untuk ke dari và với của cho hoặc nhưng \
        و ثم أو لكن في من إلى على مع או אבל ואז עם של את 그리고 그런데 하고
        """)

    /// The same for languages written without spaces.
    private static let unspacedLinks = ["和", "跟", "然后", "然後", "还有", "還有", "但是", "或者", "因为", "因為", "如果", "把", "给", "給", "を", "と", "が", "そして", "それから", "または"]

    /// Requests that say what to do but not yet with what. Only for languages that put the thing after the verb:
    /// in Tamil, Hindi, Turkish or Japanese a verb is the normal end.
    private static let verbs = list("""
        open write type find show create make add choose rename tell give put set change launch draw remind email press \
        abre abrir escribe escribir busca buscar muestra crea pon añade ouvre ouvrir ouvrez écris écrire cherche chercher montre crée mets ajoute trouve \
        öffne schreibe schreib suche such zeige zeig erstelle finde apri scrivi cerca mostra metti trova abra escreva escreve procure mostre crie coloque \
        schrijf zoek toon öppna skriv sök visa skapa åbn åpne søg søk buka tulis cari tampilkan buat mở viết tìm \
        открой напиши найди покажи создай добавь відкрий напиши знайди покажи otwórz napisz znajdź pokaż افتح اكتب ابحث 打开 打開 写 寫 搜索
        """)

    /// What can stand before such a verb. Not "yes": "yes, open" is a whole answer.
    private static let leadIns = list("""
        please can could would will you i we want need like let let's lets us me now just first next okay ok hey so also \
        favor puedes quiero ahora después s'il te plaît vous plais peux-tu veux maintenant bitte jetzt kannst du per favore puoi ora \
        você pode quero agora alsjeblieft kun je tolong bisa пожалуйста можешь будь ласка proszę
        """)

    private static let keyWords = list("press type key letter hit tap drücke tippe taste tecla pulsa touche appuie tasto premi")
}
