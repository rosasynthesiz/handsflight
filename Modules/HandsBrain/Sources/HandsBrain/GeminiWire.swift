import Foundation
import HandsCore

/// Google's own Live API. It always answers aloud, so the model is given a function that it calls instead.
struct GeminiWire: LiveWire {
    let model: LiveModel
    var greets: Bool { false }
    var forgets: Bool { false }
    var stop: [String: Any]? { nil }
    func drop(_ item: String) -> [String: Any]? { nil }

    func start(_ instructions: String, plain: Bool) -> [String: Any]? {
        guard !plain else { return nil }
        var generation: [String: Any] = ["responseModalities": ["AUDIO"]]
        if !model.id.contains("gemini-3") { generation["thinkingConfig"] = ["thinkingLevel": "MINIMAL"] }
        let lines: [String: Any] = ["type": "OBJECT", "required": ["lines"], "properties": ["lines": ["type": "STRING", "description": "Action lines, one per line."]]]
        return ["setup": [
            "model": "models/" + model.id,
            "generationConfig": generation,
            "systemInstruction": ["parts": [["text": instructions]]],
            "tools": [["functionDeclarations": [["name": "act", "description": "Does the action lines on the computer, in their order.", "parameters": lines] as [String: Any]]]],
            // Every picture counts, not only those while somebody speaks.
            "realtimeInputConfig": ["turnCoverage": "TURN_INCLUDES_ALL_INPUT"],
        ] as [String: Any]]
    }

    func look(_ jpeg: Data, id: String, at time: String) -> [[String: Any]] {
        [["realtimeInput": ["video": ["mimeType": "image/jpeg", "data": jpeg.base64EncodedString()]]]]
    }

    func ask(_ words: String, _ jpeg: Data?, id: String, answering call: String?, rules: String, maxTokens: Int) -> [[String: Any]] {
        let data = jpeg?.base64EncodedString()
        guard let call else {
            let parts: [[String: Any]] = (data.map { [["inlineData": ["mimeType": "image/jpeg", "data": $0]]] } ?? []) + [["text": words]]
            return [["clientContent": ["turns": [["role": "user", "parts": parts] as [String: Any]], "turnComplete": true] as [String: Any]]]
        }
        // The picture goes with the result: one from the video may come too late for this answer.
        var result: [String: Any] = ["id": call, "name": "act", "response": ["result": words]]
        if let data {
            result["response"] = ["result": words, "screen": ["$ref": "screen.jpg"]] as [String: Any]
            result["parts"] = [["inlineData": ["mimeType": "image/jpeg", "data": data, "displayName": "screen.jpg"]]]
        }
        return [["toolResponse": ["functionResponses": [result]]]]
    }

    func read(_ message: String) -> [LiveEvent] {
        guard let m = [String: Any].read(message) else { return [] }
        if m["setupComplete"] != nil { return [.ready] }
        var all: [LiveEvent] = []
        let used = (m["usageMetadata"] as? [String: Any]).map(Self.used)
        if let ids = (m["toolCallCancellation"] as? [String: Any])?["ids"] as? [String] { all.append(.cancelled(ids)) }
        if let calls = (m["toolCall"] as? [String: Any])?["functionCalls"] as? [[String: Any]] {
            // It says nothing more until it has the result, so the answer is whole.
            all.append(.done(LiveDone(status: "completed", calls: calls.compactMap { c in
                (c["id"] as? String).map { .init(id: $0, lines: (c["args"] as? [String: Any])?.actionLines ?? "") }
            }, usage: used)))
        } else if let c = m["serverContent"] as? [String: Any], c["turnComplete"] as? Bool == true || c["interrupted"] as? Bool == true {
            all.append(.done(LiveDone(status: c["interrupted"] as? Bool == true ? "cancelled" : "completed", usage: used)))
        } else if let used { all.append(.used(used)) }
        if m["goAway"] != nil { all.append(.leaving) }
        return all
    }

    private static func used(_ u: [String: Any]) -> LiveUsed {
        func n(_ name: String) -> Int { u[name] as? Int ?? 0 }
        func pictures(_ name: String) -> Int {
            (u[name] as? [[String: Any]] ?? []).filter { ["IMAGE", "VIDEO"].contains($0["modality"] as? String) }.reduce(0) { $0 + ($1["tokenCount"] as? Int ?? 0) }
        }
        return LiveUsed(input: n("promptTokenCount") + n("toolUsePromptTokenCount"), cached: n("cachedContentTokenCount"), output: n("responseTokenCount") + n("thoughtsTokenCount"),
                        pictures: pictures("promptTokensDetails") + pictures("toolUsePromptTokensDetails"), cachedPictures: pictures("cacheTokensDetails"))
    }
}
