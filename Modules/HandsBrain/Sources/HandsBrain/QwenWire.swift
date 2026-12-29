import Foundation
import HandsCore

/// Qwen's own Realtime API at Alibaba Cloud. Its events look like OpenAI's older ones, with three differences:
/// pictures ride on the sound, so a moment of silence goes ahead of each one; a typed question is no part of its documents,
/// so the question stands in the instructions; and nothing can be taken out of the talk again.
struct QwenWire: LiveWire {
    var greets: Bool { true }
    var forgets: Bool { false }
    /// The service takes no larger picture, counted in the letters that go along the line.
    var mostPicture: Int { 250_000 }

    func start(_ instructions: String, plain: Bool) -> [String: Any]? { update(instructions) }

    func look(_ jpeg: Data, id: String, at time: String) -> [[String: Any]] {
        [Self.silence, ["type": "input_image_buffer.append", "image": jpeg.base64EncodedString()]]
    }

    func ask(_ words: String, _ jpeg: Data?, id: String, answering call: String?, rules: String, maxTokens: Int) -> [[String: Any]] {
        (jpeg.map { look($0, id: id, at: "now") } ?? [Self.silence])
            + [["type": "input_audio_buffer.commit"], update(rules + "\n\n" + words), ["type": "response.create", "event_id": id]]
    }

    func drop(_ item: String) -> [String: Any]? { nil }
    var stop: [String: Any]? { ["type": "response.cancel", "event_id": "stop"] }

    func read(_ message: String) -> [LiveEvent] { RealtimeWire.event(message).map { [$0] } ?? [] }

    /// A tenth of a second at 16 kHz, 16 bits.
    private static let silence = ["type": "input_audio_buffer.append", "audio": Data(count: 3200).base64EncodedString()]

    private func update(_ instructions: String) -> [String: Any] {
        ["type": "session.update", "session": ["modalities": ["text"], "turn_detection": NSNull(), "instructions": instructions] as [String: Any]]
    }
}
