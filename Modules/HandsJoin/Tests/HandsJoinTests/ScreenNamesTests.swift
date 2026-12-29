import Foundation
import HandsCore
@testable import HandsEars
@testable import HandsRules
import Testing
@testable import HandsJoin

private let gate = SafetyGate(ownBundleID: "io.github.handsflight.HandsFlight", privateApps: ["com.example.diary", "medical"])
private let reflex = CommandReflex(apps: ["Notes", "Blender"])

private func made(running: [ScreenNames.App] = [], others: [ScreenNames.App] = []) -> ScreenNames { ScreenNames(gate: gate, reflex: reflex) { (running, others) } }

private func map(_ title: String = "", app: String = "com.example.app", _ elements: [(role: String, label: String)] = []) -> ScreenMap {
    ScreenMap(seq: 1, time: 0, appName: "App", bundleID: app, pid: 1, windowTitle: title, windowFrame: .zero,
              elements: elements.enumerated().map { UIElement(id: $0 + 1, role: $1.role, label: $1.label, value: "Contents", frame: .zero) }, complete: true, ms: 1)
}

extension ScreenNames {
    fileprivate func told(_ map: ScreenMap? = nil) -> [String] {
        if let map { saw(map) }
        waitUntilTold()
        return expected.names
    }
}

@Test func theMostUsefulNamesComeFirst() {
    let names = made(running: [("Figma", "a"), ("1Password", "com.1password.1password"), ("Diary", "com.example.diary")], others: [("Zotero", "b"), ("Medical Notes", "c"), ("Figma", "a")])
    #expect(names.told() == ["Figma", "Zotero"])
    #expect(names.told(map("Garden Plan — Priya Kumar", [("button", "Rasterize"), ("link", "Siobhan"), ("tab", "figma")])) == ["Figma", "Garden Plan", "Priya Kumar", "Rasterize", "Siobhan", "Zotero"])
    let letters = "bcdfghklmnprst".map(String.init)
    let many = letters.flatMap { a in letters.map { b in (role: "button", label: "Bevel \(a)a\(b)a") } }
    #expect(many.count > ExpectedWords.most && names.told(map("", many)).count == ExpectedWords.most)
}

/// Contents of fields, texts, rows and pictures are no names of things to press.
@Test func onlyLabelsOfWhatCanBePressed() {
    let kinds = ["button", "popup", "link", "tab", "menu", "menuitem"]
    #expect(made().told(map("", kinds.map { ($0, "Mateusz") } + ["field", "text", "row", "image", "slider", "checkbox", "other"].map { ($0, "Giulia") })) == ["Mateusz"])
    var secret = map("", [("button", "Mateusz")])
    secret.elements[0].secure = true
    #expect(made().told(secret).isEmpty)
}

@Test func nothingFromWindowsThatAreCutOut() {
    let names = made(running: [("Figma", "a")])
    let labels = [("button", "Mateusz")]
    #expect(names.told(map("Inbox Zero", labels)) == ["Figma", "Inbox Zero", "Mateusz"])
    for hidden in [map("Vault", app: "com.1password.1password", labels), map("Chase Online Banking", labels), map("News (Incognito)", app: "com.google.Chrome", labels),
                   map("Garden", app: "com.example.diary", labels), map("Medical letters", labels)] {
        #expect(names.told(hidden) == ["Figma"], "\(hidden.bundleID)")
        #expect(names.told(map("Garden Plan", labels)).count == 3)
    }
}

