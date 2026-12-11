import AVFoundation
import Foundation
import Speech

/// Le moteur de transcription intégré à macOS (SpeechAnalyzer), sur l'appareil.
public actor AppleTranscriber: Transcriber {
    private let requestedLocale: Locale
    private var locale: Locale?

    public init(locale: Locale = Locale(identifier: "fr_CA")) {
        self.requestedLocale = locale
    }

    public func prepare() async throws {
        guard locale == nil else { return }
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale) else {
            throw TranscriptionError.unsupportedLocale(requestedLocale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        locale = supported
        _ = try? await transcribe([Float](repeating: 0, count: Int(AudioConstants.sampleRate)))
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        guard let locale else { throw TranscriptionError.notPrepared }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let buffer = try AudioFileLoader.buffer(from: samples, convertedTo: target)

        let collector = Task {
            var text = AttributedString()
            for try await result in transcriber.results where result.isFinal {
                text += result.text
            }
            return String(text.characters)
        }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        continuation.yield(AnalyzerInput(buffer: buffer))
        continuation.finish()

        if let last = try await analyzer.analyzeSequence(stream) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collector.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
