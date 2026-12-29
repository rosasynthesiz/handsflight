import Foundation

/// A model that watches the screen while a task runs: the usual one, or a live one over a line that stays open.
public struct LiveModel: Codable, Equatable, Identifiable, Sendable {
    /// How the screen gets there and how the answer comes back.
    public enum Way: String, Codable, Sendable {
        /// No line of its own: the usual model gets the pictures since its last answer together with each question.
        case steps
        /// Single pictures, which can be taken out again once they were seen. The answer is text.
        case pictures
        /// The pictures of a video. Such a model answers aloud, so it is given a function that it calls instead.
        case video
    }
    /// US dollars per million tokens. `output` is the price of the dearest kind that it may answer with.
    public struct Prices: Codable, Equatable, Sendable {
        public var text: Double, cachedText: Double, picture: Double, cachedPicture: Double, output: Double
        public init(text: Double, cachedText: Double, picture: Double, cachedPicture: Double, output: Double) {
            self.text = text; self.cachedText = cachedText; self.picture = picture; self.cachedPicture = cachedPicture; self.output = output
        }
        /// For a model whose price nobody has told us: a high guess, so that a money limit still holds.
        public static let assumed = Prices(text: 5, cachedText: 5, picture: 5, cachedPicture: 5, output: 25)
        public static let free = Prices(text: 0, cachedText: 0, picture: 0, cachedPicture: 0, output: 0)
    }

    /// The words that its service understands on an open line.
    public enum Dialect: String, Codable, Sendable { case openAI, google, qwen }

    public var id: String, name: String, way: Way, dialect: Dialect, prices: Prices?
    public init(id: String, name: String, way: Way = .pictures, dialect: Dialect = .openAI, prices: Prices? = nil) {
        self.id = id; self.name = name; self.way = way; self.dialect = dialect; self.prices = prices
    }

    /// The model that does the steps watches too. Works with every one that sees pictures, on this computer as well.
    public static let same = LiveModel(id: "same", name: "Same model", way: .steps)

    /// What a person can choose from. `seesPictures`: whether the usual model does.
    public static func offered(at address: String, seesPictures: Bool = true) -> [LiveModel] { (seesPictures ? [same] : []) + known(at: address) }

    /// The live ones we know at a service, the cheapest first. Prices of 2026-12-29.
    public static func known(at address: String) -> [LiveModel] {
        let mini = Prices(text: 0.6, cachedText: 0.06, picture: 0.8, cachedPicture: 0.08, output: 2.4)
        let full = Prices(text: 4, cachedText: 0.4, picture: 5, cachedPicture: 0.5, output: 24)
        let gemini = Prices(text: 0.75, cachedText: 0.75, picture: 1, cachedPicture: 1, output: 12)
        let host = URL(string: address)?.host()?.lowercased() ?? ""
        switch host {
        case "openrouter.ai":
            return [LiveModel(id: "openai/gpt-realtime-2.1-mini", name: "GPT Realtime 2.1 Mini", prices: mini),
                    LiveModel(id: "google/gemini-live-1", name: "Gemini Live 1", way: .video, prices: gemini),
                    LiveModel(id: "google/gemini-4-live", name: "Gemini 4 Live", way: .video, prices: gemini),
                    LiveModel(id: "google/gemini-3.8-live", name: "Gemini 3.8 Live", way: .video, prices: gemini),
                    LiveModel(id: "openai/gpt-realtime-2.1", name: "GPT Realtime 2.1", prices: full)]
        case "api.openai.com":
            return [LiveModel(id: "gpt-realtime-2.1-mini", name: "GPT Realtime 2.1 Mini", prices: mini),
                    LiveModel(id: "gpt-realtime-2.1", name: "GPT Realtime 2.1", prices: full)]
        case "generativelanguage.googleapis.com":
            return [("gemini-live-1", "Gemini Live 1"), ("gemini-4-live", "Gemini 4 Live"), ("gemini-3.8-live", "Gemini 3.8 Live")].map {
                LiveModel(id: $0.0, name: $0.1, way: .video, dialect: .google, prices: gemini)
            }
        // The dollar prices of Singapore, a little above those of China.
        case let h where h.hasPrefix("dashscope") && h.hasSuffix(".aliyuncs.com") || h.hasSuffix(".maas.aliyuncs.com"):
            return [LiveModel(id: "qwen3.8-omni-flash-realtime", name: "Qwen 3.8 Omni Flash Realtime", dialect: .qwen,
                              prices: Prices(text: 0.23, cachedText: 0.23, picture: 0.23, cachedPicture: 0.23, output: 0.7))]
        default: return []
        }
    }

    /// What the person chose. A name that we do not know belongs to a server that talks like OpenAI's.
    public static func chosen(_ id: String, at address: String) -> LiveModel? {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : ([same] + known(at: address)).first { $0.id == id } ?? LiveModel(id: id, name: id)
    }
}