@Test func noNumbersAddressesCodesOrLongTexts() {
    for text in ["4 new messages", "priya@example.com", "www.example.com", "https://example.com/a", "example.com", "hx7kQ2", "sk-proj-abc", "ABCDEFGH", "abcd-efgh-ijkl", "aBcDeFgH", "client_secret",
                 "hjkdfg", "$5", "+", "", "Me", "This is a longer line of text", "Donaudampfschifffahrtsgesellschaft"] { #expect(!ScreenNames.isPlain(text), "\(text)") }
    for text in ["Figma", "DaVinci Resolve", "GarageBand", "Conor O'Brien", "Jean-Luc", "Geometry Nodes", "Joaquín", "प्रिया", "பிரியா", "Ольга"] { #expect(made().isName(text), "\(text)") }
}

/// Everything that stops, answers, sends or deletes stays off the list, alone and inside a longer label.
@Test func noCommandIsExpected() {
    let own = [Words.stop, Words.halt, Words.yes, Words.no, Words.pause, Words.resume, Words.sleep, Words.undo, Words.nearStop].flatMap { $0 }
    let labels = """
        Stop,Halt,Wait,Pause,Resume,Cancel,Abort,Yes,No,Yeah,Nope,OK,Okay,Sure,Right,Done,Finish,Next,Continue,Proceed,Confirm,Allow,Accept,Agree,Approve,Send,Reply,Forward,Share,Post,Publish,Submit,\
        Delete,Remove,Erase,Trash,Empty,Reset,Replace,Overwrite,Save,Don't Save,Close,Quit,Log Out,Sign Out,Restart,Shutdown,Lock,Sleep,Pay,Buy,Order,Checkout,Donate,Subscribe,Transfer,Install,Uninstall,Run,Undo,Listen,\
        All,Everyone,Everything,Block,Report,Dismiss,Apply,Commit,Merge,Deploy,Oui,Non,Ja,Nein,Sí,Да,Нет,हाँ,नहीं,ஆமா,வேண்டாம்,はい,いいえ,是的,不是,예,아니요,Tak,Nie,Evet,Hayır,Senden,Löschen,Abbrechen,Bezahlen,Weiter,Fertig,Enviar,Eliminar,Cancelar,\
        Supprimer,Envoyer,Annuler,Arrêter,Acheter,Elimina,Annulla,Ferma,Verwijderen,Удалить,Отправить,Стоп,削除,送信,停止,중지,हटाएं,भेजें,அனுப்பு
        """.split(separator: ",").map(String.init)
    let names = made()
    for word in own + labels + ["Stop Sharing", "Block Priya", "Select All Rows", "Send to Priya", "Delete Ananya", "Quit Figma", "HandsFlight", "Hands Flight Tour"] { #expect(!names.isName(word), "\(word)") }
}

/// These are not heard a second time, so they come as quickly as before.
@Test func whatIsClearDoesNotWaitForNames() {
    let expected = made().expected
    for text in ["Stop.", "Stop it now", "open the mail stop", "HandsFlight, stop", "Scroll down.", "Open Notes."] { #expect(expected.isClear(text), "\(text)") }
    for text in ["Reply to Tio.", "Open the chat with Priya", "Press Bevel"] { #expect(!expected.isClear(text), "\(text)") }
}

@Test func aListIsOnlyMadeForTheRecognitionOfMacOS() {
    var choice = EarsChoice()
    for kind in EarsChoice.Kind.allCases {
        choice.kind = kind
        #expect((ScreenNames.make(for: choice, gate: gate, reflex: reflex) { ([], []) } != nil) == (kind == .builtIn))
    }
}

private final class FakeMap: MapSource, @unchecked Sendable {
    func snapshot(budgetMs: Int) async throws -> ScreenMap { map("Garden Plan", [("button", "Mateusz")]) }
    func refresh(_ id: Int, in map: ScreenMap) async -> UIElement? { map.element(id) }
    func press(_ id: Int, in map: ScreenMap) async -> Bool { id == 1 }
    func focus(_ id: Int, in map: ScreenMap) async -> Bool { id == 2 }
    func setValue(_ id: Int, _ text: String, in map: ScreenMap) async -> Bool { id == 3 && text == "a" }
    func element(at point: CGPoint) async -> UIElement? { UIElement(id: Int(point.x), role: "", label: "", frame: .zero) }
    func front() async -> Front? { Front(appName: "Front", bundleID: "", windowTitle: "") }
}

/// The list comes from what the loop reads anyway, and the loop does not wait for it.
@Test func theMapWorksAsBeforeAndShowsItsLists() async throws {
    let names = made(), seen = SeenMap(FakeMap()) { names.saw($0) }
    let list = try await seen.snapshot(budgetMs: 1)
    #expect(names.told() == ["Garden Plan", "Mateusz"])
    #expect(await seen.refresh(1, in: list)?.label == "Mateusz")
    let answers = (await seen.press(1, in: list), await seen.focus(2, in: list), await seen.setValue(3, "a", in: list), await seen.press(2, in: list))
    #expect(answers == (true, true, true, false))
    #expect(await seen.element(at: CGPoint(x: 7, y: 0))?.id == 7)
    #expect(await seen.front()?.appName == "Front")
}
