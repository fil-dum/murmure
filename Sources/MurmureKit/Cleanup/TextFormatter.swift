import Foundation

/// Décide si un texte dicté mérite une mise en paragraphes ou en liste, et applique les
/// coupures. Tout ce qui est ici est déterministe; le modèle de langage ne fait que choisir
/// où couper (paragraphes) ou réécrire une énumération en liste (voir `LLMCleaner`).
public enum TextFormatter {
    /// Abréviations qui finissent par un point sans finir la phrase.
    private static let abbreviations: Set<String> = ["m.", "mme.", "dr.", "st.", "no.", "p.", "ex.", "vs."]

    /// Découpe en phrases, à la ponctuation forte suivie d'une majuscule ou d'un chiffre.
    public static func sentences(_ text: String) -> [String] {
        let pattern = #"(?<=[.!?…])\s+(?=[\p{Lu}«"“0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
        let source = text as NSString
        var result: [String] = []
        var start = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let piece = source.substring(with: NSRange(location: start, length: match.range.location - start))
            let lastWord = piece.split(separator: " ").last.map { $0.lowercased() } ?? ""
            if abbreviations.contains(lastWord) { continue }
            result.append(piece.trimmingCharacters(in: .whitespacesAndNewlines))
            start = match.range.location + match.range.length
        }
        let tail = source.substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(tail) }
        return result
    }

    /// Vrai si le texte est assez long pour contenir plus d'un sujet.
    public static func wantsParagraphs(_ text: String) -> Bool {
        sentences(text).count >= 3 && text.split(whereSeparator: \.isWhitespace).count >= 40
    }

    /// Vrai si le texte contient les marques d'une énumération ou d'étapes numérotées.
    public static func hasListCues(_ text: String) -> Bool {
        let patterns = [
            // Ordinaux.
            #"\b(premièrement|deuxièmement|troisièmement|quatrièmement|firstly|secondly|thirdly)\b"#,
            #"\ben (premier|deuxième|troisième)\b"#,
            #"\b(première|deuxième|troisième|prochaine) (étape|chose|affaire)\b"#,
            // Annonce d'une liste.
            #"\b(les|des) (points|étapes|éléments|choses|affaires) suivant(e)?s\b"#,
            #"\bvoici (les|la liste|ce qu)"#,
            #"\b(deux|trois|quatre|cinq|six|\d+) (points|étapes|choses|affaires|éléments|raisons|options)\b"#,
            // Les mêmes marques en anglais.
            englishOrdinals,
            #"\bthe (first|second|third|next|last) (step|thing|point|item)\b"#,
            #"\bthe following (points|steps|items|things)\b"#,
            #"\bhere (is|are) (the|a list|what)\b"#,
            #"\b(two|three|four|five|six|\d+) (points|steps|things|items|reasons|options)\b"#,
            // Trois éléments ou plus, séparés par des virgules, le dernier amené par une conjonction.
            #"(?:[^,.!?:;]{2,45},\s+){2,}[^,.!?:;]{0,45}\b(pis|et|puis|ou|and|or)\b"#,
        ]
        if patterns.contains(where: { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) {
            return true
        }
        // « Un, … Deux, … »: au moins deux numéros dits en début de phrase ou de proposition.
        return countedItems(in: text) >= 2
    }

    /// Recolle les phrases; celles dont le numéro (à partir de 1) est dans `starts` ouvrent
    /// un nouveau paragraphe.
    public static func join(_ sentences: [String], startingParagraphsAt starts: [Int]) -> String {
        var paragraphs: [[String]] = []
        for (index, sentence) in sentences.enumerated() {
            if index == 0 || starts.contains(index + 1) {
                paragraphs.append([sentence])
            } else {
                paragraphs[paragraphs.count - 1].append(sentence)
            }
        }
        return paragraphs.map { $0.joined(separator: " ") }.joined(separator: "\n\n")
    }

    /// Lit les numéros de phrase rendus par le modèle. Liste vide si la réponse n'a pas de
    /// sens (une coupure à chaque phrase d'un long texte).
    public static func parseStarts(_ answer: String, sentenceCount: Int) -> [Int] {
        let numbers = answer
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { Int($0) }
        let starts = Array(Set(numbers.filter { $0 >= 2 && $0 <= sentenceCount })).sorted()
        if sentenceCount >= 5, starts.count == sentenceCount - 1 { return [] }
        return starts
    }

    /// Vrai si la phrase commence par une tournure qui annonce un autre sujet.
    public static func opensNewTopic(_ sentence: String) -> Bool {
        let lead = #"^(?:(?:pis|et|puis|mais|bon|ok|okay|so|and|but)[, ]+)?"#
        let markers = [
            #"sinon\b"#, #"par contre\b"#, #"aussi,"#, #"ensuite\b"#, #"en passant\b"#,
            #"(?:un |l')?autre (?:sujet|chose|affaire|point)\b"#,
            #"(?:sur|pour) un autre sujet\b"#, #"changement de sujet\b"#,
            #"(?:la |une )?(?:dernière|deuxième|troisième) (?:chose|affaire)\b"#,
            #"(?:le |un )?(?:dernier|deuxième|troisième) point\b"#,
            #"pour ce qui est\b"#, #"en ce qui concerne\b"#, #"concernant\b"#, #"côté \p{L}"#,
            #"au niveau d"#, #"à propos d"#, #"par rapport (?:à|au)"#,
            #"pour (?:le|la|les|l')\s?[^,.!?]{1,40},"#,
            #"finalement\b"#, #"pour finir\b"#, #"en terminant\b"#, #"maintenant,"#,
            #"also,"#, #"anyway\b"#, #"by the way\b"#, #"another thing\b"#, #"on another note\b"#,
            #"next,"#, #"finally,"#, #"last thing\b"#,
        ]
        let text = sentence.trimmingCharacters(in: .whitespaces)
        return markers.contains {
            text.range(of: lead + $0, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// « First, … Second, … » en début de phrase ou de proposition. Pas « the first time ».
    private static let englishOrdinals =
        #"(?:^|[.!?:;,]\s+)(?:and |then )?(first|second|third|fourth)(?: of all)?,?\s"#

    /// Vrai si la personne a numéroté elle-même (ordinaux, « un, … deux, … », étapes).
    public static func hasNumberCues(_ text: String) -> Bool {
        let patterns = [
            #"\b(premièrement|deuxièmement|troisièmement|firstly|secondly|thirdly)\b"#,
            #"\ben (premier|deuxième|troisième)\b"#,
            #"\b(première|deuxième|troisième) étape\b"#,
            englishOrdinals,
            #"\bthe (first|second|third) step\b"#,
        ]
        if patterns.contains(where: { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) {
            return true
        }
        return countedItems(in: text) >= 2
    }

    /// Nombre de « Un, », « Deux, »… dits en début de phrase ou de proposition.
    private static func countedItems(in text: String) -> Int {
        let counting = #"(?:^|[.!?:;,]\s+)(un|deux|trois|quatre|cinq|six|one|two|three|four|five)[,:]\s"#
        guard let regex = try? NSRegularExpression(pattern: counting, options: [.caseInsensitive]) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    /// Transforme une liste à puces en liste numérotée: « - x » devient « 1. X. ».
    public static func numbered(_ list: String) -> String {
        var index = 0
        return list.components(separatedBy: "\n").map { line -> String in
            guard line.hasPrefix("- ") else { return line }
            index += 1
            var item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            item = item.prefix(1).uppercased() + item.dropFirst()
            if let last = item.last, !".!?".contains(last) { item += "." }
            return "\(index). \(item)"
        }.joined(separator: "\n")
    }

    /// Mots d'un texte, sans les marques de liste en début de ligne.
    static func words(_ text: String) -> [String] {
        text.replacingOccurrences(of: #"(?m)^\s*(-|\d+\.)\s+"#, with: "", options: .regularExpression)
            .lowercased()
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { !$0.isEmpty }
    }

    /// La mise en liste ne doit pas réécrire: presque tous les mots du résultat viennent du
    /// texte d'origine, et presque tous ceux d'origine s'y retrouvent (seuls les mots qui
    /// numérotaient ou reliaient les éléments peuvent tomber).
    public static func keepsWords(_ output: String, of input: String) -> Bool {
        // Les ordinaux qui numérotaient (« premièrement », « first ») deviennent « 1. »: leur
        // disparition n'est pas une perte de texte.
        let source = words(input).filter { !numberingWords.contains($0) }
        let result = words(output).filter { !numberingWords.contains($0) }
        guard let shares = wordShares(result, of: source) else { return false }
        return shares.invented <= 0.08 && shares.dropped <= 0.25
    }

    private static let numberingWords: Set<String> = [
        "premièrement", "deuxièmement", "troisièmement", "quatrièmement",
        "firstly", "secondly", "thirdly", "first", "second", "third", "fourth",
    ]

    /// Part des mots du résultat absents de l'original (inventés) et part des mots de
    /// l'original absents du résultat (retirés). `nil` si l'un des deux est vide.
    /// Presque tous les mots du résultat viennent de la dictée: au plus `tolerance` de mots
    /// nouveaux (accord, orthographe), et toujours au moins un, pour les textes courts.
    static func keepsDictatedWords(_ output: String, of input: String, tolerance: Double) -> Bool {
        guard let shares = wordShares(output, of: input) else { return false }
        let invented = (shares.invented * Double(words(output).count)).rounded()
        return invented <= 1 || shares.invented <= tolerance
    }

    static func wordShares(_ output: String, of input: String) -> (invented: Double, dropped: Double)? {
        wordShares(words(output), of: words(input))
    }

    private static func wordShares(_ result: [String], of source: [String]) -> (invented: Double, dropped: Double)? {
        guard !source.isEmpty, !result.isEmpty else { return nil }
        var available: [String: Int] = [:]
        for word in source { available[word, default: 0] += 1 }
        var kept = 0
        for word in result where (available[word] ?? 0) > 0 {
            available[word]! -= 1
            kept += 1
        }
        return (Double(result.count - kept) / Double(result.count),
                Double(source.count - kept) / Double(source.count))
    }
}
