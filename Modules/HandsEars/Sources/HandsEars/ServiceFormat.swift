import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HandsCore

/// The question and the answer as the OpenAI format has them.
enum ServiceFormat {
    /// A file upload: every server of this kind takes it, OpenRouter too.
    static func request(to address: ServiceAddress, _ audio: [Float], model: String, language: String?) -> URLRequest {
        var fields = [("response_format", "json")]
        // whisper.cpp has one model and needs no name.
        if !model.isEmpty { fields.append(("model", model)) }
        if let language = short(language) { fields.append(("language", language)) }
        // The sound goes only to companies that keep nothing. Other servers may refuse a field they do not know.
        // It knows no times for speech and changes between its companies, and some took 1 to 4 s for a short sentence. Groq always
        // took less than one (measured 2026-12-29). It is only asked first: without it, or for a model it does not have, others answer.
        if address.isOpenRouter { fields.append(("provider", #"{"zdr": true, "data_collection": "deny", "order": ["groq"]}"#)) }

        let boundary = "hands-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
        }
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        body += wav(audio) + Data("\r\n--\(boundary)--\r\n".utf8)

        var request = URLRequest(url: address.url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        return request
    }

    /// "en-IN" becomes "en", the only form these services know.
    static func short(_ language: String?) -> String? {
        guard let first = language?.lowercased().split(whereSeparator: { "-_".contains($0) }).first.map(String.init) else { return nil }
        // macOS and the Whisper models name these two differently.
        return ["nb": "no", "fil": "tl"][first] ?? first
    }

    /// 16 kHz, mono, 16-bit.
    static func wav(_ audio: [Float]) -> Data {
        let sound = EarsAudio.bytes(audio), rate = UInt32(EarsAudio.rate)
        func number<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var file = Data("RIFF".utf8) + number(UInt32(36 + sound.count)) + Data("WAVEfmt ".utf8)
        file += number(UInt32(16)) + number(UInt16(1)) + number(UInt16(1))
        file += number(rate) + number(rate * 2) + number(UInt16(2)) + number(UInt16(16))
        return file + Data("data".utf8) + number(UInt32(sound.count)) + sound
    }

    static func cost(_ json: [String: Any]) -> Double? {
        ((json["usage"] as? [String: Any])?["cost"] as? Double).flatMap { $0 >= 0 ? $0 : nil }
    }

    static func words(_ json: [String: Any], _ data: Data, at address: ServiceAddress) throws -> String {
        guard let text = json["text"] as? String else {
            // Some servers report a problem as if all were well.
            if json["error"] != nil { throw problem(400, data, at: address, hasKey: true) }
            throw EarsError("\(address.name) answers, but not like a speech service. Check the address in Setup. It often ends with /v1.")
        }
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return isOnlyNotes(words) ? "" : words
    }

    /// "[BLANK_AUDIO]", "(music)" or "♪": what a model writes about a sound that has no words.
    static func isOnlyNotes(_ words: String) -> Bool {
        words.wholeMatch(of: #/(?>\[[^\]]*\]|\([^)]*\)|（[^）]*）|【[^】]*】|\*[^*]*\*|♪[^♪]*♪|♪|[\s.,!?])++/#) != nil
    }

    // MARK: problems

    /// `body` is only searched for known words and never shown: the key or the person's words could be in it.
    static func problem(_ status: Int, _ body: Data, at address: ServiceAddress, hasKey: Bool) -> EarsError {
        let said = String(decoding: body.prefix(20_000), as: UTF8.self).lowercased()
        let isJSON = said.drop(while: \.isWhitespace).first == "{"
        func says(_ words: String...) -> Bool { isJSON && words.contains(where: said.contains) }
        if [400, 404, 422].contains(status) {
            if address.isOpenRouter, says("data policy", "data retention", "zdr", "guardrail", "allowed providers") {
                return EarsError("No service for this model promises to keep nothing. Choose another model in Setup.")
            }
            if says("model") { return EarsError("The speech service cannot use this model. Choose another one in Setup.") }
        }
        switch status {
        case 401, 403:
            return EarsError(hasKey ? "The speech service did not accept the key. Check it in Setup." : "This speech service needs a key. Add it in Setup.")
        case 402:
            return noMoney
        case 429 where says("insufficient_quota"):
            return noMoney
        case 429:
            return EarsError("The speech service is busy right now. Wait a moment, then try again.", mayPass: true)
        case 408, 504:
            return tooSlow
        case 413:
            return EarsError("That was too long for the speech service. Say it in shorter pieces.")
        case 300..<400, 404, 405:
            return EarsError("\(address.name) has no speech service at this address. Check the address in Setup. It often ends with /v1.")
        case 500...:
            return EarsError("The speech service has a problem right now. Try again in a moment, or choose another model in Setup.", mayPass: true)
        default:
            return EarsError("The speech service did not accept the request. Check the model and the language in Setup.")
        }
    }

    static func problem(_ error: URLError, at address: ServiceAddress) -> EarsError {
        switch error.code {
        case .timedOut:
            return tooSlow
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid, .clientCertificateRejected, .clientCertificateRequired:
            return EarsError("There is no safe connection to \(address.name). Check the address in Setup.")
        case .badServerResponse, .cannotParseResponse, .cannotDecodeRawData, .cannotDecodeContentData:
            return EarsError("\(address.name) answers, but not like a speech service. Check the address in Setup.")
        default:
            break
        }
        switch address.place {
        case .thisMac:
            return EarsError("No speech server answers at \(address.name). Start it, then try again.", mayPass: true)
        case .home:
            // A Mac asks before a program may speak with the home network. Windows does not.
            let more = OS.here == .mac ? "and allow HandsFlight in System Settings, Privacy & Security, Local Network" : "and look whether its firewall lets this computer in"
            return EarsError("No speech server answers at \(address.name). Start it, \(more).", mayPass: true)
        case .internet where error.code == .notConnectedToInternet:
            return EarsError("There is no internet connection. Connect, then try again.", mayPass: true)
        case .internet:
            return EarsError("\(address.name) cannot be reached. Check the internet connection and the address in Setup.", mayPass: true)
        }
    }

    private static let noMoney = EarsError("There is no money left at the speech service. Add some there, or choose another way to listen in Setup.")
    private static let tooSlow = EarsError("The speech service took too long. Try again, or choose a faster model in Setup.", mayPass: true)
}
