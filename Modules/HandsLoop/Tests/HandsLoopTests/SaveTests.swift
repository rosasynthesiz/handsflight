import Foundation
import HandsCore
import Testing
@testable import HandsLoop

// Saving is asked for in every language, and a brain that saves out of habit is held back.

private let press = Action.key("cmd+s")

@Test(arguments: [
    "Speichere das Dokument", "bitte abspeichern", "Guarda el archivo", "guárdalo por favor", "Enregistre le document", "sauvegarde ça", "Salva il documento", "salve o arquivo",
    "Sla het document op", "zapisz plik", "Ulož dokument", "сохрани документ", "збережи файл", "αποθήκευσε το αρχείο", "belgeyi kaydet", "spara dokumentet", "lagre filen", "tallenna tiedosto",
    "इसको सुरक्षित करो", "फाइल सेव करो", "इसे सहेजें", "ফাইলটা সেভ করো", "ఫైల్ సేవ్ చేయి", "ഫയൽ സേവ് ചെയ്യൂ", "ಫೈಲ್ ಸೇವ್ ಮಾಡಿ", "idha save pannu", "இதை சேமி", "احفظ الملف", "فایل را ذخیره کن", "שמור את הקובץ",
    "保存这个文件", "把它存檔", "このファイルを保存して", "이 파일 저장해 줘", "บันทึกไฟล์นี้", "lưu tệp này", "simpan dokumen ini",
]) func savingIsAskedForInManyLanguages(_ words: String) async {
    let r = await Rig(FakeBrain([press], [.done("ok")]))
    r.loop.submit(words)
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(words) \(r.now.question?.text ?? "")")
    #expect(r.motor.did.value == [press])
    await r.loop.shutdown()
}

/// "she" stands for words in a language that we do not know. A brain that saves out of habit gets a hint there as well, and nobody has to answer.
@Test func aHabitIsNoQuestionInAnyLanguage() async {
    let r = await Rig(FakeBrain([.type("hallo"), press], [.done("ok")]))
    r.loop.submit("she schreib hallo in die notiz")
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now.question?.text ?? r.now.caption)")
    #expect(r.motor.did.value == [.type("hallo")])
    await r.loop.shutdown()
}

/// A brain that tries again may have understood that the person did ask for it.
@Test(arguments: [true, false]) func unknownWordsAreAskedAboutOnce(_ yes: Bool) async {
    let r = await Rig(FakeBrain([press], [press], [press], [.key("cmd+p"), .done("ok")]))
    r.loop.submit("she hifazi hiki")
    #expect(await r.until { r.now.question?.text == "Save this?" })
    #expect(r.motor.did.value.isEmpty)
    if let q = r.now.question { r.loop.answer(yes, to: q.id) }
    #expect(await r.until { r.idle && r.now.caption == "ok" }, "\(r.now.caption) \(r.now.question?.text ?? "")")
    #expect(r.motor.did.value == (yes ? [press, press] : []) + [.key("cmd+p")] && r.now.problem == nil)
    await r.loop.shutdown()
}

/// In words that we do understand nobody asked for it. One hint is enough for most brains; one that insists may have understood more than we did.
@Test func aHabitIsNoQuestionButInsistingIs() async {
    let a = await Rig(FakeBrain([press], [.key("cmd+p"), .done("ok")]))
    a.loop.submit("make it red")
    #expect(await a.until { a.idle && a.now.caption == "ok" })
    #expect(a.motor.did.value == [.key("cmd+p")])
    let b = await Rig(FakeBrain([press], [press], [.done("ok")]))
    b.loop.submit("write this file to disk")
    #expect(await b.until { b.now.question?.text == "Save this?" })
    if let q = b.now.question { b.loop.answer(true, to: q.id) }
    #expect(await b.until { b.idle && b.now.caption == "ok" })
    #expect(b.motor.did.value == [press])
    await a.loop.shutdown(); await b.loop.shutdown()
}

/// A brain that wants nothing but to save, after a no.
@Test func aNoToSavingEndsInPeace() async {
    let r = await Rig(FakeBrain([press]))
    r.loop.submit("she hifazi hiki")
    #expect(await r.until { r.now.question?.text == "Save this?" })
    if let q = r.now.question { r.loop.answer(false, to: q.id) }
    #expect(await r.until { r.idle && r.now.caption == "Okay, I didn't save it." }, "\(r.now.caption)")
    #expect(r.motor.did.value.isEmpty && r.now.problem == nil)
    await r.loop.shutdown()
}
