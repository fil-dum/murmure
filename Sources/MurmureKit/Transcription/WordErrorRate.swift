import Foundation

/// Taux d'erreur de mots entre une transcription et sa référence.
public enum WordErrorRate {
    /// Minuscules, sans ponctuation ni accents décoratifs de typographie (apostrophes courbes).
    public static func normalize(_ text: String) -> [String] {
        let lowered = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "-", with: " ")
        let kept = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) || scalar == "'" {
                return Character(scalar)
            }
            return " "
        }
        return String(kept).split(separator: " ").map(String.init)
    }

    /// (substitutions + insertions + suppressions) / mots de la référence.
    public static func compute(hypothesis: String, reference: String) -> Double {
        let hyp = normalize(hypothesis)
        let ref = normalize(reference)
        guard !ref.isEmpty else { return hyp.isEmpty ? 0 : 1 }
        var previous = Array(0...hyp.count)
        for (i, refWord) in ref.enumerated() {
            var current = [i + 1] + [Int](repeating: 0, count: hyp.count)
            for (j, hypWord) in hyp.enumerated() {
                let cost = refWord == hypWord ? 0 : 1
                current[j + 1] = min(previous[j] + cost, previous[j + 1] + 1, current[j] + 1)
            }
            previous = current
        }
        return Double(previous[hyp.count]) / Double(ref.count)
    }
}
