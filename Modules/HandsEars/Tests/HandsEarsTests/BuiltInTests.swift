#if canImport(Speech)
import Foundation
import HandsCore
import Speech
import Testing
@testable import HandsEars

/// Pretends to be macOS. An answer names how many tenths of a second it was given.
private final class FakeSpeech: BuiltInSpeech, @unchecked Sendable {
    var supported: [BuiltInRecognizer: [String]] = [.speech: ["en-GB", "en-IN", "fr-FR"], .dictation: ["en-IN", "fr-FR", "hi-IN"]]
    var installed: [BuiltInRecognizer: [String]] = [.speech: ["en-GB", "en-IN"], .dictation: ["en-IN", "fr-FR"]]
    var delay = 0.0
    /// From now on no question is answered, also not when it is cancelled.
    let isStuck = Locked(false)
    /// How far a download comes, and the seconds between its steps.
    var steps = [0.5], stepTime = 0.0
    private let lock = NSLock()
    private var heard: [Int] = [], downloads: [BuiltInChoice] = []
    var given: [Int] { lock.withLock { heard } }
    var downloaded: [BuiltInChoice] { lock.withLock { downloads } }

    func supported(by recognizer: BuiltInRecognizer) async -> [String] { supported[recognizer]! }
    func installed(for recognizer: BuiltInRecognizer) async -> [String] {
        await stuck()
        return lock.withLock { installed[recognizer]! }
    }
    private func stuck() async {
        while isStuck.withLock({ $0 }) { await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 0.01) { c.resume() } } }
    }
    func closest(to language: String, for recognizer: BuiltInRecognizer) async -> String? {
        // As the real one does: Hindi is named although the newer recognition does not list it.
        if language == "hi" { return "hi-IN" }
        return supported[recognizer]!.first { $0 == language } ?? supported[recognizer]!.last { $0.prefix(2) == language.prefix(2) }
    }
    func install(_ choice: BuiltInChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        for step in steps {
            if stepTime > 0 { try await Task.sleep(for: .seconds(stepTime)) }
            progress(step)
        }
        lock.withLock {
            downloads.append(choice)
            installed[choice.recognizer]!.append(choice.language)
        }
    }
    func words(in audio: [Float], _ choice: BuiltInChoice) async throws -> String {
        lock.withLock { heard.append(audio.count) }
        await stuck()
        // Does not care about being cancelled.
        if delay > 0 { await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + delay) { c.resume() } } }
        return says.withLock { $0 } ?? "\(audio.count / 1600)"
    }

    /// What it hears instead of a number, and what it hears with names in mind. Nil fails.
    let says = Locked<String?>(nil), saysWithNames = Locked<String?>(nil)
    /// The lists it was given, how often one was used, and the seconds that getting ready and hearing take.
    let lists = Locked<[[String]]>([]), used = Locked(0), readyTime = Locked(0.0), nameTime = Locked(0.0)
    struct Refused: Error {}
    func ready(for names: [String], _ choice: BuiltInChoice) async throws -> NameHearing {
        #expect(choice.recognizer == .dictation)
        lists.withLock { $0.append(names) }
        try await Task.sleep(for: .seconds(readyTime.withLock { $0 }))
        return { [self] _ in
            used.withLock { $0 += 1 }
            let seconds = nameTime.withLock { $0 }
            await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { c.resume() } }
            guard let words = saysWithNames.withLock({ $0 }) else { throw Refused() }
            return words
        }
    }
}

private final class Numbers: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Double] = []
    var all: [Double] { lock.withLock { list } }
    func add(_ n: Double) { lock.withLock { list.append(n) } }
}

@Suite struct BuiltInTests {
    private let speech = FakeSpeech()

    @Test func choosesWhatIsReadyAndThenTheNewerRecognition() async {
        #expect(await speech.choice(for: "en-IN") == BuiltInChoice(language: "en-IN", recognizer: .speech, isReady: true))
        #expect(await speech.choice(for: "fr-FR") == BuiltInChoice(language: "fr-FR", recognizer: .dictation, isReady: true))
        #expect(await speech.choice(for: "hi") == BuiltInChoice(language: "hi-IN", recognizer: .dictation, isReady: false))
        #expect(await speech.choice(for: "ta-IN") == nil)
        speech.installed[.dictation] = []
        #expect(await speech.choice(for: "fr") == BuiltInChoice(language: "fr-FR", recognizer: .speech, isReady: false))
    }

