import Foundation

private func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map { Text.fold(Text.plainTamil(Text.clean(String($0)))) }) }

/// Tells commands for a computer from commands to a person in the room, without a model. People say "close the door", "put it
/// down" and "send me the photo tomorrow" to each other. One word that is not known here is enough to be unsure.
extension CommandReflex {
    public func isForComputer(_ text: String, isFinal: Bool) -> Bool {
        guard text.utf8.count <= 400 else { return false }
        let spoken = Text.words(Text.clean(text))
        var words = spoken.map { Text.fold(Text.plainTamil($0)) }
        // "Can I play my music?" is asked of a person.
        if words.count > 1, ["can", "could", "may", "shall"].contains(words[0]), ["i", "we"].contains(words[1]) { return false }
        while let f = words.first, Words.leadIn.contains(f) || Words.filler.contains(f) { words.removeFirst() }
        // "send pannitten" tells what is already done.
        if !words.contains(where: Words.tell.contains), words.contains(where: { w in Words.told.contains { w.hasPrefix($0) } }) { return false }
        let asks = address(text) == .request || words.first.map(ForComputer.more.contains) ?? false || words.contains(where: ForComputer.tamilVerbs.contains)
        if asks ? ForComputer.asks(words, text, isStrong: spoken.contains(where: ForComputer.verbs.contains), isFinal: isFinal) : isFinal && ForComputer.names(words) { return true }
        let apps = Set(apps(in: Tongue.plain(text).joined(separator: " ")).flatMap { Tongue.plain($0) }.map { $0.lowercased() })
        return Tongue.all.contains { $0.asks(text, apps: apps, isFinal: isFinal) }
    }
}

/// English, and Tamil with the English words that people mix into it.
private enum ForComputer {
    /// The sentence has the form of a command.
    static func asks(_ all: [String], _ text: String, isStrong: Bool, isFinal: Bool) -> Bool {
        var words = all
        // What is written, or what something is called, can be anything.
        if words.first == "type", words.count > 1 { return true }
        if let i = words.firstIndex(where: quotes.contains), i < words.count - 1, words[..<i].contains(where: isThing) { words = Array(words[..<i]) }
        // One searches a drawer for "the keys" and the web for "flights to Rome".
        if words.starts(with: ["search", "for"]), words.count > 2, !someone.contains(words[2]), !words.contains(where: people.contains) { return true }
        // "Sign out" and "sign in to the website", but "sign the document" is for a hand.
        if words.first == "sign" { return words.count > 1 && ["in", "out", "of"].contains(words[1]) && !words.contains("here") && words.dropFirst().allSatisfy(knows) }
        if words.count > 1, words.first == Text.fold("press"), words.dropFirst().allSatisfy({ keys.contains($0) || small.contains($0) || $0.allSatisfy(\.isNumber) }) {
            return words.contains(where: onKeyboard.contains) || words.contains { $0.allSatisfy(\.isNumber) || $0 == "times" }
        }

        if words.count == 2, words.first == Text.fold("press"), onButtons.contains(words[1]) { return true }
        if isStrong { return !words.contains(where: people.contains) }
        let named = words.contains(where: isThing) ? names(in: text) : []
        guard words.allSatisfy({ knows($0) || named.contains($0) }) else { return false }
        // Books have pages too.
        if words.contains("turn"), words.contains("page") { return false }
        if words.contains(where: toPeople.contains) { return words.contains { isThing($0) && !onPaper.contains($0) } }
        let byHand = words.contains(where: byHand.contains)
        let looks = !byHand && words.contains(where: looks.contains), points = words.contains(where: pointers.contains)
        if words.contains(where: isThing) { return true }
        // A room has windows too, and people say what about them afterwards: "it is cold".
        if words.contains(where: windows.contains), points { return isFinal }
        // "Make the picture bigger" is work on a screen. "Move the picture" may be work on a wall.
        if words.contains(where: both.contains) { return looks || words.first == Text.fold("attach") }
        return looks || (points && isFinal && words.contains(where: withIt.contains))
    }

    /// No verb at all: "next song", "volume up", "full screen".
    static func names(_ all: [String]) -> Bool {
        let words = all.filter { !Words.filler.contains($0) }, s = Set(words)
        guard let first = words.first else { return false }
        if s.isSubset(of: shots) { return true }
        return words.count == 2 && pairs.contains { $0.0.contains(first) && $0.1.contains(words[1]) }
    }
    private static let pairs: [(Set<String>, Set<String>)] = [
        (set("next previous last"), set("song track tab")), (set("new"), set("tab folder note document file window")),
        (set("volume brightness"), set("up down")), (set("wifi bluetooth"), set("on off")), (set("full"), set("screen")),
    ]

    static func knows(_ w: String) -> Bool {
        Words.command.contains(w) || more.contains(w) || tamilVerbs.contains(w) || shots.contains(w) || Words.tell.contains(w) || Words.pannu.contains(w) || Words.filler.contains(w) || looks.contains(w) || pointers.contains(w)
            || small.contains(w) || isThing(w) || both.contains(w) || windows.contains(w) || w.allSatisfy(\.isNumber)
    }
    static func isThing(_ w: String) -> Bool { things.contains(w) || shots.contains(w) || tamilThings.contains { w.utf8.starts(with: $0.utf8) } }

