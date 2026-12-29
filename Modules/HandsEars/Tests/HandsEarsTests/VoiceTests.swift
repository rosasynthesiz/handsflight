import Foundation
import HandsCore
import HandsPretendVoice
import Testing
@testable import HandsEars

/// A real room: other voices, noise, quiet people. The clock is the sound itself.
@Suite struct VoiceRoomTests {
    @Test(arguments: [12, 20, 30] as [Float]) func aTelevisionDoesNotKeepTheSentenceOpen(quieter: Float) async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(mix(Sound.silence(4) + Sound.voice(3) + Sound.silence(12), Sound.television(19, level: -28 - quieter)))
        #expect(ears.finals.count == 1)
        #expect(ears.finals.allSatisfy { (7.0...8.1).contains($0.at) }, "\(ears.finals.map(\.at))")
        #expect(ears.starts.contains { abs($0 - 4) < 0.3 }, "\(ears.starts)")
    }

    @Test(arguments: [12, 20, 30] as [Float]) func aTelevisionThatComesOnWhileThePersonSpeaks(quieter: Float) async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(mix(Sound.silence(1) + Sound.voice(3) + Sound.silence(12), Sound.silence(2) + Sound.television(14, level: -28 - quieter)))
        #expect(ears.finals.count == 1 && ears.finals.allSatisfy { (4.0...5.1).contains($0.at) }, "\(ears.finals.map(\.at))")
    }

    @Test func aQuietPersonIsHeard() async {
        let ears = VirtualEars(ScriptedModel())
        var sound = Sound.silence(1)
        for level in [-50, -28, -45, -50] as [Float] { sound += Sound.voice(1.5, level: level) + Sound.silence(6) }
        await ears.hear(sound)
        #expect(ears.finals.count == 4)
    }

    /// Slowly or at once further away, until the TV is only a little quieter.
    @Test(arguments: [[-26, -30, -34, -36, -38, -40, -40], [-28, -28, -28, -39, -39, -39, -39]] as [[Float]])
    func aPersonWhoMovesAwayIsStillHeard(levels: [Float]) async {
        let ears = VirtualEars(ScriptedModel(isLive: false))
        var sound = Sound.silence(3), ends: [Double] = []
        for (i, level) in levels.enumerated() {
            sound += Sound.voice(i % 2 == 0 ? 2 : 0.6, level: level, from: Double(i) * 2)
            ends.append(Double(sound.count) / 16_000)
            sound += Sound.silence(3)
        }
        await ears.hear(mix(sound, (0..<8).flatMap { Sound.television(1.7, level: -49, from: Double($0) * 2) + Sound.silence(0.5) }))
        for end in ends { #expect(ears.finals.contains { abs($0.heard.speechEnd - end) < 0.6 }, "\(end) of \(ears.finals.map(\.heard.speechEnd))") }
    }

    /// The words of a TV after a request must not become the next request only because they came soon.
    @Test func whatIsMuchQuieterThanTheRequestsIsFaint() async {
        let ears = VirtualEars(ScriptedModel()), pause = Sound.silence(1.5)
        for (i, level) in ([-28, -25, -31, -28] as [Float]).enumerated() { await ears.hear(pause + Sound.voice(1.5, level: level, from: Double(i) * 3)) }
        await ears.hear(pause)
        #expect(ears.finals.map(\.heard.isFaint) == [false, false, false, false])
        for i in 0..<3 { await ears.hear(Sound.television(2, level: -39, from: Double(i) * 3) + pause) }
        #expect(ears.finals.count > 4 && ears.finals.dropFirst(4).allSatisfy(\.heard.isFaint))
        #expect(ears.log.contains { if case .partial(let h) = $0.event { h.isFaint } else { false } })
        await ears.hear(Sound.voice(1.5, level: -29, from: 12) + pause)
        #expect(ears.finals.last?.heard.isFaint == false)
    }

    @Test func oneLoudCallDoesNotMakeTheRestQuiet() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(Sound.silence(1) + Sound.voice(2, level: -32) + Sound.silence(3) + Sound.voice(0.7, level: -10) + Sound.silence(3)
            + Sound.voice(10, level: -32) + Sound.silence(2))
        #expect(ears.finals.count == 3)
    }

    @Test func peopleInTheBackgroundDoNotGoOnMakingRequests() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(Sound.silence(1) + Sound.voice(2) + Sound.silence(3))
        #expect(ears.finals.count == 1)
        for i in 0..<12 { await ears.hear(Sound.television(3, level: -48, from: Double(i) * 2) + Sound.silence(0.8)) }
        let early = ears.starts.filter { $0 < 22 }.count
        #expect(ears.starts.count == early && early <= 5, "\(ears.starts)")
        await ears.hear(Sound.voice(2) + Sound.silence(1.5))
        #expect(ears.finals.last.map { ears.now - $0.at < 1.2 } == true, "the person is still heard")
    }

    @Test func talkWithoutAnEndIsCutAndThenExplained() async {
        let ears = VirtualEars(ScriptedModel(), finder: LoudFinder(level: 0.0004))
        await ears.hear(Sound.silence(1) + Sound.television(210, level: -28))
        #expect(ears.finals.count == 2 && (46.0...51.5).contains(ears.finals[0].at))
        #expect(ears.nothings == 2, "only the first two could be the person")
        #expect(ears.notices == [EarsCore.crowded])
    }

    /// Everything the person said before must be there, and nothing is said about other people.
    @Test(arguments: [(false, 100.0), (true, 230.0)]) func aLongDictationKeepsAllItsWords(isKnown: Bool, seconds: Double) async {
        let ears = VirtualEars(ScriptedModel(isLive: false), finder: LoudFinder(level: 0.0004))
        if isKnown { await ears.hear(Sound.silence(1) + Sound.voice(2) + Sound.silence(2)) }
        let before = ears.last.count
        var sound = Sound.silence(1)
        while sound.count < Int(seconds * 16_000) { sound += Sound.voice(4.8, from: Double(sound.count / 16_000)) + Sound.silence(0.2) }
        await ears.hear(sound + Sound.silence(2))
        let heard = ears.last.dropFirst(before).map(\.audio.count).reduce(0, +)
        #expect(Double(heard) / 16_000 > seconds - 1.5)
        #expect(ears.nothings == 0 && ears.notices.isEmpty && ears.finals.count == ears.last.count)
    }

    /// The TV was on, with pauses, before the person said anything.
    @Test(arguments: [true, false]) func aTelevisionThatWasThereFirstIsNotThePerson(isLive: Bool) async {
        let ears = VirtualEars(ScriptedModel(isLive: isLive))
        func television(_ from: Int, _ to: Int) async {
            for i in from..<to { await ears.hear(Sound.television(2, level: -43, from: Double(i) * 1.7) + Sound.silence(1)) }
        }
        await television(0, 6)
        for i in 0..<2 {
            await ears.hear(mix(Sound.silence(0.5) + Sound.voice(2, from: Double(i) * 3) + Sound.silence(1.5), Sound.television(4, level: -43, from: 12)))
        }
        let finals = ears.finals.count
        await television(6, 16)
        #expect(ears.finals.count == finals, "\(ears.finals.count - finals) false requests")
        await ears.hear(Sound.voice(2, from: 9) + Sound.silence(1.5))
        #expect(ears.finals.count == finals + 1, "the person is still heard")
    }

    /// Two words of the TV before a yes, and it is no yes any more.
    @Test(arguments: [true, false]) func whatTheTelevisionSaidIsNotPartOfTheRequest(isLive: Bool) async throws {
        let ears = VirtualEars(ScriptedModel(isLive: isLive))
        let room = Sound.silence(0.5) + Sound.television(30, level: -45)
        let sound = mix(room, Sound.silence(3) + Sound.voice(2) + Sound.silence(7) + Sound.voice(1, from: 4) + Sound.silence(8) + Sound.voice(1, from: 9) + Sound.silence(8.5))
        await ears.hear(sound)
        #expect(ears.last.count == 3)
        for (call, voice) in zip(ears.last, [3.0, 12, 21]).dropFirst() {
            let sent = try #require(place(of: call.audio, in: sound))
            #expect((0.15...0.55).contains(voice - sent.lowerBound), "\(voice - sent.lowerBound) s before the voice")
        }
    }

    @Test func noiseAloneIsNeverAnnounced() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(mix(Sound.noise(20, level: -35), Sound.keys(20, level: -20)) + Sound.beep(0.4, level: -20) + Sound.silence(1))
        #expect(ears.log.isEmpty && ears.model.calls.isEmpty)
    }

    /// A yes must come after the question. The time that is compared is the start of the voice, not of the noise before it.
    @Test func theVoiceStartsWhereItStartsAlsoAfterALongNoise() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(mix(Sound.silence(50) + Sound.voice(0.5) + Sound.silence(2), Sound.noise(30, level: -42)))
        #expect(ears.starts.count == 1 && abs(ears.starts[0] - 50) < 0.15, "\(ears.starts)")
        #expect(ears.finals.count == 1)
    }
}

