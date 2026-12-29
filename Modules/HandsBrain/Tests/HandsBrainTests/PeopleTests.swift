import Foundation
import HandsCore
import Testing
@testable import HandsBrain
import HandsPretendServer

@Suite(.serialized) struct People {
    @Test func messagesArePlain() {
        let plain: [(BrainError, String)] = [
            (.http(402, "secret words"), "There is no money left on this key. Add some at the service, or choose a free model in Setup."),
            (.http(404, "secret words"), "This model was not found. Choose another model in Setup."),
            (.http(429, "secret words"), "Too many requests right now. Try again in a minute."),
            (.dailyLimit(spent: 0.4999, limit: 0.5), "Today's limit of $0.50 is reached. You can change it in Setup."),
            (.taskLimit(spent: 0.0499, limit: 0.05), "This task reached its limit of $0.05. You can change it in Setup."),
            (.noKey(name: "K", file: "/a/b.env"), "Add your key in Setup first."),
        ]
        for (error, text) in plain { #expect(error.localizedDescription == text) }
        for e: BrainError in [.http(500, "secret words"), .http(418, "secret words"), .provider("secret words"), .connection("secret words"),
                              .spendFileUnreadable("/a/b.json"), .badBaseURL, .priceRequired, .timeout] {
            let text = e.localizedDescription
            #expect(!text.contains("secret") && !text.contains("/") && !text.contains("500") && !text.contains("418"), "\(text)")
        }
    }

    @Test func twoGuardsOnOneFileLoseNoMoney() async throws {
        let file = temp("spend.json")
        let guards = [SpendGuard(file: file), SpendGuard(file: file)]
        DispatchQueue.concurrentPerform(iterations: 400) { guards[$0 % 2].addSpeech(usd: 0.25) }
        #expect(try SpendGuard(file: file).today().usd == 100)
        // What one is still waiting for counts for the other too.
        let other = temp("spend.json"), a = SpendGuard(file: other), b = SpendGuard(file: other)
        try a.reserve(1, daily: 1.5, perTask: nil)
        #expect(throws: BrainError.self) { try b.reserve(1, daily: 1.5, perTask: nil) }
    }

    @Test func thePromptsFitEveryLanguage() {
        let prompts = [Prompt.system(.pixels), Prompt.meantSystem]
        for p in prompts { #expect(!p.contains("Tamil") && !p.contains("Tanglish")) }
        #expect(Prompt.system(.pixels).contains("in the language and script the person used"))
        #expect(Prompt.meantSystem.contains("any language, also mixed"))
        for correction in ["wrong", "not that one", "the other one", "undo that"] { #expect(Prompt.meantSystem.contains("\"\(correction)\"")) }
    }

    @Test func aKeyIsCheckedOnOtherServicesToo() async throws {
        let server = Server { _, c, _ in c.head(401) }
        let key = temp("keys.env")
        try KeyFile.save("wrong", name: "K", to: key)
        await #expect(throws: BrainError.self) { try await brain(server) { $0.key = .init(file: key.path, name: "K") }.credit() }
    }

    /// Entries copied from OpenRouter's list of speech models on 2026-12-26.
    @Test func listsSpeechModelsCheapestFirst() async throws {
        let server = Server { _, c, _ in c.head(200); c.write(speechList.utf8) }
        let b = brain(server)
        b.isOpenRouter = true
        let list = try await b.listSpeechModels()
        #expect(server.requests[0].path == "/v1/models?output_modalities=transcription")
        #expect(list.map(\.id) == ["fish-audio/transcribe-2-pro:free", "openai/whisper-large-v3-turbo", "microsoft/mai-transcribe-2",
                                    "deepgram/nova-3", "microsoft/azure-llm-speech", "openai/whisper-1", "openai/gpt-4o-transcribe"], "no batch models")
        let perMinute = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.usdPerMinute) })
        func near(_ id: String, _ usd: Double) -> Bool { abs((perMinute[id]! ?? -1) - usd) < 1e-5 }
        #expect(near("fish-audio/transcribe-2-pro:free", 0))
        #expect(near("openai/whisper-large-v3-turbo", 0.0002) && near("openai/whisper-1", 0.006) && near("deepgram/nova-3", 0.0043), "per second")
        #expect(near("microsoft/azure-llm-speech", 0.006) && near("microsoft/mai-transcribe-2", 0.00167), "per hour")
        #expect(perMinute["openai/gpt-4o-transcribe"]! == nil, "counted in tokens")
        #expect(list.first { $0.id == "openai/whisper-1" }?.name == "OpenAI: Whisper 1")
    }

    @Test func picksSpeechModelsOnOtherServers() async throws {
        let server = Server { _, c, i in
            c.head(200)
            c.write((i == 0 ? #"{"data":[{"id":"gemma"},{"id":"Systran/faster-whisper-small"},{"id":"nvidia/parakeet"},{"id":"iic/SenseVoiceSmall"},{"id":"FunASR"},{"id":"my-stt"},{"id":"voxtral-tts"},{"id":"nova"}]}"#
                            : #"{"data":[{"id":"b"},{"id":"a"}]}"#).utf8)
        }
        let speech = try await brain(server).listSpeechModels()
        #expect(speech.map(\.id) == ["FunASR", "Systran/faster-whisper-small", "iic/SenseVoiceSmall", "my-stt", "nvidia/parakeet"])
        #expect(speech.allSatisfy { $0.usdPerMinute == 0 }, "this Mac costs nothing")
        #expect(try await brain(server).listSpeechModels().map(\.id) == ["a", "b"], "all of them when none looks like one")
    }

    @Test func aRefusedKeyAndNoServerAreSaidPlainly() async throws {
        let key = temp("keys.env")
        try KeyFile.save("secret-key", name: "K", to: key)
        for status in [401, 403] {
            let server = Server { _, c, _ in c.head(status); c.write(#"{"error":{"message":"bad secret-key"}}"#.utf8) }
            let b = brain(server) { $0.key = .init(file: key.path, name: "K") }
            b.isOpenRouter = true
            let refused = BrainError.keyRefused(service: "OpenRouter")
            await #expect(throws: refused) { try await b.credit() }
            #expect(server.requests.last?.path == "/v1/key")
            #expect(await run(b).error == refused)
            #expect(refused.description == "OpenRouter did not accept the key. Open Setup and paste it again.")
            #expect(!refused.worthRetry && refused.kind == "key refused")
        }
        let noKey = brain(Server { _, _, _ in })
        noKey.isOpenRouter = true
        await #expect(throws: BrainError.noKey(name: "OPENROUTER_API_KEY", file: "")) { try await noKey.credit() }
        #expect(await run(noKey).error == .noKey(name: "OPENROUTER_API_KEY", file: ""))

        // Port 1 has no server.
        let gone = ChatBrain(config: .init(name: "x", baseURL: "http://127.0.0.1:1/v1", model: "m"), spend: SpendGuard(file: temp("s.json")))
        await #expect(throws: BrainError.unreachable(ollama: false)) { try await gone.credit() }
        #expect(await run(gone).error == .unreachable(ollama: false))
        #expect(BrainError.unreachable(ollama: false).description == "Nothing answers at this address. Start your model server and try again.")
        #expect(BrainError.unreachable(ollama: true).description == "Ollama is not running. Open Ollama and try again.")
        #expect(BrainError.offline.description == "There is no internet connection. Connect and try again.")

        let service = ChatBrain(config: .init(name: "x", baseURL: "https://speech.example/v1", model: "m"), spend: SpendGuard(file: temp("s.json")))
        #expect(service.failure(URLError(.cannotFindHost)) == .notFound)
        #expect(service.failure(URLError(.notConnectedToInternet)) == .offline)
        #expect(BrainError.notFound.description == "This service cannot be found. Check the internet connection, then the address in Setup.")
        let router = ChatBrain(config: .init(name: "x", baseURL: "https://openrouter.ai/api/v1", model: "m"), spend: SpendGuard(file: temp("s.json")))
        #expect(router.failure(URLError(.cannotFindHost)) == .offline)
    }

    @Test func onlyWhatCouldHelpIsTriedAgain() {
        for e: BrainError in [.offline, .notFound, .unreachable(ollama: true), .connection(""), .timeout, .http(429, ""), .http(503, "")] { #expect(e.worthRetry, "\(e.kind)") }
        for e: BrainError in [.keyRefused(service: "x"), .noKey(name: "", file: ""), .http(402, ""), .http(404, ""), .noPrivateService,
                              .dailyLimit(spent: 1, limit: 1), .taskLimit(spent: 1, limit: 1)] { #expect(!e.worthRetry, "\(e.kind)") }
    }

    @Test func saysWhenNoProviderKeepsNothing() async {
        let server = Server { r, c, _ in
            c.head(404); c.write(#"{"error":{"message":"No endpoints found matching your data policy (Zero data retention)"}}"#.utf8)
        }
        let asked = await run(brain(server) { $0.extraBody = ["provider": .object(["zdr": .bool(true)])] })
        #expect(asked.error == .noPrivateService)
        #expect(asked.error?.description == "No service for this model promises to keep nothing. Choose another model, or turn that off in Setup.")
        #expect((server.requests[0].json["provider"] as? [String: Any])?["zdr"] as? Bool == true)
        guard case .http(404, _)? = await run(brain(server)).error else { Issue.record("not asked for, so not the reason"); return }
        let unknown = Server { _, c, _ in c.head(400); c.write(#"{"error":{"message":"x/y is not a valid model ID"}}"#.utf8) }
        #expect(await run(brain(unknown)).error?.description == "This model was not found. Choose another model in Setup.")
    }
}

let speechList = #"""
{"data":[{"id":"openai/whisper-large-v3-turbo","name":"OpenAI: Whisper Large V3 Turbo","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"GPT","instruct_type":null},"pricing":{"prompt":"0.00000333","completion":"0"}},{"id":"openai/whisper-1","name":"OpenAI: Whisper 1","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"GPT","instruct_type":null},"pricing":{"prompt":"0.0001","completion":"0"}},{"id":"mistralai/voxtral-mini-transcribe-3-1:batch","name":"Mistral: Voxtral Mini Transcribe 3.1 (batch)","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"Mistral","instruct_type":null},"pricing":{"prompt":"0.0000291667","completion":"0"}},{"id":"microsoft/mai-transcribe-2","name":"Microsoft AI: MAI-Transcribe 2","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"Other","instruct_type":null},"pricing":{"prompt":"0.1","completion":"0"}},{"id":"microsoft/azure-llm-speech","name":"Microsoft: Azure LLM Speech","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"Other","instruct_type":null},"pricing":{"prompt":"0.36","completion":"0"}},{"id":"openai/gpt-4o-transcribe","name":"OpenAI: GPT-4o Transcribe","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"GPT","instruct_type":null},"pricing":{"prompt":"0.0000025","completion":"0.00001"}},{"id":"fish-audio/transcribe-2-pro:free","name":"Fish Audio: Transcribe 2 Pro (free)","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"Other","instruct_type":null},"pricing":{"prompt":"0","completion":"0"}},{"id":"deepgram/nova-3","name":"Deepgram: Nova-3","architecture":{"modality":"audio->transcription","input_modalities":["audio"],"output_modalities":["transcription"],"tokenizer":"Other","instruct_type":null},"pricing":{"prompt":"0.0000716666666667","completion":"0"}}]}
"""#