    /// Words that the ears write with a capital: "the Privacy tab", "the font to Menlo". Not right after the verb, where it is
    /// somebody ("show Maya the video"), and not at the beginning of a sentence.
    static func names(in text: String) -> Set<String> {
        let raw = text.split(whereSeparator: \.isWhitespace), folded = raw.map { Text.fold(Text.words(Text.clean(String($0))).first ?? "") }
        return Set(raw.indices.dropFirst().filter { i in
            raw[i].first!.isUppercase && !Words.command.contains(folded[i - 1]) && !".!?".contains(raw[i - 1].last!)
        }.map { folded[$0] })
    }

    /// Nobody asks a person for these. Compared as they are written: the evened out "zoom" is also the German "zum".
    static let verbs = Set("""
        click scroll zoom paste undo redo rename download upload minimise minimize maximise maximize mute unmute refresh reload unzip crop translate highlight google italicise italicize indent outdent \
        ungroup unpin bookmark deselect unselect uninstall screenshot \
        கிளிக் ஸ்க்ரோல் ஸ்க்ரால் ஜூம் பேஸ்ட் டவுன்லோட் அப்லோட்
        """.split(whereSeparator: \.isWhitespace).map { Text.words(Text.clean(String($0))).joined() })
    /// With these even such a verb may be part of a talk.
    static let people = set("""
        me us him her them you your yours our mom mum mommy mummy mama mamma dad daddy papa mother father brother sister son daughter wife husband uncle aunt grandma grandpa \
        baby kid kids child children honey darling sweetheart guys everybody somebody tomorrow tonight yesterday later dinner lunch breakfast home kitchen
        """)
    /// Things a hand or a foot can do as well: "pick it up", "put this there", "look here".
    static let byHand = set("pick put go use run drag choose po போ")
    /// Verbs that one hears between people far more often. Only a thing that is never on paper makes them clear.
    static let toPeople = set("read explain check find look watch visit book order cancel hold give bring")
    static let onPaper = set("""
        page pages line lines word words sentence sentences paragraph paragraphs title titles heading headings headline caption captions subtitle note notes music song songs album track tracks text texts document documents \
        project projects column columns row rows chart graph circle square triangle rectangle star arrow event events comment comments message messages version account image images code sound audio history shape shapes \
        presentation border margin slide slides paattu pattu paatu vari varigal pakkam pakkatha ezhuthu
        """)
    /// With no more than an "it", these are said to a computer. "Turn it down" and "read it" are not.
    static let withIt = set("close send save delete copy print select open export share insert replace submit edit launch duplicate archive")
    /// More words that a command begins with.
    static let more = set("""
        take capture attach align duplicate skip merge enlarge shrink connect disconnect lock unlock center centre flip archive pin expand collapse compress extract split group rewind sync update install enable disable \
        activate log mark snooze restore bold underline italic record stop indent justify stretch scale preview tick untick uncheck dismiss
        """)
    static let shots = set("screenshot screenshots ஸ்க்ரீன்ஷாட் ஸ்கிரீன்ஷாட்")
    /// Tamil verbs that the reflex does not know as commands.
    static let tamilVerbs = set("""
        edu edunga eduthudu edukka kura korai kurai koranga kuranga kuraikka kootu kootunga koottu ethu yethu ethunga yethunga uyarthu nakarthu neekku neekkunga uruvaakku perusaakku maathidu moodidu \
        எடு எடுங்க எடுக்கவும் எடுத்துடு குறை குறைங்க குறைக்கவும் கூட்டு கூட்டுங்க ஏத்து ஏத்துங்க ஏற்று உயர்த்து நகர்த்து நீக்கு நீக்குங்க நீக்கவும் உருவாக்கு உருவாக்கவும் பெரிதாக்கு பெருசாக்கு சிறிதாக்கு மாத்து மாற்று மாற்றவும் சேர் சேர்க்கவும்
        """)
    /// Keys, and those that can be nothing else.
    static let keys = set("enter return escape space tab delete backspace shift command control option arrow key up down left right home end page the and plus")
    static let onKeyboard = set("enter return escape space tab backspace shift command control option")
    static let onButtons = set("continue ok okay cancel save next done submit send back skip apply accept agree close yes no")
    /// What follows "search for" when somebody searches a room.
    static let someone = set("the a an my your his her our their it them him me us that this those these")
    static let quotes = set("says saying called named titled about")