    @Test func listsTheOwnLanguagesFirstAndNoneTwice() async {
        let list = await speech.languages(own: ["fr-CA", "ta-IN", "en-IN"])
        #expect(list.map(\.id) == ["fr-FR", "en-IN", "en-GB", "hi-IN"])
        #expect(list.map(\.isReady) == [true, true, true, false])
        #expect(list[1].name.contains("(") && list[1].name != "en-IN")
    }

    @Test func aMissingLanguageSaysWhatToDo() async {
        for (language, words) in [("hi", "Open Setup and download it"), ("ta-IN", "choose another language or another way to listen")] {
            let error = await #expect(throws: EarsError.self) { try await BuiltInTranscriber(language: language, speech: speech).start() }
            #expect(error?.description.contains(words) == true)
            #expect(error?.mayPass == false)
        }
        #expect(speech.given.isEmpty)
    }

    @Test func prepareDownloadsOnlyWhatIsMissing() async throws {
        let progress = Numbers()
        try await speech.prepare("en-IN") { progress.add($0) }
        #expect(speech.downloaded.isEmpty && progress.all == [1])
        try await speech.prepare("hi") { progress.add($0) }
        #expect(speech.downloaded == [BuiltInChoice(language: "hi-IN", recognizer: .dictation, isReady: false)])
        #expect(progress.all == [1, 0.5, 1])
        try await BuiltInTranscriber(language: "hi", speech: speech).start()
        await #expect(throws: EarsError.self) { try await speech.prepare("ta-IN") { _ in } }
    }

    /// Slow is fine. Standing still is not.
    @Test func aDownloadMayTakeLongAsLongAsItMoves() async throws {
        let progress = Numbers()
        speech.steps = (1...10).map { Double($0) / 10 }
        speech.stepTime = 0.1
        try await speech.prepare("hi", pause: 0.7) { progress.add($0) }
        #expect(speech.downloaded.count == 1 && progress.all.count == 11)
        speech.installed[.dictation] = []
        speech.steps = [0.4] + Array(repeating: 0.4, count: 200)
        let error = await #expect(throws: EarsError.self) { try await speech.prepare("hi", pause: 0.3) { _ in } }
        #expect(error?.description.contains("does not move") == true && error?.description.contains("try again") == true)
        #expect(speech.downloaded.count == 1)
    }

