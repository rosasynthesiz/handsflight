import Foundation

private func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map { Text.fold(String($0)) }) }
private func phrases(_ s: String) -> Set<String> {
    Set(s.split(separator: ",").map { $0.split(separator: " ").map { Text.fold(String($0)) }.joined(separator: " ") })
}

/// Spoken vocabulary, stored folded so it compares directly with folded input.
enum Words {
    static let filler = set("please pls plz konjam ippo ipo ippa hey da dei bro um uh ah கொஞ்சம் இப்போ இப்ப ப்ளீஸ் டா")
    static let politeness = set("please pls plz ப்ளீஸ் da pa டா")
    static let pannu = set("pannu panu pann pannunga pannungo pannuda panni பண்ணு பண்ணுங்க பண்ணி")

    static let stop = set("stop niruthu niruthunga niruthuda நிறுத்து நிறுத்துங்க ஸ்டாப்")
    /// "Stop" in other words and languages, as all that is said.
    static let halt = whole("""
        halt,stopp,stop at once,stop for now,stop for a moment,stop for a second,stop for a minute,stop it,stop that,stop now,hör auf,hör jetzt auf,hör sofort auf,hör auf damit,hören sie auf,aufhören,sofort aufhören,anhalten,arrête,arrêtez,arrête ça,arrête tout,arrête toi,arrêtez vous,stoppe,detente,deténgase,para ya,pare já,\
        pare agora,para com isso,fermati,si fermi,hou op,ophouden,стоп,остановись,остановитесь,прекрати,прекратите,зупинись,зупиніться,zatrzymaj się,przestań,přestaň,zastav se,durdur,durun,yeter,sluta,lopeta,állj meg,hagyd abba,oprește te,σταμάτα,σταματήστε,\
        תעצור,עצור,توقف,توقفي,بس كفاية,ruko,ruk jao,ruk jaiye,rukiye,band karo,mat karo,रुको,रुकिए,रुक जाओ,रुक जाइए,बंद करो,থামো,থামুন,ఆపు,ఆపండి,ఆగు,నిలిపివేయి,നിർത്തൂ,നിർത്തുക,ನಿಲ್ಲಿಸು,ನಿಲ್ಲಿಸಿ,રોકો,ਰੁਕੋ,थांब,थांबा,berhenti,hentikan,dừng lại,หยุดเถอะ,หยุดก่อน,\
        停下,停下来,停下來,快停,快停下,请停,请停下,停止吧,停下吧,别动,別動,nillu,nillunga,நில்லு,நில்லுங்க,もうやめて,もうやめてください,止まれ,止まって,止まってください,止めてください,やめて,やめてください,やめろ,ストップして,멈춰,멈춰요,멈춰줘,멈춰 줘,멈춰주세요,멈춰 주세요,멈추세요,그만,그만해,그만하세요,simama
        """)
    /// The same as the end of a longer sentence. "Mach es halt" is no "halt".
    static let haltAtTheEnd = halt.subtracting(whole("halt,stopp,sluta,yeter"))
    /// These can begin another sentence ("freeze the first row", "seis personas"), so they count when they were all.
    static let haltAlone = whole("""
        freeze,hands off,don't do anything,do nothing,don't do anything else,don't touch anything,don't touch it,don't click anything,don't press anything,cancel everything,cancel all,abort,abort everything,stop everything,leave everything,quit,quit it,don't,no don't,don't do it,don't do that,cut it out,hold it,\
        para,pare,pará,parar,alto,seis,dur,stans,stanna,hold op,állj,fermo,stoppen,zatrzymaj,zastav,oprește,סטופ,قف,ایست,停,停止,快停止,止めて,ストップ,스톱,หยุด,dừng,\
        enough,that's enough,that is enough,enough now,that will do,that'll do,podhum,pothum,போதும்,genug,genug jetzt,das reicht,es reicht,ça suffit,assez,basta,basta così,ya basta,es suficiente,chega,já chega,genoeg,хватит,достаточно,досить,dość,wystarczy,stačí,det räcker,riittää,elég,ajunge,φτάνει,מספיק,كفى,يكفي,bas,bas bas,बस,बस करो,够了,夠了,可以了,もういい,もういいです,됐어,충분해,cukup,đủ rồi,พอแล้ว,\
        mach nichts,mach nichts mehr,tu nichts,nichts mehr machen,fass nichts an,alles abbrechen,ne fais rien,ne touche à rien,annule tout,no hagas nada,no toques nada,cancela todo,não faça nada,não toque em nada,cancela tudo,non fare niente,non toccare niente,annulla tutto,\
        ничего не делай,ничего не трогай,отмени всё,kuch mat karo,कुछ मत करो,onnum pannatha,onnum pannadha,edhuvum pannatha,edhuvum pannadha,ஒன்னும் பண்ணாத,எதுவும் பண்ணாத,எதுவும் பண்ணாதே,ஒண்ணும் பண்ணாத,什么都别做,何もしないで,아무것도 하지 마
        """)
    /// "Please" and the like, as words of their own. They change nothing about what is meant.
    static let polite = whole("""
        bitte,sofort,jetzt,endlich,s'il te plaît,s'il vous plaît,stp,svp,maintenant,tout de suite,immédiatement,arre,arrey,yaar,bhai,ji,अरे,यार,भाई,जी,por favor,ahora,agora,ya,per favore,per piacere,subito,alsjeblieft,alstublieft,nu,пожалуйста,будь ласка,сейчас же,proszę,prosím,lütfen,hemen,snälla,vær så snill,vær venlig,kérlek,te rog,vă rog,\
        παρακαλώ,בבקשה,من فضلك,لو سمحت,لطفا,kripya,zara,कृपया,ज़रा,प्लीज़,দয়া করে,దయచేసి,ദയവായി,ದಯವಿಟ್ಟು,કૃપા કરીને,ਕਿਰਪਾ ਕਰਕੇ,कृपा करून,tolong,làm ơn,请,請,お願い,お願いします,nein,non,não,нет,ні,nie,hayır,nej,nahi,नहीं,不,いや,아니
        """).sorted { $0.count > $1.count }
    private static func whole(_ s: String) -> Set<String> { Set(s.split(separator: ",").map { Text.words(Text.clean(String($0))).map(Text.fold).joined(separator: " ") }) }
    static let stopTail = set("pannu panu pannunga பண்ணு பண்ணுங்க it now right there everything da pa ma டா")
    /// What the ears write for a badly heard "stop".
    static let nearStop = set("stock stap staff spot")
    static let playing = set("music song songs video timer alarm playback podcast radio movie film track stopwatch clock")
    /// What they do not like about our work, in what they say after "wait".
    static let objections = set("not dont don't isn't isnt wrong mistake typo instead rather actually without")
    static let pointing = set("the my this that")
    static let others = set("they he she people")
    static let haveTo = set("have has had need needs must should to")
    static let forAText = set("add ask write say type mention note remind tell explain put insert")
    static let canYou = set("can could would will you please")
    /// Nobody asks somebody at home to close one of these. "Window", "door", "box" and "it" are not here on purpose.
    static let onlyOnAMac = set("tab tabs app apps file files folder program browser document popup popups dialog menu settings sidebar message email mail chat video search")
    /// "Stop, look what you did".
    static let aboutUs = set("nothing anything you wrong what mistake no away")
    static let afterAStop = set("what whatever everything all that this it him her them me us i you we he she they or if when where while before after at for by in on to until till because as with there here so but no right just")
    static let beforeAWait = set("can could would will you handsflight just now ok okay hey no")
    /// "It needs to stop".
    static let itShould = phrases("make it,make this,make that,get it to,get this to,tell it to,it needs to,this needs to,it has to,this has to,that has to,that needs to,it got to")
    static let aWhile = set("now it here there this that on up a an the for one two few couple of bit little while moment second seconds sec minute minutes min task work job typing writing clicking scrolling everything right please first all your whole entire thing things")
    static let dont = set("dont not never nicht pas inte niet non")
    static let beforeANoun = set("the my your our his her their a an all")
    static let interjection = set("hey ok okay no wait please pls ayyo dei enough pothum konjam ippo ellam ஐயோ கொஞ்சம் போதும்")
    /// Words that may stand before "stop" in a longer sentence.
    static let beforeAStop = leadIn.union(interjection).union(filler).union(politeness).union(set("i said told should must have oh no god my handsflight now everything that it thats right you to be quiet listen look"))
    /// "Don't stop" in other languages.
    static let goingOn = whole("""
        मत रुको,मत रुकिए,रुको मत,रुकना मत,mat ruko,mat rukiye,ruko mat,rukna mat,jangan berhenti,jangan stop,não pare,não pares,não para,nicht aufhören,nicht anhalten,nicht stoppen,hör nicht auf,hören sie nicht auf,n'arrête pas,ne t'arrête pas,n'arrêtez pas,ne vous arrêtez pas,\
        no pares,no pare,no te detengas,no se detenga,non fermarti,non si fermi,niet stoppen,niet ophouden,hou niet op,не останавливайся,не останавливайтесь,не прекращай,не зупиняйся,nie zatrzymuj się,nie przestawaj,nepřestávej,nezastavuj,sluta inte,stanna inte,\
        别停,別停,不要停,不要停下,不要停下来,不要停下來,やめないで,止めないで,止まらないで,멈추지 마,멈추지 마세요,đừng dừng,đừng dừng lại,อย่าหยุด,لا تتوقف,אל תעצור,nikkadha,நிக்காத
        """)
    /// Behind these, "stop" is what somebody else does: "he told her to stop", "will this ever stop".
    static let beforeTheirStop = set("to ever will would should could might may did does they we he she never always finally eventually")
    static let wishing = set("you your youre need want has have must please")
    static let whenWhere = set("when where whether if how")
    static let beforeWhenWhere = set("me us him her them out know see ask check wonder and remember understand explain learn")
    static let betweenDontAndStop = set("you ever please just yet even do have need to")
    /// "Stop" behind these is a thing.
    static let beforeAThing = set("bus the a full word next last tram train metro truck pit non nearest every each first second third final gas rest tab glottal whistle")
    static let later = set("and then at when after before if once until til by on in for near")
    static let beforeStop = set("wait hey ayyo ஐயோ")
    /// Before "write" these are about what we are doing wrong.
    static let against = set("dont not never no didnt wrong you youre said nein non nahi illa இல்ல")
    static let typing = set("type write say says search spell டைப்")

