import Foundation

/// Un moteur de transcription local. L'audio est toujours du 16 kHz mono en Float32.
public protocol Transcriber: Sendable {
    /// Télécharge le modèle au besoin, le charge et le réchauffe. À appeler une fois.
    func prepare() async throws
    func transcribe(_ samples: [Float]) async throws -> String
}

public enum EngineID: String, CaseIterable, Identifiable, Sendable {
    case parakeetV3 = "parakeet-v3"
    case parakeetUltra = "parakeet-ultra"
    case whisperTurbo = "whisper-turbo"
    case apple = "apple"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .parakeetV3: "Parakeet TDT v3"
        case .parakeetUltra: "Parakeet Ultra"
        case .whisperTurbo: "Whisper large-v3 turbo"
        case .apple: "Apple (SpeechTranscriber)"
        }
    }

    public func make() -> any Transcriber {
        switch self {
        case .parakeetV3: ParakeetTranscriber(version: .v3)
        case .parakeetUltra: ParakeetTranscriber(version: .ultra)
        case .whisperTurbo: WhisperTranscriber()
        case .apple: AppleTranscriber()
        }
    }
}

public enum TranscriptionError: LocalizedError {
    case notPrepared
    case unsupportedLocale(String)
    case audioConversionFailed

    public var errorDescription: String? {
        switch self {
        case .notPrepared: tr("Le moteur de transcription n'est pas chargé.", "The transcription engine is not loaded.")
        case .unsupportedLocale(let id): tr("Langue non offerte par ce moteur: \(id).", "Language not offered by this engine: \(id).")
        case .audioConversionFailed: tr("Conversion audio impossible.", "Audio conversion failed.")
        }
    }
}

public enum AudioConstants {
    public static let sampleRate: Double = 16_000
}
