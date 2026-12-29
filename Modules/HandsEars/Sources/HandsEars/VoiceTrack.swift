import Foundation

/// What the ears know about the room from one sentence to the next.
struct VoiceRoom {
    /// How loud the person is now, in dB below full scale. It follows a person who moves away; one loud call does not change it.
    var person: Float? { requests.isEmpty ? nil : requests.sorted()[requests.count / 2] }
    private var requests: [Float] = []
    /// The loudest request, 1 dB less with each one after it.
    private(set) var loudest: Float?
    /// How loud other voices are here: a TV, or people at the next table.
    private(set) var others: Float?
    private var othersHeard = 0.0
    /// Seconds of talk by a much quieter voice, with the time between it taken off slowly.
    private var quiet = 0.0
    private var quietHeard = 0.0

    /// Other voices that were not heard for this long are gone.
    private static let forget = 60.0
    /// So much quieter than the person is somebody else, once it goes on and on. A person who leans back or whispers
    /// a request now and then is heard.
    private static let muchQuieter: Float = 15
    private static let quieter: Float = 10
    private static let quietTalk = 8.0
    /// One voice is not always equally loud.
    private static let margin: Float = 5
    /// This much louder than the others so far is not one of them.
    private static let louder: Float = 3
    /// This much quieter than the loudest request is faint.
    private static let faint: Float = 7
    /// Closer to the other voices than this was one of them. A person who gets quieter comes close to a loud TV too.
    private static let same: Float = 2

    init(loudest: Float? = nil) { self.loudest = loudest }

    /// Words came of a voice this loud.
    mutating func heardPerson(_ level: Float) {
        if level > (person ?? level) - Self.muchQuieter { quiet = 0 }
        // More than one short request without a pause: maybe not the person.
        guard quiet < Self.quietTalk / 3 else { return }
        requests = requests.suffix(2) + [level]
        loudest = max(level, (loudest ?? level) - 1)
    }

    mutating func heardOthers(_ level: Float, at time: Double) {
        others = max(level, (others ?? level) - 0.05)
        // Those that were taken for the person, before the person had said anything, were these others.
        requests.removeAll { $0 < level + Self.same }
        othersHeard = time
    }

    mutating func passes(to time: Double) {
        if time - othersHeard > Self.forget { others = nil }
    }

    /// One more frame of a voice that seems to be the person's, whose loudest so far is `level`.
    mutating func hears(_ level: Float, at time: Double) {
        guard others == nil, let person, level < person - Self.muchQuieter else { return }
        let frame = Double(VoiceNet.frame) / Double(EarsAudio.rate)
        quiet = max(0, quiet - (time - quietHeard) / 4) + frame
        quietHeard = time
        if quiet >= Self.quietTalk { heardOthers(level, at: time) }
    }

    /// Talk this loud never paused. If the person is usually louder, it is somebody else's.
    mutating func hearsEndlessTalk(_ level: Float, at time: Double) {
        if let person, level < person - Self.quieter { heardOthers(level, at: time) }
    }

    /// About as loud as the person's requests so far.
    func isPerson(_ level: Float) -> Bool { person.map { level > $0 - Self.margin } ?? false }

    /// A voice this loud is not the person's.
    func isOther(_ level: Float) -> Bool {
        guard let others else { return false }
        return level < others + Self.louder && level < (person ?? .infinity) - Self.quieter
    }

    /// It may be the person's, but the requests so far were much louder.
    func isFaint(_ level: Float) -> Bool { loudest.map { level < $0 - Self.faint } ?? false }
}

/// Follows the person's voice through one utterance, frame by frame, past fans, music and other voices. Pure.
struct VoiceTrack {
    /// A sound with so many frames of a voice is a voice. One alone can be a click, and a signal of a phone has only tones.
    private static let least = 4
    /// Speech goes up and down. Its level now is the mean over 256 ms, and its own level is the loudest half second.
    private static let short = 8, long = 16
    /// Not further below the own level than this: surely the person.
    private static let near: Float = 10
    /// Down to this it may be the end of a sentence that fades, if no other voice in the room is as loud.
    private static let far: Float = 18
    /// A vowel can look like a tone for this long. A signal of a phone lasts longer or stands alone.
    private static let longestTone = 12
    /// In one frame the level of the others goes up by no more than this.
    private static let rise: Float = 1
    /// This much quieter speech before the person's was somebody else's, and not a soft first word.
    private static let quietFront = 32

    private(set) var room: VoiceRoom
    /// Frames looked at.
    private(set) var count = 0
    /// The first frame of the person's voice, once there is one.
    var start: Int? { room.isOther(own) ? nil : first }
    /// A voice may just have begun. A moment later it is known.
    var mayBegin: Bool { first == nil && voices > 0 && run < 2 * Self.least }
    /// The frame after the last one that was surely the person's, and after the last one that may have been.
    private(set) var sure = 0
    private(set) var maybe = 0
    /// The person's own level.
    private(set) var own = -Float.infinity