    static let pause = phrases("pause,pause pannu,pause pannunga,paus pannu,wait,wait pannu,iru,irunga,poru,பாஸ்,பாஸ் பண்ணு,இரு,பொறு,hold on").union(whole("""
        hang on,hang on a second,hang on a minute,wait a moment,wait a minute,wait a second,wait a sec,hold on a second,hold on a minute,wait for me,take a break,mach mal pause,kurz pause,mach eine pause,fais une pause,haz una pausa,pausa,konjam neram iru,konjam iru,neram iru,pause what you are doing,pause what you're doing,one moment,one second,one sec,one minute,just a moment,just a second,just a sec,just a minute,just one second,just one sec,just one moment,just one minute,give me a second,give me a sec,give me a minute,give me a moment,give me one second,give me one minute,give me one moment,இருங்க,கொஞ்சம் இருங்க,பொறுங்க,oru nimisham,ஒரு நிமிஷம்,warte,warte mal,warte kurz,warten sie,moment,moment mal,\
        einen moment,attends,attendez,un moment,un instant,espera,espere,espera un momento,un momento,aspetta,aspetti,um momento,wacht,wacht even,подожди,подождите,зачекай,czekaj,poczekaj,počkej,bekle,bir dakika,vänta,vent,odota,várj,așteaptă,περίμενε,חכה,רגע,انتظر,لحظة,\
        ek minute,एक मिनट,thehro,ठहरो,একটু দাঁড়াও,ఒక్క నిమిషం,ആഗു,ഒരു നിമിഷം,ಒಂದು ನಿಮಿಷ,tunggu,tunggu sebentar,chờ đã,รอก่อน,เดี๋ยว,等一下,等等,等一等,待って,ちょっと待って,待ってください,잠깐,잠깐만,잠깐만요,기다려
        """))
    static let resume = phrases("resume,resume pannu,continue,continue pannu,thodaru,todaru,தொடரு,ரெஸ்யூம்,ரெஸ்யூம் பண்ணு,கண்டினியூ,கண்டினியூ பண்ணு")
    static let yes = phrases("yes,yeah,yep,yes do it,aama,ஆமா,ஆமாம்,ஆம்,seri,sari,சரி,ok,okay,ஓகே,எஸ்,ok pannu,seri pannu,aama pannu,சரி பண்ணு")
    static let no = phrases("no,nope,no no,illa,illai,இல்லை,இல்ல,venda,vendam,vena,venam,வேண்டாம்,வேணாம்,நோ,cancel,cancel pannu").union(whole("nein,nein nein,non,non non,não,não não,нет,нет нет,ні,nie,hayır,nej,nahi,nahi nahi,नहीं,नहीं नहीं,ne,nee,nem,όχι,לא,لا,不要,不对,不對,不是,いいえ,だめ,ダメ,違う,아니,아니요,안돼,안 돼,không,không phải,ไม่,ไม่ใช่,jangan"))
    static let sleep = phrases("stop listening,stop listening pannu,listening stop,listening stop pannu,listening off,listening off pannu,mic off,mic off pannu,turn off the mic,turn off mic,turn the mic off,switch off the mic,mic stop,mic stop pannu,ஸ்டாப் லிசனிங்,லிசனிங் ஸ்டாப்,லிசனிங் ஸ்டாப் பண்ணு,லிசனிங் நிறுத்து,லிசனிங் ஆஃப்,லிசனிங் ஆஃப் பண்ணு,மைக் ஆஃப்,மைக் ஆஃப் பண்ணு,மைக் நிறுத்து,கேட்பதை நிறுத்து,கேக்கறத நிறுத்து")
    static let undo = phrases("undo,undo pannu,undo that,undo it,அன்டூ,அன்டூ பண்ணு")
    /// Few and exact: "remember that I have a meeting" is for the model.
    static let remember = phrases("remember that,remember this,remember this task,remember how you did that")
    static let forget = phrases("forget that")