    static let pointers = set("""
        it its this that these those here there one ones all both everything same other another \
        idha idhu adha adhu indha andha intha antha inga anga inge ange ellam ella இதை இத அதை அத இது அது இந்த அந்த இங்க இங்கே அங்க அங்கே எல்லா எல்லாம் எல்லாத்தையும்
        """)
    /// How something looks or sounds: sizes, colours, styles.
    static let looks = set("""
        bigger larger smaller wider narrower taller longer shorter thicker thinner bolder brighter darker lighter louder quieter faster slower higher lower \
        big large small tiny huge wide narrow tall thick thin bold italic underlined underline loud quiet bright dark transparent round uppercase lowercase capital capitals \
        size sizes width height colour colours color colors red blue green yellow orange purple violet pink black white grey gray brown gold golden silver cyan magenta teal turquoise beige \
        perusa perisa perusu perisu periya chinnadha chinnatha chinna sirusa sirisa siriya sivappu sigappu sevappu neela neelam pachai pacha manjal karuppu vellai \
        பெருசா பெரிசா பெரிதாக பெரிய சின்னதா சின்ன சிறுசா சிறிய சிறிதாக சிவப்பு சிவப்பா சிவப்பாக நீலம் நீல நீலமா பச்சை பச்சையா மஞ்சள் மஞ்சளா கருப்பு கருப்பா வெள்ளை வெள்ளையா
        """)
    /// Small words, places, order and numbers.
    static let small = set("""
        the a an and then or of to in on off at from into onto with without by for as over under above below between next previous last first second third fourth fifth final \
        top bottom left right up down middle centre center side corner edge beginning start end back forward again now more less little bit lot much very too some new old empty \
        half double twice once times time zero two three four five six seven eight nine ten eleven twelve fifteen twenty thirty forty fifty hundred percent degrees points point pixels pixel minute minutes hour hours seconds am pm monday tuesday wednesday thursday friday saturday sunday today yesterday \
        unread other others full dark light as out \
        please only just my is are not page mode \
        ah ai a ku kku la le konjam innum romba rombo adutha aduththa munthaya munthaiya kadaisi modhal mudhal rendu renda moonu onnu oru pudhu puthu mela keela idadhu valadhu idathu valathu \
        ஓபன் ஓப்பன் க்ளோஸ் டெலீட் காப்பி சேவ் செலக்ட் பிரிண்ட் ஷேர் எடிட் ரீநேம் மூவ் போல்ட் ஃபுல் டார்க் மோட் ஆன் ஆஃப் புதுசா \
        கொஞ்சம் இன்னும் ரொம்ப அடுத்த முந்தைய கடைசி முதல் ரெண்டு ரெண்டாவது இரண்டு இரண்டாவது மூணு மூன்று மூன்றாவது ஒன்னு ஒரு புது புதிய மேல மேலே கீழ கீழே இடது வலது
        """)
    /// Things that only a computer has, or that people rarely ask each other for.
    static let things = set("""
        tab tabs file files folder folders note notes mail mails email emails inbox outbox draft drafts attachment attachments page pages song songs track tracks playlist album video videos \
        volume sound audio music text texts line lines word words sentence sentences paragraph paragraphs title titles heading headings headline caption captions subtitle subtitles font fonts footer header \
        column columns row rows cell cells spreadsheet formula chart graph slide slides presentation document documents doc docs pdf app apps program browser website site webpage link links url \
        bullet bullets bookmark bookmarks history cursor selection field fields image images toolbar sidebar desktop dock screen screenshot screenshots clipboard code function terminal wifi bluetooth brightness battery notification notifications \
        setting settings preferences downloads uploads comment comments post thread channel layer layers shape shapes circle square triangle rectangle arrow star icon icons logo background theme wallpaper \
        canvas brush filter shadow border margin emoji hashtag event events reminder reminders timer alarm version account profile project projects message messages podcast template hyperlink dropdown bar poem essay recording trackpad mouse keyboard internet network \
        paattu pattu paatu vari varigal pakkam pakkatha ezhuthu
        """)
    /// Tamil words carry endings, so their beginnings are compared.
    static let tamilThings = ["ஃபைல்", "பைல்", "ஃபைலை", "டேப்", "டேப", "டெக்ஸ்ட்", "டெக்ஸ்ட", "பேஜ்", "பேஜ", "பக்கத்", "பக்கம்", "மெயில்", "மெயில", "மெசேஜ்", "மெசேஜ", "நோட்", "நோட்ட", "பாட்டு", "பாட்ட", "வால்யூம்", "வால்யூம",
                               "லைன்", "லைன", "வரி", "ஃபான்ட்", "ஃபான்ட", "ஃபாண்ட்", "ஃபாண்ட", "ஃபோல்டர்", "ஃபோல்டர", "வீடியோ", "டைட்டில்", "டைட்டில", "ஸ்லைட்", "ஸ்லைட", "டாகுமெண்ட்", "டாகுமெண்ட", "லிங்க்", "லிங்க",
                               "செட்டிங்", "ஸ்க்ரீன்", "ஸ்க்ரீன", "சவுண்ட்", "சவுண்ட", "எழுத்து", "எழுத்த", "பிரைட்னஸ", "வைஃபை", "ப்ளூடூத", "புளூடூத", "டெஸ்க்டாப", "ப்ரௌசர", "கமெண்ட", "பேக்ரவுண்ட", "அட்டாச்மெண்ட"]
    /// A room has them too.
    static let both = set("table tables light lights trash bin picture pictures photo photos letter letters book paper box card board clock button buttons menu phone camera list movie film key keys drawing movies calendar")
    static let windows = set("window windows")
}
