import Foundation

/// Met l'audio en forme avant la transcription.
///
/// Mesuré le 2026-12-11 sur des dictées réelles de 1,3 s au micro intégré (crête 0,05 à 0,08):
/// Parakeet rend un texte vide ou de l'anglais sur une phrase courte et peu forte, et le bon
/// texte une fois le volume remonté et du silence ajouté autour.
public enum AudioConditioner {
    /// Crête visée après normalisation.
    static let targetPeak: Float = 0.5
    /// Gain maximal: au-delà, on n'amplifie que du bruit de fond.
    static let maxGain: Float = 20
    /// Silence ajouté avant et après, en échantillons (0,5 s).
    static let padding = Int(AudioConstants.sampleRate / 2)

    public static func condition(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return samples }
        var peak: Float = 0
        for value in samples { peak = max(peak, abs(value)) }
        let gain: Float = peak > 0 && peak < targetPeak ? min(targetPeak / peak, maxGain) : 1
        var output = [Float](repeating: 0, count: samples.count + 2 * padding)
        for (index, value) in samples.enumerated() { output[padding + index] = value * gain }
        return output
    }
}