    static let negation = set("dont not never venda vendam vena venam pannatha pannadha pannadhe வேண்டாம் வேணாம் பண்ணாத பண்ணாதே")
    static let joiner = set("and then apparam appuram அப்புறம் மற்றும்")
    static let that = set("that this adhu athu adhuku athukku அது அதுக்கு")
    static let gerund = set("panni pannitu pannittu பண்ணி பண்ணிட்டு")
    /// "Having opened": the next step follows.
    static let opened = set("thirandhu thiranthu thorandhu thoranthu திறந்து தொறந்து")
    static let asking = set("can could would wil")
    /// Small words before "open" that change nothing.
    static let opener = set("ok okay so now just kindly quickly lets")
    static let laterVerb = set("search type play send write find thedu podu anuppu click scroll தேடு போடு அனுப்பு")

    /// Also a second step, but only behind "open …": many names of apps and files have such a word.
    static let making = set("make create add draw")
    static let writing = set("type write say search send find ezhudhu ezhuthu eludhu eluthu thedu anuppu டைப் எழுது தேடு அனுப்பு")
    /// What follows is the text to write.
    static let tellsWhat = set("that about for saying says")
    static let condition = set("when whenever if once until till unless while before after later yet wait soon aprama apparama appurama piragu peragu munnadi munadi அப்புறமா பிறகு முன்னாடி")
    /// Endings of the Tamil "as soon as" and "if": "mudinjadhum", "vandhaa".
    static let asSoonAs = ["adhum", "athum", "ndha", "ndhaa", "ntha", "nthaa", "nja", "njaa", "ncha", "nchaa", "தும்", "ந்தா", "ஞ்சா"].map(Text.fold)
    static let laterTime = set("tomorrow tonight morning evening noon midnight minute minutes hour hours second seconds oclock pm am monday tuesday wednesday thursday friday saturday sunday week naalaikku nalaikku naalaiku nalaiku nimisham nimishathula mani நாளைக்கு நிமிஷம் மணி")

