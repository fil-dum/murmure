import Foundation

/// Repère les deux façons dont un moteur de transcription invente du texte (surtout Whisper,
/// sur un audio court ou peu fort): bien plus de texte que ce qu'on peut dire dans le temps,
/// et une boucle où la même phrase revient (« merci. merci. merci. »).
///
/// Idée reprise de whisper-local (drajb/whisper-local, licence MIT), `hallucination_guard.py`.
public enum HallucinationGuard {
    /// On parle vite à 15-20 caractères par seconde, espaces compris: 30 laisse de la marge.
    static let maxCharactersPerSecond = 30.0
    /// En dessous, le débit ne veut rien dire: un seul long mot sur une demi-seconde est normal.
    static let minCharacters = 40
    /// Une boucle: une phrase d'au plus 6 mots répétée au moins 3 fois de suite.
    static let maxPhraseWords = 6
    static let loopRepeats = 3
    /// On redit volontiers un mot court (« non, non, non », « très très très »):
    /// une phrase de moins de 5 lettres ne compte comme boucle qu'à 5 répétitions.
    static let shortPhraseLetters = 5
    static let shortLoopRepeats = 5

    /// Le texte à garder: vide s'il est impossible pour la durée, les boucles ramenées à une fois.
    public static func filter(_ text: String, audioSeconds: Double) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if isTooFast(trimmed, audioSeconds: audioSeconds) { return "" }
        return collapseLoops(trimmed)
    }

    static func isTooFast(_ text: String, audioSeconds: Double) -> Bool {
        audioSeconds > 0 && text.count >= minCharacters
            && Double(text.count) / audioSeconds > maxCharactersPerSecond
    }

    /// Ramène chaque phrase répétée en boucle à une seule occurrence (la dernière, qui porte
    /// en général la ponctuation finale).
    static func collapseLoops(_ text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        while let loop = findLoop(in: words) {
            let lastStart = loop.start + (loop.repeats - 1) * loop.size
            let kept = Array(words[lastStart..<(lastStart + loop.size)])
            words.replaceSubrange(loop.start..<(loop.start + loop.repeats * loop.size), with: kept)
        }
        return words.joined(separator: " ")
    }

    private static func normalized(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// La première phrase répétée assez de fois de suite: (début, nombre de mots, répétitions).
    static func findLoop(in words: [String]) -> (start: Int, size: Int, repeats: Int)? {
        let keys = words.map(normalized)
        for size in 1...maxPhraseWords {
            guard keys.count >= size * loopRepeats else { break }
            for start in 0...(keys.count - size * loopRepeats) {
                let phrase = keys[start..<(start + size)]
                guard phrase.contains(where: { !$0.isEmpty }) else { continue }
                var repeats = 1
                while start + (repeats + 1) * size <= keys.count,
                      keys[(start + repeats * size)..<(start + (repeats + 1) * size)].elementsEqual(phrase) {
                    repeats += 1
                }
                let letters = phrase.reduce(0) { $0 + $1.count }
                let needed = letters >= shortPhraseLetters ? loopRepeats : shortLoopRepeats
                if repeats >= needed { return (start, size, repeats) }
            }
        }
        return nil
    }
}