    private var first: Int?
    /// Frames of a voice or a tone without a break, and how many of them were a voice.
    private var run = 0, voices = 0
    private var lastVoice = -VoiceTrack.longestTone
    private var powers = [Float](repeating: 0, count: VoiceTrack.long)
    /// The level at each frame from `first` on.
    private var levels: [Float] = []
    private var rose = 0

    init(room: VoiceRoom) { self.room = room }

    mutating func add(_ kind: VoiceFrame, level: Float, at time: Double) {
        let now = count
        count += 1
        if kind == .voice { lastVoice = now }
        let isVoice = kind == .voice || (kind == .tone && (first == nil || now - lastVoice <= Self.longestTone))
        run = kind == .none ? 0 : run + 1
        voices = kind == .none ? 0 : kind == .voice ? voices + 1 : voices
        powers.removeFirst()
        powers.append(isVoice ? pow(10, level / 10) : 0)
        room.passes(to: time)
        if first == nil {
            guard voices >= Self.least else { return }
            begin(at: count - min(run, Self.long))
        }
        let short = Self.decibel(powers.suffix(Self.short)), long = Self.decibel(powers[...])
        levels.append(isVoice ? short : -.infinity)
        if long > own {
            if long > own + 1 { rose = now }
            own = long
        }
        guard isVoice else { return }
        if room.isOther(own) {
            // Only the others so far. The person begins where it gets louder.
            guard let others = room.others, short <= others + 3 else { return }
            // The person's first sounds are as quiet as the others and get louder from frame to frame.
            room.heardOthers(min(short, others + Self.rise), at: time)
            forget()
        } else if short >= own - near {
            sure = count
            maybe = count
            room.hears(own, at: time)
        } else if short >= own - Self.far, short > (room.others ?? -.infinity) + 3 {
            maybe = count
        }
    }

    /// Nearer to the own level when another voice in the room is about that loud.
    private var near: Float { min(Self.near, max(6, own - (room.others ?? -.infinity) - 3)) }

    /// Somebody else spoke first, and then the person, much louder: begin again with the person. True when that was so.
    /// `ended`: nothing more will come. Else it waits until the voice has reached its level.
    mutating func skipOthers(ended: Bool, at time: Double) -> Bool {
        guard let first, ended || count - rose >= Self.long else { return false }
        // The longest beginning that is much quieter on the whole. A few louder moments do not matter.
        var sum: Float = 0, voiced: Float = 0, front = 0
        for (i, level) in levels.enumerated() where level > -.infinity {
            sum += pow(10, level / 10)
            voiced += 1
            if 10 * log10(sum / voiced) <= own - Self.near { front = i + 1 }
        }
        // It took a moment until the person's voice weighed that much.
        while front > 0, levels[front - 1] >= own - Self.near + 2 { front -= 1 }
        guard front >= Self.quietFront else { return false }
        room.heardOthers(Self.loudest(levels[..<front]), at: time)
        levels.removeFirst(front)
        self.first = first + front
        return true
    }

    /// The level that only one frame in ten is above.
    private static func loudest(_ levels: ArraySlice<Float>) -> Float {
        let voiced = levels.filter { $0 > -.infinity }.sorted()
        return voiced.isEmpty ? -.infinity : voiced[voiced.count * 9 / 10]
    }

    /// Words came of this voice, so it was the person.
    mutating func heardPerson(_ level: Float) { room.heardPerson(level) }

    /// The utterance became too long to be a request.
    mutating func isEndless(at time: Double) { room.hearsEndlessTalk(own, at: time) }

    /// The utterance is over. A voice that still goes on below the person's is somebody else's.
    mutating func end(at time: Double) {
        guard let first, start != nil else { return }
        let after = levels.dropFirst(max(0, sure + Self.short - first))
        if after.count(where: { $0 > -.infinity }) >= 5 { room.heardOthers(Self.loudest(after), at: time) }
    }

    /// The longest stretch without a voice inside `range`; nil when there is none of at least 100 ms.
    func pause(in range: Range<Int>) -> Range<Int>? {
        guard let first else { return nil }
        var best = 0..<0, from: Int?
        for i in range.clamped(to: first..<first + levels.count) {
            if levels[i - first] > -.infinity { from = nil; continue }
            from = from ?? i
            if i + 1 - from! > best.count { best = from!..<i + 1 }
        }
        return best.count >= 3 ? best : nil
    }

    private mutating func begin(at frame: Int) {
        first = frame
        levels = [Float](repeating: -.infinity, count: count - 1 - frame)
        // These frames had a voice; how loud they were is in `powers`.
        for i in levels.indices { levels[i] = Self.decibel(powers.dropLast(levels.count - i).suffix(Self.short)) }
        // Where others talk, the person begins where it gets louder.
        if let others = room.others {
            let front = levels.prefix { $0 <= others + 3 }.count
            first = frame + front
            levels.removeFirst(front)
        }
        own = -.infinity
        rose = count
        sure = first!
        maybe = first!
    }

    private mutating func forget() {
        first = nil
        levels = []
    }

    private static func decibel(_ powers: ArraySlice<Float>) -> Float {
        10 * log10(max(powers.reduce(0, +) / Float(powers.count), 1e-10))
    }
}
