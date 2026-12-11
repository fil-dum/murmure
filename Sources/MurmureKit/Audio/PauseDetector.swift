import Foundation

/// Repère les pauses dans la parole, pour couper une longue dictée en segments
/// traités pendant que la personne continue de parler.
public enum PauseDetector {
    static let frame = 320  // 20 ms à 16 kHz

    /// Point de coupe (index d'échantillon): le milieu de la dernière pause d'au moins
    /// `pause` secondes qui commence après `minLeading` secondes d'audio. Nil s'il n'y en a pas.
    public static func cutPoint(in samples: [Float], minLeading: Double, pause: Double) -> Int? {
        let frameCount = samples.count / frame
        let pauseFrames = Int(pause / 0.02)
        let leadingFrames = Int(minLeading / 0.02)
        guard frameCount >= leadingFrames + pauseFrames else { return nil }

        var energy = [Float](repeating: 0, count: frameCount)
        samples.withUnsafeBufferPointer { buffer in
            for index in 0..<frameCount {
                var sum: Float = 0
                for offset in 0..<frame {
                    let value = buffer[index * frame + offset]
                    sum += value * value
                }
                energy[index] = (sum / Float(frame)).squareRoot()
            }
        }
        // Seuil relatif au niveau de la voix: s'adapte au micro et à la distance.
        let loud = energy.sorted()[Int(Double(frameCount - 1) * 0.9)]
        let threshold = max(0.003, loud * 0.12)
        guard loud > threshold else { return nil }  // que du silence

        var best: Int?
        var runStart: Int?
        for index in 0...frameCount {
            let silent = index < frameCount && energy[index] < threshold
            if silent {
                if runStart == nil { runStart = index }
            } else if let start = runStart {
                if index - start >= pauseFrames, start >= leadingFrames {
                    best = (start + index) / 2
                }
                runStart = nil
            }
        }
        return best.map { $0 * frame }
    }

    /// Vrai si l'audio ne contient que du silence (rien à transcrire).
    public static func isSilent(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return true }
        var sum: Float = 0
        for value in samples { sum += value * value }
        return (sum / Float(samples.count)).squareRoot() < 0.002
    }
}
