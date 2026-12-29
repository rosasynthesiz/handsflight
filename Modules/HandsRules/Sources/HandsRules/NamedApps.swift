import Foundation
import HandsCore

/// Where an app comes into a wish: "copy this and open Notes" begins here, "open Notes and write" begins there.
extension CommandReflex {
    public func named(in text: String) -> [NamedApp] {
        guard text.utf8.count <= 2000 else { return [] }
        // Some languages write no spaces.
        let spaced = Self.signs.reduce(text) { $0.replacingOccurrences(of: $1, with: " \($1) ") }
        var out: [NamedApp] = [], isLater = false
        for step in Self.segments(spaced).flatMap(Self.steps) {
            let opened = opened(in: step)
            for app in apps.named(in: step) where !out.contains(where: { $0.name == app }) { out.append(NamedApp(app, isLater: isLater, isOpened: opened.contains(app))) }
            // "Okay, and now" is no step yet.
            if !step.allSatisfy({ Words.leadIn.contains($0) || Words.filler.contains($0) || Words.noise.contains($0) || $0 == OurName.word }) { isLater = true }
        }
        // A name with "and" in it. What we cannot place counts as the first step.
        return out + apps(in: text).filter { app in !out.contains { $0.name == app } }.map { NamedApp($0) }
    }

    private static func steps(_ words: [String]) -> [[String]] {
        var out: [[String]] = [[]]
        for w in words {
            if joiners.contains(w) { out.append([]); continue }
            out[out.count - 1].append(w)
            if havingDone.contains(w) || w.hasSuffix("하고") || w.hasSuffix("해서") { out.append([]) }
        }
        return out.filter { !$0.isEmpty }
    }

    /// The name stands right behind "open", or right before it. "Start a list in Notes" opens nothing.
    private func opened(in step: [String]) -> [String] {
        step.indices.filter { Self.opening.contains(step[$0]) }.flatMap { i -> [String] in
            let after = step[(i + 1)...].drop(while: Self.between.contains)
            let before = step[..<i].reversed().drop(while: Self.between.contains)
            return (1...3).flatMap { n in [apps.exact(Array(after.prefix(n))), apps.exact(before.prefix(n).reversed())] }.compactMap { $0 }
        }
    }

    private static func set(_ s: String) -> Set<String> { Set(Text.words(Text.clean(s)).map { Text.fold(Text.plainTamil($0)) }) }
    private static let signs = ["然后", "然後", "接着", "之后", "並且", "并且", "打开", "打開", "して", "開いて", "開く", "ひらいて", "起動", "แล้ว", "เปิด"]
    private static let joiners = Words.joiner.union(set("""
        afterwards after next und dann danach anschließend y luego después entonces et puis ensuite e poi dopo depois então en daarna vervolgens и потом затем та потім i potem następnie potom pak och sedan og derefter ja sitten \
        aztán majd și apoi ve sonra και μετά و ثم وبعدين بعدين سپس پھر اور और फिर उसके aur phir uske আর তারপর এবং మరియు తర్వాత ಮತ್ತು ನಂತರ പിന്നെ എന്നിട്ട് અને પછી ਅਤੇ ਫਿਰ dan lalu kemudian terus và rồi sau \
        kisha halafu at saka pagkatapos ואז אחר 然后 然後 接着 之后 並且 并且 して 그리고 그다음 แล้ว และ
        """))
    private static let havingDone = Words.gerund.union(set("""
        seithu seidhu seithuttu eduthu eduthutu செய்து செஞ்சு எடுத்து karke करके করে చేసి ಮಾಡಿ ചെയ്തിട്ട് ചെയ്ത് કરીને ਕਰਕੇ kopyalayıp seçip alıp yazıp kaydedip kesip
        """))
    private static let opening = Words.openVerb.union(Words.opened).union(set("""
        opens opening go bring show öffne öffnen öffnet starte starten wechsle wechseln abre abra abrir abran inicia iniciar ouvre ouvrez ouvrir lance lancer apri aprire apra avvia openen start открой откройте открыть запусти запустить \
        відкрий відкрити otwórz otworzyć uruchom otevři otevřít spusť öppna åpne åbn avaa nyisd deschide aç açın başlat άνοιξε ανοιξε افتح شغل باز کھولو kholo khol kholna खोलो खोल खोलें खोलिए খোলো খুলুন খোল తెరువు తెరవండి ತೆರೆ തുറക്കുക തുറക്ക് ખોલો ਖੋਲ੍ਹੋ \
        buka mở fungua buksan פתח פתחי 打开 打開 開いて 開く ひらいて 起動 열어 열어줘 열기 켜줘 실행해 เปิด
        """))
    /// Small words between the two.
    private static let between = Words.pannu.union(set("""
        the my up to over app application a an i el la los le les l lo il die das den der zu o os het de naar mi mon ma mein meine program programm ko को কে nu ni ai kku ku ah を は 를 을 앱 на до к w na til
        """))
}