    /// macOS can stop answering without an error.
    @Test func aRecognitionThatNeverAnswersIsGivenUp() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech, loadTime: 0.3, answerTime: 0.1)
        func isTold(_ work: @escaping @Sendable () async throws -> Void) async {
            let told = Locked<EarsError?>(nil)
            let task = Task { do { try await work() } catch let error as EarsError { told.withLock { $0 = error } } }
            defer { task.cancel() }
            #expect(await until { told.withLock { $0 } != nil })
            let error = told.withLock { $0 }
            #expect(error?.description.contains("took too long") == true && error?.description.contains("Setup") == true && error?.mayPass == false)
        }
        speech.isStuck.withLock { $0 = true }
        await isTold { try await ears.start() }
        #expect(await speech.languages(own: ["en-IN"], atMost: 0.1).isEmpty)
        speech.isStuck.withLock { $0 = false }
        try await ears.start()
        #expect(try await ears.transcribe([Float](repeating: 0, count: 16_000), segment: 1, isLast: false) == "10")
        speech.isStuck.withLock { $0 = true }
        await isTold { _ = try await ears.transcribe([0, 0], segment: 2, isLast: true) }
        await isTold { try await ears.start() }
        speech.isStuck.withLock { $0 = false }
    }

    @Test func thePersonIsToldThatMacOSDoesNotAnswer() async throws {
        let feed = FakeFeed(), log = Collected()
        let ears = LocalEars(feed: feed, transcriber: BuiltInTranscriber(language: "en-IN", speech: speech, answerTime: 0.3), finder: { LoudFinder(level: 0.1) },
                             timing: EarsTiming(endSilence: 0.45, unfinishedSilence: 0.9))
        let stream = ears.events()
        Task { for await e in stream { await log.add(e) } }
        try await ears.start()
        speech.isStuck.withLock { $0 = true }
        await feed.push(silence(0.5) + tone(1) + silence(0.8))
        #expect(await until { failures(await log.events) == 1 })
        #expect(await log.events.last == .failed("The speech recognition of macOS took too long. Try again, or choose another way to listen in Setup."))
        #expect(feed.stopped)
        speech.isStuck.withLock { $0 = false }
    }

    @Test func everyAnswerCoversAllOfTheSound() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech)
        try await ears.start()
        #expect(try await ears.transcribe([Float](repeating: 0, count: 16_000), segment: 1, isLast: false) == "10")
        #expect(try await ears.transcribe([Float](repeating: 0, count: 32_000), segment: 1, isLast: false) == "20")
    }

    /// The ears ask once more at the end of a sentence, often without new sound.
    @Test func theSameSoundIsNotHeardTwice() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech)
        try await ears.start()
        let audio = [Float](repeating: 0.1, count: 16_000)
        for isLast in [false, true] { #expect(try await ears.transcribe(audio, segment: 1, isLast: isLast) == "10") }
        #expect(speech.given.count == 2)   // one of them at the start
        _ = try await ears.transcribe(audio, segment: 2, isLast: true)
        ears.stop()
        _ = try await ears.transcribe(audio, segment: 2, isLast: true)
        #expect(speech.given.count == 4)
    }

    @Test func longSoundIsHeardInPiecesAndOnlyTheNewPartAgain() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech)
        try await ears.start()
        // 12 s with a pause at 6 s.
        var audio = (0..<12 * 16_000).map { Float($0 % 3) * 0.1 }
        for i in 95_000..<99_000 { audio[i] = 0 }
        let words = try await ears.transcribe(audio, segment: 1, isLast: false)
        let pieces = words.split(separator: " ").compactMap { Int($0) }
        #expect(pieces.count == 2 && (59...62).contains(pieces[0]) && (118...120).contains(pieces.reduce(0, +)))
        let before = speech.given.count
        _ = try await ears.transcribe(audio + audio[..<1600], segment: 1, isLast: true)
        #expect(speech.given.count == before + 1 && speech.given.last! < 100_000)
        #expect(speech.given.allSatisfy { $0 <= BuiltInTranscriber.longest })
        // The ears cut a long sentence themselves, sometimes before the part that is kept.
        #expect(try await ears.transcribe(Array(audio[..<64_000]), segment: 1, isLast: true) == "40")
        #expect(try await ears.transcribe(Array(audio[..<16_000]), segment: 2, isLast: true) == "10")
    }

    @Test func cancelAndStopLetGoAtOnce() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech)
        try await ears.start()
        speech.delay = 0.5
        for stop in [true, false] {
            let ms = await quickest(under: 20 * slower) {
                let task = Task { try await ears.transcribe([0, 0], segment: 1, isLast: true) }
                try? await Task.sleep(for: .milliseconds(30))
                let began = Mono.now
                if stop { ears.stop() } else { task.cancel() }
                await #expect(throws: CancellationError.self) { try await task.value }
                return Mono.ms(since: began)
            }
            #expect(ms < 20 * slower)
        }
    }
}

private let commands: Set<String> = ["stop", "send", "delete", "yes", "no", "handsflight"]
private func list(_ names: [String]) -> ExpectedWords {
    let made = ExpectedWords(isCommand: { $0.lowercased().split { !$0.isLetter }.contains { commands.contains(String($0)) } }, isClear: { $0 == "Scroll down." })
    made.set(names)
    return made
}

@Suite struct ExpectedWordsTests {
    private let speech = FakeSpeech(), audio = [Float](repeating: 0.1, count: 16_000)

