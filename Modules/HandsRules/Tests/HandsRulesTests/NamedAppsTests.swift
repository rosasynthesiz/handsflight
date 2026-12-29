import HandsCore
import Testing
@testable import HandsRules

private let reflex = CommandReflex(apps: ["Notes", "Safari", "Mail", "Keynote", "Final Cut Pro", "Notion"])

/// l: comes with a later step, o: the words ask to open it.
private let cases: [(String, String)] = [
    ("copy this and open Notes", "Notes lo"), ("Copy this, then open Notes.", "Notes lo"), ("copy this. Open Notes and paste it", "Notes lo"), ("copy the title and go to Notes", "Notes lo"), ("copy this and switch to the Notes app", "Notes lo"),
    ("copy this and put it into Notes", "Notes l"), ("write hello here and then launch Keynote", "Keynote lo"), ("okay, copy this and open up Final Cut Pro", "Final Cut Pro lo"),
    ("open Notes and write hello", "Notes o"), ("okay and now open Notes", "Notes o"), ("open Notes", "Notes o"), ("open Notes only when I say so", "Notes o"), ("Notes open pannadha", "Notes o"),
    ("write hello in Notes", "Notes"), ("write hello in Notes and open Safari", "Notes, Safari lo"), ("copy this and start a list in Notes", "Notes l"), ("start a list in Notes", "Notes"), ("copy bread and butter in Notes", "Notes l"),
    ("open Safari and copy the title into Notes", "Safari o, Notes l"), ("make it red", ""),
    ("idha copy panni Notes open pannu", "Notes lo"), ("இதை காப்பி பண்ணி Notes ஓபன் பண்ணு", "Notes lo"), ("Notes open panni hello ezhudhu", "Notes o"),
    ("Kopiere das und öffne Notes", "Notes lo"), ("Kopier das, dann Notes öffnen", "Notes lo"), ("Schreib hallo in Notes", "Notes"), ("copia esto y abre Notes", "Notes lo"), ("copie ça et ouvre Notes", "Notes lo"), ("copia questo e apri Notes", "Notes lo"),
    ("copia isso e abra o Notes", "Notes lo"), ("kopieer dit en open Notes", "Notes lo"), ("скопируй это и открой Notes", "Notes lo"), ("skopiuj to i otwórz Notes", "Notes lo"), ("bunu kopyala ve Notes aç", "Notes lo"), ("bunu kopyalayıp Notes aç", "Notes lo"),
    ("انسخ هذا ثم افتح Notes", "Notes lo"), ("isko copy karke Notes kholo", "Notes lo"), ("इसे कॉपी करो और Notes खोलो", "Notes lo"), ("salin ini lalu buka Notes", "Notes lo"), ("chép cái này rồi mở Notes", "Notes lo"),
    ("复制这个然后打开 Notes", "Notes lo"), ("复制这个，打开Notes", "Notes lo"), ("これをコピーして Notes を開いて", "Notes lo"), ("이거 복사하고 Notes 열어줘", "Notes lo"), ("คัดลอกอันนี้แล้วเปิด Notes", "Notes lo"),
    ("打开 Notes 然后写你好", "Notes o"), ("Notes を開いて hello と書いて", "Notes o"),
]

@Test func theAppsOfAWishHaveTheirPlace() {
    var wrong = 0
    for (text, expected) in cases {
        let got = reflex.named(in: text).map { $0.name + ($0.isLater || $0.isOpened ? " " : "") + ($0.isLater ? "l" : "") + ($0.isOpened ? "o" : "") }.joined(separator: ", ")
        #expect(got == expected, "\(text)")
        if got != expected { wrong += 1 }
        #expect(Set(reflex.named(in: text).map(\.name)).isSuperset(of: reflex.apps(in: text)), "\(text)")
    }
    print("PLACES cases=\(cases.count) wrong=\(wrong)")
}
