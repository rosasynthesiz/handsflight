import Foundation
import HandsCore

enum Words {
    static func same(_ a: String, _ b: String) -> Bool { key(a) == key(b) }
    /// Whole words only: "Go" is not in "Google" or "Log out".
    static func contains(_ label: String, _ text: String) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init) }
        let l = words(label), t = words(text)
        guard !t.isEmpty, l.count >= t.count else { return false }
        return (0...(l.count - t.count)).contains { Array(l[$0..<($0 + t.count)]) == t }
    }
    static func key(_ s: String) -> String {
        String(s.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || CharacterSet.nonBaseCharacters.contains($0)
        })
    }
    /// The newest words of a long talk.
    static func joined(_ said: [Sentence]) -> String {
        let all = said.map(\.text).joined(separator: " ")
        return all.count <= 400 ? all : String(all.suffix(400).drop { !$0.isWhitespace }.dropFirst())
    }
    /// Each word as `key` writes it.
    static func list(_ s: String) -> [String] { OurName.joined(s).split(whereSeparator: \.isWhitespace).map { key(String($0)) }.filter { !$0.isEmpty } }

    /// True when the sentence means one of these apps. Many have the name of an everyday thing: "open Mail" and "write it in Notes"
    /// mean the app, "send the mail with the postman" and "go home" do not.
    static func mean(_ apps: [String], in text: String) -> Bool {
        if apps.contains(where: { !everyday.contains($0.lowercased()) }) { return true }
        let names = Set(apps.map { $0.lowercased() }), w = list(text)
        return w.indices.contains { i in
            guard names.contains(w[i]), i > 0 else { return false }
            return beforeApp.contains(w[i - 1]) || (w[i - 1] == "the" && i > 1 && beforeApp.contains(w[i - 2]))
        }
    }
    private static let beforeApp: Set<String> = ["open", "launch", "start", "quit", "close", "to", "in"]
    private static let everyday: Set<String> = ["mail", "music", "photos", "notes", "messages", "home", "books", "clock", "phone", "games", "news", "weather", "tips", "numbers", "pages", "maps", "calendar", "contacts", "reminders",
                                                "stocks", "tv", "podcasts", "journal", "passwords", "preview", "dictionary", "chess", "shortcuts", "calculator"]

    /// "Just a second", "one moment": people say it to each other too. "Pause" and "wait" are always for the hands.
    static func isShortWhile(_ text: String) -> Bool {
        ["second", "sec", "seconds", "minute", "minutes", "moment", "momento", "segundo", "minuto", "secondo", "attimo", "seconde", "sekunde", "nimisham", "நிமிஷம்", "நிமிடம்"].contains(list(text).last ?? "")
    }
    /// "Just a second, let me check that", "one moment, I'll do that myself".
    static func looksFirst(_ text: String) -> Bool {
        text.lowercased().replacingOccurrences(of: "’", with: "'").range(of: #"\b(let me|i'll|i will|i have to|i need to|i want to|i must|i should) (just |quickly |first )?(check|look|think|read|see|do|finish|fix|try|find)\b(?!.*\b(and|then|make|open|write)\b)[^.;!?]*[.!]?$"#, options: .regularExpression) != nil
    }
    /// "Don't send it yet", "never do that", "no, not there".
    static func forbids(_ text: String) -> Bool {
        let w = list(text).drop(while: fillers.contains)
        return w.first.map { refusals.contains($0) || ["dont", "don't", "never"].contains($0) } ?? false || w.starts(with: ["do", "not"])
    }
    /// "Just a second, I am coming", "one moment, there is somebody at the door". Everything else may be about what we do: "that is the
    /// old address".
    static func isForSomebody(_ text: String) -> Bool {
        let t = " " + list(text).joined(separator: " ") + " "
        return !objects(text) && !["number", "address", "name", "file", "page", "mail", "email", "boss"].contains { t.contains(" \($0) ") } && aside.contains { t.contains(" \($0) ") }
    }
    static func objects(_ text: String) -> Bool { list(text).contains { ["not", "dont", "don't", "never", "wrong", "stop", "wait", "hold", "yet"].contains($0) } }
    private static let aside = ["coming", "phone", "calling", "on a call", "on the line", "door", "be there", "be right there", "be right back", "on my way", "mom", "mum", "dad", "honey", "dear", "darling", "sweetheart", "amma", "appa", "kanna", "varen", "vaaren", "varren", "vandhuten",
                                "வரேன்", "வர்றேன்", "வந்துட்டேன்", "அம்மா", "அப்பா", "ich komme", "komme gleich", "j'arrive", "ya voy", "arrivo", "já vou", "aa raha", "aa rahi", "आ रहा", "आ रही"].map { list($0).joined(separator: " ") }

    /// "No, blue", "the other one": short words that put right what was just done. They count only near a task, so a few too many
    /// do no harm there: the brain still sees that they are not for it.
    static func corrects(_ s: String) -> Bool {
        let w = Array(list(s).drop(while: fillers.contains))
        guard let first = w.first, w.count <= 7, s.count <= 60 else { return false }
        if refusals.contains(first) || !changes.isDisjoint(with: w) { return true }
        // "That is not it."
        if w.count <= 5, pointers.contains(first), w.prefix(3).contains(where: refusals.contains) { return true }
        // Written without spaces, so words can only be looked for inside.
        return s.count <= 16 && inside.contains(where: s.contains)
    }
    private static let fillers = keys("oh ah uh um hm hmm hey ok okay so and then now well but sorry please ayyo aiyo அய்யோ ஐயோ arre अरे mais aber ach pero ay ма но ой あの えっと 저기")
    /// At the beginning.
    private static let refusals = keys("""
        no nope nah not actually rather another non pas plutôt nein nicht lieber não nao nee niet nie ne nu nej nei inte ikke ei hayır hayir değil degil \
        bukan tidak jangan không khong illa illai ille nahi nahin nahee nahi இல்ல இல்லை కాదు അല്ല ಅಲ್ಲ नहीं नही मत না نہیں لا ليس مش نه לא нет не ні όχι οχι
        """)
    /// "No, not to Kumar", after "it can go to Kumar": it says no to these words. "No, make it nine" says no to one thing in them, and the
    /// rest still counts.
    static func speaks(_ s: String, against words: String) -> Bool {
        let w = list(s).drop(while: fillers.contains)
        guard corrects(s), let first = w.first, refusals.contains(first) else { return false }
        let rest = w.filter { !refusals.contains($0) && !fillers.contains($0) && !polite.contains($0) }, said = Set(list(words))
        return rest.isEmpty || rest.contains { said.contains($0) && $0.unicodeScalars.count > 3 && !small.contains($0) }
    }
    private static let small = pointers.union(stands).union(joins).union(questions).union(keys("make want wants have would should could will must need needs like just very more less than then there here this that these those does done been being also hacer haré haben machen faire fare"))
    /// Anywhere.
    private static let changes = keys("""
        wrong incorrect mistake other instead equivocado equivocada incorrecto incorrecta otro otra faux fausse mauvais mauvaise autre l'autre \
        falsch falsche falschen andere anderen anderes stattdessen sbagliato sbagliata altro altra l'altro l'altra errado errada outro outra \
        verkeerd verkeerde ander źle zły inny inna špatně jiný fel andra yanlış yanlis diğer diger salah lain sai khác \
        thappu tappu thavaru vera veru vere தப்பு தவறு வேற வேறு తప్పు వేరే തെറ്റ് വേറെ ತಪ್ಪು ಬೇರೆ \
        galat dusra doosra dusri doosri गलत ग़लत दूसरा दूसरी दूसरे ভুল অন্য غلط دوسرا دوسری خطأ آخر الآخر الثاني اشتباه دیگر אחר השני טעות \
        неправильно неверно другой другая другое другую інший інша λάθος άλλο 틀렸어 다른 말고
        """)
    private static let pointers = keys("that that's this it it's eso ese esa ça c'est das ist questo quello isso dat это 그거 அது athu yeh ye यह वो")
    private static let inside = ["不对", "不對", "不是", "错了", "錯了", "另一个", "另一個", "别的", "別的", "違う", "違い", "ちがう", "じゃない", "別の", "他の", "ほかの", "間違", "아니", "ไม่ใช่", "ผิด", "อันอื่น"]
    private static func keys(_ s: String) -> Set<String> { Set(list(s)) }

    /// The first word that means something else at another time or place, as it was said.
    static func thatChanges(in s: String) -> String? {
        s.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }.first { changing.contains(key($0)) }
    }
    private static let changing = keys("""
        this that that's it it's its these those here there today tonight tomorrow yesterday now \
        idhu ithu idha itha adhu athu adha atha inga anga innaikku inniku naalaikku naalaiku nethu ippo \
        இது இதை இந்த அது அதை அந்த இங்க இங்கே அங்க அங்கே இன்று இன்னைக்கு நாளை நாளைக்கு நேற்று நேத்து இப்போ இப்போது
        """)
    /// The person has said these words themselves: nothing was made up, and no Return is in it.
    static func says(_ goal: String, _ text: String) -> Bool {
        contains(goal, text) && !text.contains { $0.isNewline || $0 == "\t" || $0.unicodeScalars.contains(where: \.properties.isEmojiPresentation) }
    }

    /// "Never mind", "forget it", "leave it": the person does not want the task any more. Only when nothing else is said.
    static func takesBack(_ s: String) -> Bool {
        let w = list(s).filter { !fillers.contains($0) }
        // "Podhum podhum." And "bas" is a small word in one language and "enough" in another.
        let once = w.indices.filter { $0 == 0 || w[$0] != w[$0 - 1] }.map { w[$0] }
        return [w, once, w.filter { !polite.contains($0) }, once.filter { !polite.contains($0) }].contains { gone.contains($0.joined(separator: " ")) }
    }
    private static let polite = keys("please just thanks thank you actually bitte doch einfach por favor porfa s'il vous plaît allez per favore dai alsjeblieft пожалуйста lütfen da di pa ma bas saja")
    private static let gone = Set("""
        never mind,nevermind,forget it,forget that,forget this,forget about it,forget about that,leave it,leave that,leave this,leave it be,leave it alone,let it be,let it go,drop it,drop that,scrap it,scrap that,\
        cancel,cancel it,cancel that,cancel this,abort,abort it,abort that,abort this,don't,don't bother,don't do it,don't do that,no need,not needed,that's enough,enough,that is enough,it's enough,it is enough,this is enough,enough now,enough of that,enough of this,\
        podhum,pothum,podum,podhunga,podhumnga,idhu podhum,ithu pothum,idhu pothum,ithu podhum,போதும்,போதுங்க,இது போதும்,bas,bas karo,bas kar,bas kijiye,bas ho gaya,itna bas,itna kaafi hai,itna kafi hai,kaafi hai,kafi hai,बस,बस करो,बस कर,बस कीजिए,बस हो गया,इतना बस,काफी है,काफ़ी है,इतना काफी है,इतना काफ़ी है,\
        genug,das ist genug,es ist genug,das reicht,es reicht,reicht,jetzt reicht's,das genügt,es genügt,schluss,schluss jetzt,schluss damit,basta,ya basta,ya está bien,es suficiente,ya es suficiente,suficiente,con eso basta,eso es suficiente,así está bien,\
        ça suffit,ca suffit,suffit,ça suffira,c'est assez,assez,c'est suffisant,ça ira,chega,já chega,é suficiente,é o suficiente,já basta,basta così,adesso basta,ora basta,abbastanza,è abbastanza,è sufficiente,può bastare,genoeg,het is genoeg,dat is genoeg,zo is het genoeg,\
        хватит,довольно,достаточно,этого достаточно,этого хватит,всё хватит,досить,вистачить,цього досить,dosyć,dość,wystarczy,starczy,to wystarczy,stačí,to stačí,už stačí,dosť,det räcker,räcker,nu räcker det,det är nog,det er nok,det holder,det rækker,riittää,se riittää,nyt riittää,elég,elég volt,ez elég,ajunge,destul,e destul,e suficient,dosta je,dovolj,достатъчно,\
        yeter,yeterli,yeter artık,bu kadar yeter,bu yeterli,αρκετά,αρκεί,φτάνει,αυτό αρκεί,كفاية,كفى,يكفي,بس,هذا يكفي,بس كده,کافیه,بسه,کافی است,بس کرو,کافی ہے,מספיק,די,זה מספיק,cukup,sudah cukup,itu cukup,udah cukup,đủ rồi,vậy đủ rồi,thế đủ rồi,đủ,พอแล้ว,พอ,พอแค่นี้,แค่นี้พอ,แค่นี้พอแล้ว,\
        够了,夠了,可以了,行了,就这样吧,到此为止,好了够了,もう十分,十分です,もう十分です,もういいよ十分,そこまで,そこまででいい,충분해,충분해요,이제 충분해,그만,이제 그만,그만하세요,যথেষ্ট,ব্যস,এতেই হবে,पुरे,बस झालं,બસ,બસ કરો,ਬਸ,ਬੱਸ,ਬੱਸ ਕਰੋ,\
        చాలు,ఇక చాలు,chaalu,ika chaalu,ಸಾಕು,saaku,മതി,mathi,madhi,inatosha,imetosha,tama na,sapat na,\
        vergiss es,vergiss das,lass es,lass das,lass gut sein,lass mal,schon gut,egal,abbrechen,brich ab,olvídalo,olvidalo,olvídate,déjalo,dejalo,déjalo así,no importa,cancela,cancélalo,ya no,\
        laisse tomber,laisse,oublie,oublie ça,tant pis,peu importe,annule,c'est bon,esquece,esquece isso,deixa,deixa pra lá,deixa para lá,deixa isso,cancela isso,lascia stare,lascia perdere,lascia,dimentica,fa niente,annulla,\
        laat maar,vergeet het,annuleer,забудь,забудь об этом,неважно,не важно,не надо,оставь,отмена,отмени,nieważne,zapomnij,daj spokój,anuluj,to nic,zapomeň na to,nech to být,glöm det,strunt samma,glem det,skidt med det,\
        boşver,boş ver,vazgeç,vazgeçtim,iptal,iptal et,rehne do,rahne do,chhodo,chodo,jaane do,jane do,chhod do,रहने दो,रहने दीजिए,छोड़ो,छोड़ दो,जाने दो,थाक,থাক,বাদ দাও,వదిలేయ్,వద్దు,ಬಿಡು,ಬೇಡ,വിട്ടേക്ക്,വേണ്ട,\
        vidu,vitudu,vittudu,vitru,viduda,paravailla,paravaillai,onnum vendam,விடு,விட்டுடு,விட்டுடுங்க,விட்ரு,பரவாயில்ல,பரவாயில்லை,ஒன்னும் வேண்டாம்,\
        算了,算了吧,不用了,没事了,沒事了,取消,取消吧,もういい,もういいです,もういいよ,いいや,やっぱりいい,やっぱりいいです,キャンセル,됐어,됐어요,그만둬,그만해,취소,취소해,취소해줘,신경 쓰지 마,\
        خلاص,انس الأمر,انسى الأمر,انساه,لا يهم,دعه,إلغاء,ولش کن,بیخیال,בטל,לא משנה,עזוב,תשכח מזה,lupakan,biarkan,nggak jadi,tidak jadi,batalkan,thôi,thôi bỏ đi,bỏ đi,không cần nữa,hủy,ช่างมัน,ช่างมันเถอะ,ไม่เป็นไร,ยกเลิก,άσ' το,ξέχνα το,δεν πειράζει
        """.split(separator: ",").map { list(String($0)).joined(separator: " ") })

    /// "Go on", "weiter": the paused task, and nothing new.
    static func goesOn(with s: String) -> Bool {
        let w = list(s).filter { !fillers.contains($0) && !polite.contains($0) && !mayYou.contains($0) && !agreeing.contains($0) }.joined(separator: " ")
        return onwards.contains(w) || theWork.contains(w)
    }
    /// "Continue", "keep working": nothing but the work. "Go ahead", "carry on" and "after you" are also said to a guest.
    static func meansTheWork(_ s: String) -> Bool {
        let w = list(s).filter { !fillers.contains($0) && !polite.contains($0) }.joined(separator: " ")
        return theWork.contains(w) && !["carry on", "keep going"].contains(w)
    }
    private static let mayYou = keys("you can may could du kannst puedes tu peux vous pouvez você pode puoi")
    private static let agreeing = keys("yes yeah yep sure alright ja jawohl sí si oui sim sì да так tak evet haan han haa aama aamaa seri sari ஆமா ஆமாம் சரி हाँ हां जी نعم بله כן はい 네 好的")
    private static let theWork = phrases("""
        continue,keep going,keep on going,keep working,carry on,resume,continue working,continue it,continue that,continue with it,continue with that,continue this,continue the work,continue the task,continue your work,\
        continue with the work,continue with the task,continue with your work,continue where you left off,continue where you stopped,continue from there,go on with the work,go on with the task,carry on with it,carry on with the task,carry on with the work,\
        mach weiter,machen sie weiter,weitermachen,weiterarbeiten,arbeite weiter,fahr fort,fortfahren,fortsetzen,setz es fort,mach damit weiter,continúa,continua,continúe,continuar,sigue trabajando,sigue con eso,continúa con eso,\
        continuez,poursuis,poursuivez,reprends,reprenez,continue comme ça,continue le travail,continue a trabalhar,continue com isso,prosegui,riprendi,continua a lavorare,continua il lavoro,doorgaan,ga door met het werk,werk verder,\
        продолжай,продолжайте,продолжить,продолжи,продолжай работать,продовжуй,kontynuuj,pokračuj,pokračujte,fortsätt,fortsett,fortsæt,jatka,devam et,devam edin,continuă,folytasd,\
        lanjutkan,teruskan,tiếp tục,làm tiếp,ทำต่อ,ทำต่อไป,συνέχισε,συνεχίστε,endelea,\
        jaari rakho,jari rakho,kaam jaari rakho,chalu rakho,जारी रखो,जारी रखें,जारी रखिए,काम जारी रखो,चालू रखो,চালিয়ে যাও,চালিয়ে যান,కొనసాగించు,కొనసాగించండి,തുടരുക,തുടരൂ,ಮುಂದುವರಿಸಿ,ಮುಂದುವರಿಸು,ચાલુ રાખો,\
        thodarnthu pannu,thodarndhu pannu,thodarnthu pannunga,thodarnthu sei,thodarunga,தொடர்ந்து பண்ணு,தொடர்ந்து செய்,தொடரவும்,தொடருங்கள்,தொடருங்க,தொடர்ந்து பண்ணுங்க,\
        أكمل,اكمل,أكمل العمل,ادامه بده,ادامه بدهید,جاری رکھو,جاری رکھیں,תמשיך,תמשיכי,המשך,继续,繼續,继续做,继续工作,接着做,続けて,続けてください,続行,続きをやって,계속해,계속해줘,계속해주세요,계속하세요,계속 진행해
        """)
    private static let onwards = phrases("""
        go on,go ahead,keep on,keep at it,proceed,go on with it,weiter,sigue,siga,sigue así,sigue adelante,adelante,prosigue,vas-y,allez-y,segue,siga em frente,prossiga,vai avanti,vada avanti,\
        ga door,ga verder,verder,ga maar door,дальше,давай дальше,далі,dalej,rób dalej,devam,lanjut,sambung,tiếp tục đi,tiếp đi,ไปต่อ,ต่อเลย,ต่อไป,aage badho,आगे बढ़ो,आगे बढ़ें,mela pannu,\
        استمر,تابع,واصل,继续吧,接着,繼續吧,계속
        """)
    private static func phrases(_ s: String) -> Set<String> { Set(s.split(separator: ",").map { list(String($0)).joined(separator: " ") }) }

    /// "And a blue one", "in English", "aber größer": the beginning says that the words belong to what was said before.
    static func adds(_ s: String) -> Bool { list(s).first.map(joins.contains) ?? false }
    private static let joins = keys("""
        and also plus too but with without in on to for from at by into as like und auch dazu außerdem aber mit ohne auf für im zu als y e también además pero con sin en para et aussi mais avec sans pour dans \
        também mas com sem em anche ma senza per ook maar met zonder voor и также ещё еще но с без на в для і також але i też ale z bez na w dla och också men med utan på för ve ama ile dan juga tapi dengan và nhưng với \
        aur lekin और लेकिन apparam appuram aana அப்புறம் ஆனா ஆனால் மற்றும் আর কিন্তু మరియు కానీ و لكن مع אבל עם וגם και αλλά με 然后 還有 还有 而且 但是 そして あと でも 그리고 그런데 그런 แล้วก็ แต่
        """)
    /// "Close it", "make them red": the word stands for something, on the screen or in what was said before.
    static func pointsBack(_ s: String) -> Bool {
        let w = list(s)
        // "Zamknij to". In English that is a small word in the middle.
        return !stands.isDisjoint(with: w) || (w.count > 1 && w.last == "to") || ["它", "それ", "그거", "그걸", "มัน"].contains(where: s.contains)
    }
    private static let stands = keys("it its them they one ones same again es ihn dasselbe nochmal eso ça celui-ci isso ciò dat его её их это onu bunu isko usko ise इसे उसे इसको उसको idha adha itha atha இதை அதை இத அத")

    static func asksToSave(_ s: String) -> Bool {
        let t = s.lowercased(), w = list(s)
        return saveInside.contains(where: t.contains) || w.contains { w in saveStems.contains { w.utf8.starts(with: $0.utf8) } } || Set(w).isSuperset(of: ["sla", "op"])
    }
    private static let saveInside = ["save", "sev ", "store", "keep", "export", "semi", "semm", "சேவ்", "சேமி", "சேவ", "保存", "储存", "儲存", "存档", "存檔", "存盘", "存起来", "存一下", "另存", "セーブ", "저장", "세이브", "บันทึก", "เซฟ"]
    /// Beginnings of words, compared by their letters: a vowel sign after the stem changes the last visible character.
    private static let saveStems = keys("""
        speicher abspeicher gespeichert sichern sichere guarda guarde guárda enregistr sauvegard sauve salva salve gravar grave memorizza opslaan opgeslagen bewaar bewaren \
        spara lagre lagra gemme tallenna salvesta zapisz zapisa zachowaj ulož uloz mentsd mentés sačuvaj sacuvaj spremi kaydet simpan lưu hifadhi desa \
        сохран збереж зберег запази сачува αποθήκευ αποθηκεύ सेव सहेज सुरक्षित जतन সেভ সংরক্ষণ సేవ్ భద్రప ಸೇವ್ ಉಳಿಸ സേവ് സംരക്ഷി સેવ સાચવ ਸੇਵ ਸੰਭਾਲ \
        احفظ حفظ خزن محفوظ سیو ذخیره שמור שמרי לשמור
        """)

    /// Words at the end of a text that say what not to do with it, when the person said them too.
    static func orderAtEnd(of a: Action, in goal: String) -> String? {
        let text: String
        switch a { case .type(let t), .fill(_, let t): text = t; default: return nil }
        let plain = { (s: String) in s.lowercased().replacing("’", with: "'") }
        guard let m = plain(text).firstMatch(of: #/[\s,;.]+((?:but |and )?(?:please )?(?:don't|dont|do not|without) (?:save|saving|send|sending|submit|submitting|post|posting|press|pressing|close|closing)(?: (?:it|this|that|them|anything|yet|now|return|enter|send))*)[.!]?\s*$/#),
              let said = plain(goal).range(of: String(m.1), options: .backwards), !isQuoted(said, in: plain(goal)) else { return nil }
        return String(m.1)
    }

    /// "hello, but don't save it" goes on after the text. "The draft is ready, please don't send it yet" can be either.
    static func isPlainlyAnOrder(_ order: String) -> Bool { ["but ", "and ", "without "].contains(where: order.hasPrefix) }

    /// Type "please do not close it": the words between the marks are the text.
    private static func isQuoted(_ r: Range<String.Index>, in s: String) -> Bool {
        let before = s[..<r.lowerBound], after = s[r.upperBound...]
        if before.count(where: { $0 == "\"" }) % 2 == 1, after.contains("\"") { return true }
        for (open, close) in [("“", "”"), ("„", "“"), ("«", "»"), ("‘", "'"), ("「", "」")] {
            guard let o = before.range(of: open, options: .backwards), after.contains(close) else { continue }
            if !before[o.upperBound...].contains(close) || open == "‘" { return true }
        }
        // An apostrophe inside a word is no mark.
        return before.contains(#/(?:^|[\s:(])'(?=\S)(?!.*\S'(?:[\s.,;:!?)]|$))/#) && after.contains(#/^[^']*'(?:[\s.,;:!?)]|$)/#)
    }

    /// "What is this?" wants an answer. "Can you make it red?" wants work.
    static func asks(_ s: String) -> Bool {
        let w = Array(list(s).drop(while: fillers.contains))
        guard let first = w.first else { return false }
        if first == "do" { return w.count > 1 && ["i", "you", "we", "they", "these", "those"].contains(w[1]) }
        return questions.contains(first) || !anywhere.isDisjoint(with: w) || askInside.contains(where: s.contains)
    }
    /// At the beginning.
    private static let questions = keys("""
        what what's whats which who who's whom whose where where's when why how is are was were does did has have tell explain describe summarise summarize read count \
        was wer wie wo wann warum wieso welche welcher welches ist sind hat erkläre qué que quién quien dónde donde cuándo cuando cuánto cuántos cómo como cuál está hay dime \
        quoi quel quelle quels quelles qui où quand pourquoi comment combien est-ce est dis quem onde quando quanto quantos qual é há diga che cosa chi dove perché quanti quale c'è dimmi \
        wat waar wanneer waarom hoe welke zijn что кто где когда почему зачем как какой какая какие сколько есть скажи co kto gdzie kiedy dlaczego jak ile czy vad vem var när varför hur \
        apa siapa mana kapan mengapa kenapa bagaimana berapa apakah ne kim nerede zaman neden nasıl kaç hangi ما ماذا من أين متى لماذا كيف كم هل چه چی کی کجا چرا چطور چند آیا מה מי איפה מתי למה איך כמה האם τι ποιος πού πότε γιατί πώς
        """)
    /// In languages that put them later in the sentence.
    private static let anywhere = keys("""
        kya kaun kahan kahaan kab kyon kyun kaise kitne kitna kaunsa enna yaar yaaru enga eppo yen eppadi ethana evlo irukka irukkaa \
        क्या कौन कहाँ कहां कब क्यों कैसे कितने कितना कितनी कौनसा என்ன யார் யாரு எங்க எங்கே எப்போ எப்போது ஏன் எப்படி எத்தனை எவ்வளவு எது இருக்கா \
        কি কী কে কোথায় কখন কেন কিভাবে কত ఏమిటి ఏంటి ఎవరు ఎక్కడ ఎప్పుడు ఎందుకు ఎలా ఎన్ని എന്ത് എന്താണ് ആര് എവിടെ എപ്പോൾ എന്തുകൊണ്ട് എങ്ങനെ എത്ര ಏನು ಯಾರು ಎಲ್ಲಿ ಯಾವಾಗ ಯಾಕೆ ಹೇಗೆ ಎಷ್ಟು gì đâu sao nào
        """)
    private static let askInside = ["什么", "什麼", "怎么", "怎麼", "谁", "誰", "哪", "多少", "几个", "幾個", "为什么", "吗", "嗎", "呢", "何", "どこ", "いつ", "なぜ", "どう", "いくつ", "ですか", "ますか",
                                    "무엇", "뭐", "누구", "어디", "언제", "왜", "어떻게", "얼마", "몇", "อะไร", "ใคร", "ที่ไหน", "เมื่อไ", "ทำไม", "อย่างไร", "กี่"]

    /// How many times something is wanted, from 2 to 100: "press it 5 times", "delete these 5 lines", "twice". Larger numbers are
    /// years, sizes and the like. So are those with nothing after them, or a unit: "size 14", "to 80 percent".
    static func number(in s: String) -> Int? {
        let w = list(s), n = w.map(value)
        return w.indices.compactMap { i -> Int? in
            guard let v = n[i], (2...100).contains(v) else { return nil }
            if times[w[i]] != nil { return v }
            return i + 1 < w.count && !units.contains(w[i + 1]) ? v : nil
        }.max()
    }
    static func numbers(in s: String) -> [Int] { list(s).compactMap(value) }

    private static let times = ["twice": 2, "thrice": 3]
    private static let units = keys("percent per cent prozent por pour procent точка процентов point points pixel pixels px pt pts cm mm em degrees grad and und y et e")
    private static func value(_ w: String) -> Int? {
        if let n = times[w] { return n }
        let digits = w.compactMap(\.wholeNumberValue)
        if digits.count == w.count, digits.count <= 3 { return digits.reduce(0) { $0 * 10 + $1 } }
        return spelled.lazy.compactMap { $0.number(from: w)?.intValue }.first
    }
    private static let spelled = (["en"] + Locale.preferredLanguages).map { l in
        let f = NumberFormatter(); f.locale = Locale(identifier: l); f.numberStyle = .spellOut; return f
    }

    /// "Until the end", "all of them", "play": work that takes the same step many times. A word too many only means a later look.
    static func isLong(_ s: String) -> Bool {
        let w = list(s)
        // "One by one", "page by page".
        return !long.isDisjoint(with: w) || zip(w, w.dropFirst(2)).contains { $0 == $1 } || longInside.contains(where: s.contains)
    }
    private static let long = keys("""
        until till all every each everything everywhere everyone whole entire through throughout keep keeps continue rest remaining play game loop repeat repeatedly many several always \
        bis alle alles allen aller jede jeden jedes jeder ganze ganzen durch überall weiter spiel spiele wiederhole viele mehrere immer hasta todo toda todos todas cada entero entera juega jugar juego sigue repite muchos muchas siempre \
        jusqu jusqu'à jusqu'au tout toute tous toutes chaque entier entière partout joue jouer jeu continuer répète plusieurs toujours até inteiro inteira joga jogar jogo repete muitos muitas sempre \
        fino tutto tutta tutti tutte ogni intero intera ovunque gioca giocare gioco continua ripeti molti molte tot elke elk overal speel spelen herhaal veel altijd \
        до пока все всё всех каждый каждую каждое весь всю везде играй играть игру продолжай повторяй много всегда wszystkie wszystko każdy każdą każde całe cały graj zagraj powtarzaj aż zawsze všechny každý alla varje spela \
        hepsi hepsini tüm bütün her kadar oyna devam tekrarla semua setiap sampai seluruh terus ulangi tất mỗi hết chơi \
        sab sabhi har pura poora puri poori tak khelo ellam ella ellathaiyum varai varaikkum ovvoru muzhu vilaiyadu sagala सब सभी हर पूरा पूरी पूरे तक खेलो बारबार সব প্রতিটি পর্যন্ত అన్ని ప్రతి వరకు എല്ലാ ವರೆಗೆ ಎಲ್ಲಾ \
        كل جميع حتى العب استمر دائما همه هر تا بازی כל עד שחק όλα κάθε μέχρι παίξε
        """)
    /// "Next", "Load more": buttons made to be pressed again and again.
    static func goesOn(_ label: String) -> Bool {
        let w = list(label)
        return w.count <= 3 && (!onward.isDisjoint(with: w) || ["次", "前へ", "もっと", "下一", "上一", "更多", "继续", "다음", "이전", "더보기", "ถัดไป", "เพิ่มเติม", "அடுத்"].contains(where: label.contains))
    }
    private static let onward = keys("""
        next forward continue more older newer previous back weiter zurück mehr siguiente anterior más suivant précédent próximo mais avanti successivo indietro \
        volgende vorige meer далее вперёд вперед назад ещё еще dalej wstecz więcej næste nästa neste ileri devam geri selanjutnya lanjut berikutnya tiếp thêm \
        अगला आगे மேலும் পরবর্তী తదుపరి التالي المزيد السابق بعدی הבא επόμενο
        """)
    /// Languages that add endings or write no spaces.
    private static let longInside = ["எல்லா", "அனைத்து", "ஒவ்வொ", "வரை", "முழு", "விளையாடு", "全部", "所有", "每", "直到", "一直", "都", "玩", "全て", "すべて", "まで", "ずっと", "続け", "遊", "모두", "모든", "전부", "까지", "계속", "마다", "ทั้งหมด", "ทุก", "จน"]

    /// One line for the brain's history.
    static func describe(_ a: Action, _ map: ScreenMap?) -> String {
        func t(_ x: Target) -> String {
            switch x {
            case .element(let i): return map?.element(i).map { "\($0.role) \"\($0.label)\"" } ?? "control \(i)"
            case .point(let p): return "point \(Int(p.x)),\(Int(p.y))"
            }
        }
        switch a {
        case .click(let x, _, _), .hover(let x): return "\(a.kind) \(t(x))"
        case .drag(let f, let to): return "drag \(t(f)) to \(t(to))"
        case .draw(let points): return a.pull.map { "draw \(t($0.from)) to \(t($0.to)), \(points.count) points" } ?? "draw"
        case .trace(let photo, let page): return "trace \(t(.point(photo.origin))) onto \(t(.point(page.origin)))"
        case .scroll(let d, let n, _): return "scroll \(d.rawValue) \(n)"
        case .type(let s) where BlenderCode.read(s) != nil: return "code \"\((BlenderCode.read(s)?.code ?? "").replacingOccurrences(of: "\n", with: "\\n").prefix(1500))\""
        case .type(let s): return "type \"\(s.prefix(200))\""
        case .fill(let x, let s): return "fill \(t(x)) with \"\(s.prefix(200))\""
        case .key(let k): return "key \(k)"
        case .openApp(let n): return "open \(n)"
        case .openURL(let u): return "open \(u.prefix(200))"
        case .focusWindow(let n): return "switch to \(n)"
        case .wait(let ms): return "wait \(ms)"
        case .watch: return "watch"
        case .say(let s): return "say \"\(s)\""
        case .ask(let s): return "ask \"\(s)\""
        case .done(let s): return "done \"\(s)\""
        case .answer(let s): return "answer \"\(s)\""
        case .show(let x, let s): return "show \(t(x)) \"\(s)\""
        case .ignore: return "ignore"
        }
    }
    /// Short caption for the person. No typed text.
    static func caption(_ a: Action, _ e: UIElement?) -> String {
        let name = (e?.label).map { $0.isEmpty ? "" : " \($0.prefix(40))" } ?? ""
        switch a {
        case .click: return "Clicking" + name
        case .hover: return "Pointing at" + name
        case .drag: return "Dragging"
        case .draw, .trace: return "Drawing"
        case .scroll: return "Scrolling"
        case .type: return "Typing"
        case .fill: return "Filling" + name
        case .key(let k): return "Pressing \(k)"
        case .openApp(let n): return "Opening \(n.prefix(40))"
        case .openURL: return "Opening link"
        case .focusWindow(let n): return "Switching to \(n.prefix(40))"
        case .watch: return "Watching"
        default: return ""
        }
    }
}
