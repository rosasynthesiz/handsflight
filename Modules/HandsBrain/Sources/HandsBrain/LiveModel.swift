import Foundation
import HandsCore

extension LiveModel {
    /// The maker of GPT counts in pixels of the picture, the others in thousandths of it. The models for
    /// speech and video only give control numbers: they aim badly, or nobody has tried.
    var coordinates: ProviderConfig.Coordinates { way == .video || dialect == .qwen ? .controlsOnly : id.contains("gpt") ? .pixels : .norm1000 }
}

extension ProviderConfig {
    /// Where the line to this model begins: the realtime address beside the usual one.
    func liveAddress(_ model: LiveModel) throws -> URL {
        let usual = try endpoint("realtime")
        guard var c = URLComponents(url: usual, resolvingAgainstBaseURL: false) else { throw BrainError.badBaseURL }
        c.scheme = usual.scheme?.lowercased() == "https" ? "wss" : "ws"
        if model.dialect == .google {
            // The key goes in a header, never in the address.
            c.path = "/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
            guard let url = c.url else { throw BrainError.badBaseURL }
            return url
        }
        if model.dialect == .qwen { c.path = "/api-ws/v1/realtime" }
        if usual.host()?.lowercased() == "openrouter.ai" { c.path = "/api/alpha/realtime" }
        c.queryItems = [URLQueryItem(name: "model", value: model.id)]
        guard let url = c.url else { throw BrainError.badBaseURL }
        return url
    }
}
