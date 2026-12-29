import Foundation
import HandsCore
import Testing
@testable import HandsRules

// Long after the last task, in sixteen languages: what goes to work at once, and what people say to each other. These sentences were
// written before the lists of words, so they show what the lists are worth.

private let toComputer = """
    capture the screen|flip this image|archive this email|close all the other tabs|make the headline a bit smaller|move this file to the desktop|add a comment here|skip this song|open my downloads|empty the trash|put this paragraph in bold|search for cheap flights to Rome|start a new document|duplicate this slide|turn off bluetooth|sort the table by date|mark this email as unread|sign out of this account|open the last file|merge these two cells|press enter|center the title|play the video from the beginning|reply with thanks|make the background white|split the screen|insert a new row|full screen please|send this file to Priya|show me my calendar for next week
    Öffne den Ordner Dokumente|Mach die Schrift kleiner|Schließ alle Tabs|Lösch die letzte Zeile|Kopier den ganzen Text
    Ouvre un nouvel onglet|Supprime ce fichier|Mets le titre en gras|Fais une capture d'écran|Envoie ce mail
    Abre una pestaña nueva|Copia este texto|Sube el volumen|Guarda el documento|Haz una captura de pantalla
    Abre o arquivo|Aumenta o volume|Apaga esta linha|Fecha esta aba
    Chiudi questa scheda|Fai uno screenshot|Cancella l'ultima riga|Ingrandisci il testo
    Maak een nieuwe map|Sluit dit tabblad|Maak de tekst groter|Verwijder deze regel
    Открой новую вкладку|Удали этот файл|Сделай скриншот|Увеличь громкость
    Bu dosyayı sil|Yeni bir sekme aç|Yazıyı büyüt|Ekran görüntüsü al
    नया टैब खोलो|यह फाइल डिलीट करो|स्क्रीनशॉट लो|वॉल्यूम बढ़ाओ|naya folder banao|ye file delete kar do
    Buka tab baru|Hapus file ini|Perbesar tulisannya|Ambil tangkapan layar
    新しいタブを開いて|このファイルを削除して|スクリーンショットを撮って|音量を上げて
    打开新标签页|删除这个文件|截个屏|把音量调大
    새 탭 열어줘|이 파일 삭제해줘|스크린샷 찍어줘|볼륨 높여줘
    افتح علامة تبويب جديدة|احذف هذا الملف|خذ لقطة شاشة|ارفع الصوت
    புது டேப் திற|இந்த ஃபைலை டெலீட் பண்ணு|ஸ்க்ரீன்ஷாட் எடு|வால்யூமை ஏத்து
    pudhu tab open pannu|screenshot edunga|indha file ah delete pannidu|volume ah koranga
    """
private let toPerson = """
    sign here please|sign the document|read it|read the last page again|take a seat|take the file to your boss|skip the first question|attach the hose to the tap|lock the car|cut the paper in half|merge the two lists we made|show him the picture|open the box on the table|open it, it's for you|turn it off before you leave|move the table a bit to the left|write it down|put the book back|make it sweeter|make the soup hotter|hold this for a second|check the mail when you go out|change the light bulb|copy what I do|call me when the file is ready|play it again, Sam|give it a new title, I told her|the last song was better|this page is empty|he sent me the video
    Mach die Tür zu|Mach das Fenster auf|Gib mir das Salz|Mach die Musik für die Kinder leiser|Lies das bitte vor
    Ferme la porte|Ouvre la fenêtre, il fait chaud|Donne-moi le livre|Mets la table|Fais tes devoirs
    Abre la puerta|Cierra la ventana que hace frío|Pon la mesa|Haz la cama|Dame el papel
    Fecha a porta|Apaga a luz|Abre a janela, está calor|Faz a cama
    Chiudi la porta|Apri la finestra|Fai i compiti|Metti la tavola
    Doe de deur dicht|Maak je huiswerk|Zet de tafel klaar|Doe het licht uit
    Закрой дверь|Сделай уроки|Дай мне книгу|Выключи свет
    Kapıyı kapat|Işığı kapat|Bana su getir|Ödevini yap
    दरवाज़ा बंद करो|पानी लाओ|यह किताब पढ़ो|बत्ती बंद करो|darwaza kholo|khana lagao
    Tutup pintunya|Buka jendela, panas|Ambil air minum|Matikan lampu
    ドアを閉めて|窓を開けて|本を読んで|電気を消して
    把门关上|打开窗户|把灯关了|把书给我
    문 닫아줘|창문 열어줘|불 꺼줘|책 읽어줘
    أغلق الباب|افتح النافذة الجو حار|أطفئ النور|أعطني الكتاب
    ஜன்னலை திற|லைட்டை ஆஃப் பண்ணு|தண்ணி எடு|புத்தகத்தை படி
    kadhava mudu|light ah off pannu|thanni eduthutu vaa|saapadu podu
    """
private func list(_ s: String) -> [String] { s.split(whereSeparator: { $0 == "|" || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) } }
private let reflex = CommandReflex(apps: ["Safari", "Notes", "Mail", "Finder"])
private func goesStraight(_ s: String) -> Bool { reflex.match(s, isFinal: true, map: nil) != .none || reflex.isForComputer(s, isFinal: true) }

@Test func sixteenLanguages() {
    let computer = list(toComputer), person = list(toPerson)
    #expect(computer.count == 99 && person.count == 99)
    let slow = computer.filter { !goesStraight($0) }, leaks = person.filter(goesStraight)
    print("SIXTEEN LANGUAGES: \(slow.count) of 99 judged first: \(slow); \(leaks.count) of 99 sent at once: \(leaks)")
    #expect(slow.count <= 6 && leaks.isEmpty)
}

/// Said to people more often than to a computer.
@Test func aHandSignsAndAPersonReads() {
    for s in ["sign this", "sign it", "sign the document", "sign here", "press harder", "press the button", "read it", "read this", "read the last page", "turn it down", "watch this", "take a seat", "Can I turn on my playlist?"] {
        #expect(!reflex.isForComputer(s, isFinal: true), "\(s)")
    }
    for s in ["sign out", "sign in to the website", "read this email", "take a screenshot", "attach the photo", "press enter", "press Continue", "press down 10 times", "volume up", "next song", "set a timer for ten minutes"] {
        #expect(reflex.isForComputer(s, isFinal: true), "\(s)")
    }
}

/// One word that says no, or one that is about somebody, and it is judged first.
@Test func otherLanguagesNeedEveryWord() {
    for s in ["Lösch die Datei nicht", "ne ferme pas l'onglet", "no borres el archivo", "Schick mir die Datei", "他打开文件夹", "ファイルを削除しないで", "파일 삭제하지 마", "Dosyayı silme", "फाइल डिलीट मत करो", "не удаляй файл", "zum Abendessen mache ich Pasta",
              "Mach die Musik aus", "Öffne die Datei, wenn Oma kommt", "창문 닫아줘", "关窗"] {
        #expect(!reflex.isForComputer(s, isFinal: true), "\(s)")
    }
    for s in ["Öffne den Ordner Rechnungen", "Öffne Safari", "打开Safari", "Safariを開いて", "Ferme cette fenêtre", "Mach es größer", "hazlo más grande", "把字放大", "screenshot lo"] {
        #expect(reflex.isForComputer(s, isFinal: true), "\(s)")
    }
    // Half a sentence: "this window" may be the one in the wall.
    #expect(!reflex.isForComputer("Ferme cette fenêtre", isFinal: false) && reflex.isForComputer("Ferme cet onglet", isFinal: false))
}