    /// Sounds and small words that ask for nothing.
    static let noise = set("hm hmm hmmm mm mmm mhm ah aah aha oh ohh uh um er ha haha hahaha hehe wow ayyo aiyo ada adada apdiya appadiya apdi appadi seri sari ok okay yeah yes no right really aama illa super nice good great thanks thank you hello hi bye da di dei pa ma bro the a ஹ்ம் ஹ்ம்ம் ம் ம்ம் ஆ ஆஹா ஓ ஓஹோ ஐயோ ஐயையோ அட அடடா அப்படியா அப்டியா அப்படி சரி ஆமா ஆமாம் இல்ல இல்லை சூப்பர் நன்றி தேங்க்ஸ் ஹலோ ஹாய் பை டா டி டேய் பா மா ஹா ஹாஹா ஓகே")
    /// Words that may stand before an English command: "can you please open", "I want to send".
    static let leadIn = set("hey ok okay so now then and also just please pls plz can could would wil you i want need to lets kindly quickly")
    /// English commands start with one of these.
    static let command = set("open close click press tap type write send scroll go show find search play pause start turn set change make create add delete remove copy paste move drag select choose pick switch save rename download upload book order message email mail reply read check put increase decrease raise lower mute unmute quit hide minimise minimize maximise maximize zoom fill enter submit sign log print share export import insert replace undo redo highlight draw translate summarise summarize explain schedule cancel attach forward edit launch run restart reload refresh clear empty organise organize sort convert crop resize rotate focus use visit look watch")
    /// Tamil commands, wherever they stand in the sentence. Only the form that tells someone to do it.
    static let tell = set("pannu panu pannunga pannungo pannuda pannidu pannirunga panidu podu podunga podra thira thara thora thirakka anuppu anupu anuppunga anupidu eludhu ezhuthu eluthu eludhunga thedu thedunga kaattu kattu kaatu kaattunga mudu moodu moodunga azhi maathu mathu maathunga matru seru serthidu vaasi vasi aakku akku amukku azhuthu niruthu ezhudhu பண்ணு பண்ணுங்க பண்ணுங்கள் பண்ணுடா பண்ணிடு பண்ணிடுங்க பண்ணவும் செய் செய்யுங்க செய்யுங்கள் செய்யவும் போடு போடுங்க போடுங்கள் போட்டுடு திற திறங்க திறக்கவும் அனுப்பு அனுப்புங்க அனுப்பிடு அனுப்பிவிடு அனுப்பவும் எழுது எழுதுங்க எழுதிடு தேடு தேடுங்க காட்டு காட்டுங்க காமி காமிங்க மூடு மூடுங்க அழி அழிச்சிடு மாத்து மாத்துங்க மாற்று மாற்றுங்கள் சேர் சேர்த்திடு சேர்த்துவிடு வாசி வாசிங்க அழுத்து அழுத்துங்க நிறுத்து ஆக்கு ஆக்குங்க ஆக்குங்கள் குறை குறைங்க குறைங்கள் குறைச்சிடு கூட்டு கூட்டுங்க கூட்டுங்கள் திறங்கள் அனுப்புங்கள் எழுதுங்கள் தேடுங்கள் காட்டுங்கள் காமிங்கள் மூடுங்கள் வாசியுங்கள் அழுத்துங்கள்")

