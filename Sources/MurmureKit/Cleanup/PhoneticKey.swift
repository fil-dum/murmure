import Foundation

/// Clé « comme ça se prononce », pour reconnaître un mot que la transcription écrit chaque fois
/// un peu autrement (« on shape », « on chèpe », « onshap »). Règles simples du français, avec
/// quelques graphies anglaises courantes; ce n'est pas une vraie phonétique, juste assez pour
/// rapprocher les variantes d'un même mot.
public enum PhoneticKey {
    /// Remplacements dans l'ordre: les groupes de lettres d'abord, les lettres seules ensuite.
    private static let rules: [(String, String)] = [
        ("sch", "ch"), ("sh", "ch"), ("ph", "f"), ("th", "t"), ("ck", "k"),
        ("qu", "k"), ("q", "k"),
        ("gu(?=[eiy])", "g"), ("ge(?=[aou])", "j"), ("g(?=[eiy])", "j"),
        // « ch » devient un seul signe, pour que la règle du « h » muet ne le touche pas.
        ("c(?=[eiy])", "s"), ("ch", "§"), ("c", "k"),
        ("x", "ks"), ("z", "s"), ("w", "v"), ("y", "i"),
        ("eau", "o"), ("au", "o"), ("ou", "u"), ("oo", "u"), ("ai", "e"), ("ei", "e"), ("ea", "i"), ("ee", "i"),
        ("(?<=[aeiou])s(?=[aeiou])", "z"),
        ("h", ""),
        ("(er|ez|et)$", "e"),
        ("[stdx]+$", ""),
        ("(?<=.)e$", ""),
        ("(.)\\1+", "$1"),
    ]

    /// La clé d'un mot ou d'une suite de mots (les espaces et la ponctuation disparaissent).
    public static func of(_ text: String) -> String {
        var key = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        for (pattern, replacement) in rules {
            key = key.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return key
    }

    private static let vowels = Set("aeiou")

    /// Coût pour passer de `a` à `b`, en demi-points: 2 par lettre ajoutée, retirée ou changée,
    /// 1 seulement quand une voyelle en remplace une autre (« chèpe » et « shape »).
    public static func cost(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return 2 * b.count }
        if b.isEmpty { return 2 * a.count }
        var previous = (0...b.count).map { 2 * $0 }
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = 2 * i
            for j in 1...b.count {
                let x = a[i - 1], y = b[j - 1]
                let change = x == y ? 0 : (vowels.contains(x) && vowels.contains(y) ? 1 : 2)
                current[j] = min(previous[j] + 2, current[j - 1] + 2, previous[j - 1] + change)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    /// Coût toléré entre deux clés, en demi-points: -1 sous 4 signes (trop court pour comparer),
    /// rien à 4, une voyelle à 5, une lettre de 6 à 8, deux au-delà.
    public static func tolerance(forLength length: Int) -> Int {
        switch length {
        case ..<4: -1
        case 4: 0
        case 5: 1
        case ..<9: 2
        default: 4
        }
    }

    /// Vrai si les deux textes se prononcent à peu près pareil.
    public static func soundAlike(_ a: String, _ b: String) -> Bool {
        let ka = of(a), kb = of(b)
        let allowed = tolerance(forLength: min(ka.count, kb.count))
        guard allowed >= 0 else { return ka == kb && !ka.isEmpty }
        return cost(ka, kb) <= allowed
    }
}

/// Petits mots très fréquents: jamais appris ni remplacés par approximation, sinon une correction
/// de grammaire (« a » → « à ») ou un mot ordinaire changerait partout.
public enum CommonWords {
    public static let all: Set<String> = [
        "a", "à", "ai", "as", "au", "aux", "avec", "c", "ça", "ce", "ces", "cet", "cette", "d", "dans", "de",
        "des", "du", "elle", "elles", "en", "est", "et", "été", "être", "eu", "fait", "faire", "il", "ils",
        "j", "je", "l", "la", "le", "les", "leur", "lui", "m", "ma", "mais", "me", "mes", "moi", "mon", "n",
        "ne", "ni", "nous", "on", "ont", "ou", "où", "par", "pas", "pis", "plus", "pour", "qu", "que", "qui",
        "s", "sa", "se", "ses", "si", "son", "sont", "sur", "t", "ta", "te", "tes", "toi", "ton", "tu", "un",
        "une", "va", "vais", "vous", "y", "là", "ben", "faque", "oui", "non", "bon", "comme", "tout", "tous",
        "the", "an", "and", "or", "of", "to", "in", "on", "is", "it", "be", "are", "was", "for", "with",
        "that", "this", "i", "you", "we", "they", "he", "she", "my", "your", "at", "by", "as", "so", "do",
    ]

    public static func contains(_ word: String) -> Bool {
        all.contains(word.lowercased().trimmingCharacters(in: .punctuationCharacters))
    }

    /// Vrai si tous les mots du texte sont des petits mots fréquents.
    public static func onlyCommon(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "'" || $0 == "’" })
        return !words.isEmpty && words.allSatisfy { contains(String($0)) }
    }
}