    @Test func onlyANameTakesTheOldPlace() {
        let names = list(["Thibault", "Priya Kumar", "Joaquín", "Figma"])
        for (heard, again, result) in [("Reply to Tio.", "reply to Thibault", "Reply to Thibault."), ("Open the chat with pre a coomer, please.", "Open the chat with Priya Kumar please", "Open the chat with Priya Kumar, please."),
                                       ("Call wakin now", "call Joaquin now", "Call Joaquín now"), ("Reply to Thibault.", "Reply to Thibault", "Reply to Thibault.")] {
            #expect(names.named(again, in: heard) == result)
        }
        // Another word differs as well, the name is not on the list, there is nothing around it, or too much would go.
        for (heard, again) in [("Reply to Tio.", "Replied to Thibault"), ("Reply to Tio.", "Reply to Tim"), ("Tio.", "Thibault"), ("Go to a very long way round now", "Go to Figma now"), ("Reply to Tio.", ""),
                               ("Reply to Figma.", "Reply to Thibault"), ("Click on Joaquin.", "Click Joaquín"), ("Click on Priya Kumar now", "Click Figma now")] { #expect(names.named(again, in: heard) == heard) }
        #expect(list(["", " "]).named("Reply to Thibault", in: "Reply to Tio.") == "Reply to Tio.")
        #expect(list([]).named("Reply to Thibault", in: "Reply to Tio.") == "Reply to Tio.")
    }

    /// Whatever stands on the screen, a command is neither lost nor made by it.
    @Test func aCommandStaysWhereItIsAndNoneIsAdded() {
        let names = list(["Shop", "Zend", "Celete", "Jess", "Noah", "Figma"])
        func said(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter }.map(String.init).filter(commands.contains) }
        for heard in ["Please stop", "Stop, HandsFlight.", "Please send it", "Now delete it", "I say yes", "Well no", "Stop it now", "Hey HandsFlight, wait"] {
            let words = heard.split(separator: " ").map(String.init)
            for i in words.indices {
                for name in names.names {
                    var again = words
                    again[i] = name
                    #expect(said(names.named(again.joined(separator: " "), in: heard)) == said(heard), "\(heard) / \(name)")
                }
            }
        }
        // Heard only the second time.
        #expect(names.named("Please stop Figma", in: "Please top figs") == "Please top figs")
    }

