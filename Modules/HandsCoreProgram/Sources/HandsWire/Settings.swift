import Foundation
import HandsBrain
import HandsCore

/// What the person has chosen. The shell keeps it and sends it.
struct Settings: Sendable {
    var provider: ProviderConfig?
    var ears: Fields
    /// For speech that costs when thinking does not.
    var dailyUSD: Double
    var confirmSeconds: Double
    var privateApps: [String], ownShortcuts: [String]
    /// What is wrong with the settings, for the person. While it is set, nothing is looked at and no session starts.
    var problem: String?
    /// For the day's spending and the log.
    var folder: URL?

    init(_ f: Fields) {
        provider = f.inner("provider").flatMap(Self.config)
        ears = f.inner("ears") ?? Fields()
        dailyUSD = f.inner("provider")?.number("dailyLimitUSD") ?? 0.50
        confirmSeconds = f.number("confirmSeconds").flatMap { $0 > 0 ? $0 : nil } ?? 20
        // A list that cannot be read must never count as an empty one.
        privateApps = f.strings("privateApps")
        if let given = f.all["privateApps"], !(given is [String]) {
            problem = "The list of private apps in settings.json is not a list of names. Correct it, then start HandsFlight again."
        }
        ownShortcuts = f.strings("ownShortcuts").map(Shortcut.inner)
        folder = f.string("folder").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The address and the name of a key, and what we know about such a server. Never the key.
    static func config(_ f: Fields) -> ProviderConfig? { f.string("model").flatMap { config(f, model: $0) } }
    static func config(_ f: Fields, model: String) -> ProviderConfig? {
        guard let address = f.string("baseURL") else { return nil }
        return .known(name: f.string("name") ?? address, address: address, model: model, key: f.string("keyName").map { .init(file: "", name: $0) },
                      usdPerTask: f.number("taskLimitUSD") ?? 0.05, usdPerDay: f.number("dailyLimitUSD") ?? 0.50,
                      info: f.inner("info").flatMap(ModelInfo.init), privateOnly: !f.isOn("mayKeep"), live: f.string("live"))
    }
}

extension ModelInfo {
    /// The shell keeps an entry of our list as it is and sends it back with the settings.
    init?(_ f: Fields) {
        guard let id = f.string("id") else { return nil }
        self.init(id: id, name: f.string("name"), seesPictures: f.isOn("seesPictures"), thinking: Thinking(rawValue: f.text("thinking")) ?? .never,
                  lowestEffort: f.string("lowestEffort"), usdIn: f.number("usdIn"), usdOut: f.number("usdOut"), usdCachedIn: f.number("usdCachedIn"))
    }
    var fields: [String: Any] {
        Fields.filled(["id": id, "name": name, "seesPictures": seesPictures, "thinking": thinking == .never ? nil : thinking.rawValue, "lowestEffort": lowestEffort,
                       "usdIn": usdIn, "usdOut": usdOut, "usdCachedIn": usdCachedIn, "free": isFree])
    }
}

extension SessionSnapshot {
    /// Everything the pill shows, with the keys as they are called on Windows.
    var fields: [String: Any] {
        func say(_ s: String) -> String { Shortcut.shownInside(s) }
        let q: [String: Any]? = question.map {
            Fields.filled(["id": $0.id.uuidString, "text": say($0.text), "say": $0.say, "expires": $0.expires, "area": $0.place.flatMap(Fields.list)])
        }
        let n: [String: Any]? = note.map {
            Fields.filled(["id": $0.id.uuidString, "kind": $0.kind == .answer ? "answer" : "question", "text": say($0.text), "heard": $0.heard, "area": $0.place.flatMap(Fields.list)])
        }
        return Fields.filled(["phase": phase.rawValue, "heard": heard, "caption": say(caption), "question": q, "note": n,
                              "level": level.isFinite ? Double(level) : 0, "steps": steps, "startedAt": startedAt, "usd": usd.isFinite ? usd : 0,
                              "at": point.map(Fields.list), "problem": problem.map(say), "unsure": unsure, "wantsSilence": wantsSilence, "deaf": deaf,
                              "opening": opening, "silent": silent, "canGoOn": canGoOn, "watching": watching, "receipt": receipt,
                              "canRemember": canRemember, "fromMemory": fromMemory])
    }
}

extension Job {
    /// A line of the list. The steps are nobody's business but ours.
    var fields: [String: Any] {
        Fields.filled(["id": id.uuidString, "words": words, "app": appName, "made": made.timeIntervalSince1970.rounded(), "lastRun": lastRun?.timeIntervalSince1970.rounded(),
                       "runs": runs, "off": isOff])
    }
}
