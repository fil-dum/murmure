import Foundation

/// Une entrée du dictionnaire perso: ce que le modèle entend, et ce qu'il faut écrire.
public struct DictionaryEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Ce que la transcription produit (ex. « on shape »). Insensible à la casse.
    public var heard: String
    /// Ce qu'il faut écrire (ex. « Onshape »).
    public var written: String
    /// Ajoutée par murmure à partir de tes corrections, pas tapée à la main.
    public var learned: Bool

    public init(id: UUID = UUID(), heard: String, written: String, learned: Bool = false) {
        self.id = id
        self.heard = heard
        self.written = written
        self.learned = learned
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        heard = try container.decode(String.self, forKey: .heard)
        written = try container.decode(String.self, forKey: .written)
        learned = try container.decodeIfPresent(Bool.self, forKey: .learned) ?? false
    }
}

/// Nettoyage par règles, instantané: hésitations, bégaiements, dictionnaire perso, espaces.
public struct RuleCleaner: Sendable {
    public var dictionary: [DictionaryEntry]
    /// Remplace aussi les mots qui se prononcent à peu près comme un terme du dictionnaire.
    public var approximate: Bool

    public init(dictionary: [DictionaryEntry] = [], approximate: Bool = true) {
        self.dictionary = dictionary
        self.approximate = approximate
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
        if approximate { result = Self.soundAlikeTerms(in: result, dictionary: dictionary) }

        return Self.tidy(result)
    }

    /// Mots qui ne coupent pas une suite: lettres et chiffres, avec trait d'union. L'apostrophe
    /// coupe, pour que « l'onchèpe » devienne « l'Onshape » et non « Onshape ».
    private static let wordPattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:-[\\p{L}\\p{N}]+)*")

    /// Remplace les suites de 1 à 3 mots qui se prononcent comme un terme du dictionnaire
    /// (forme entendue ou forme écrite). Les petits mots fréquents ne sont jamais touchés.
    static func soundAlikeTerms(in text: String, dictionary: [DictionaryEntry]) -> String {
        struct Target { let key: String; let written: String }
        var targets: [Target] = []
        var writtenForms = Set<String>()
        for entry in dictionary {
            let written = entry.written.trimmingCharacters(in: .whitespaces)
            guard !written.isEmpty else { continue }
            writtenForms.insert(written)
            for form in [entry.heard, written] {
                let key = PhoneticKey.of(form)
                if key.count >= 4 { targets.append(Target(key: key, written: written)) }
            }
        }
        guard !targets.isEmpty else { return text }

        let ns = text as NSString
        let words = wordPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
        var replacements: [(NSRange, String)] = []
        var i = 0
        while i < words.count {
            var best: (size: Int, distance: Int, written: String)?
            for size in 1...3 where i + size <= words.count {
                // Une suite ne traverse ni ponctuation ni apostrophe.
                if size > 1 {
                    let gap = NSRange(location: NSMaxRange(words[i + size - 2]), length: words[i + size - 1].location - NSMaxRange(words[i + size - 2]))
                    if !ns.substring(with: gap).allSatisfy(\.isWhitespace) { break }
                }
                let range = NSRange(location: words[i].location, length: NSMaxRange(words[i + size - 1]) - words[i].location)
                let phrase = ns.substring(with: range)
                // Déjà écrit comme dans le dictionnaire: on garde tel quel.
                if writtenForms.contains(phrase) { best = (size, -1, phrase); break }
                if CommonWords.onlyCommon(phrase) { continue }
                let key = PhoneticKey.of(phrase)
                guard key.count >= 4 else { continue }
                for target in targets {
                    let allowed = PhoneticKey.tolerance(forLength: min(key.count, target.key.count))
                    guard allowed >= 0 else { continue }
                    let distance = PhoneticKey.cost(key, target.key)
                    guard distance <= allowed else { continue }
                    if best == nil || distance < best!.distance || (distance == best!.distance && size > best!.size) {
                        best = (size, distance, target.written)
                    }
                }
            }
            if let best {
                let range = NSRange(location: words[i].location, length: NSMaxRange(words[i + best.size - 1]) - words[i].location)
                if ns.substring(with: range) != best.written { replacements.append((range, best.written)) }
                i += best.size
            } else {
                i += 1
            }
        }
        var result = text
        for (range, written) in replacements.reversed() {
            result = (result as NSString).replacingCharacters(in: range, with: written)
        }
        return result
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