    @Test func onlyAFinishedSentenceIsHeardAgain() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: list(["Thibault"]), nameTime: 20)
        try await ears.start()
        speech.saysWithNames.withLock { $0 = "Reply to Thibault" }
        speech.says.withLock { $0 = "Reply to Tio." }
        #expect(try await ears.transcribe(audio, segment: 1, isLast: false) == "Reply to Tio.")
        #expect(speech.used.withLock { $0 } == 0)
        // Also when the ears ask again without new sound.
        #expect(try await ears.transcribe(audio, segment: 1, isLast: true) == "Reply to Thibault.")
        // What is understood already, and one word alone: "stop" and "yes" never wait for this.
        for (i, plain) in ["Scroll down.", "Stop.", "Yes.", ""].enumerated() {
            speech.says.withLock { $0 = plain }
            #expect(try await ears.transcribe(audio, segment: i + 2, isLast: true) == plain)
        }
        #expect(speech.used.withLock { $0 } == 1)
    }

    /// Without new names nothing is made ready again, however often the ears ask.
    @Test func theListIsOnlyGivenWhenItIsNewOrUsedUp() async throws {
        let names = list(["Thibault"]), ears = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: names, nameTime: 20)
        try await ears.start()
        speech.says.withLock { $0 = "Reply to Tio." }
        speech.saysWithNames.withLock { $0 = "Reply to Thibault" }
        func ask(_ segment: Int, _ isLast: Bool = false) async throws { _ = try await ears.transcribe(audio, segment: segment, isLast: isLast) }
        for i in 1...5 { names.set(["Thibault"]); try await ask(i) }
        #expect(await until { speech.lists.withLock { $0 } == [["Thibault"]] })
        names.set(["Figma"])
        try await ask(6)
        #expect(await until { speech.lists.withLock { $0 } == [["Thibault"], ["Figma"]] })
        try await ask(6, true)
        try await ask(7)
        #expect(await until { speech.lists.withLock { $0.count } == 3 })
        names.set([])
        try await ask(8)
        try await ask(8, true)
        #expect(speech.lists.withLock { $0.count } == 3 && speech.used.withLock { $0 } == 1)
        names.set((0..<500).map { "Name \($0)" })
        #expect(names.names.count == ExpectedWords.most && names.names.first == "Name 0")
    }

    /// The microphone does not wait for the list, and a sentence is never lost by it.
    @Test func namesInTroubleLeaveTheWordsAlone() async throws {
        let hasty = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: list(["Thibault"]), nameTime: 0.2)
        speech.readyTime.withLock { $0 = 60 }
        let began = Mono.now
        try await hasty.start()
        speech.says.withLock { $0 = "Reply to Tio." }
        speech.saysWithNames.withLock { $0 = "Reply to Thibault" }
        // Not ready in time.
        #expect(try await hasty.transcribe(audio, segment: 1, isLast: true) == "Reply to Tio.")
        #expect(Mono.ms(since: began) < 20_000 * slower)
        speech.readyTime.withLock { $0 = 0 }
        // Too slow, an error of macOS, and no second recognition on this Mac.
        speech.nameTime.withLock { $0 = 2 }
        #expect(try await hasty.transcribe(audio, segment: 2, isLast: true) == "Reply to Tio.")
        speech.nameTime.withLock { $0 = 0 }
        speech.saysWithNames.withLock { $0 = nil }
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: list(["Thibault"]), nameTime: 20)
        try await ears.start()
        #expect(try await ears.transcribe(audio, segment: 3, isLast: true) == "Reply to Tio.")
        speech.saysWithNames.withLock { $0 = "Reply to Thibault" }
        let alone = FakeSpeech()
        alone.installed[.dictation] = ["fr-FR"]
        alone.says.withLock { $0 = "Reply to Tio." }
        let others = BuiltInTranscriber(language: "en-IN", speech: alone, expecting: list(["Thibault"]))
        try await others.start()
        #expect(try await others.transcribe(audio, segment: 1, isLast: true) == "Reply to Tio.")
        #expect(alone.lists.withLock { $0.isEmpty } && alone.downloaded.isEmpty)
        #expect(try await ears.transcribe(audio, segment: 4, isLast: true) == "Reply to Thibault.")
    }

    @Test func cancelAndStopLetGoAtOnceHereToo() async throws {
        let ears = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: list(["Thibault"]), nameTime: 20)
        try await ears.start()
        speech.says.withLock { $0 = "Reply to Tio." }
        speech.nameTime.withLock { $0 = 0.5 }
        for stop in [true, false] {
            let ms = await quickest(under: 20 * slower) {
                let before = speech.used.withLock { $0 }
                let task = Task { try await ears.transcribe(audio, segment: 1, isLast: true) }
                #expect(await until { speech.used.withLock { $0 } > before })
                let began = Mono.now
                if stop { ears.stop() } else { task.cancel() }
                await #expect(throws: CancellationError.self) { try await task.value }
                return Mono.ms(since: began)
            }
            #expect(ms < 20 * slower)
        }
    }

    @Test func namesAreHeardInTheNearestLanguageOnThisMac() async {
        #expect(await speech.nameChoice(for: "en-IN")?.language == "en-IN")
        #expect(await speech.nameChoice(for: "en-GB")?.language == "en-IN")
        #expect(await speech.nameChoice(for: "hi-IN") == nil)
    }

    /// Names from the screen reach neither a server nor a program, not even one of the person's own, and never the log.
    @Test func nobodyElseGetsTheNames() async throws {
        let names = list(["Zanzibarquux"]), secret = Data("Zanzibarquux".utf8)
        let server = ServiceServer { _, _ in .init() }
        let service = EarsEngine.service(EarsService(base: server.url, model: "m")).transcriber(expecting: names)
        try await service.start()
        for isLast in [false, true] { _ = try await service.transcribe(audio, segment: 1, isLast: isLast) }
        #expect(!server.requests.isEmpty)
        for request in server.requests {
            #expect(request.field("prompt") == nil && request.body.range(of: secret) == nil && !"\(request.path) \(request.headers)".contains("Zanzibarquux"))
        }

        let folder = FileManager.default.temporaryDirectory.appending(path: "ears-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appending(path: "ears.sh"), got = folder.appending(path: "got")
        // Writes down its arguments, its environment and all that it is sent.
        try Data("#!/bin/sh\n(echo \"$@\"; env) > '\(got.path)'\necho '{\"type\":\"ready\"}'\nexec tee -a '\(got.path)'\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        let own = EarsEngine.program(program).transcriber(expecting: names)
        try await own.start()
        let question = Task { try await own.transcribe(audio, segment: 1, isLast: true) }
        #expect(await until { ((try? Data(contentsOf: got))?.count ?? 0) > 32_000 })
        question.cancel()
        own.stop()
        #expect(try Data(contentsOf: got).range(of: secret) == nil)

        let ears = BuiltInTranscriber(language: "en-IN", speech: speech, expecting: names, nameTime: 20)
        try await ears.start()
        speech.says.withLock { $0 = "Reply to Tio." }
        speech.saysWithNames.withLock { $0 = "Reply to Zanzibarquux" }
        #expect(try await ears.transcribe(audio, segment: 1, isLast: true) == "Reply to Zanzibarquux.")
        #expect(!Trace.shared.all().contains { "\($0)".contains("Zanzibarquux") })
    }
}

/// The real recognition, with a voice written to a file. Nothing is played, downloaded or asked. Skipped where English is not installed.
/// One after the other, as in the app: macOS sometimes lets one of two recognitions at the same time wait for ever.
@Suite(.serialized, .enabled { await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == "en-US" } })
struct BuiltInRealTests {
    private func voice(_ words: String) throws -> [Float] {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", file.path, "--data-format=LEI16@16000", words]
        try say.run()
        say.waitUntilExit()
        return try FileFeed.read(file)
    }

