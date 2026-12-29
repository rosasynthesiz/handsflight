import Foundation
import HandsCore

struct EarsTiming: Sendable {
    var endSilence: Double
    var unfinishedSilence: Double
    /// Used instead of both when there are no words before the end that could show an unfinished sentence.
    var wordlessSilence = 0.8
    /// Words that never go on with an unfinished sentence, such as "stop".
    var standsAlone: @Sendable (String) -> Bool = { _ in false }
}

/// Turns chunks into events. Where the person's voice begins and ends is decided here and not by the speech model.
/// Keeps at most one request to the model running and always sends the newest audio.
actor EarsCore {
    /// A live model gets no more than this at once: the start of the utterance is committed, so that decoding stays quick.
    static let longestSegment = 20 * EarsAudio.rate
    static let earliestCut = 8 * EarsAudio.rate
    /// Nobody gives a request without any pause for this long. It is talk in the room, or somebody dictates.
    /// From here on a very short pause ends it, so that no word is cut in two.
    static let longUtterance = 45 * EarsAudio.rate
    static let longestUtterance = 50 * EarsAudio.rate
    private static let shortPause = EarsAudio.rate * 3 / 20
    /// So many of them in a row are kept when it is not known whose voice it is.
    private static let mostUnknown = 2
    /// Who talks for longer than this, in seconds, is telling a longer story and also takes longer pauses, up to twice as long.
    private static let shortTalk = 4.0
    private static let shortestDecode = EarsAudio.rate * 3 / 10
    private static let newAudio = EarsAudio.rate / 10
    /// Audio wanted after the voice before a result covers the whole utterance.
    private static let tail = EarsAudio.rate / 10
    /// What the last request keeps around the voice: soft first and last sounds.
    private static let before = EarsAudio.rate * 4 / 10
    /// Where others talk, what comes before the voice is their words.
    private static let beforeAmongOthers = EarsAudio.rate / 4
    private static let after = EarsAudio.rate / 4
    /// A service is asked after this much silence, while it is still open whether the person goes on.
    private static let earlySilence = EarsAudio.rate * 3 / 10
    /// Each of these questions costs, so somebody who pauses again and again is not asked for more often than this.
    private static let mostEarly = 3
    /// Sound without the person's voice is dropped after this much of it, except the end, where the voice may just have begun.
    private static let voiceless = 2 * EarsAudio.rate
    private static let voicelessKept = EarsAudio.rate / 2
    /// No sound came for this long, in seconds: the microphone was away.
    private static let gap = 0.7

    static let crowded = "There is a lot of talking around you. Come closer or use a headset."

    /// Samples are counted from the beginning of the utterance, also after its front was dropped.
    private struct Utterance {
        var id: Int
        var segment: Int
        var audio: [Float]
        /// Samples dropped off the front.
        var dropped = 0
        /// The person's voice.
        var start = 0
        var voiced = 0
        var own: Float = 0
        /// When the last sample came in.
        var latest: Double
        /// `speechStarted` was sent.
        var isAnnounced = false
        /// The person's voice is in it, as far as it was heard.
        var hasVoice = false
        var isEnded = false
        var isTooLong = false
        /// It goes on and on and is not known to be the person's.
        var isTalkAround = false
        var loudest: Float = -100
        var sent = 0
        var covered = 0
        /// The early questions about it, and where the voice ended at the last one.
        var early = 0
        var earlyEnd = -1
        var committed = ""
        var text = ""
        var shown = ""
        var count: Int { dropped + audio.count }
        var full: String { [committed, text].filter { !$0.isEmpty }.joined(separator: " ") }
        var isCovered: Bool { covered > 0 && covered >= min(voiced + EarsCore.tail, count) }
        func time(of sample: Int) -> Double { latest - Double(count - sample) / Double(EarsAudio.rate) }
        var speechEnd: Double { time(of: voiced) }
    }

    private let transcriber: Transcriber
    private let finder: VoiceFinder
    private let events: Broadcast<EarEvent>
    private let timing: EarsTiming
    /// Closes the microphone and the model for good. Called before `failed` is sent.
    private let close: @Sendable () -> Void
    private var detector: SpeechDetector
    /// Follows the last utterance while that is open.
    private var track: VoiceTrack
    /// Oldest first; only the last one can still be open.
    private var open: [Utterance] = []
    /// Its words end in the middle of a sentence. The person may only be thinking. The utterance that goes on with it has its id.
    private var held: Utterance?
    /// When the last chunk came.
    private var clock = 0.0
    private var lastUtterance = 0
    private var lastSegment = 0
    /// Utterances in a row that never came to an end and may not be the person's.
    private var endless = 0
    private(set) var busy = false
    private var restarted = false
    private var running = true
    private(set) var work: Task<Void, Never>?
    /// The question that is on its way is an early one, about this voice.
    private var early: (id: Int, segment: Int, voiced: Int)?
    /// Counts the questions. The answer to one that was given up is not for us any more.
    private var turn = 0

    /// `loudest`: of the requests before the microphone was closed, if there were any.
    init(transcriber: Transcriber, finder: VoiceFinder, events: Broadcast<EarEvent>, timing: EarsTiming, loudest: Float? = nil,
         close: @escaping @Sendable () -> Void = {}) {
        self.transcriber = transcriber
        self.finder = finder
        self.events = events
        self.timing = timing
        self.close = close
        track = VoiceTrack(room: VoiceRoom(loudest: loudest))
        detector = SpeechDetector(hangover: Int(timing.endSilence * Double(EarsAudio.rate)))
    }

    /// `muted` marks audio that is our own voice.
    func ingest(_ chunk: [Float], at time: Double, muted: Bool) {
        guard running else { return }
        clock = time
        if muted {
            // What the person said before our voice started still counts.
            finish()
            detector.end()
            return pump()
        }
        if let u = open.last, !u.isEnded, time - u.latest > Self.gap {
            finish()
            detector.end()
            pump()
        }
        let step = detector.feed(chunk)
        switch step {
        case .quiet:
            guard held != nil else { return }
        case .started(let audio):
            lastUtterance += 1
            lastSegment += 1
            detector.hangover = samples(timing.endSilence)
            open.append(Utterance(id: lastUtterance, segment: lastSegment, audio: audio, latest: time))
            track = VoiceTrack(room: track.room)
            finder.reset()
            look()
        case .speech, .ended:
            let i = open.count - 1
            open[i].audio += chunk
            open[i].latest = time
            open[i].loudest = max(open[i].loudest, SpeechDetector.level(chunk))
            look()
            if step == .ended { finish() }
        }
        pump()
    }

    /// The sound may come from another microphone now, where the person is as loud as they never were before.
    func microphoneChanged() {
        finish()
        detector = SpeechDetector(hangover: samples(timing.endSilence))
        track = VoiceTrack(room: VoiceRoom())
        pump()
    }

    var loudest: Float? { track.room.loudest }

    func shutdown() {
        running = false
        work?.cancel()
        abandon()
    }

    /// The speech model went away while idle: bring it back before the next words.
    func modelExited() {
        guard running, !busy else { return }
        busy = true
        work = Task { await recover(nil) }
    }

    private var before: Int { track.room.others == nil ? Self.before : Self.beforeAmongOthers }

    private func samples(_ seconds: Double) -> Int { Int(seconds * Double(EarsAudio.rate)) }

    // MARK: where the voice is

    private func look() {
        let i = open.count - 1, size = VoiceNet.frame
        while (track.count + 1) * size <= open[i].count {
            let from = track.count * size - open[i].dropped, frame = open[i].audio[from..<from + size]
            track.add(finder.look(at: frame), level: SpeechDetector.level(frame), at: open[i].latest)
        }
        follow(i)
    }

    private func follow(_ i: Int) {
        guard track.start != nil else {
            open[i].hasVoice = false
            if open[i].isAnnounced {
                // It was taken for the person, but it goes on and on and is too quiet for that.
                finish()
            } else if open[i].audio.count >= Self.voiceless {
                drop(open[i].audio.count - Self.voicelessKept, from: i)
            }
            return
        }
        if track.skipOthers(ended: false, at: open[i].latest) { beginAgain(i) }
        read(i)
        let patience = patience(i), size = VoiceNet.frame, count = open[i].count
        detector.hangover = patience
        let length = count - track.start! * size
        if length >= Self.longestUtterance || (length >= Self.longUtterance && count - track.maybe * size >= Self.shortPause) {
            open[i].isTooLong = true
            track.isEndless(at: open[i].latest)
            open[i].hasVoice = track.start != nil
            finish()
        } else if count - track.maybe * size >= patience || count - track.sure * size >= max(patience, samples(2 * timing.endSilence)) {
            finish()
        }
    }

    private func read(_ i: Int) {
        guard let start = track.start else { return }
        // What others said before the person is not part of the request.
        let spare = start * VoiceNet.frame - before - open[i].dropped
        if !open[i].hasVoice, spare > 0 { drop(spare, from: i) }
        open[i].hasVoice = true
        open[i].start = start * VoiceNet.frame
        open[i].voiced = track.maybe * VoiceNet.frame
        open[i].own = track.own
    }

    /// Silence that ends the utterance, in samples.
    private func patience(_ i: Int) -> Int {
        let u = open[i], talk = Double(u.voiced - u.start) / Double(EarsAudio.rate)
        let long = timing.endSilence * min(2, max(1, talk / Self.shortTalk))
        guard transcriber.isLive else {
            // Only the answer to an early question can show that nothing is missing. What is not finished waits in `hold`.
            let isWhole = u.isCovered && !u.full.isEmpty && SpeechText.ending(of: u.full) == .complete
            return samples(max(isWhole ? timing.endSilence : timing.wordlessSilence, long))
        }
        let wanted = switch SpeechText.ending(of: u.full) {
        case .complete: timing.endSilence
        case .doubtful: 2 * timing.endSilence
        case .unfinished: timing.unfinishedSilence
        }
        // Words that are still on their way could show that the sentence is not finished.
        return samples(max(wanted, long) * (u.isCovered ? 1 : 2))
    }

    /// Words of somebody else came before the person's. They are not part of the request.
    private func beginAgain(_ i: Int) {
        if open[i].isAnnounced {
            if open[i].id != held?.id { events.send(.nothing(utterance: open[i].id)) }
            lastUtterance += 1
            open[i].id = lastUtterance
            open[i].isAnnounced = false
        }
        read(i)
        open[i].committed = ""
        open[i].shown = ""
        drop(max(0, open[i].start - open[i].dropped - before), from: i)
    }

    private func finish() {
        guard let i = open.indices.last, !open[i].isEnded else { return }
        if open[i].hasVoice, track.start != nil {
            if track.skipOthers(ended: true, at: open[i].latest) { beginAgain(i) }
            read(i)
            // When another voice goes on, only what was surely the person's counts.
            if open[i].count - open[i].voiced < samples(timing.endSilence) { open[i].voiced = track.sure * VoiceNet.frame }
        }
        if open[i].isTooLong, open[i].hasVoice, !track.room.isPerson(track.own) {
            endless += 1
            open[i].isTalkAround = endless > Self.mostUnknown
        }
        track.end(at: open[i].latest)
        open[i].isEnded = true
        // The next sentence may already have begun, too softly to be noticed.
        detector.end(keeping: Array(open[i].audio.suffix(min(Self.before, max(0, open[i].count - open[i].voiced)))))
    }

    /// Takes audio that is done with off the front. What is left is a new segment for the model.
    private func drop(_ count: Int, from i: Int) {
        lastSegment += 1
        open[i].segment = lastSegment
        open[i].audio.removeFirst(count)
        open[i].dropped += count
        open[i].text = ""
        open[i].earlyEnd = -1
        open[i].sent = 0
        open[i].covered = 0
    }

    // MARK: what is said

    private func pump() {
        guard running else { return }
        while let u = open.first, u.isEnded, !u.hasVoice || u.isTalkAround {
            open.removeFirst()
            if u.id == held?.id { letGo() } else if u.isAnnounced { events.send(.nothing(utterance: u.id)) }
            if u.isTalkAround, endless == Self.mostUnknown + 1 { events.send(.notice(Self.crowded)) }
        }
        join()
        if let e = early, open.first.map({ $0.hasVoice && $0.id == e.id && $0.segment == e.segment && $0.voiced == e.voiced }) != true {
            // The person has gone on.
            early = nil
            turn += 1
            work?.cancel()
            busy = false
        }
        guard let u = open.first, u.hasVoice else { return }
        if !u.isAnnounced {
            open[0].isAnnounced = true
            events.send(.speechStarted(utterance: u.id, time: u.time(of: u.start)))
        }
        guard !busy else { return }
        if transcriber.isLive, u.audio.count > Self.longestSegment {
            let cut = cut(u)
            run(u, 0..<cut, .commit)
        } else if u.isEnded {
            // The last request is sent even when the words are already known: a model that is fed as the person speaks
            // gives its best words only then. If nothing is new it gets exactly the audio it had before, so a model that
            // hears everything again each time can answer with what it has.
            let end = min(u.voiced + Self.after, u.count) - u.dropped, had = u.covered - u.dropped
            let from = transcriber.isLive ? 0 : max(0, u.start - before - u.dropped)
            run(u, from..<(transcriber.isLive && u.isCovered && had <= end + Self.tail ? had : end), .last)
        } else if transcriber.isLive, u.sent < u.voiced + Self.tail, u.count - u.sent >= Self.newAudio, u.audio.count >= Self.shortestDecode {
            open[0].sent = u.count
            run(u, 0..<u.audio.count, .live)
        } else if transcriber.asksEarly, !transcriber.isLive, u.voiced != u.earlyEnd, u.count - u.voiced >= Self.earlySilence, u.early < Self.mostEarly,
                  u.audio.count <= Self.longestSegment {
            open[0].early += 1
            open[0].earlyEnd = u.voiced
            early = (u.id, u.segment, u.voiced)
            // Exactly what the last request would send. If nothing is added, that one has its answer already.
            run(u, max(0, u.start - before - u.dropped)..<u.voiced + Self.after - u.dropped, .early)
        }
    }

    /// Where to cut a long utterance: in the longest pause, or at the quietest place when there was none.
    private func cut(_ u: Utterance) -> Int {
        let range = Self.earliestCut..<Self.longestSegment - 2 * EarsAudio.rate, size = VoiceNet.frame
        if open.count == 1, let pause = track.pause(in: (u.dropped + range.lowerBound) / size..<(u.dropped + range.upperBound) / size) {
            return (pause.lowerBound + pause.upperBound) * size / 2 - u.dropped
        }
        return SpeechText.pauseCut(u.audio, in: range)
    }

    private enum Request { case live, commit, last, early }

    private func run(_ u: Utterance, _ part: Range<Int>, _ request: Request) {
        busy = true
        turn += 1
        let audio = Array(u.audio[part]), mine = turn
        work = Task {
            do {
                let text = try await transcriber.transcribe(audio, segment: u.segment, isLast: request != .live)
                guard mine == turn else { return }
                accept(text, for: u, until: part.upperBound, request)
            } catch {
                guard mine == turn else { return }
                guard request == .early else { return await recover(error) }
                // Nobody waits for it yet. The last request finds out whether something is wrong.
                early = nil
                busy = false
                pump()
            }
        }
    }

    private func accept(_ text: String, for u: Utterance, until end: Int, _ request: Request) {
        busy = false
        early = nil
        restarted = false
        guard running else { return }
        if let i = open.firstIndex(where: { $0.id == u.id && $0.segment == u.segment }) {
            // Some models hear nothing for a moment or in the end, although they have already shown the words.
            // A service was asked about less before, so only its newest answer counts.
            if request == .commit || !text.isEmpty || !transcriber.isLive { open[i].text = text }
            switch request {
            case .live:
                open[i].covered = open[i].dropped + end
                let full = open[i].full
                if !full.isEmpty, full != open[i].shown {
                    open[i].shown = full
                    events.send(.partial(heard(open[i])))
                }
                if !open[i].isEnded { follow(i) }
            case .early:
                open[i].covered = open[i].dropped + end
                if !open[i].isEnded { follow(i) }
            case .commit:
                open[i].committed = open[i].full
                drop(end, from: i)
            case .last:
                var u = open.remove(at: i)
                if let first = held, first.id == u.id {
                    // "Send a message to ... stop": the person broke off, and only the last word counts.
                    u.committed = timing.standsAlone(text) ? "" : first.full.trimmingCharacters(in: CharacterSet(charactersIn: ".…").union(.whitespaces))
                    held = nil
                }
                // A live model has shown its words before the end, and the ears have waited for the rest then.
                if !transcriber.isLive, SpeechText.ending(of: u.full) == .unfinished { hold(u) } else { resolve(u) }
            }
        }
        pump()
    }

    private func hold(_ u: Utterance) {
        held = u
        Task {
            // Without new sound nothing else ends the wait, as when the microphone is gone.
            var seen = -1.0
            while held?.id == u.id, clock != seen || !open.isEmpty {
                seen = clock
                try? await Task.sleep(for: .seconds(timing.unfinishedSilence))
            }
            if held?.id == u.id { letGo() }
        }
    }

    /// What the person says next, soon enough, goes on with the sentence that is held.
    private func join() {
        guard let first = held, open.first?.id != first.id else { return }
        let end = first.speechEnd + timing.unfinishedSilence
        if let next = open.first, next.hasVoice, next.time(of: next.start) < end {
            open[0].id = first.id
            open[0].isAnnounced = true
        } else if clock >= end, open.last?.isEnded != false || !track.mayBegin {
            letGo()
        }
    }

    private func letGo() {
        guard let u = held else { return }
        held = nil
        resolve(u)
    }

    /// One restart; if the model still fails, say so and stop listening.
    private func recover(_ error: Error?) async {
        guard running else { return }
        var reason = error as? EarsError
        if !restarted, reason?.mayPass != false {
            restarted = true
            do {
                try await transcriber.start()
                busy = false
                for i in open.indices { open[i].sent = 0 }
                pump()
                return
            } catch { reason = error as? EarsError }
        }
        guard running else { return }
        fail(reason?.description ?? "The speech model stopped working. Try again, or choose another way to listen in Setup.")
    }

    /// Which of our sentences it was, without the address in it. What was said is in none of them.
    static func forLog(_ reason: String) -> String {
        let words = reason.split(separator: " ").map { word in
            word.trimmingCharacters(in: .punctuationCharacters).contains { ".:/@\\".contains($0) } ? "…" : String(word)
        }
        return String(words.joined(separator: " ").prefix(160))
    }

    func fail(_ reason: String) {
        guard running else { return }
        running = false
        Trace.shared.mark("ears.failed", tag: Self.forLog(reason))
        work?.cancel()
        close()
        abandon()
        events.send(.failed(reason))
    }

    private func abandon() {
        if let held { events.send(.nothing(utterance: held.id)) }
        for u in open where u.isAnnounced && u.id != held?.id { events.send(.nothing(utterance: u.id)) }
        held = nil
        open = []
    }

    private func heard(_ u: Utterance) -> Heard {
        Heard(utterance: u.id, text: u.full, speechEnd: u.speechEnd, time: Mono.now, isFaint: track.room.isFaint(u.own))
    }

    private func resolve(_ u: Utterance) {
        // For "it does not hear me": was it heard, how loud was it, and how loud is the room (in dB below full scale)?
        Trace.shared.mark("heard", ["words": Double(u.full.split(separator: " ").count), "seconds": u.speechEnd - u.time(of: u.start),
                                    "loudest": Double(u.loudest.rounded()), "room": Double(detector.noise.rounded()), "ms": Mono.ms(since: u.speechEnd)])
        guard !u.full.isEmpty else { return events.send(.nothing(utterance: u.id)) }
        events.send(.final(heard(u)))
        if !u.isTooLong {
            endless = 0
            track.heardPerson(u.own)
        }
    }
}
