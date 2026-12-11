import Foundation
import WhisperKit

/// Whisper large-v3 turbo par WhisperKit, sur CoreML.
public actor WhisperTranscriber: Transcriber {
    public static let defaultModel = "openai_whisper-large-v3-v20240930_turbo"

    private let model: String
    private let language: String?
    private var kit: WhisperKit?

    /// `language` nil = détection automatique à chaque dictée.
    public init(model: String = WhisperTranscriber.defaultModel, language: String? = "fr") {
        self.model = model
        self.language = language
    }

    public func prepare() async throws {
        guard kit == nil else { return }
        let config = WhisperKitConfig(model: model, verbose: false, prewarm: true, load: true, download: true)
        kit = try await WhisperKit(config)
        _ = try? await transcribe([Float](repeating: 0, count: Int(AudioConstants.sampleRate)))
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        guard let kit else { throw TranscriptionError.notPrepared }
        var options = DecodingOptions()
        options.language = language
        options.detectLanguage = language == nil
        options.temperature = 0
        options.withoutTimestamps = true
        options.skipSpecialTokens = true
        let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
        return results.map(\.text).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