    /// Fails when macOS stops using the names, or starts to use them where it did not.
    @Test(.enabled { await DictationTranscriber.installedLocales.contains { $0.identifier(.bcp47) == "en-US" } })
    func hearsANameOfTheList() async throws {
        let audio = try voice("Reply to Thibault"), names = list(["Figma", "Thibault", "Priya Kumar"])
        let ears = EarsEngine.builtIn(language: "en-US").transcriber(expecting: names)
        try await ears.start()
        let plain = try await ears.transcribe(audio, segment: 1, isLast: false)
        #expect(plain.hasPrefix("Reply to") && !plain.contains("Thibault"))
        #expect(await until { (try? await ears.transcribe(audio, segment: 1, isLast: true))?.contains("Thibault") == true })
        ears.stop()
    }

    @Test func hearsAVoice() async throws {
        let audio = try voice("Open the downloads folder")
        let ears = EarsEngine.builtIn(language: "en-US").transcriber()
        try await ears.start()
        let first = try await ears.transcribe(Array(audio[..<(audio.count / 2)]), segment: 1, isLast: false)
        #expect(first.lowercased().hasPrefix("open"))
        let all = try await ears.transcribe(audio, segment: 1, isLast: true)
        #expect(all.lowercased().contains("downloads folder"))
        let ms = await quickest(under: 20 * slower) {
            let task = Task { try await ears.transcribe(audio, segment: 2, isLast: true) }
            try? await Task.sleep(for: .milliseconds(15))
            let began = Mono.now
            task.cancel()
            _ = await task.result
            return Mono.ms(since: began)
        }
        #expect(ms < 20 * slower)
        #expect(try await ears.transcribe(audio, segment: 3, isLast: true) == all)
        ears.stop()
        try await EarsEngine.builtIn(language: "en-US").test()
    }

    @Test func listsRealLanguages() async {
        let list = await EarsEngine.builtInLanguages()
        #expect(list.count > 40 && Set(list.map(\.id)).count == list.count && Set(list.map(\.name)).count == list.count)
        #expect(list.contains { $0.id == "en-US" && $0.isReady })
    }
}
#endif
