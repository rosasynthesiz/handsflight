import Foundation

/// "Perfect" and "it's fine now", said to "Go on?": the work is finished, so they are no yes there.
struct Finished {
    /// The words that say so, by their place in the sentence.
    let words: Set<Int>
    /// Only praise or thanks, which may also stand beside a yes: "yes, great".
    let isPraise: Bool

    /// Nil when nothing says that it is finished.
    init?(_ all: [Heard]) {
        var found = Set(all.indices.filter { Self.over.contains(all[$0]) })
        let raw = all.map(\.raw)
        for p in Self.phrases where p.count <= raw.count {
            for i in 0...(raw.count - p.count) where Array(raw[i..<(i + p.count)]) == p { found.formUnion(i..<(i + p.count)) }
        }
        for (good, now) in Self.asItIs {
            let a = all.indices.filter { good.contains(all[$0]) }, b = all.indices.filter { now.contains(all[$0]) }
            if !a.isEmpty, !b.isEmpty { found.formUnion(a + b) }
        }
        // "It is big enough now."
        if let i = raw.firstIndex(of: "enough"), i > 0, !all.contains(where: Self.isNotQuite) { found.formUnion([i - 1, i]) }
        // Chinese, Japanese, Korean and Thai have no spaces, so the parts are looked at together.
        if Self.inside.contains(where: { Text.holds(raw.joined(), $0) }) { found.formUnion(all.indices.filter { !raw[$0].utf8.allSatisfy { $0 < 0x80 } }) }
        let praise = all.indices.filter { Self.praise.contains(all[$0]) }
        guard !found.isEmpty || !praise.isEmpty else { return nil }
        isPraise = found.isEmpty
        words = found.union(praise).union(all.indices.filter { Self.around.contains(all[$0]) })
    }

    /// "Not perfect", which is no "stop" either.
    static func isNotQuite(_ w: Heard) -> Bool { notQuite.contains(w) }
    private static let notQuite = Vocabulary("not isnt arent wasnt doesnt didnt nicht noch pas não niet не nie inte ikke değil 不 没 नहीं", spelled: "nahi illa", loose: true)
    /// Alone they may praise the work or agree. They count beside a clear yes and are asked about again without one.
    static let weak = Vocabulary("""
        fine good right correct better cool nice perfect gut schön richtig passt bon bien bueno listo bom bem bene buono goed prima mooi нормально dobre iyi güzel oldu تمام सही いい 大丈夫 좋아 좋아요 좋네 bagus baik tốt ดี καλό טוב bra klart fint
        """, spelled: "nalla nallaa sahi")

