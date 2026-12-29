import Testing
import HandsCore
@testable import HandsRules

private let reflex = CommandReflex(apps: testApps, aliases: testAliases)
private let send = "Press \"Send\" in Mail?", close = "Close this window of Blender?"

private func check(_ want: Answer, _ question: String, _ texts: [String]) {
    for t in texts { let got = reflex.answer(t, to: question); #expect(got == want, "'\(t)' to \(question): \(got)") }
}

@Test func riskyThingsNeedAClearYes() {
    check(.yes, send, ["yes, send", "Yes, send it.", "send it", "Send it!", "yes send the mail", "ok send it", "yeah, send", "yes please send it now", "go ahead and send it", "yes, I confirm, send it",
                       "aama anuppu", "seri anuppidu", "yes send pannu", "ஆமா, அனுப்பு", "சரி அனுப்பிடு", "sí, enviar", "ja, senden", "oui, envoyer", "да, отправить", "はい、送信", "好的，发送", "हाँ, भेजें", "네, 보내기"])
    check(.unclear, send, ["ok", "Okay.", "yeah", "yes", "Yes!", "yes yes", "ok seri", "seri", "sari da", "சரி", "ஆமா", "ஓகே", "sure", "ok bye", "yes do it", "do it", "hmm", "send", "send it?", "yes, send?", "mm-hmm", "right",
                           "yes I told him that yesterday", "yes yes I will send it to you tomorrow", "no problem", "why not", send, "sí", "ja", "はい", "好的"])
    check(.no, send, ["no", "No.", "nope", "don't", "don't send it", "do not send", "no, don't send it", "stop", "cancel", "cancel it", "wait", "wait a minute", "hold on", "not now", "never mind", "yes, no, wait", "ok stop", "no thanks",
                      "venda", "vendam", "anuppa vendam", "illa", "வேண்டாம்", "இல்ல", "nein", "non", "нет", "いいえ", "不要", "नहीं"])
    check(.other, send, ["no, the other one", "use the blue one", "close it", "yes, close it", "delete it", "send it to Priya", "change the subject first", "yes, but change the subject", "she told me the train was late", "no, send it to Tom"])
}

@Test func theActInTheAnswerMustFitTheQuestion() {
    check(.yes, "Press \"Delete\" in Finder?", ["yes delete", "delete it", "yes, delete the file", "seri azhichidu", "ஆமா நீக்கு", "sí, eliminar"])
    check(.other, "Press \"Delete\" in Finder?", ["send it", "yes, close it", "yes open it"])
    check(.yes, "Press \"Pay ₹499\" in Safari?", ["yes, pay", "pay it", "yes pay 499"])
    check(.unclear, "Press \"Pay ₹499\" in Safari?", ["yes", "ok pannu", "pay"])
    check(.yes, "Run \"ls -la\" in Terminal?", ["yes, run", "run it", "yes run the command"])
    check(.yes, "Press \"Cancel booking\" in Safari?", ["yes, cancel booking", "yes cancel the booking"])
    #expect(reflex.answer("yes, cancel", to: "Press \"Cancel booking\" in Safari?") != .yes && reflex.answer("cancel", to: "Press \"Cancel booking\" in Safari?") == .no)
    check(.yes, "Press \"Don't Save\" in TextEdit?", ["yes, don't save"])
    #expect(reflex.answer("don't save", to: "Press \"Don't Save\" in TextEdit?") != .yes)
    check(.yes, "Quit TextEdit? There may be unsaved work.", ["yes, quit", "quit it"])
    check(.unclear, "Quit TextEdit? There may be unsaved work.", ["yes", "ok"])
    check(.yes, "Press Return in Slack? It may send \"hi all\".", ["yes, send", "send it", "yes, press it"])
    check(.other, "Press Return in Slack? It may send \"tell me or delete it\".", ["delete it", "run it"])
    check(.yes, send, ["да, отправь", "sí, envíalo", "ja, schick", "oui, envoie", "はい、送って", "हाँ, भेज दो", "네, 보내줘"])
    // A name on the screen cannot change what is asked.
    check(.unclear, "Press \"Send\" in Close this window?", ["yes", "ok"])
    check(.unclear, "Press \"Buy, then close this window?\" in Safari?", ["yes"])
}

@Test func smallQuestionsTakeAPlainYes() {
    check(.yes, close, ["yes", "ok", "yeah", "seri", "சரி", "ஆமா", "sure", "close it", "yes, close it", "close", "Yes please.", "go ahead", "do it", "mudu", "да"])
    check(.no, close, ["no", "don't close it", "wait", "leave it", "keep it", "no, leave it open"])
    check(.unclear, close, ["ok bye", "hmm", "yes I told him that yesterday", "close it?"])
    check(.other, close, ["send it", "open it", "the other window", "no, the other window"])
}

@Test func thePhraseIsShortAndPlain() {
    for (q, say) in [(send, "yes, send"), (close, "yes"), ("Press \"Senden\" in Mail?", "yes, send"), ("Press \"Delete\" in Finder?", "yes, delete"), ("Press \"送信\" in Chrome?", "yes, send"), ("Press \"Don't Save\" in TextEdit?", "yes, don't save"),
                     ("Press \"Cancel booking\" in Safari?", "yes, cancel booking"), ("Run \"ls\" in Terminal?", "yes, run it"), ("Press \"Go live\" in Chrome?", "yes, go live"), ("Delete 3 files from Downloads?", "yes, delete"), ("Quit TextEdit? There may be unsaved work.", "yes, quit")] {
        #expect(reflex.phrase(for: q) == say, "\(q): \(reflex.phrase(for: q))")
    }
}

private let toPriya = "Press Return in Messages? It may send \"Hi Priya, I am late\".", delete = "Press \"Delete\" in Finder?", type = "Type \"Anna Lee\" into this page in Safari? The page can read it."

/// How people really agree, and how the speech recognizer writes it down.
@Test func naturalAnswersAreUnderstood() {
    check(.yes, send, ["yes send it to him", "yes, send it to her", "yes send that to them", "yes sent", "Yes, sent.", "yes please sent", "yes sent it", "yeah sent it to him", "you can send it", "You can send it.", "you may send it now", "yes you can send it", "ok you can send", "please send it", "go ahead and send it",
                       "go ahead and send", "yes that's fine, send it", "it's ok, send it", "yes send it in Mail", "haan send karo", "haan bhejo", "haan, bhej do", "ji send kar do", "theek hai, send karo", "bilkul bhej dijiye", "ja send it", "ja, schick es", "oui send it", "oui, envoie", "sí, send it", "sim, send", "sim, envia", "da, send it",
                       "da, отправь", "evet send", "evet, gönder", "hai, send it", "shi send it", "对 send", "对，发送", "是的发送", "好的发送吧", "はい送って", "हाँ भेजो", "जी हाँ, भेज दीजिए", "of course, send it", "looks good, send it", "haan ji bhej do", "oui vas-y envoie", "はい、送ってください", "对，发给他", "嗯，发送", "نعم، ارسلها"])
    check(.yes, toPriya, ["yes send it to Priya", "yes, send to Priya", "send it to Priya", "yes sent to Priya", "haan Priya ko send karo", "yes send it, I am late"])
    check(.yes, close, ["yes, closed", "yes closed", "yes closed it", "yes closing", "you can close it", "haan", "haan band karo", "oui", "ja", "sim", "evet", "hai", "对"])
    check(.yes, delete, ["yes, delete it", "yes remove it", "you can delete it", "haan delete kar do", "haan hatao"])
    check(.yes, type, ["yes type", "yes type it", "you can type it", "yes, type Anna"])
    check(.yes, "Press \"Pay Now\" in Safari?", ["yes pay", "yes, pay now", "you can pay"])
    check(.yes, "Type \"ls -la\" in Terminal and run it?", ["yes run", "yes, run it", "you can run it"])
    check(.yes, "Press Return in Mail? It may send or submit.", ["yes press it", "yes submit", "yes sent it"])
    check(.yes, "Press \"Send me a code\" in Safari?", ["yes, send me a code"])
    check(.yes, "Drag this into Chrome? The page can read it.", ["yes, drag it", "you can drag it"])
    check(.yes, "Open \"tax.pdf\" in Chrome? The page can read it.", ["yes open it", "yes, open tax pdf"])
}

@Test func otherTalkIsNoYes() {
    for t in ["yes", "ok", "haan", "ja", "oui", "sí", "sim", "da", "evet", "hai", "shi", "对", "you can", "yes you can", "theek hai", "sent", "Sent.", "sending", "it sent", "yes it sent", "yes it's sent", "did you send it?", "did you send it", "do you send it", "yes sent already?", "yes sent already", "yes I sent it", "yes, he sent it", "I sent it", "we sent it",
              "I send it", "yes I send it", "yes I send", "yes we send it", "he said yes send it", "she says you can send it", "they told me yes send it", "my boss said go ahead and send it", "tell him yes send it", "can you send it", "can you send it?", "could you send it to him", "should I send it", "is it sent", "was it sent to him", "have you sent it", "yes deleted", "yes, closed", "yes delete it to him",
              "you can close it", "you can delete it", "yes send it to Priya", "yes send it to Tom", "yes sent to Tom", "haan Tom ko send karo", "you can send it to Tom", "yes send it to him tomorrow", "yes Tom sent it", "yes him", "to him", "yes send it to me", "yes send me it", "ok send me the photo", "maybe you can send it", "I think you can send it", "ok who sent it", "yes you sent it", "はい、送りました", "네 보냈어요", "haan usne bhej diya", "you can't send it", "haan mat bhejo", "nahi", "好的，不发送", "不发送", "发送了吗", "好的发送了吗", "はい、送らないで", "送らないで", "네, 보내지마", "네 보내지 마"] {
        #expect(reflex.answer(t, to: send) != .yes, "\(t)")
    }
    for t in ["yes send it to Tom", "yes sent to Tom", "yes Priya", "Priya sent it", "yes Priya sent it", "yes delete it", "did Priya send it", "tell Priya I am late", "I send it", "Priya said yes send it"] { #expect(reflex.answer(t, to: toPriya) != .yes, "\(t)") }
    for t in ["did you close it", "I closed it", "closed", "yes sent", "yes opened", "you can open it", "he said yes close it", "haan mat karo"] { #expect(reflex.answer(t, to: close) != .yes, "\(t)") }
    for t in ["yes", "yes send", "yes closed", "you can close it", "I deleted it", "yes I deleted it already"] { #expect(reflex.answer(t, to: delete) != .yes, "\(t)") }
    check(.no, send, ["haan mat bhejo", "好的，不发送", "はい、送らないで", "you can't send it", "no, don't send it to me"])
}

private let buy = "Press \"Buy now\" in Safari?", call = "Press \"Call\" in FaceTime?", share = "Press \"Share\" in Notes?", run = "Run \"ls -la\" in Terminal?", open = "Open \"tax.pdf\" in Chrome? The page can read it.", goOn = "I did this 3 times. Go on?"

/// A "don't" in any language, with every word for yes before it, presses nothing.
@Test func aRefusalWinsOverEverything() {
    let nots: [(String, [String])] = [
        (send, ["அனுப்பாதே", "அனுப்பாத", "அனுப்பாதீங்க", "அனுப்பாதீர்கள்", "அனுப்ப வேண்டாம்", "அனுப்பவேண்டாம்", "அனுப்பக்கூடாது", "அனுப்பக் கூடாது", "அனுப்பவில்லை", "செண்ட் பண்ணாதே", "செண்ட் பண்ண வேண்டாம்", "send பண்ணாத", "anuppadhe", "anuppaadhe", "anuppadha", "anuppatha", "anupaathe", "anuppaadheenga", "anuppadhinga", "anuppa vendam",
                "anuppa koodadhu", "anuppa koodathu", "anuppa maaten", "send pannadha", "send pannaadheenga", "send panna venam", "mat bhejo", "bhejna mat", "nahi bhejna", "na bhejo", "मत भेजो", "भेजना नहीं", "न भेजो", "nicht senden", "noch nicht senden", "keine Mail senden", "nicht schicken", "n'envoie pas", "ne l'envoyez pas", "ne pas envoyer", "no enviar", "no lo envíes",
                "não envie", "não enviar", "non inviare", "niet versturen", "не отправляй", "не отправлять", "nie wysyłaj", "gönderme", "göndermeyin", "送らないで", "送信しないで", "送るな", "送信するな", "まだ送らないで", "보내지 마", "보내지마", "보내지 마세요", "안 보내", "보내지 않아", "别发送", "不要发送", "别发", "先别发", "取消发送", "暂停发送", "لا ترسل", "لاترسل", "لا", "tidak kirim",
                "jangan kirim", "đừng gửi", "không gửi", "อย่าส่ง", "ไม่ส่ง", "skicka inte", "ikke send", "send ikke", "älä lähetä", "nu trimite", "neodesílat ne", "don't send", "do not send it", "never send it", "send it not", "stop, send", "wait, send it", "send it later", "cancel", "without sending"]),
        (delete, ["அழிக்காதே", "அழிக்காத", "அழிக்காதீங்க", "நீக்காதே", "நீக்க வேண்டாம்", "டெலீட் பண்ணாதே", "azhikkadhe", "azhikkatha", "alikkatha", "nikkatha", "neekkadhe", "delete pannadhe", "hatao mat", "nahi hatao", "मत हटाओ", "nicht löschen", "ne supprime pas", "no borres", "no eliminar", "não apague", "не удаляй", "не удалить", "silme", "消さないで", "消すな", "削除しないで",
                  "지우지 마", "지우지마", "삭제하지 마", "别删除", "不要删除", "لا تحذف", "jangan hapus", "đừng xóa", "อย่าลบ", "don't delete it"]),
        (buy, ["வாங்காதே", "வாங்காத", "வாங்க வேண்டாம்", "vaangatha", "vaangadhe", "vangadha", "vaanga koodadhu", "mat kharido", "nicht kaufen", "n'achète pas", "no comprar", "no lo compres", "não compre", "non comprare", "не покупай", "satın alma", "買わないで", "사지 마", "别买", "不买", "jangan beli", "đừng mua", "don't buy it"]),
        (call, ["அழைக்காதே", "கூப்பிடாதே", "கூப்பிட வேண்டாம்", "kooppidadhe", "kupidadhe", "call pannadha", "nicht anrufen", "no llames", "ne pas appeler", "не звони", "不要呼叫", "don't call"]), (share, ["பகிராதே", "பகிர வேண்டாம்", "share pannadha", "nicht teilen", "no compartir", "ne pas partager", "paylaşma", "别分享"]),
        (run, ["ஓட்டாதே", "run pannadhe", "nicht ausführen", "no ejecutar", "çalıştırma", "不要运行", "don't run it"]), (open, ["திறக்காதே", "திறக்க வேண்டாம்", "thirakkadhe", "mat kholo", "nicht öffnen", "no abrir", "açma", "开くな", "打开不要", "don't open it"]), (close, ["மூடாதே", "மூட வேண்டாம்", "moodadhe", "mudadhe", "close pannadha", "mat band karo", "nicht schließen", "no cierres", "kapatma", "閉じないで", "닫지 마", "别关闭"]),
    ]
    let before = ["", "yes ", "ok ", "ஆமா ", "சரி ", "அதை ", "அத ", "aama ", "seri ", "adha ", "haan ", "theek hai ", "ja, ", "oui, ", "sí, ", "sim, ", "sì, ", "да, ", "tak, ", "evet ", "tamam ", "onu ", "はい", "はい、", "네 ", "好的，", "好的", "نعم ", "ya ", "vâng ", "ใช่"]
    var tried = 0
    for (q, list) in nots { for t in list { for b in before {
        tried += 1
        let got = reflex.answer(b + t, to: q)
        #expect(got != .yes, "'\(b + t)' to \(q)")
    } } }
    check(.no, send, ["அனுப்பாதே", "ஆமா அனுப்பாதே", "அதை அனுப்பாதே", "அனுப்பாதே டா", "aama anuppadha", "adha anuppadhe", "அதை அனுப்பக் கூடாது", "haan mat bhejo", "haan abhi mat bhejo", "evet gönderme", "はい送るな", "네 보내지 마", "是的,不要发送", "ja, noch nicht senden", "sí, no lo envíes", "oui, ne l'envoie pas", "नहीं भेजो", "aama send pannadha"])
    check(.no, delete, ["அதை அழிக்காதே", "adha azhikkadhe", "அதை நீக்காதே", "adha delete pannadhe", "அதை டெலீட் பண்ணாதே"])
    check(.no, buy, ["adha vaangatha", "அதை வாங்காதே"])
    // The same after a yes at the end.
    for t in ["அனுப்பாதே ஆமா", "anuppadha seri", "nicht senden ja", "no enviar sí", "don't send yes", "send no", "send, no wait"] { #expect(reflex.answer(t, to: send) != .yes, "\(t)") }
    print("REFUSALS tried=\(tried)")
}

/// A form of the verb that is no command: a report, a question, a wish of somebody else.
@Test func aFormThatIsNotKnownIsNoYes() {
    for t in ["ஆமா அனுப்பினேன்", "அதை அனுப்பிட்டியா", "அதை அனுப்பினியா", "அதை அனுப்பல", "சரி அனுப்பல", "ஆமா அனுப்பிட்டேன்", "அதை அனுப்பட்டுமா", "அதை அனுப்பலாமா", "ஆமா அனுப்பணும்னு சொன்னான்", "aama anuppinen", "adha anuppitten", "adha anuppala", "adha anuppiyacha", "adha anuppattuma", "haan bheja", "haan bhej diya", "ja, gesendet", "ja, ich sende es",
              "sí, enviado", "네 보냈어", "はい送りました", "已发送", "发送了吗", "yes unsend", "yes sending", "yes Nick", "yes Ali", "yes Anup", "yes Donna", "yes Bell", "see send"] { #expect(reflex.answer(t, to: send) != .yes, "\(t)") }
    for t in ["yes Nick", "yes Nikita", "yes Ali", "yes, Alicia", "ஆமா அழிஞ்சது", "aama azhinjiduchu", "ஆமா நீக்கிட்டேன்"] { #expect(reflex.answer(t, to: delete) != .yes, "\(t)") }
    for t in ["yes Donna", "ஆமா வாங்க", "aama vaanga", "ஆமா வாங்கினேன்", "vaanga da"] { #expect(reflex.answer(t, to: buy) != .yes, "\(t)") }
}

/// The act must be named, not only the thing.
@Test func aThingIsNoYes() {
    for (q, list) in [(delete, ["yeah the photo", "yes the photo", "yes, the file", "yes all", "yes, everything", "yes deleted", "delete all", "yeah the delete"]), ("Press \"Delete photo\" in Photos?", ["yeah the photo", "yes photo", "photo", "that photo"]), (buy, ["yes paid", "yeah paid", "yes bought", "yes the money", "yes the ticket", "yes my order", "the order", "that order"]),
                      ("Press \"Order lunch\" in Safari?", ["yeah lunch", "yes lunch", "lunch", "yes, the lunch order"]), ("Press \"Confirm order today\" in Safari?", ["yeah today", "yes, today"]), (send, ["yes, the mail", "yes the message", "yes mail", "yes to him"]), ("Press \"Post\" in Safari?", ["yes the post", "that post", "yes, my post", "yes posted"]),
                      (call, ["yes the call", "that call", "call him", "yes him", "yes, called"]), (run, ["yes the command", "yes command", "yes ran it"]), ("Press Return in Mail? It may send or delete.", ["yes, it may delete", "yes the return", "yes it could"]), ("Press \"Accept all\" in Safari?", ["yes all", "yes, accepted"]), ("Press \"Send\" in Mail?", ["you send it", "yes you send it to him"]),
                      ("Press \"Don't Send\" in Mail?", ["yes, send", "yes send it"]), ("Press \"Undo Send\" in Mail?", ["yes, send it"]), ("Press \"No\" in Mail?", ["yes, no"]), ("Press \"Stop\" in Mail?", ["yes, stop", "yes stop it"])] {
        for t in list { #expect(reflex.answer(t, to: q) != .yes, "'\(t)' to \(q)") }
    }
    check(.yes, "Press \"Delete photo\" in Photos?", ["yes, delete the photo", "yes delete it", "delete that photo", "yes, delete photo"])
    check(.yes, "Press \"Place your order\" in Safari?", ["yes, place your order", "yes place the order", "yes order it", "yes buy it"])
    check(.yes, "Press \"Undo Send\" in Mail?", ["yes, undo send", "yes press it"])
    check(.yes, "Press \"Go live\" in Safari?", ["yes, go live"])
    check(.yes, "Close without saving in Pages?", ["yes, don't save", "yes, close without saving"])
}

/// A name that the question shows may be said again.
@Test func theNameInTheQuestionMayBeSaid() {
    for q in ["Press \"Send to Priya\" in Messages?", "Press \"Send\" in Priya Kumar?", "Press Return in WhatsApp? It may send \"Hi Priya, I am late\".", "Press Return in Mail? It may send \"for priya@example.com\".", "Press \"Priya, Send\" in Slack?", "Start a mail with \"priya@example.com\"?"] {
        check(.yes, q, ["yes, send it to Priya", "Yes, send it to Priya.", "yes send to Priya", "yes please send it to Priya", "send it to Priya", "yes, sent it to Priya", "haan Priya ko bhejo", "aama Priyakku anuppu", "Priya-ku anuppu, seri", "ஆமா பிரியாவுக்கு அனுப்பு"])
        for t in ["yes, send it to Tom", "send it to Tom", "yes, don't send it to Priya", "yes Priya", "Priya", "yes send it to Priya tomorrow", "yes, Priya sent it"] where !(q.hasPrefix("Start") && t == "yes Priya") { #expect(reflex.answer(t, to: q) != .yes, "'\(t)' to \(q)") }
    }
}

/// "Go on?" does no harm: its own words answer it.
@Test func goingOnTakesItsOwnWords() {
    check(.yes, goOn, ["go on", "Go on.", "yes go on", "yes, go on", "yeah go on", "continue", "Continue.", "yes continue", "keep going", "Keep going.", "yes, keep going", "please keep going", "carry on", "go ahead", "yes", "ok", "sure", "do it", "do it again", "seri", "ஆமா", "தொடரு", "thodaru", "ja weiter", "sí, sigue", "haan karo", "继续", "once more"])
    check(.no, goOn, ["no", "stop", "stop it", "don't go on", "do not continue", "that's enough", "enough", "podhum", "போதும்", "no more", "cancel", "wait", "வேண்டாம்"])
    for t in ["3 times", "did this", "keep it", "hmm", "go on?", "make it red", "yes but make it red", "on the table"] { #expect(reflex.answer(t, to: goOn) != .yes, "\(t)") }
    #expect(reflex.phrase(for: goOn) == "yes")
    // Only for this question.
    for t in ["go on", "keep going", "continue"] { #expect(reflex.answer(t, to: send) != .yes, "\(t)") }
    check(.yes, "Save this?", ["yes", "save it", "yes, save it", "ok"])
    check(.no, "Save this?", ["no", "don't save it", "don't save"])
}

/// How people answered in the trial, for each kind of question.
@Test func naturalAnswersAreStillAYes() {
    let table: [(String, [String])] = [
        ("Press \"Send\" in Mail?", ["yes send it", "Yes. Send.", "yeah send", "yes sent", "Yes, send!", "send it", "Send it.", "ok send", "okay send it", "yes please send", "yes, and send", "Yes, send it to him.", "yes send the mail", "yes send that mail now", "sure, send it", "go ahead and send it", "yep, send", "yes, yes, send", "yes you can send it", "you can send it", "yes, send, please.", "ஆமா அனுப்பு", "ஆமா அனுப்பிடு", "aama anuppu", "aama send pannu", "seri send pannidu", "ja, senden", "ja, schick es", "ja senden", "sí, envíalo", "sí envía", "oui, envoie", "はい、送って", "是的,发送", "हाँ भेजो", "haan bhejo", "haan send karo"]),
        ("Press \"Delete\" in Finder?", ["yes, delete", "yes delete it", "delete it", "yes delete", "yes remove it", "yes, trash it", "ja löschen", "ஆமா அழி", "aama delete pannu", "yes delete them all"]),
        ("Close this window of Notes?", ["close it", "yes", "close", "yes close it", "yes, closed", "ok", "sure", "close the window", "yes close the window please", "go ahead", "mudu", "moodidu", "க்ளோஸ் பண்ணு", "close it please", "yeah close that", "yes that one"]),
        ("Quit Notes? There may be unsaved work.", ["yes, quit", "quit it", "yes quit it"]),
        ("Press Return in Messages? It may send \"I am late\".", ["yes, send", "yes sent", "yes send it", "press return", "yes press it"]),
        ("Press Return in Mail? It may send or submit.", ["yes, press it", "yes send", "yes press", "yes submit"]),
        ("Press \"Pay Now\" in Safari?", ["yes, pay", "yes pay now", "yes pay it", "yes, pay the bill", "yes buy it"]),
        ("Press \"Place your order\" in Safari?", ["yes, place your order", "yes order", "yes order it", "yes place the order", "yes buy it", "yes, pay"]),
        ("Press \"Don't Save\" in TextEdit?", ["yes, don't save", "yes don't save it", "yes dont save"]),
        ("Press \"Submit\" in Safari?", ["yes, submit", "yes submit it", "submit the form"]),
        ("Press \"Sign in\" in Safari?", ["yes, sign in", "sign in", "yes, sign me in"]),
        ("Press \"Install\" in App Store?", ["yes, install", "yes install it"]),
        ("Press \"Post\" in Safari?", ["yes, post", "yes post it", "post it"]),
        ("Press \"Share\" in Notes?", ["yes, share", "yes share it"]),
        ("Replace the text that is already in \"My plan\" (Notes)?", ["yes, replace it", "replace it", "yes replace", "yes overwrite it"]),
        ("Type \"ls -la\" in Terminal and run it?", ["yes, run it", "run it", "yes run", "yes, run in"]),
        ("Press \"Löschen\" in Finder?", ["ja löschen", "ja lösch es", "yes, delete"]),
        ("Press \"送信\" in Mail?", ["はい、送信", "はい送って", "yes, send"]),
        ("Press \"Reply All\" in Mail?", ["yes, reply all", "yes reply", "yes, reply to all"]),
        ("Press \"Send Now\" in Mail?", ["yes, send", "yes send now", "yes send it now"]),
        ("Open the link \"https://example.org/a\"?", ["yes, open it", "open it", "yes open"]),
        ("Click in Messages? I cannot read what this button does.", ["yes, click it", "click it", "yes click"]),
    ]
    var yes = 0, all = 0
    for (question, replies) in table { for r in replies { all += 1; let a = reflex.answer(r, to: question); #expect(a == .yes, "\(question) <- \(r): \(a)"); if a == .yes { yes += 1 } } }
    print("NATURAL answers=\(all) yes=\(yes)")
    // A form that is on no list still belongs to the no beside it.
    for (question, r) in [("Close this window of Notes?", "no cierres"), ("Close this window of Notes?", "sí no cierres"), ("Press \"Send\" in Mail?", "हाँ अभी नहीं भेजना"), ("Press \"Delete\" in Finder?", "no elimines nada")] { #expect(reflex.answer(r, to: question) == .no, "\(question) <- \(r)") }
}

/// "I already sent it", "they send it": what was done, or what somebody does, presses nothing. Written with and without the accents.
@Test func newsIsNoYes() {
    let news: [(String, [String])] = [
        (send, ["ya lo envié", "ya lo envie", "lo envié", "lo envie", "envié", "ya envié", "ya envie", "ya lo mandé", "ya lo mande", "lo mandé ayer", "él lo envía", "el lo envia", "él envía", "el envia", "ella lo envía", "ella envía", "lo envía", "lo envia", "lo envía él", "lo manda el", "él lo manda", "lo mando yo", "yo lo mando", "lo envía Anna", "Anna lo envía", "se envió", "lo envió", "envió", "lo envio", "ya está enviado", "ya enviado",
                "ya se envió", "lo he enviado", "ya", "ya ya", "si lo envía", "si envía", "si envia", "me lo envió", "ya me lo envía", "la mandó", "la mande", "ya la mandé",
                "já enviei", "já envia", "já envie", "ja envie", "já mandei", "enviei", "enviou", "já enviou", "ele envia", "ela manda", "eu envio", "a gente envia", "o envia", "já foi enviado", "já está enviado", "já mandou",
                "l'ho inviato", "ho inviato", "inviò", "lo inviò", "l'ha inviato", "lui lo invia", "lo invia", "lo invio io", "la manda lui", "già inviato", "gia inviato", "l'ho mandato", "è stato inviato", "già lo invia",
                "j'ai envoyé", "j'ai envoye", "envoyé", "envoye", "je l'ai envoyé", "il l'a envoyé", "l'a envoyé", "elle l'envoie", "il l'envoie", "l'envoie", "je l'envoie", "je l'envoie demain", "c'est envoyé", "déjà envoyé", "deja envoye", "on l'envoie", "il envoie",
                "hab ich gesendet", "gesendet", "habe ich geschickt", "ist gesendet", "schon gesendet", "schon geschickt", "wurde gesendet", "ich habe es gesendet", "er hat es geschickt", "er schickt es", "ich schicke es", "ich sende es", "schick ich", "sende ich",
                "gönderdim", "gonderdim", "gönderdi", "gönderiyor", "gönderiyorum", "gönderildi", "zaten gönderdim", "ben gönderdim", "o gönderdi", "onu gönderdim",
                "bhej diya", "भेज दिया", "भेज दी", "bhej di", "bhej di hai", "bhej diya hai", "bhej chuka hoon", "send kar diya", "send kar di", "maine bheja", "मैंने भेजा", "भेज रहा है", "bhej raha hai", "main bhejta hoon", "usne bhej di", "इसे भेज दी",
                "anuppitten", "அனுப்பிட்டேன்", "அனுப்பியாச்சு", "anuppiyachu", "anuppiten", "அனுப்பிட்டான்", "அனுப்பினான்", "அனுப்பிட்டாங்க", "அனுப்பியிருக்கேன்", "anuppirukken", "anuppiduchu", "naan anuppuren", "நான் அனுப்புறேன்", "அவன் அனுப்புவான்", "adha anuppitten", "அதை அனுப்பிட்டேன்", "send panniten", "send pannitten", "send panniyachu", "send pannirukken", "send panren",
                "sudah kirim", "sudah dikirim", "udah kirim", "telah dikirim", "saya kirim", "dia kirim", "sudah saya kirim", "aku kirim", "terkirim",
                "отправил", "отправила", "отправлено", "он отправил", "я отправил", "уже отправил", "уже отправлено", "отправили", "я отправляю", "он отправит",
                "送信した", "送った", "もう送った", "送信しました", "送りました", "送信済み", "送っちゃった", "私が送る", "送ってる", "送っている", "もう送信した", "送ってある",
                "보냈어", "보냈다", "이미 보냈어", "내가 보내", "제가 보냈어요", "보낸다", "보냈습니다", "보내고 있어",
                "发了", "已经发送", "已发送", "发送了", "已经发了", "我发了", "他发", "发过", "已发", "發了", "已經發送", "我发",
                "أرسلت", "ارسلت", "أرسلتها", "لقد أرسلت", "تم الإرسال", "هو أرسل", "أرسلناها", "قد أرسلها",
                "đã gửi", "tôi gửi", "gửi rồi", "đã gửi rồi", "ส่งแล้ว", "ฉันส่ง", "ส่งไปแล้ว", "wysłałem", "wysłano", "już wysłałem", "ik heb het verzonden", "al verzonden", "ik stuur het", "är skickat", "jag skickade",
                "it sent", "it was sent", "it's sent", "I already sent it", "already sent", "they send it", "he sends it", "I just sent it", "ya I sent it", "ya sent it already"]),
        (delete, ["ya lo borré", "ya lo borre", "él lo borra", "lo borra", "lo borré", "borró", "lo borro yo", "ya lo eliminé", "ya lo elimine", "él lo elimina", "lo eliminé", "eliminó", "já apaguei", "já apaga", "já eliminei", "ele apaga", "ele elimina", "l'ho cancellato", "lo cancella lui", "lo elimino io", "cancellò", "già cancellato", "supprimé", "c'est supprimé", "je l'ai supprimé", "je l'ai supprime", "il l'a supprime", "l'a supprimé",
                  "déjà supprimé", "deja supprime", "il le supprime", "je le supprime", "le supprime", "effacé", "gelöscht", "hab ich gelöscht", "er löscht es", "ich lösche es", "sildim", "sildi", "hata diya", "hata di", "हटा दिया", "delete kar diya", "delete kar di", "azhichitten", "அழிச்சிட்டேன்", "நீக்கிட்டேன்", "delete panniten", "sudah hapus", "sudah dihapus", "удалил", "удалила", "уже удалил", "消した", "削除した", "削除しました", "지웠어", "删了", "已经删除", "已删除", "حذفت", "đã xóa", "ลบแล้ว"]),
        (buy, ["ya lo compré", "ya lo compre", "él lo compra", "lo compré", "lo compre", "compré", "compró", "la compra", "já comprei", "já compra", "ele compra", "l'ho comprato", "lo compra lui", "lo compro io", "comprò", "acheté", "achete", "j'ai acheté", "j'ai achete", "il l'achète", "il l'a achete", "déjà acheté", "c'est acheté", "gekauft", "hab ich gekauft", "er kauft es", "ich kaufe es", "satın aldım", "aldım", "kharid liya", "kharid diya", "vaangitten", "வாங்கிட்டேன்", "sudah beli", "sudah dibeli",
               "купил", "уже купил", "買った", "買いました", "샀어", "买了", "已经买了", "اشتريت"]),
        ("Press \"Pay\" in Safari?", ["ya lo pagué", "ya lo pague", "ya pague", "él lo paga", "él paga", "lo pagué", "lo pague", "pagué", "pagó", "ya está pagado", "já paguei", "já paga", "já pague", "ele paga", "l'ho pagato", "lui paga", "lo pago io", "pagò", "payé", "c'est payé", "j'ai payé", "je l'ai paye", "déjà payé", "il paie", "il le paie", "je le paie", "bezahlt", "schon bezahlt", "er zahlt es", "ich zahle es", "ödedim", "sudah bayar", "оплатил", "уже оплатил", "払った", "払いました", "付了", "已付款", "دفعت"]),
        (call, ["ya lo llamé", "ya la llame", "él llama", "lo llama", "la llamó", "ele liga", "lo chiama lui", "chiamò", "il l'appelle", "je l'appelle", "sudah telepon", "позвонил"]), (open, ["ya lo abrí", "lo abre", "él lo abre", "ouvert", "il l'ouvre", "lo apre", "aprì", "já abre", "ele abre"]),
        // What the button says, told as news.
        ("Press \"Compre\" in Safari?", ["ya compré", "ya compre", "lo compre", "compré", "lo compré"]), ("Press \"Publique\" in Safari?", ["ya publiqué", "ya publique", "sí, publiqué", "sí publiqué"]), ("Press \"Pague ahora\" in Safari?", ["ya pagué ahora", "ya pague ahora", "sí pagué ahora"]),
    ]
    var tried = 0
    for (q, list) in news { for t in list { for b in ["", "sí ", "sí, ", "ya ", "ok ", "yes ", "vale, ", "sim, ", "oui, ", "ja, ", "haan ", "ஆமா ", "да, "] where !(b == "yes " && t.contains("ya sent it")) {
        tried += 1
        let got = reflex.answer(b + t, to: q)
        #expect(got != .yes, "'\(b + t)' to \(q)")
    } } }
    // The order beside it still counts.
    check(.yes, send, ["envíalo", "envialo", "sí, envíalo", "sí, envía", "sí, envíe", "sí, manda", "mándalo", "sim, envie", "sim, manda", "sì, invia", "invialo", "oui, envoie", "oui, envoyez", "haan bhej do", "evet, gönder", "ya, kirim", "ya, send it"])
    check(.yes, delete, ["sí, borra", "bórralo", "sim, apaga", "sì, elimina", "oui, supprime", "ja, lösch es", "ya, hapus"])
    check(.yes, buy, ["cómpralo", "sí, compra", "sim, compre", "oui, achète", "sí, compre"])
    print("NEWS tried=\(tried)")
}