    /// Beginnings of the other forms of "pannu": did, does, will do, may do.
    static let told = ["pani", "pano", "pana", "panr", "pandr", "பண்ணி", "பண்ணா", "பண்ணே", "பண்ணல", "பண்ணன", "பண்ற", "பண்றே", "பண்ணப்"].map(Text.fold)

    static let openVerb = set("open opan oapen ஓபன் ஓப்பன் ஒபன் thira thara thora திற திறங்க launch லான்ச் start ஸ்டார்ட் switch ஸ்விட்ச் focus")

    static let scroll = set("scroll ஸ்க்ரோல் ஸ்க்ரால் ஸ்குரோல்")
    static let go = set("po poo go போ போங்க")
    static let down = set("down keela keele கீழே கீழ டவுன்")
    static let up = set("up mela mele மேலே மேல அப்")
    static let left = set("left idathu idadhu இடது லெஃப்ட்")
    static let right = set("right valathu valadhu வலது ரைட்")
    static let side = set("side pakkam pakka பக்கம் the")
    static let lot = set("lot romba nalla ரொம்ப நல்லா")

    static let click = set("click press tap கிளிக் amukku அழுத்து")
    static let neverClick = set("close quit delete send submit remove erase ok yes confirm continue proceed done finish")

    /// Whole phrase (after fillers and a trailing "pannu" are gone) to key combo.
    static let keys: [String: String] = {
        var out: [String: String] = [:]
        for (combo, list) in [
            ("pagedown", "page down,பேஜ் டவுன்"), ("pageup", "page up,பேஜ் அப்"),
            ("cmd+[", "back,go back,back po,pinnadi po,pinnadi,பின்னாடி போ,பின்னாடி,பேக்"),
            ("cmd+]", "forward,go forward,forward po,munnadi po,முன்னாடி போ"),
            ("cmd+t", "new tab,new tab open,open new tab,puthu tab,puthu tab open,புது டேப்,புது டேப் ஓபன்,நியூ டேப்"),
            ("cmd+w", "close tab,tab close,close this tab,this tab close,டேப் க்ளோஸ்,க்ளோஸ் டேப்"),
            ("cmd+r", "reload,refresh,ரீலோட்,ரிஃப்ரெஷ்"), ("cmd+c", "copy,copy this,காப்பி"), ("cmd+v", "paste,paste here,பேஸ்ட்"),
            ("cmd+x", "cut,cut this,கட்"), ("cmd+a", "select all,ellam select,எல்லாம் செலக்ட்"), ("cmd+shift+z", "redo,ரீடூ"),
            ("cmd+s", "save,save this,சேவ்"), ("cmd+f", "find,ஃபைண்ட்"), ("cmd+m", "minimise,minimize,minimise window,minimize window,மினிமைஸ்"),
            ("cmd+=", "zoom in,ஜூம் இன்"), ("cmd+-", "zoom out,ஜூம் அவுட்"),
            ("ctrl+tab", "next tab,aduththa tab,adutha tab,அடுத்த டேப்"), ("ctrl+shift+tab", "previous tab,prev tab,munthaya tab,முந்தைய டேப்"),
        ] {
            for p in phrases(list) { out[p] = combo }
        }
        return out
    }()

    /// Where Windows has another shortcut for the same.
    static let onWindows = ["cmd+[": "alt+left", "cmd+]": "alt+right", "cmd+shift+z": "cmd+y", "cmd+m": "win+down"]

    static let sites: [String: String] = {
        var out: [String: String] = [:]
        for (host, list) in [
            ("youtube.com", "youtube,you tube,யூடியூப்,யூட்யூப்"), ("google.com", "google,கூகுள்"), ("mail.google.com", "gmail,ஜிமெயில்"),
            ("github.com", "github"), ("facebook.com", "facebook,பேஸ்புக்"), ("instagram.com", "instagram,இன்ஸ்டாகிராம்"),
            ("web.whatsapp.com", "whatsapp web"), ("x.com", "twitter"), ("chatgpt.com", "chatgpt,chat gpt"), ("claude.ai", "claude"), ("gemini.google.com", "gemini"),
            ("amazon.in", "amazon,அமேசான்"), ("flipkart.com", "flipkart"), ("netflix.com", "netflix"), ("wikipedia.org", "wikipedia"),
            ("linkedin.com", "linkedin"), ("reddit.com", "reddit"), ("maps.google.com", "google maps"),
        ] {
            for p in phrases(list) { out[p] = host }
        }
        return out
    }()
}
