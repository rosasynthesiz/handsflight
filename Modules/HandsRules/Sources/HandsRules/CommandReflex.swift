#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HandsCore

/// Answers simple commands with no model. Anything it is not sure of is `.none`.
public struct CommandReflex: Reflex {
    /// Scroll amounts, in the units of `Action.scroll`.
    public static let scrollLittle = 2, scrollNormal = 5, scrollLot = 15

    let apps: AppMatcher

    /// - Parameters:
    ///   - apps: names of installed apps, as `Action.openApp` expects them.
    ///   - aliases: other spoken names, each pointing at one of `apps`.
    public init(apps: [String], aliases: [String: String] = [:]) {
        self.apps = AppMatcher(apps: apps, aliases: aliases)
        // Builds the word tables now, so the first real command is as quick as the rest.
        _ = match("open zzz", isFinal: true, map: nil)
    }

    public func match(_ text: String, isFinal: Bool, map: ScreenMap?) -> ReflexResult {
        // A long sentence is never a simple command.
        guard text.utf8.count <= 400 else { return .none }
        let segments = Self.withoutName(Self.segments(text))
        guard let last = segments.last else { return .none }
        if isStop(last) { return .control(.stop) }

        let all = segments.flatMap { $0 }
        if let word = control(all) { return isFinal || word == .pause ? .control(word) : .none }

        if isFinal, let rule = Moment.rule(in: text) { return .act([.watch(rule)]) }
        if isFinal, let action = corrected(all) { return .act([action]) }

        var words = all.filter { !Words.filler.contains($0) }
        if words.count > 2, Words.asking.contains(words[0]), words[1] == "you" { words.removeFirst(2) }
        if words.isEmpty { return .none }

        if let (head, rest) = firstSentence(segments, map) ?? cut(words) {
            guard !Self.putsOff(head), !Self.putsOff(rest), let action = simple(head, map: map), action.isSafeEarly else { return .none }
            return .prepare([action])
        }
        if words.contains(where: Words.negation.contains) { return .none }
        // "Open Notes and": a next step follows, so this one is clear.
        if !isFinal, words.count > 1, Words.joiner.contains(words[words.count - 1]) { words.removeLast() }
        guard let action = simple(words, map: map) else { return .none }
        if isFinal { return .act([action]) }
        return action.isSafeEarly ? .prepare([action]) : .none
    }

    /// "HandsFlight, open Notes" is as quick as "open Notes".
    private static func withoutName(_ segments: [[String]]) -> [[String]] {
        var s = segments
        guard let first = s.first, let i = first.firstIndex(where: { !["hey", "hi", "ok", "okay"].contains($0) }), first[i] == OurName.word else { return s }
        let rest = Array(first[(i + 1)...])
        if rest.isEmpty { s.removeFirst() } else { s[0] = rest }
        return s.isEmpty ? segments : s
    }

    public func apps(in text: String) -> [String] {
        guard text.utf8.count <= 2000 else { return [] }
        return apps.named(in: Self.segments(text).flatMap { $0 })
    }

    public func reach(ofClosing text: String, named: Bool) -> Closing.Reach { Closing.reach(of: text, named: named) }
    public func closes(_ text: String) -> Bool { Closing.isSaid(in: text) || Closing.isKey(in: text) }

    public func urgentStop(_ text: String, isFinal: Bool) -> Bool {
        guard text.count <= 100, !Self.saysToGoOn(text) else { return false }
        if Self.isHalt(text, isFinal: isFinal) { return true }
        let words = Self.segments(text).flatMap { $0 }
        let stop = words.firstIndex(where: Self.meansStop) ?? words.endIndex
        // "Don't stop" and "stop panna vendam" say no to the stop. "Stop, don't do anything" and "no, not that one, stop" do not.
        guard !words.indices.contains(where: { i in
            guard Words.negation.contains(words[i]) else { return false }
            // "Why don't you stop?"
            if i > 0, words[i - 1] == "why" { return false }
            return ["dont", "not", "never"].contains(words[i]) ? i < stop && words[(i + 1)..<stop].allSatisfy(Words.betweenDontAndStop.contains)
                // "Don't, you have to stop!"
                && !(words[(i + 1)..<stop].first == "you" && words[(i + 1)..<stop].contains("to")) : i > stop
        }) else { return false }
        if words.count > 3 { return Self.stopsAll(words, isFinal: isFinal) }
        let near = isFinal && words.count <= 2
        guard let i = words.firstIndex(where: { Self.meansStop($0) || (near && Words.nearStop.contains($0)) }) else { return false }
        return !Self.isThing(words, i) && !words[..<i].contains { Words.typing.contains($0) || ["find", "தேடு"].contains($0) }
    }

