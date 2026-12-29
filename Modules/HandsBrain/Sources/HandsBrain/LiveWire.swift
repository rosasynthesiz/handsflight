import Foundation
import HandsCore

/// The words that go along an open line. Each kind of service has its own.
protocol LiveWire: Sendable {
    /// Whether the service speaks first. The others wait for us.
    var greets: Bool { get }
    /// Whether a picture or a question can be taken out of the talk again. What stays is paid for again with each answer.
    var forgets: Bool { get }
    /// What we wish for, before the first question.
    /// - Parameter plain: without the wishes that an older server may not know. Nil when nobody can wish twice on one line.
    func start(_ instructions: String, plain: Bool) -> [String: Any]?
    /// A look at the screen while the work goes on. Nothing is answered to it.
    func look(_ jpeg: Data, id: String, at time: String) -> [[String: Any]]
    /// The last one of these makes the model answer.
    /// - Parameter call: a call of our function that still waits for its result. The next question is that result.
    /// - Parameter rules: the instructions of the start, for a service that has no other place for a question.
    func ask(_ words: String, _ jpeg: Data?, id: String, answering call: String?, rules: String, maxTokens: Int) -> [[String: Any]]
    func drop(_ item: String) -> [String: Any]?
    /// Breaks off the answer that is under way, where the service can do that.
    var stop: [String: Any]? { get }
    func read(_ message: String) -> [LiveEvent]
    /// The largest picture, in letters of base64.
    var mostPicture: Int { get }
}

extension LiveWire { var mostPicture: Int { 10_000_000 } }

/// What a service says.
enum LiveEvent: Equatable {
    case greeted, ready
    case begun(String?)
    case text(String?, String)
    /// All that a call of our function holds.
    case called(answer: String?, call: String, lines: String)
    case done(LiveDone)
    /// The model no longer waits for the results of these calls.
    case cancelled([String])
    /// Numbers that came without an answer.
    case used(LiveUsed)
    /// What the session has cost since its start.
    case cost(Double)
    /// This line ends soon.
    case leaving
    case trouble(about: String?, String)
}

struct LiveDone: Equatable {
    var id: String?, status = "", why = ""
    /// Everything that this answer left in the talk.
    var items: [String] = []
    var calls: [Call] = []
    var usage: LiveUsed?
    struct Call: Equatable { var id: String, lines: String }
}

struct LiveUsed: Equatable {
    var input = 0, cached = 0, output = 0, pictures = 0, cachedPictures = 0
    func usd(_ p: LiveModel.Prices) -> Double {
        let text = max(0, input - pictures), cachedText = min(text, max(0, cached - cachedPictures)), old = min(pictures, cachedPictures)
        return (Double(text - cachedText) * p.text + Double(cachedText) * p.cachedText
            + Double(pictures - old) * p.picture + Double(old) * p.cachedPicture + Double(output) * p.output) / 1_000_000
    }
}

extension LiveModel {
    var wire: any LiveWire {
        switch dialect {
        case .openAI: RealtimeWire(model: self)
        case .google: GeminiWire(model: self)
        case .qwen: QwenWire()
        }
    }
}

extension [String: Any] {
    /// The action lines in the arguments of our function.
    var actionLines: String { self["lines"] as? String ?? (self["lines"] as? [String])?.joined(separator: "\n") ?? "" }

    static func read(_ message: String) -> Self? { (try? JSONSerialization.jsonObject(with: Data(message.utf8))) as? Self }
}