/// What the speech model is asked, and when a sentence is over.
@Suite struct VoiceRequestTests {
    private let sentence = Sound.silence(1) + Sound.voice(2) + Sound.silence(3)

    @Test func aModelThatIsNotLiveIsAskedOncePerSentence() async throws {
        let ears = VirtualEars(ScriptedModel(isLive: false)), sound = sentence + Sound.voice(1, from: 4) + Sound.silence(2)
        await ears.hear(sound)
        #expect(ears.model.calls.map(\.isLast) == [true, true] && ears.finals.count == 2)
        for (call, voice) in zip(ears.model.calls, [1.0...3.0, 6.0...7.0]) {
            let sent = try #require(place(of: call.audio, in: sound))
            #expect((0.05...0.55).contains(voice.lowerBound - sent.lowerBound) && (0.05...0.5).contains(sent.upperBound - voice.upperBound), "\(sent)")
        }
    }

    @Test func aModelThatIsNotLiveHearsNothingWithoutAVoice() async {
        let ears = VirtualEars(ScriptedModel(isLive: false))
        await ears.hear(Sound.noise(5, level: -30) + Sound.keys(5, level: -15) + Sound.silence(1))
        #expect(ears.model.calls.isEmpty)
    }

    @Test func onlyTheLastRequestOfASegmentIsTheLast() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(sentence + Sound.voice(30, from: 2) + Sound.silence(2))
        for segment in Set(ears.model.calls.map(\.segment)) {
            let calls = ears.model.calls.filter { $0.segment == segment }
            #expect(calls.last!.isLast && calls.dropLast().allSatisfy { !$0.isLast }, "segment \(segment)")
        }
    }

    /// Nothing new since the request before: the same audio, so the model can answer with what it has.
    @Test func theLastRequestRepeatsWhatIsCovered() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(sentence)
        let calls = ears.model.calls.suffix(2).map { $0 }
        #expect(calls[1].isLast && !calls[0].isLast && calls[0].audio == calls[1].audio)
    }

    @Test func aNormalRequestEndsAsQuicklyAsBefore() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(sentence)
        #expect(ears.finals.count == 1 && (3.4...3.62).contains(ears.finals[0].at), "\(ears.finals.map(\.at))")
    }

    @Test(arguments: ["open notes and", "open", "please write", "abre", "அந்த செயலி மற்றும்", "गाना और", "发给"]) func thinkingDoesNotSplitARequest(words: String) async {
        let ears = VirtualEars(ScriptedModel { $0.audio.count < 48_000 ? words : "all of it" })
        await ears.hear(Sound.silence(1) + Sound.voice(1.2) + Sound.silence(1.2) + Sound.voice(1.5, from: 6) + Sound.silence(2))
        #expect(ears.finals.map(\.heard.text) == ["all of it"])
    }

    /// It is asked only when the person pauses. What it answers then shows that they were still thinking.
    @Test(arguments: ["Send a message to", "Send a message to.", "Send a message to..."], [false, true])
    func aServiceDoesNotSplitARequestEither(words: String, early: Bool) async {
        let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: early) { $0.segment < 2 ? words : "Priya." })
        await ears.hear(Sound.silence(1) + Sound.voice(1.2) + Sound.silence(1.2) + Sound.voice(1, from: 6) + Sound.silence(3))
        #expect(ears.finals.map(\.heard.text) == ["Send a message to Priya."])
        #expect(ears.starts.count == 1 && abs(ears.starts[0] - 1) < 0.3 && ears.nothings == 0)
        let wait = early ? 0.4...0.6 : 0.75...1.05
        #expect(ears.finals.allSatisfy { wait.contains($0.at - 4.4) }, "\(ears.finals.map(\.at))")
    }

    /// The next word has begun just in time, but a voice is only known as one a moment later.
    @Test(arguments: [1.4, 1.44, 1.46, 1.48, 1.5], [false, true]) func whoGoesOnInTheLastMomentIsNotCut(pause: Double, early: Bool) async {
        let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: early) { $0.segment < 2 ? "Send a message to" : "Priya." })
        await ears.hear(Sound.silence(1) + Sound.voice(1.2) + Sound.silence(pause) + Sound.voice(1, from: 6) + Sound.silence(3))
        #expect(ears.finals.map(\.heard.text) == ["Send a message to Priya."])
        #expect(ears.starts.count == 1 && ears.nothings == 0)
    }

    /// "Send a message to ... stop": as one sentence it would not stop anything.
    @Test(arguments: [("Stop.", "Stop."), ("Priya.", "Send a message to Priya.")], [false, true])
    func aStopIsNotTheEndOfAnUnfinishedSentence(_ words: (said: String, heard: String), early: Bool) async {
        let (said, heard) = words
        let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: early) { $0.segment < 2 ? "Send a message to" : said })
        await ears.hear(Sound.silence(1) + Sound.voice(1.2) + Sound.silence(1) + Sound.voice(0.5, from: 6) + Sound.silence(3))
        #expect(ears.finals.map(\.heard.text) == [heard])
        #expect(ears.starts.count == 1 && ears.nothings == 0)
    }

    /// The question goes out while it is still open whether the person goes on. The last one then has its answer already.
    @Test func anEarlyQuestionMakesTheAnswerQuicker() async {
        let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: true))
        await ears.hear(Sound.silence(1) + Sound.voice(1) + Sound.silence(3) + Sound.voice(1, from: 6) + Sound.silence(3))
        #expect(ears.finals.map(\.heard.text) == ["open notes", "open notes"] && ears.nothings == 0)
        for (wait, voice) in zip(ears.finals, [2.0, 6]) { #expect((0.4...0.6).contains(wait.at - voice), "\(wait.at - voice)") }
        let calls = ears.model.calls
        #expect(calls.count == 4 && calls[0].audio == calls[1].audio && calls[2].audio == calls[3].audio)
    }

    @Test func whoGoesOnAfterAShortPauseIsHeardWhole() async {
        // The early answer is about the first half only, and the last one is empty when the service heard no words in it.
        for last in ["open notes and calculator", ""] {
            let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: true) { $0.audio.count < 30_000 ? "open notes" : last })
            await ears.hear(Sound.silence(1) + Sound.voice(1) + Sound.silence(0.38) + Sound.voice(1, from: 6) + Sound.silence(3))
            #expect(ears.finals.map(\.heard.text) == (last.isEmpty ? [] : [last]) && ears.nothings == (last.isEmpty ? 1 : 0))
        }
    }

    @Test func manyPausesAreNotManyBills() async {
        let ears = VirtualEars(ScriptedModel(isLive: false, asksEarly: true))
        await ears.hear((0..<8).reduce(Sound.silence(1)) { sound, i in sound + Sound.voice(0.8, from: Double(i)) + Sound.silence(0.36) } + Sound.silence(3))
        #expect(ears.finals.count == 1 && ears.last.count == ears.model.calls.count && ears.model.calls.count <= 4, "\(ears.model.calls.count)")
    }

    /// The early question hangs or fails: neither may hold up the sentence or end the listening.
    @Test(arguments: [true, false]) func anEarlyQuestionThatGoesWrongIsForgotten(hangs: Bool) async throws {
        let model = FailingFirst(hangs: hangs), events = Broadcast<EarEvent>(keep: 100_000), stream = events.stream()
        let core = EarsCore(transcriber: model, finder: NetFinder.make(), events: events,
                            timing: EarsTiming(endSilence: LocalEars.defaultEndSilence, unfinishedSilence: LocalEars.defaultUnfinishedSilence))
        let sound = Sound.silence(1) + Sound.voice(1) + Sound.silence(0.38) + Sound.voice(1, from: 6) + Sound.silence(3)
        var now = 0.0
        for from in stride(from: 0, through: sound.count - EarsAudio.chunk, by: EarsAudio.chunk) {
            now += 0.02
            await core.ingest(Array(sound[from..<from + EarsAudio.chunk]), at: now, muted: false)
            // Time for a question to come through, but nobody waits for its answer.
            await Task.yield()
        }
        for await e in stream {
            if case .final(let h) = e { #expect(h.text == "open notes and calculator"); break }
            if case .failed(let why) = e { Issue.record("\(why)"); break }
        }
        #expect(model.starts == 0)
        await core.shutdown()
    }

    @Test func aServiceWaitsOnlyAMomentAndOnlyForUnfinishedWords() async {
        let sound = Sound.silence(1) + Sound.voice(1) + Sound.silence(4) + Sound.voice(1, from: 6) + Sound.silence(4)
        let unfinished = VirtualEars(ScriptedModel(isLive: false) { _ in "send it to" }), finished = VirtualEars(ScriptedModel(isLive: false))
        await unfinished.hear(sound)
        await finished.hear(sound)
        #expect(unfinished.finals.map(\.heard.text) == ["send it to", "send it to"] && unfinished.nothings == 0)
        for (wait, voice) in zip(unfinished.finals, [2.0, 7]) { #expect((1.5...1.75).contains(wait.at - voice), "\(wait.at - voice)") }
        for (wait, voice) in zip(finished.finals, [2.0, 7]) { #expect((0.75...0.95).contains(wait.at - voice), "\(wait.at - voice)") }
    }

    /// Whatever happens after "send it to", each request that was announced has one end.
    @Test func heldWordsAreNotLost() async {
        for isClosed in [true, false] {
            let ears = VirtualEars(ScriptedModel(isLive: false) { _ in "send it to" })
            await ears.hear(Sound.silence(1) + Sound.voice(1) + Sound.silence(1))
            #expect(ears.finals.isEmpty && ears.starts.count == 1)
            if isClosed { await ears.core.shutdown() } else { await ears.core.microphoneChanged() }
            await ears.hear(Sound.silence(0.8))
            #expect(ears.nothings == (isClosed ? 1 : 0) && ears.finals.count == (isClosed ? 0 : 1))
        }
        // The app stops listening while the person goes on.
        let ears = VirtualEars(ScriptedModel(isLive: false) { _ in "send it to" })
        await ears.hear(Sound.silence(1) + Sound.voice(1) + Sound.silence(1) + Sound.voice(1, from: 6))
        await ears.core.shutdown()
        await ears.hear(Sound.silence(0.02))
        #expect(ears.starts.count == 1 && ears.nothings == 1 && ears.finals.isEmpty)
    }

    /// What goes on is not the person but the TV. That shows only after a while.
    @Test func theTelevisionDoesNotTakeHeldWordsAway() async {
        let asked = Locked(0)
        let ears = VirtualEars(ScriptedModel(isLive: false) { _ in asked.withLock { $0 += 1; return $0 == 3 ? "send it to" : "open it" } })
        for i in 0..<3 { await ears.hear(Sound.silence(2) + Sound.voice(1.5, level: -26, from: Double(i) * 3)) }
        await ears.hear(Sound.silence(1) + Sound.television(20, level: -48) + Sound.silence(3))
        #expect(ears.finals.map(\.heard.text) == ["open it", "open it", "send it to"])
        #expect(ears.starts.count == 3 && ears.nothings == 0, "\(ears.starts)")
    }

    @Test func aLongSentenceIsNotCut() async throws {
        let ears = VirtualEars(ScriptedModel { "part\($0.segment)" })
        var sound = Sound.silence(1)
        for i in 0..<4 { sound += Sound.voice(5, from: Double(i) * 5) + Sound.silence(i == 3 ? 2 : 0.4) }
        await ears.hear(sound)
        #expect(ears.finals.count == 1 && ears.nothings == 0)
        let sent = try ears.last.map { try #require(place(of: $0.audio, in: sound)) }
        #expect(sent.count == 2 && sent[0].lowerBound < 1 && abs(sent[0].upperBound - sent[1].lowerBound) < 0.001 && sent[1].upperBound > 22.2, "\(sent)")
        #expect(ears.finals[0].heard.text.split(separator: " ").count == 2)
        // The piece ends in one of the pauses.
        #expect((0..<3).contains { (0...0.4).contains(sent[0].upperBound - (6 + 5.4 * Double($0))) }, "\(sent)")
    }

    /// The first sentence ends while the next one has just begun.
    @Test(arguments: [0, 0.1, 0.2, 0.3, 0.5, 0.8]) func theNextSentenceKeepsItsStart(pause: Double) async throws {
        let ears = VirtualEars(ScriptedModel(isLive: false)), next = 3 + 0.3 + pause
        let soft = Sound.voice(0.3, level: -44, from: 8)
        let sound = Sound.silence(1) + Sound.voice(2) + Sound.silence(0.3 + pause) + soft + Sound.voice(1.5, from: 9) + Sound.silence(2)
        await ears.hear(sound)
        #expect(ears.last.count == 1 || ears.last.count == 2)
        let sent = try #require(place(of: ears.last.last!.audio, in: sound))
        #expect(sent.lowerBound <= next, "\(sent) starts after \(next)")
    }

    @Test func ourOwnVoiceEndsTheSentenceAndIsNotSent() async throws {
        let ears = VirtualEars(ScriptedModel()), first = Sound.silence(1) + Sound.voice(1)
        await ears.hear(first)
        await ears.hear(Sound.voice(3, from: 4), muted: true)
        #expect(ears.finals.count == 1 && ears.model.calls.allSatisfy { $0.audio.count <= first.count })
    }

    @Test func aGapInTheSoundEndsTheSentence() async {
        let ears = VirtualEars(ScriptedModel())
        await ears.hear(Sound.silence(1) + Sound.voice(1))
        ears.pass(1)
        await ears.hear(Sound.silence(0.1))
        #expect(ears.finals.count == 1)
    }
}

@Suite struct VoiceWordsTests {
    @Test(arguments: ["open", "Write.", "please open", "open notes and", "send it to", "a note with", "abre", "ouvre", "öffne", "открой", "打开",
                      "open Safari and then", "திற இந்த", "गाना चलाओ और", "メモを", "escribe una nota con", "wait…", "Search for."])
    func theseAreNotFinished(text: String) { #expect(SpeechText.ending(of: text) == .unfinished) }

    /// These also end normal requests, so the ears wait only a little longer.
    @Test(arguments: ["zoom in", "turn it on", "this is what it is for", "first this,", "search", "and", "ஆனா"])
    func theseMayBeFinished(text: String) { #expect(SpeechText.ending(of: text) == .doubtful) }

    @Test(arguments: ["", "yes", "no", "stop", "yes, open", "open Safari", "press a", "குறிப்புகளைத் திற", "ஆமா", "திற", "नोट्स खोलो", "メモを開いて", "打开备忘录",
                      "what is it for?", "go to example.com", "close it", "scroll down"])
    func theseAreFinished(text: String) { #expect(SpeechText.ending(of: text) == .complete) }
}
