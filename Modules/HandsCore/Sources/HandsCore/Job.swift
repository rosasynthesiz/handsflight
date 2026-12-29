import Foundation

/// A request that was done once and that the person had us remember. It runs again without the model.
public struct Job: Codable, Equatable, Sendable, Identifiable {
    public static let mostSteps = 8
    public let id: UUID
    /// As the person said it.
    public var words: String
    /// The app that it works in.
    public var appName: String, bundleID: String
    public var steps: [JobStep]
    public var made: Date, lastRun: Date?
    public var runs = 0
    /// Runs in a row in which the model had to take over.
    public var fails = 0
    /// After two of them the model does the task again, until the person has it remembered once more.
    public var isOff = false

    public init(id: UUID = UUID(), words: String, appName: String, bundleID: String, steps: [JobStep], made: Date = Date()) {
        self.id = id; self.words = words; self.appName = appName; self.bundleID = bundleID; self.steps = steps; self.made = made
    }

    /// Two requests with the same key are the same: only capitals, spaces, our name in front and the signs of a sentence may differ.
    public static func key(_ words: String) -> String {
        let all = OurName.joined(words).split(whereSeparator: \.isWhitespace).map { bare($0.precomposedStringWithCanonicalMapping.lowercased()) }.filter { !$0.isEmpty }
        return (all.first == OurName.word ? all.dropFirst() : all[...]).joined(separator: " ")
    }
    /// Without the signs of a sentence at its ends, and without quotes and brackets. Every other sign counts: "3.5" is not "35", "-5" is not "5",
    /// "a.b" is not "ab", and "5 + 3" is not "5 - 3".
    private static func bare(_ word: String) -> String {
        let all = word.unicodeScalars.filter { !"\"'’‘“”„«»‹›()[]{}¿¡「」『』".unicodeScalars.contains($0) }
        func isEnd(_ c: Unicode.Scalar) -> Bool { ".,;:!?…।。，、；：！？؟،۔".unicodeScalars.contains(c) }
        guard var from = all.firstIndex(where: { !isEnd($0) }), let to = all.lastIndex(where: { !isEnd($0) }) else { return "" }
        // ".5" is a number.
        if from > all.startIndex, all[from].properties.numericType != nil, [".", ","].contains(all[all.index(before: from)]) { from = all.index(before: from) }
        var kept = String.UnicodeScalarView(); kept.append(contentsOf: all[from...to])
        return String(kept)
    }

    /// - Parameter well: it came to its end without the model.
    mutating func ran(well: Bool, at now: Date) {
        lastRun = now; runs += 1
        fails = well ? 0 : fails + 1
        isOff = fails >= 2
    }
}

public struct JobStep: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case open, click, fill, type, key }
    public var kind: Kind
    /// The app that it is done in. For `open`, the one that comes to the front.
    public var bundleID: String
    /// The name of the app, the key, or what is written: only words of the request itself.
    public var text: String?
    /// What is pressed or filled. For `type`, and for a key such as Return, what has the focus.
    public var control: JobControl?
    /// The exact name of the window, as a number, when the step belongs in this one and no step before has opened it.
    public var window: UInt32?
    /// What had the focus, as a number, when the words name it: "Archive" in the toolbar works on the chosen line.
    public var focus: UInt32?
    /// It was written into an empty text. A text of somebody is not to be written into.
    public var isIntoEmpty = false
    /// What showed that it had worked. One of them is enough.
    public var signs: [JobSign]
    public init(_ kind: Kind, in bundleID: String, text: String? = nil, control: JobControl? = nil, signs: [JobSign] = []) {
        self.kind = kind; self.bundleID = bundleID; self.text = text; self.control = control; self.signs = signs
    }
}

/// How a control is found again: by its kind and its exact name. The rest only counts when several have that name.
public struct JobControl: Codable, Equatable, Sendable {
    public var role: String, label: String
    /// No other control had this name.
    public var isAlone: Bool
    /// The exact names of what stood next to it: "Invoice 12" is not "Invoice 13".
    public var around: [UInt32]
    /// The exact name of what stood above it, when the words name it.
    public var above: UInt32?
    /// Its middle, as a part of the window: 0 to 1.
    public var x: Double, y: Double
    public init(role: String, label: String, isAlone: Bool = true, around: [UInt32] = [], x: Double = 0, y: Double = 0) {
        self.role = role; self.label = label; self.isAlone = isAlone; self.around = around; self.x = x; self.y = y
    }
}

/// Something on the screen, known by its kind and its name. The name is kept as a number, so that what else was on the screen cannot be read
/// in the file. Digits count as one and the same: "Inbox 3" is "Inbox 4".
public struct ScreenMark: Codable, Hashable, Sendable {
    public var role: String, name: UInt32
    public init(_ e: UIElement) { self.init(role: e.role, label: e.label) }
    public init(role: String, label: String) { self.role = role; name = Self.number(String(label.map { $0.isNumber ? "0" : $0 })) }
    /// The same in every run of the program, unlike `hashValue`.
    public static func number(_ text: String) -> UInt32 {
        text.precomposedStringWithCanonicalMapping.utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
}

/// What shows that a step has worked. It must not have been so before the step.
public enum JobSign: Codable, Equatable, Sendable {
    /// The app is in front.
    case front
    /// The words are in the field.
    case written
    /// It has come, it has gone, or there is another number in its name.
    case came(ScreenMark), gone(ScreenMark), counted(ScreenMark)
    /// A control has this value now, such as a tick, or the choice of a pop-up menu.
    case turned(ScreenMark, UInt32)
    /// It has the focus.
    case focus(ScreenMark)
    /// Another window, or one with another title.
    case window
    /// The text that has the focus is empty now.
    case emptied
    /// Anything in the list. Only for a step that was done together with others, where nobody saw which of them did what.
    case anything
}
