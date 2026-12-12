import FluidAudio
import Foundation

/// Parakeet TDT (famille v3, multilingue) par FluidAudio, sur CoreML.
public actor ParakeetTranscriber: Transcriber {
    private let version: AsrModelVersion
    private var manager: AsrManager?
    private var decoderLayers = 2

    public init(version: AsrModelVersion) {
        self.version = version
    }

    public func prepare() async throws {
        guard manager == nil else { return }
        let models = try await AsrModels.downloadAndLoad(version: version)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        decoderLayers = await manager.decoderLayerCount
        self.manager = manager
        // Premier passage à vide: CoreML compile et place le modèle, ce qui évite
        // de payer ce délai sur la première vraie dictée.
        _ = try? await transcribe([Float](repeating: 0, count: Int(AudioConstants.sampleRate)))
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        guard let manager else { throw TranscriptionError.notPrepared }
        // Le modèle veut au moins une seconde d'audio.
        var input = AudioConditioner.condition(samples)
        let minimum = Int(AudioConstants.sampleRate)
        if input.count < minimum {
            input.append(contentsOf: [Float](repeating: 0, count: minimum - input.count))
        }
        var state = TdtDecoderState.make(decoderLayers: decoderLayers)
        let result = try await manager.transcribe(input, decoderState: &state)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
