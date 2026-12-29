#if canImport(Speech)
import AVFoundation
import Speech

/// The Speech framework of macOS 26.
struct MacSpeech: BuiltInSpeech {
    func supported(by recognizer: BuiltInRecognizer) async -> [String] {
        switch recognizer {
        case .speech: await SpeechTranscriber.supportedLocales.map(\.bcp47)
        case .dictation: await DictationTranscriber.supportedLocales.map(\.bcp47)
        }
    }

    func installed(for recognizer: BuiltInRecognizer) async -> [String] {
        switch recognizer {
        case .speech: await SpeechTranscriber.installedLocales.map(\.bcp47)
        case .dictation: await DictationTranscriber.installedLocales.map(\.bcp47)
        }
    }

    func closest(to language: String, for recognizer: BuiltInRecognizer) async -> String? {
        let locale = Locale(identifier: language)
        return switch recognizer {
        case .speech: await SpeechTranscriber.supportedLocale(equivalentTo: locale)?.bcp47
        case .dictation: await DictationTranscriber.supportedLocale(equivalentTo: locale)?.bcp47
        }
    }

    func install(_ choice: BuiltInChoice, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        do {
            // An app may hold only a few languages. One is in use at a time, so an older one can go.
            let held = await AssetInventory.reservedLocales
            if held.count >= AssetInventory.maximumReservedLocales, let old = held.first(where: { $0.bcp47 != choice.language }) {
                await AssetInventory.release(reservedLocale: old)
            }
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: [Hearing(choice).module]) else { return }
            let watch = request.progress.observe(\.fractionCompleted) { now, _ in progress(now.fractionCompleted) }
            defer { watch.invalidate() }
            try await withTaskCancellationHandler { try await request.downloadAndInstall() } onCancel: { request.progress.cancel() }
        } catch {
            try Task.checkCancellation()
            throw EarsError("macOS could not download \(Self.name(choice.language)). Check the internet connection and the free space, then try again.", mayPass: true)
        }
    }

    func words(in audio: [Float], _ choice: BuiltInChoice) async throws -> String {
        let hearing = Hearing(choice)
        return try await words(in: audio, choice, hearing, Self.analyzer(for: hearing))
    }

    func ready(for names: [String], _ choice: BuiltInChoice) async throws -> NameHearing {
        let hearing = Hearing(choice), analyzer = Self.analyzer(for: hearing), context = AnalysisContext()
        context.contextualStrings[.general] = names
        try await analyzer.setContext(context)
        try await analyzer.prepareToAnalyze(in: Self.format)
        return { try await words(in: $0, choice, hearing, analyzer) }
    }

    /// The model stays loaded for a while, because the next question comes soon.
    private static func analyzer(for hearing: Hearing) -> SpeechAnalyzer {
        SpeechAnalyzer(modules: [hearing.module], options: .init(priority: .userInitiated, modelRetention: .lingering))
    }

    private func words(in audio: [Float], _ choice: BuiltInChoice, _ hearing: Hearing, _ analyzer: SpeechAnalyzer) async throws -> String {
        let (input, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        feed.yield(AnalyzerInput(buffer: try Self.buffer(audio)))
        feed.finish()
        do {
            return try await withTaskCancellationHandler {
                async let words = hearing.words()
                try await analyzer.start(inputSequence: input)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await words
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
        } catch {
            try Task.checkCancellation()
            throw Self.plain(error, choice)
        }
    }

    private static func plain(_ error: Error, _ choice: BuiltInChoice) -> EarsError {
        switch (error as? SFSpeechError)?.code {
        case .noModel, .assetLocaleNotAllocated:
            EarsError("\(name(choice.language)) is not on this Mac any more. Open Setup and download it again.")
        case .insufficientResources:
            EarsError("Another app is using the speech recognition of macOS. Close it, then try again.", mayPass: true)
        default:
            EarsError("The speech recognition of macOS stopped for a moment. Please say it again.", mayPass: true)
        }
    }

    /// 16-bit, as both recognitions want it.
    private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(EarsAudio.rate), channels: 1, interleaved: true)

    private static func buffer(_ audio: [Float]) throws -> AVAudioPCMBuffer {
        guard let format, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.count)),
              let samples = buffer.int16ChannelData?[0] else { throw EarsError("There was no sound to listen to. Please say it again.", mayPass: true) }
        for (i, sample) in EarsAudio.int16(audio).enumerated() { samples[i] = sample }
        buffer.frameLength = buffer.frameCapacity
        return buffer
    }
}

/// One use of a recognition; macOS does not let it be used twice.
private enum Hearing {
    case speech(SpeechTranscriber)
    case dictation(DictationTranscriber)

    init(_ choice: BuiltInChoice) {
        let locale = Locale(identifier: choice.language)
        self = switch choice.recognizer {
        case .speech: .speech(SpeechTranscriber(locale: locale, preset: .progressiveTranscription))
        case .dictation: .dictation(DictationTranscriber(locale: locale, preset: .progressiveShortDictation))
        }
    }

    var module: any SpeechModule {
        switch self {
        case .speech(let module): module
        case .dictation(let module): module
        }
    }

    func words() async throws -> String {
        var words = ""
        switch self {
        case .speech(let module): for try await part in module.results where part.isFinal { words += String(part.text.characters) }
        case .dictation(let module): for try await part in module.results where part.isFinal { words += String(part.text.characters) }
        }
        return words.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension Locale {
    var bcp47: String { identifier(.bcp47) }
}
#endif