    private static let over = Vocabulary("""
        perfect perfectly done finished complete completed works perfekt fertig erledigt vollbracht parfait parfaite fini terminé suffit perfecto perfecta terminado terminada acabado perfeito perfeita concluído acabou pronto perfetto perfetta finito fatto \
        klaar voltooid идеально готово закончено закончил gotowe idealnie skończone doskonale mükemmel bitti مثالي خلاص انتهى كامل परफेक्ट खत्म ख़त्म പൂർത്തിയായി കഴിഞ്ഞു అయిపోయింది ಆಯ್ತು ಮುಗಿಯಿತು শেষ झालं પૂરું ਪੂਰਾ \
        முடிஞ்சிடுச்சு முடிஞ்சுடுச்சு முடிஞ்சிருச்சு முடிஞ்சுது முடிஞ்சது முடிந்தது முடிந்துவிட்டது ஆச்சு ஆயிடுச்சு ஆயிருச்சு பர்ஃபெக்ட் பெர்ஃபெக்ட் selesai sempurna xong τέλειο τέλεια έτοιμο τελείωσε מושלם סיימנו גמרנו färdig färdigt ferdig færdig valmis hotovo gata kész
        """, spelled: "mudinjiduchu mudinjuduchu mudinjiruchu mudinjirichu mudinjadhu mudinjathu mudinchiduchu aachu aayiduchu aayiruchu khatam")
    private static let praise = Vocabulary("""
        great excellent awesome brilliant wonderful lovely beautiful amazing fantastic super toll klasse wunderbar génial magnifique superbe excelente genial estupendo ótimo ótima maravilhoso ottimo eccellente stupendo magnifico geweldig uitstekend \
        отлично супер прекрасно świetnie wspaniale harika ممتاز رائع बढ़िया शानदार சூப்பர் செம்ம அருமை நன்றி 太棒了 最高 최고 mantap tuyệt υπέροχα מעולה \
        thank thanks thankyou danke gracias merci obrigado obrigada grazie спасибо dziękuję dzięki teşekkürler شكرا धन्यवाद शुक्रिया 谢谢 謝謝 ありがとう ありがとうございます 감사합니다 고마워 makasih ευχαριστώ תודה tack takk bedankt
        """, spelled: "semma arumai nandri badhiya shukriya dhanyavaad")
    /// Consecutive words.
    private static let phrases = [
        "that's it", "that is it", "that's all", "that is all", "that's enough", "good enough", "looks good", "look good", "looks fine", "looks right", "looks great", "all set", "all done", "it's fixed", "it's ok now", "it is ok now", "it's okay now", "it is okay now", "it's alright now", "it's all right now", "I like it", "love it", "leave it", "as it is",
        "das war's", "das ist alles", "das reicht", "sieht gut aus", "c'est tout", "c'est fait", "c'est bien comme", "comme ça", "eso es todo", "ya está", "está listo", "está hecho", "isso é tudo", "já está", "está pronto", "è tutto", "va bene così", "va bene ora", "va bene adesso", "è fatta",
        "это все", "to wszystko", "bu kadar", "ho gaya", "हो गया", "हो गई", "ban gaya", "बन गया", "হয়ে গেছে", "terima kasih", "sudah cukup", "sudah bagus", "hoàn hảo", "được rồi", "đủ rồi", "tốt rồi", "cảm ơn", "zo is het", "det räcker", "är klar",
    ].map { Answers.words($0).map(\.raw) }
    /// A word that may be weak praise, and one for "now" or "like this": "it's fine now", "passt so", "va bene così".
    private static let asItIs: [(Vocabulary, Vocabulary)] = [
        ("fine good better correct", "now"), ("gut passt richtig schön", "so jetzt"), ("bon bien", "maintenant"), ("bien bueno", "así ahora"), ("bom bem", "assim agora"), ("bene buono", "così ora adesso"), ("goed", "zo nu"), ("хорошо нормально", "так теперь"),
        ("dobrze dobre", "teraz już"), ("iyi güzel", "böyle şimdi artık"), ("ठीक सही अच्छा", "अब ऐसे"), ("tamam", "böyle"), ("bagus baik", "sekarang begini"), ("bra", "nu så"),
    ].map { (Vocabulary($0.0), Vocabulary($0.1)) } + [(Vocabulary("", spelled: "theek thik sahi accha"), Vocabulary("", spelled: "ab aise")), (Vocabulary("நல்லா", spelled: "nalla nallaa"), Vocabulary("இப்போ இப்ப இப்படியே", spelled: "ippo ippa ippadiye"))]
    private static let inside = ["完美", "完成", "搞定", "好了", "可以了", "行了", "够了", "夠了", "就这样", "就這樣", "这样就好", "完璧", "完了", "終わり", "終わった", "できた", "もういい", "これでいい", "このままで", "완벽", "완료", "끝났", "다 됐", "됐어", "됐습니다", "됐네", "เสร็จ", "พอแล้ว", "ดีแล้ว", "สมบูรณ์แบบ"]
        .map { Text.heard($0).filter { !$0.isWhitespace } }
    /// Small words that stand beside them.
    private static let around = Vocabulary("is are was looks look all everything very really so much like already ist sind war sieht aus alles sehr jetzt est cest sont tout très es está están todo muy ya é são tudo muito è sono tutto molto tá adesso ora это все очень jest bardzo çok यह सब बहुत है", spelled: "irukku iruku irukkuthu romba ellam ippo bahut sab hai")
}