    /// "Nicht aufhören", "मत रुको". With a pause in it, "não, para!" is a stop.
    private static func saysToGoOn(_ text: String) -> Bool {
        guard let last = segments(text).last else { return false }
        let said = " " + last.filter { !Words.politeness.contains($0) }.joined(separator: " ")
        return Words.goingOn.contains { said.hasSuffix(" " + $0) }
    }
    /// "Hold on hold on" is said once.
    private static func once(_ w: [String]) -> [String] {
        for n in 1..<max(1, w.count / 2 + 1) where w.count % n == 0 && w.indices.allSatisfy({ w[$0] == w[$0 % n] }) { return Array(w[..<n]) }
        return w
    }

    public func wish(behindStop text: String) -> String? {
        guard text.count <= 200, !Self.saysToGoOn(text) else { return nil }
        let said = text.split(whereSeparator: \.isWhitespace).map(String.init), all = said.map { Text.words(Text.clean($0)).map(Text.fold).joined(separator: " ") }
        guard let i = all.firstIndex(where: Self.meansStop), all[..<i].allSatisfy({ $0.isEmpty || Words.beforeAStop.contains($0) }) else { return nil }
        let isSmall = { (w: String) in w.isEmpty || Words.stopTail.contains(w) || Words.politeness.contains(w) || Words.filler.contains(w) || Words.joiner.contains(w) || ["now", "at", "once", "instead", "immediately", "all", "whole", "and", "then"].contains(w) }
        let line = said[(i + 1)...].map { Text.clean($0).trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }.joined(separator: " ")
        // The brain is asked about it, so these may be wishes.
        if line.range(of: #"^((it|that|this|the \S+) should (be|say|have|look|go) |(please )?(try|do) (it |that |this )?again$)"#, options: .regularExpression) != nil, !all[(i + 1)...].contains(where: Words.aboutUs.contains) { return said[(i + 1)...].joined(separator: " ") }
        // "The" is no word of its own in `all`.
        let behind = all[(i + 1)...], first = said.indices.contains(i + 1) && said[i + 1].lowercased() == "the" ? "the" : behind.first ?? ""
        // "Stop the timer" is a wish. "Stop the email" and "stop the typing" mean us.
        if first == "the" || Words.pointing.contains(first) || Words.playing.contains(first) {
            let thing = behind.drop { $0.isEmpty || Words.pointing.contains($0) }.filter { !isSmall($0) }
            return (1...4).contains(thing.count) && thing.contains(where: Words.playing.contains) ? said[i...].joined(separator: " ") : nil
        }
        let asks = line.range(of: #"^(please )?(can|could|would|will) you "#, options: .regularExpression) != nil
        guard let j = all.indices.first(where: { $0 > i && !isSmall(all[$0]) && !Self.meansStop(all[$0]) && !(asks && $0 <= i + 3 && Words.canYou.contains(all[$0])) }) else { return nil }
        // "Stop doing that", "stop when it is full", "stop, don't send it", "stop, look what you did" are about what we do.
        if (all[j].hasSuffix("ing") && all[j] != "bring") || Words.afterAStop.contains(all[j]) || Words.dont.contains(all[j]) || all[j...].contains(where: Words.aboutUs.contains) { return nil }
        let wish = said[j...].joined(separator: " ")
        // "Stop! Close the window!" is said in every home. Only a tab, a file or an app is surely ours.
        if closesAtHome(wish) { return nil }
        switch match(wish, isFinal: true, map: nil) {
        case .act, .prepare, .control(.undo): return wish
        case .control: return nil
        // "Stop send" is half of "stop sending", and "stop, HandsFlight" says who should stop.
        default: return Text.words(wish).count > 1 && Text.words(Text.clean(wish)) != [OurName.word] && (address(wish) == .request || isForComputer(wish, isFinal: true)) ? wish : nil
        }
    }

    private func closesAtHome(_ wish: String) -> Bool {
        Closing.isSaid(in: wish) && !Text.words(Text.clean(wish)).map(Text.fold).contains { Words.onlyOnAMac.contains($0) || Words.dont.contains($0) } && apps(in: wish).isEmpty
    }
    /// How many words in front say "wait". Nil when nothing stands behind them.
    private func pauseWords(_ said: [String]) -> Int? {
        (1...6).last { $0 < said.count && match(said[..<$0].joined(separator: " "), isFinal: true, map: nil) == .control(.pause) }
    }

    public func holding(_ text: String) -> Holding? {
        guard text.count <= 200, match(text, isFinal: true, map: nil) != .control(.pause) else { return nil }
        let said = text.split(whereSeparator: \.isWhitespace).map(String.init)
        // "Pause the music" is a wish as a whole.
        if Text.clean(said.first ?? "").lowercased() == "pause", said.count <= 6, said.contains(where: { Words.playing.contains(Text.fold(Text.clean($0).trimmingCharacters(in: .punctuationCharacters))) }) || !apps(in: text).isEmpty, said[0].last?.isLetter == true { return nil }
        if let i = pauseWords(said) { return Holding(.pause, closesAtHome: closesAtHome(said[i...].joined(separator: " "))) }
        let plain = said.map { Text.fold(Text.clean($0).trimmingCharacters(in: .punctuationCharacters)) }
        // "Oh no!"
        let i = plain.firstIndex { Words.no.contains($0) || (!["oh", "ah", "oops"].contains($0) && !Words.interjection.contains($0) && !Words.filler.contains($0)) } ?? 0
        let j = plain[i...].firstIndex { !Words.no.contains($0) } ?? plain.count
        guard j > i, j < plain.count else { return nil }
        return Holding(.no, closesAtHome: closesAtHome(said[j...].joined(separator: " ")))
    }

    public func pausing(_ text: String) -> Pausing? {
        guard text.count <= 200 else { return nil }
        let said = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let i = pauseWords(said) else { return nil }
        let isLong = !said[..<i].contains { ["second", "sec", "seconds", "minute", "minutes", "moment"].contains(Text.clean($0).trimmingCharacters(in: .punctuationCharacters)) }
        let spoken = { (s: ArraySlice<String>) in " " + s.map { Text.clean($0).trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }.joined(separator: " ") + " " }
        let rest = Array(said[i...].drop { ["and", "because", "cause", "please", "now", "as", "so", "well"].contains(Text.clean($0).trimmingCharacters(in: .punctuationCharacters)) })
        let line = spoken(rest[...])
        guard line.count > 2 else { return nil }
        let has = { (p: String) in line.range(of: p, options: .regularExpression) != nil }
        if has(#"^ (i'm|i am|we're|we are) not (done|ready|finished|sure)( yet| about (it|that|this))? $"#) { return .busy }
        // "Until I say so", "for five minutes", "all".
        let more = has(#" (and|then|but|instead) "#)
        if !more, has(#"^ (until|till) (i|we|he|she|they|my|you hear|\d+|tomorrow|tonight|later|noon|morning|evening|lunch|dinner|after|next \S+) "#) || has(#"^ (for )?(\S+ ){0,2}(second|minute|hour|moment|while|bit)s? $"#) || line == " all " { return .busy }
        // "Wait, don't send it": what they do not want is good to know later.
        if !more, has(#"^ (don't|dont|do not|never(?! mind)|not yet|not now) "#), !has(#" (just|only|use|make) "#) { return .remark }
        // Who begins with "pause" wants us to pause, whatever comes behind it, unless that is a wish. "Pause the music" is one.
        let isPause = Text.words(Text.clean(said[0])) == ["pause"]
        // "Pause for lunch".
        if !more, isPause, said.count > 2, said[1].lowercased() == "for", !said.contains(where: { Words.playing.contains(Text.fold(Text.clean($0))) }) { return .busy }
        let isApart = said[0].last.map { ",.!;:".contains($0) } ?? false
        let first = rest.first.map { Text.words(Text.clean($0)).joined() } ?? ""
        let isRemark = isPause && (isApart || (rest.count > 2 && !["the", "my", "this", "that", "your"].contains(first))) && !Words.playing.contains(first) && apps(in: text).isEmpty
        let fallback: Pausing? = isRemark && !asksForWork(line.trimmingCharacters(in: .whitespaces)) && address(line) != .request && !has(#"^ (then|i want|i need) "#) ? .remark : nil
        guard !Words.objections.contains(where: { line.contains(" \($0) ") }) else { return fallback }
        // "I need to change the title" is a wish, and "I need to get the door" is none.
        if let r = line.range(of: Self.busy, options: .regularExpression) {
            let act = line[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if act.hasPrefix("you ") || act.contains(" you ") { return nil }
            if act.range(of: #"^(just |quickly |first )*(check|look|think|read|see|do|finish|find)\b"#, options: .regularExpression) != nil { return more ? nil : act.contains(" ") ? .remark : .busy }
            return asksForWork(act) ? nil : act.range(of: #"^(answer|get|take|open) (the|my|this|a) (phone|door|call|doorbell)|^(go|talk|speak|leave|eat|drink|run)( now| soon| out)?$"#, options: .regularExpression) != nil ? .busy : .remark
        }
        // After "just a second" these are for somebody in the room.
        return isLong && has(Self.reason) && !has(#" (too|also|as well) "#) && !asksForWork(line.trimmingCharacters(in: .whitespaces)) ? (has(#" (coming|waiting|asking|going|getting|guests|visitors|here)( \S+)+ $"#) ? .remark : .busy) : fallback
    }
    private static let busy = #"^ ((i|we) (need to|have to|want to|got to|gotta|wanna|must|should|will|am going to|are going to)|(i've|we've) got to|i'll|we'll|i'm going to|let me|let us|let's) "#
    /// Only what takes them away. "My name is spelled with a K" and "she is called Priya" are about the work.
    /// "Wait there" is a pause, so "there is someone at the door" may begin with "is".
    private static let reason = #"^ (is )?((i'm|i am|we're|we are) (on (the|a|my) (phone|call)|busy|thinking|talking|eating|driving|cooking|coming back|going|getting|in a (call|meeting))|((he|she|they|someone|somebody|there|the|my|our) ?\w*|(he|she|someone|somebody|there)'s)( (is|are|has|have|someone|somebody))* (at the door|here|calling|ringing|knocking|crying|asking|talking|waiting|coming|back|home|boiling|barking)|i need (a|one|some) (second|sec|minute|moment|break|time|coffee|water)|we have (guests|visitors|company)|the (phone|door|doorbell|bell) )\b"#
    private func asksForWork(_ text: String) -> Bool {
        switch match(text, isFinal: true, map: nil) {
        case .none: isForComputer(text, isFinal: true)
        default: true
        }
    }

    /// "Halt", "ruko", "no no no": nothing else is said.
    private static func isHalt(_ text: String, isFinal: Bool) -> Bool {
        let all = Text.words(Text.clean(text)).map(Text.fold)
        let said = all.indices.filter { $0 == 0 || all[$0] != all[$0 - 1] }.map { all[$0] }
        // "No no no" is more than the "no" to a question.
        if isFinal, all.count >= 3, said.count == 1, Words.no.contains(said[0]) { return true }
        // "Das ist falsch, hör auf": it is the last thing they say.
        let whole = said.joined(separator: " ")
        if isFinal, said.count > 1, said.count <= 12, !said.contains(where: Words.typing.contains), Words.haltAtTheEnd.contains(where: { whole.hasSuffix(" " + $0) && !Words.dont.contains(String(whole.dropLast($0.count + 1).split(separator: " ").last ?? "")) }) { return true }
        // "Stop and don't do anything."
        if isFinal, let first = said.first, meansStop(first), Words.haltAlone.contains(said.dropFirst().drop { Words.joiner.contains($0) }.joined(separator: " ")) { return true }
        return [whole, bare(said), bare(said.filter { !Words.interjection.contains($0) })].contains {
            Words.halt.contains($0) || (isFinal && Words.haltAlone.contains($0)) || (!$0.contains(" ") && meansStop($0))
        }
    }

    /// Without polite words, sounds, and a "no" in front of it: "vendam niruthu", "bitte hör auf", "no wait".
    private static func bare(_ words: [String]) -> String {
        var t = " " + words.joined(separator: " ") + " "
        for p in Words.polite { t = t.replacingOccurrences(of: " \(p) ", with: " ") }
        var w = t.split(separator: " ").map(String.init).filter { !Words.filler.contains($0) && !Words.politeness.contains($0) && !Words.noise.contains($0) }
        while w.count > 1, Words.no.contains(w[0]) || Words.noise.contains(w[0]) { w.removeFirst() }
        return once(w.indices.filter { $0 == 0 || w[$0] != w[$0 - 1] }.map { w[$0] }).joined(separator: " ")
    }

    /// "Please stop doing that now", "adha ippo udane niruthu". "Stop when you reach the end" is for later, and "the bus stop" is a thing.
    private static func stopsAll(_ words: [String], isFinal: Bool) -> Bool {
        guard let i = words.firstIndex(where: meansStop) else { return false }
        if words[..<i].allSatisfy({ Words.beforeAStop.contains($0) }) { return !(i + 1 < words.count && Words.later.contains(words[i + 1])) }
        if let t = words.firstIndex(where: Words.typing.contains) {
            // "Write a sign that says stop" is a text. "No, don't write that, stop" is not.
            return isFinal && t < words.count - 1 && meansStop(words.last!) && !isThing(words, words.count - 1) && (words[..<t].contains(where: Words.against.contains) || (t > 0 && words.contains("wrong")) || words.dropLast().contains { Words.negation.contains($0) && $0.count > 5 })
        }
        if words[i] != "stop", words.count <= 7, words[(i + 1)...].allSatisfy(Words.stopTail.contains) { return true }
        // "You are deleting the wrong thing, stop." In a panic the word comes last.
        let end = words.lastIndex { !Words.stopTail.contains($0) && !Words.politeness.contains($0) && !Words.filler.contains($0) } ?? 0
        return meansStop(words[end]) && !isThing(words, end) && !isTheirs(words, end) && (isFinal || (end > 0 && meansStop(words[end - 1])))
    }
    /// "He told her to stop", "show me where the trams stop". "I want you to stop" is for us.
    private static func isTheirs(_ words: [String], _ i: Int) -> Bool {
        guard i > 0 else { return false }
        // "Add that they have to stop", "ask Arun when they stop". Nothing looser: "add nothing she is wrong stop" is for us.
        if let first = words.first(where: { !Words.politeness.contains($0) && !Words.filler.contains($0) }), Words.forAText.contains(first),
           let o = words[max(0, i - 3)..<i].lastIndex(where: Words.others.contains), words[(o + 1)..<i].allSatisfy(Words.haveTo.contains), o + 1 < i || (o > 0 && Words.whenWhere.contains(words[o - 1])),
           !words[..<i].contains(where: { $0.hasPrefix("you") }) { return true }
        // "It needs to stop", "how do I make it stop", "tell it to stop".
        if (2...3).contains(where: { i >= $0 && Words.itShould.contains(words[(i - $0)..<i].joined(separator: " ")) }) { return false }
        // "Can you find out where the buses stop": only a "you" behind the "where" is us.
        if let j = words[..<i].lastIndex(where: Words.whenWhere.contains), j == 0 || Words.beforeWhenWhere.contains(words[j - 1]), !words[j...i].contains(where: { $0.hasPrefix("you") || $0 == "wrong" }) { return true }
        return Words.beforeTheirStop.contains(words[i - 1]) && !words[..<i].contains(where: Words.wishing.contains)
    }
    /// "The next bus stop", "a full stop".
    private static func isThing(_ words: [String], _ i: Int) -> Bool { i > 0 && Words.beforeAThing.contains(words[i - 1]) && !Words.beforeAStop.contains(words[i - 1]) }

    /// "Stop", "no", "cancel": said after half a sentence, it ends that sentence and is not a part of it.
    public func standsAlone(_ text: String) -> Bool {
        switch match(text, isFinal: true, map: nil) {
        case .control(.stop), .control(.no), .control(.pause), .control(.sleep): true
        default: false
        }
    }

    /// A command names what to do: first in English, anywhere in Tamil. Everything else could be talk between people.
    public func address(_ text: String) -> Address {
        let segments = Self.segments(text), words = segments.flatMap { $0 }
        if words.allSatisfy(Words.noise.contains) { return .noise }
        if words.contains(where: Words.tell.contains) || words.first == OurName.word { return .request }
        // "send pannitten" tells what is already done.
        if words.contains(where: { w in Words.told.contains { Text.begins(w, $0) } }) { return .unsure }
        return segments.contains { s in s.first { !Words.leadIn.contains($0) }.map(Words.command.contains) ?? false } ? .request : .unsure
    }

    /// Any form of the Tamil verb, except those that say not to: "நிறுத்தாதே", "niruthadha".
    private static func meansStop(_ word: String) -> Bool {
        Words.stop.contains(word) || (Text.begins(word, "நிறுத்") && !Text.begins(word, "நிறுத்தா")) || (word.hasPrefix("nirut") && !word.hasPrefix("niruta"))
    }

    // MARK: words

    /// Sentences, each as folded words. A hyphenated Tamil case ending ("Safari-a") is dropped here.
    static func segments(_ text: String) -> [[String]] {
        var out: [[String]] = [], current: [String] = []
        var cleaned = Text.clean(text)
        // "github dot com" is joined before folding, which would change the spelling of the name.
        if cleaned.contains(" dot ") {
            for tld in ["com", "in", "org", "net", "io", "ai"] { cleaned = cleaned.replacingOccurrences(of: " dot \(tld)", with: ".\(tld)") }
        }
        for raw in cleaned.split(whereSeparator: \.isWhitespace) {
            var piece = Substring(raw)
            let ends = piece.last.map { ".,!?;…".contains($0) } ?? false
            while let c = piece.last, ".,!?;…".contains(c) { piece = piece.dropLast() }
            var parts = piece.split(separator: "-")
            if parts.count > 1, ["a", "ai", "ah", "ya", "yai", "ku", "kku", "la", "ஐ"].contains(String(parts.last!)) { parts.removeLast() }
            for part in parts {
                if part.contains("."), part.split(separator: ".").count > 1, part.allSatisfy({ $0.isASCII }) {
                    current.append(String(part))
                } else {
                    current += Text.words(String(part)).map { Text.fold(Text.plainTamil($0)) }
                }
            }
            if ends, !current.isEmpty { out.append(current); current = [] }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// Stop must be the whole sentence, or clearly set apart at its end. "bus stop" and "stop the music" are not it.
    private func isStop(_ segment: [String]) -> Bool {
        var w = segment
        while let l = w.last, Words.stopTail.contains(l) { w.removeLast() }
        guard let last = w.last else { return false }
        if w.count >= 2, w[w.count - 2] == "stop", last == "scroling" { w.removeLast(); w[w.count - 1] = "stop" }
        else if w.count == 2, Words.scroll.contains(w[0]), Words.stop.contains(last) { return true }
        guard let core = w.last, Words.stop.contains(core) else { return false }
        let before = w.dropLast()
        if before.allSatisfy({ Words.interjection.contains($0) || Words.stop.contains($0) || Words.stopTail.contains($0) }) { return true }
        guard let previous = before.last, Words.beforeStop.contains(previous) || Words.stop.contains(previous) else { return false }
        return !before.contains(where: Words.typing.contains)
    }

    private func control(_ words: [String]) -> ControlWord? {
        let strict = words.filter { !Words.politeness.contains($0) }.joined(separator: " ")
        if Words.yes.contains(strict) { return .yes }
        if Words.no.contains(strict) { return .no }
        // "No no no", "illa illa illa".
        let all = words.filter { !Words.politeness.contains($0) }
        if all.count > 1, Set(all).count == 1, Words.no.contains(all[0]) { return .no }
        let loose = words.filter { !Words.filler.contains($0) }.joined(separator: " ")
        if Words.sleep.contains(loose) { return .sleep }
        // "Pause the" goes on: "… music".
        if let last = words.last, words.count > 1, Words.beforeANoun.contains(last) { return nil }
        if Words.pause.contains(loose) || Words.pause.contains(Self.bare(words)) || Self.waitsAWhile(words) || Self.waitsTwice(words) { return .pause }
        if Words.resume.contains(loose) { return .resume }
        if Words.undo.contains(loose) { return .undo }
        if Words.remember.contains(strict) { return .remember }
        if Words.forget.contains(strict) { return .forget }
        return nil
    }

    /// "Pause it now", "wait a little", "can you pause for a moment". "Pause the music" and "wait for Anna" are more than that.
    private static func waitsAWhile(_ words: [String]) -> Bool {
        let w = words.filter { !Words.politeness.contains($0) && !Words.filler.contains($0) }.drop { Words.beforeAWait.contains($0) }
        guard let first = w.first, first == "pause" || first == "wait" || w.starts(with: ["hold", "on"]) || w.starts(with: ["hold", "it", "for"]) else { return false }
        // "Wait, the second one" is a correction.
        if w.last == Text.fold("one"), w.dropLast().last == Text.fold("second") { return false }
        return w.dropFirst().allSatisfy { Words.aWhile.contains($0) }
    }
    /// "Hold on one second", "oru nimisham iru": two of them.
    private static func waitsTwice(_ words: [String]) -> Bool {
        words.count > 1 && words.count < 8 && words.indices.dropFirst().contains { i in Words.pause.contains(words[..<i].joined(separator: " ")) && Words.pause.contains(words[i...].joined(separator: " ")) }
    }

    private typealias Cut = (head: [String], rest: [String])

    /// "Open Notes. Write hello." A sentence that is a command of its own needs no joining word behind it.
    private func firstSentence(_ segments: [[String]], _ map: ScreenMap?) -> Cut? {
        let all = segments.map { s in s.filter { !Words.filler.contains($0) } }.drop { $0.allSatisfy(Words.opener.contains) }
        guard let head = all.first, case let rest = all.dropFirst().flatMap({ $0 }), !rest.isEmpty, simple(head, map: map) != nil else { return nil }
        return (head, rest)
    }

    /// The first part of a two-part request and what follows, or nil when there is only one part.
    private func cut(_ words: [String]) -> Cut? {
        func at(_ i: Int, from j: Int) -> Cut? { i > 0 && j < words.count ? (Array(words[..<i]), Array(words[j...])) : nil }
        if let i = words.firstIndex(where: Words.joiner.contains), let c = at(i, from: i + 1) { return c }
        // "after that" goes on. Any other "after" is a condition.
        if let i = words.firstIndex(of: "after"), i + 1 < words.count, Words.that.contains(words[i + 1]), let c = at(i, from: i + 2) { return c }
        if let i = words.firstIndex(where: Words.gerund.contains), let c = at(i, from: i + 1) { return c }
        if let i = words.firstIndex(where: Words.opened.contains), let c = at(i, from: i + 1) { return (c.head + ["open"], c.rest) }
        // Where the verb comes last, it ends the first part: "Safari open pannu youtube search pannu".
        if let i = words.firstIndex(where: Words.openVerb.contains), i > 0 {
            let isTold = i + 1 < words.count && Words.pannu.contains(words[i + 1]), end = i + (isTold ? 2 : 1)
            if let c = at(end, from: end), isTold || c.rest.contains(where: Words.laterVerb.contains) { return c }
        }
        if Words.openVerb.contains(words[0]) {
            if let i = words.firstIndex(where: Words.laterVerb.contains), i >= 2 { return at(i, from: i) }
            if let i = words.firstIndex(where: Words.making.contains), i >= 2, i < words.count - 1 { return at(i, from: i) }
        }
        return nil
    }

    /// A condition, a later time or a "not": then the first part may not be meant for now, and the brain reads all of it.
    /// What stands behind "write" is mostly the text itself: "open Notes and write that I am not coming".
    private static func putsOff(_ words: [String]) -> Bool {
        if words.contains(where: { w in Words.condition.contains(w) || Words.asSoonAs.contains { w.count > $0.count + 1 && w.hasSuffix($0) } }) { return true }
        // "Notes open panni irukku" tells how things are.
        if let f = words.first, Text.begins(f, "iruk") || Text.begins(f, "இருக்") { return true }
        if words.last == "first" || zip(words, words.dropFirst()).contains(where: { $0 == "but" && $1 == "first" }) { return true }
        let writes = words.firstIndex(where: Words.writing.contains) ?? words.count
        if words[..<writes].contains(where: { Words.negation.contains($0) || takesBack.contains($0) || $0 == "but" }) || words.last.map(takesBack.contains) == true { return true }
        guard let time = words.firstIndex(where: Words.laterTime.contains) else { return false }
        return time < writes || !words[writes..<time].contains(where: Words.tellsWhat.contains)
    }

    /// "open Notes, no, Mail" means Mail.
    private func corrected(_ all: [String]) -> Action? {
        guard let i = all.lastIndex(where: Self.takesBack.contains), i > 0, i < all.count - 1 else { return nil }
        let before = all[..<i].filter { !Words.filler.contains($0) && !Self.takesBack.contains($0) }
        let after = all[(i + 1)...].filter { !Words.filler.contains($0) }
        guard !after.contains(where: Words.negation.contains), case .openApp? = open(before),
              let action = open(after) ?? open(["open"] + after), case .openApp = action else { return nil }
        return action
    }
    private static let takesBack = Set(["no", "illa", "illai", "sorry", "இல்ல", "இல்லை", "சாரி"].map(Text.fold))

    // MARK: one request

    private func simple(_ words: [String], map: ScreenMap?) -> Action? {
        keyPress(words, map) ?? scroll(words) ?? click(words, map) ?? open(words)
    }

    private func keyPress(_ words: [String], _ map: ScreenMap?) -> Action? {
        var w = words
        while let l = w.last, Words.pannu.contains(l), w.count > 1 { w.removeLast() }
        guard let known = Words.keys[w.joined(separator: " ")] else { return nil }
        let combo = OS.here == .windows ? Words.onWindows[known] ?? known : known
        // Cmd+W closes the whole window where there are no tabs.
        if combo == "cmd+w", let map, !Self.tabbed.contains(map.bundleID), !map.elements.contains(where: { $0.role == "tab" }) {
            return nil
        }
        return .key(combo)
    }

    private static let tabbed: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.Browser",
        "com.brave.Browser", "com.apple.Terminal", "com.apple.finder", "com.microsoft.VSCode", "com.apple.dt.Xcode",
        "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe", "vivaldi.exe", "arc.exe", "windowsterminal.exe", "explorer.exe", "notepad.exe", "code.exe", "cursor.exe", "devenv.exe",
    ]

    private func scroll(_ words: [String]) -> Action? {
        var direction: ScrollDirection?, amount = Self.scrollNormal, moves = false
        for (i, w) in words.enumerated() {
            let d: ScrollDirection? = Words.down.contains(w) ? .down : Words.up.contains(w) ? .up
                : Words.left.contains(w) ? .left : Words.right.contains(w) ? .right : nil
            if let d { guard direction == nil else { return nil }; direction = d }
            else if Words.scroll.contains(w) || Words.go.contains(w) { moves = true }
            else if w == "litle" || w == "bit" { amount = Self.scrollLittle }
            else if Words.lot.contains(w) { amount = Self.scrollLot }
            else if let n = Int(w), (1...50).contains(n) { amount = n }
            else if w == "a", i + 1 < words.count, ["litle", "bit", "lot"].contains(words[i + 1]) { continue }
            else if !Words.pannu.contains(w), !Words.side.contains(w) { return nil }
        }
        guard moves, let direction else { return nil }
        return .scroll(direction, amount: amount, at: nil)
    }

    private func click(_ words: [String], _ map: ScreenMap?) -> Action? {
        guard let map else { return nil }
        var w = words
        if let l = w.last, Words.pannu.contains(l) { w.removeLast() }
        if let f = w.first, Words.click.contains(f) {
            w.removeFirst()
            if w.first == "on" { w.removeFirst() }
        } else if let l = w.last, Words.click.contains(l) {
            w.removeLast()
        } else {
            return nil
        }
        if w.first == "te" { w.removeFirst() }
        if w.last == "buton" { w.removeLast() }
        guard !w.isEmpty, !w.contains(where: Words.neverClick.contains) else { return nil }
        let wanted = w.joined(separator: " ")
        let hits = map.elements.filter { $0.enabled && Text.words(Text.clean($0.label)).map(Text.fold).joined(separator: " ") == wanted }
        guard hits.count == 1, let hit = hits.first else { return nil }
        let surface = Surface(bundleID: map.bundleID, appName: map.appName, windowTitle: map.windowTitle)
        guard Risk.click(hit, on: surface) == nil else { return nil }
        return .click(.element(hit.id))
    }

    private func open(_ words: [String]) -> Action? {
        var w = Array(words.drop(while: Words.opener.contains))
        if w.count > 2, Words.asking.contains(w[0]), w[1] == "you" { w.removeFirst(2) }
        var verb = false
        if let f = w.first, Words.openVerb.contains(f) {
            w.removeFirst(); verb = true
            if let p = w.first, Words.pannu.contains(p) { w.removeFirst() }
            if w.first == "to" { w.removeFirst() }
        } else if w.count > 2, w[0] == "go", w[1] == "to" {
            w.removeFirst(2); verb = true
        } else {
            if let l = w.last, Words.pannu.contains(l) { w.removeLast() }
            if let l = w.last, Words.openVerb.contains(l) {
                w.removeLast(); verb = true
            } else if w.count > 2, Words.go.contains(w[w.count - 1]), w[w.count - 2] == "ku" {
                w.removeLast(2); verb = true
            }
        }
        if w.first == "te" { w.removeFirst() }
        guard verb, !w.isEmpty, w.count <= 4 else { return nil }
        // "whats app" is a name; "Safari app" is a name followed by the word "app".
        if let app = apps.match(w) { return .openApp(app) }
        if w.count > 1, w.last == "ap" { w.removeLast() }
        if let app = apps.match(w) { return .openApp(app) }
        if let host = Words.sites[w.joined(separator: " ")] { return .openURL("https://\(host)") }
        if w.count == 1, let dot = w[0].lastIndex(of: "."), ["com", "in", "org", "net", "io", "ai"].contains(String(w[0][w[0].index(after: dot)...])),
           w[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) {
            return .openURL("https://\(w[0])")
        }
        return nil
    }
}
