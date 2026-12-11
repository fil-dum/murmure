import Foundation

/// Une entrée du dictionnaire perso: ce que le modèle entend, et ce qu'il faut écrire.
public struct DictionaryEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Ce que la transcription produit (ex. « on shape »). Insensible à la casse.
    public var heard: String
    /// Ce qu'il faut écrire (ex. « Onshape »).
    public var written: String

    public init(id: UUID = UUID(), heard: String, written: String) {
        self.id = id
        self.heard = heard
        self.written = written
    }
}

/// Nettoyage par règles, instantané: hésitations, bégaiements, dictionnaire perso, espaces.
public struct RuleCleaner: Sendable {
    public var dictionary: [DictionaryEntry]

    public init(dictionary: [DictionaryEntry] = []) {
        self.dictionary = dictionary
    }

    private static let fillers = ["euh", "heu", "euhm", "hum", "hmm", "mmm", "uh", "um", "uhm"]

    /// Petits mots qu'on bégaie en cherchant la suite. Les répétitions voulues
    /// (« nous nous », « très très ») ne sont pas dans la liste, donc conservées.
    private static let stutterWords = [
        "je", "j'ai", "le", "la", "les", "de", "du", "des", "un", "une", "et", "que", "à", "ça",
        "c'est", "the", "a", "i", "to", "of", "and",
    ]

    public func clean(_ text: String) -> String {
        var result = text

        // Hésitations, avec la virgule ou les points de suspension qui les suivent.
        let fillerPattern = "(?i)(?<![\\p{L}'’-])(?:\(Self.fillers.joined(separator: "|")))(?![\\p{L}'’-])\\s*(?:,|\\.\\.\\.|…)?"
        result = result.replacingOccurrences(of: fillerPattern, with: " ", options: .regularExpression)

        // Bégaiements: « je je veux » devient « je veux ».
        let stutterPattern = "(?i)(?<![\\p{L}'’-])(\(Self.stutterWords.joined(separator: "|")))(?:[\\s,]+\\1)+(?![\\p{L}'’-])"
        result = result.replacingOccurrences(of: stutterPattern, with: "$1", options: .regularExpression)

        // Dictionnaire perso, par mots entiers.
        for entry in dictionary where !entry.heard.trimmingCharacters(in: .whitespaces).isEmpty {
            let heard = NSRegularExpression.escapedPattern(for: entry.heard.trimmingCharacters(in: .whitespaces))
                .replacingOccurrences(of: "\\ ", with: "\\s+")
                .replacingOccurrences(of: " ", with: "\\s+")
            let pattern = "(?i)(?<![\\p{L}\\p{N}])\(heard)(?![\\p{L}\\p{N}])"
            let written = NSRegularExpression.escapedTemplate(for: entry.written)
            result = result.replacingOccurrences(of: pattern, with: written, options: .regularExpression)
        }

        return Self.tidy(result)
    }

    /// Espaces et ponctuation laissés par les retraits, majuscule initiale.
    static func tidy(_ text: String) -> String {
        var result = text
        let fixes: [(String, String)] = [
            ("\\s+", " "),
            ("\\s+([,.])", "$1"),
            ("([,.])(?:\\s*,)+", "$1"),
            ("^[\\s,]+", ""),
        ]
        for (pattern, replacement) in fixes {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = result.first, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
        }
        return result
    }
}
