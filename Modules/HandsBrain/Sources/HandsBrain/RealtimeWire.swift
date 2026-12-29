import Foundation
import HandsCore

/// Events as OpenAI's Realtime API has them. OpenRouter speaks the same for the models of other makers.
struct RealtimeWire: LiveWire {
    let model: LiveModel
    var greets: Bool { true }
    var forgets: Bool { model.way == .pictures }

    // MARK: what we say

    func start(_ instructions: String, plain: Bool) -> [String: Any]? {
        var session: [String: Any] = ["type": "realtime", "instructions": instructions, "output_modalities": [model.way == .pictures ? "text" : "audio"]]
        if model.way == .video {
            session["tools"] = [Self.act]
            session["tool_choice"] = "auto"
        } else {
            // It must not wait for a voice: the person is heard by our own ears.
            session["audio"] = ["input": ["turn_detection": NSNull()]]
            if !plain, model.id.contains("gpt-realtime-2") { session["reasoning"] = ["effort": "minimal"] }
        }
        return ["type": "session.update", "session": session]
    }

    private static let act: [String: Any] = [
        "type": "function", "name": "act", "description": "Does the action lines on the computer, in their order.",
        "parameters": ["type": "object", "required": ["lines"], "properties": ["lines": ["type": "string", "description": "Action lines, one per line."]]] as [String: Any],
    ]

    func look(_ jpeg: Data, id: String, at time: String) -> [[String: Any]] {
        [model.way == .video ? ["type": "input_video_buffer.append", "video": jpeg.base64EncodedString()]
            : message(id, [text("Live picture, \(time)"), picture(jpeg, "auto")])]
    }

    func ask(_ words: String, _ jpeg: Data?, id: String, answering call: String?, rules: String, maxTokens: Int) -> [[String: Any]] {
        if let call {
            // The model goes on by itself when it has the result.
            return (jpeg.map { look($0, id: id, at: "now") } ?? [])
                + [["type": "conversation.item.create", "item": ["type": "function_call_output", "call_id": call, "output": words]]]
        }
        var response: [String: Any] = ["max_output_tokens": maxTokens]
        if model.way == .pictures { response["output_modalities"] = ["text"] }
        return [message(id, (jpeg.map { [picture($0, "high")] } ?? []) + [text(words)]),
                ["type": "response.create", "event_id": id, "response": response]]
    }

    func drop(_ item: String) -> [String: Any]? {
        forgets ? ["type": "conversation.item.delete", "event_id": "drop_" + item, "item_id": item] : nil
    }
    var stop: [String: Any]? { forgets ? ["type": "response.cancel", "event_id": "stop"] : nil }

    private func message(_ id: String, _ content: [[String: Any]]) -> [String: Any] {
        ["type": "conversation.item.create", "item": ["id": id, "type": "message", "role": "user", "content": content] as [String: Any]]
    }
    private func text(_ s: String) -> [String: Any] { ["type": "input_text", "text": s] }
    private func picture(_ jpeg: Data, _ detail: String) -> [String: Any] {
        ["type": "input_image", "image_url": "data:image/jpeg;base64," + jpeg.base64EncodedString(), "detail": detail]
    }

    // MARK: what it says

    func read(_ message: String) -> [LiveEvent] { Self.event(message).map { [$0] } ?? [] }

    static func event(_ message: String) -> LiveEvent? {
        guard let e = [String: Any].read(message), let type = e["type"] as? String else { return nil }
        let response = e["response"] as? [String: Any], answer = e["response_id"] as? String
        switch type {
        case "session.created": return .greeted
        case "session.updated": return .ready
        case "response.created": return .begun(response?["id"] as? String)
        // The second name is the older one.
        case "response.output_text.delta", "response.text.delta": return .text(answer, e["delta"] as? String ?? "")
        case "response.function_call_arguments.done":
            return (e["call_id"] as? String).map { .called(answer: answer, call: $0, lines: lines(e["arguments"])) }
        case "response.done": return .done(done(response ?? [:]))
        case "openrouter.session.cost": return (e["cost_dollars"] as? Double).map { .cost($0) }
        case "error":
            let error = e["error"] as? [String: Any]
            return .trouble(about: error?["event_id"] as? String, error?["message"] as? String ?? error?["code"] as? String ?? "")
        default: return nil
        }
    }

    private static func lines(_ arguments: Any?) -> String { (arguments as? String).flatMap([String: Any].read)?.actionLines ?? "" }

    private static func done(_ r: [String: Any]) -> LiveDone {
        var d = LiveDone(id: r["id"] as? String, status: r["status"] as? String ?? "")
        let details = r["status_details"] as? [String: Any], error = details?["error"] as? [String: Any]
        d.why = error?["message"] as? String ?? error?["code"] as? String ?? details?["reason"] as? String ?? ""
        for item in r["output"] as? [[String: Any]] ?? [] {
            if let id = item["id"] as? String { d.items.append(id) }
            if item["type"] as? String == "function_call", let call = item["call_id"] as? String { d.calls.append(.init(id: call, lines: lines(item["arguments"]))) }
        }
        if let u = r["usage"] as? [String: Any] {
            func n(_ o: Any?, _ name: String) -> Int { (o as? [String: Any])?[name] as? Int ?? 0 }
            let input = u["input_token_details"] ?? u["input_tokens_details"], old = (input as? [String: Any])?["cached_tokens_details"]
            d.usage = LiveUsed(input: n(u, "input_tokens"), cached: n(input, "cached_tokens"), output: n(u, "output_tokens"),
                               pictures: n(input, "image_tokens"), cachedPictures: n(old, "image_tokens"))
        }
        return d
    }
}
