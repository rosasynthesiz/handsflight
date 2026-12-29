import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import HandsCore

@Suite struct JobTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hands-jobs-\(UUID().uuidString)")
    private var file: URL { folder.appendingPathComponent("jobs.json") }
    private func job(_ words: String, _ steps: [JobStep] = [JobStep(.open, in: "app.notes", text: "Notes", signs: [.front])]) -> Job {
        Job(words: words, appName: "Notes", bundleID: "app.notes", steps: steps)
    }

    @Test func aStoreKeepsEverythingInItsFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let mark = ScreenMark(UIElement(id: 1, role: "text", label: "Saved", frame: .zero))
        var full = JobStep(.fill, in: "app.notes", text: "Meena", control: JobControl(role: "field", label: "Name", isAlone: false, around: [7], x: 0.5, y: 0.25), signs: [.written])
        full.isIntoEmpty = true
        let signs: [JobSign] = [.front, .written, .came(mark), .gone(mark), .counted(mark), .turned(mark, 5), .focus(mark), .window, .emptied, .anything]
        let one = job("Write a note", [full, JobStep(.key, in: "app.notes", text: "cmd+s", signs: signs)])
        let store = JobFile(file: file)
        #expect(store.all().isEmpty)
        try store.add(one)
        try store.add(job("save it"))
        #expect(store.all().map(\.words) == ["save it", "Write a note"])
        #expect(try JSONDecoder().decode([Job].self, from: Data(contentsOf: file)).last == one)
        // Another store for the same file knows it too.
        #expect(JobFile(file: file).job(for: "write A NOTE!") == one)
        try store.remove(one.id)
        #expect(JobFile(file: file).all().map(\.words) == ["save it"])
        try store.removeAll()
        #expect(store.all().isEmpty && !FileManager.default.fileExists(atPath: file.path))
        #if !os(Windows)
        try store.add(one)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["jobs.json"])
        #endif
    }

    @Test func theSameWordsTakeTheOldPlace() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JobFile(file: file), new = job("HandsFlight, save   it")
        try store.add(job("Save it.")); try store.add(new)
        #expect(store.all() == [new])
        #expect(store.job(for: "Save it") == new && store.job(for: "save it now") == nil && store.job(for: "!") == nil)
        #expect(Job.key("Set the size to 3.5.") == "set the size to 3.5" && Job.key("set it to 12, please") == "set it to 12 please")
        for (a, b) in [("3.5", "35"), ("-5", "5"), ("12.50", "1250"), ("5%", "5"), ("C#", "C"), ("a.b", "ab"), ("$5", "5"), (".5", "5"), ("5 + 3", "5 - 3"), ("A-", "A"), ("5€", "5£")] { #expect(Job.key("write " + a) != Job.key("write " + b), "\(a), \(b)") }
        #expect(Job.key("“Budget”, don’t (now)?") == Job.key("budget don't now"))
        #expect(Job.key("படம் சேமி!") == "படம் சேமி")
    }

    @Test func noMoreThanAHundred() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JobFile(file: file)
        for i in 0..<JobFile.most { try store.add(job("task \(i)")) }
        #expect(throws: JobTrouble.full) { try store.add(job("one more")) }
        try store.add(job("task 5"))
        #expect(store.all().count == 100)
        #expect(JobTrouble.full.localizedDescription == "I know 100 tasks already. Remove one first.")
    }

    @Test func aBrokenFileIsKeptAside() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let broken = Data("[{\"id\":".utf8), store = JobFile(file: file)
        try broken.write(to: file)
        #expect(store.all().isEmpty)
        #expect(try Data(contentsOf: file.appendingPathExtension("unreadable")) == broken)
        try store.add(job("save it"))
        #expect(JobFile(file: file).all().count == 1)
        // To remove all means the words in that one too.
        try store.removeAll()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    #if !os(Windows)
    @Test func aFileThatCannotBeReadIsNotReplaced() throws {
        let store = JobFile(file: file), one = job("save it")
        try store.add(one)
        try FileManager.default.setAttributes([.posixPermissions: 0o000, .modificationDate: Date(timeIntervalSince1970: 5)], ofItemAtPath: file.path)
        #expect(store.all().isEmpty)
        #expect(throws: JobTrouble.unwritable) { try store.add(job("open it")) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(store.all() == [one])
        // Nor can anything be kept where nothing can be written.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        #expect(throws: JobTrouble.unwritable) { try store.add(job("open it")) }
        #expect(store.all() == [one])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try FileManager.default.removeItem(at: folder)
        #expect(store.all().isEmpty, "gone is gone, whatever we still knew")
    }
    #endif

    @Test func twoBadRunsInARowSwitchItOff() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let day = Date(timeIntervalSince1970: 1_800_000_000), store = JobFile(file: file, now: { day }), one = job("save it")
        try store.add(one)
        store.ran(one.id, well: false); store.ran(one.id, well: true); store.ran(one.id, well: false)
        #expect(store.job(for: "save it")?.runs == 3 && store.all()[0].lastRun == day)
        store.ran(one.id, well: false)
        #expect(store.job(for: "save it") == nil && store.all().map(\.isOff) == [true], "it stays in the list")
        try store.add(job("save it"))
        #expect(store.job(for: "save it") != nil)
    }

    @Test func wordsThatCanBecomeOnesOfATaskAreKnown() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JobFile(file: file), one = job("Set the font to Menlo")
        try store.add(one)
        #expect(store.begins(with: "set the") && store.begins(with: "Set the font to Menlo."))
        #expect(!store.begins(with: "") && !store.begins(with: "set the fo") && !store.begins(with: "set the font to Menlo now"))
        store.ran(one.id, well: false); store.ran(one.id, well: false)
        #expect(!store.begins(with: "set the"), "it is off")
    }

    @Test func aMarkKnowsAThingByItsNameWithoutItsNumbers() {
        func mark(_ label: String, _ role: String = "text") -> ScreenMark { ScreenMark(UIElement(id: 1, role: role, label: label, frame: .zero)) }
        #expect(mark("Inbox 3") == mark("Inbox 4") && mark("Inbox 3") != mark("Inbox 33") && mark("Inbox") != mark("Inbox", "row"))
        // The file is read by the next version too, so the numbers must stay as they are.
        #expect(ScreenMark.number("Send") == 0xF28E_14CF)
    }
}
