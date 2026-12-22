import Foundation

/// Une correction apprise: ce que murmure a écrit, et ce que l'utilisateur a mis à la place.
public struct LearnedPair: Codable, Hashable, Sendable {
    public var heard: String
    public var written: String

    public init(heard: String, written: String) {
        self.heard = heard
        self.written = written
    }

    /// Même paire, casse de la forme entendue ignorée.
    public func matches(_ other: LearnedPair) -> Bool {
        heard.caseInsensitiveCompare(other.heard) == .orderedSame && written == other.written
    }
}

/// Tire des corrections de vocabulaire de la différence entre le texte collé et sa version
/// retouchée par l'utilisateur. Seuls les petits remplacements comptent (1 à 3 mots de chaque
/// côté); une phrase réécrite n'est pas une erreur de transcription.
public enum CorrectionLearner {
    public static let maxWords = 3

    private struct Token {
        let core: String
        let sentenceStart: Bool
    }

    /// - Parameter requireSoundAlike: exiger que l'ancien et le nouveau mot se prononcent à peu
    ///   près pareil. Vrai pour les corrections captées en douce (on ignore les reformulations),
    ///   faux quand l'utilisateur corrige exprès dans la palette.
    public static func pairs(original: String, corrected: String, requireSoundAlike: Bool = true) -> [LearnedPair] {
        let a = tokens(original), b = tokens(corrected)
        guard !a.isEmpty, !b.isEmpty, a.count <= 600, b.count <= 600 else { return [] }

        // Plus longue suite commune de mots (comparaison exacte, casse comprise).
        var lcs = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                lcs[i][j] = a[i].core == b[j].core ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }

        var result: [LearnedPair] = []
        var i = 0, j = 0
        var removed: [Token] = [], added: [Token] = []
        func flush() {
            defer { removed = []; added = [] }
            guard let pair = candidate(removed, added, requireSoundAlike: requireSoundAlike),
                  !result.contains(where: { $0.matches(pair) })
            else { return }
            result.append(pair)
        }
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i].core == b[j].core {
                flush()
                i += 1; j += 1
            } else if j < b.count, i == a.count || lcs[i][j + 1] >= lcs[i + 1][j] {
                added.append(b[j]); j += 1
            } else {
                removed.append(a[i]); i += 1
            }
        }
        flush()
        return result
    }

    private static func candidate(_ removed: [Token], _ added: [Token], requireSoundAlike: Bool) -> LearnedPair? {
        guard (1...maxWords).contains(removed.count), (1...maxWords).contains(added.count) else { return nil }
        var heard = removed.map(\.core).joined(separator: " ")
        var written = added.map(\.core).joined(separator: " ")
        (heard, written) = stripSharedElision(heard, written)
        guard !heard.isEmpty, !written.isEmpty, heard != written else { return nil }
        guard !CommonWords.onlyCommon(heard), !CommonWords.onlyCommon(written) else { return nil }
        guard !heard.allSatisfy(\.isNumber), !written.allSatisfy(\.isNumber) else { return nil }

        if heard.lowercased() == written.lowercased() {
            // Casse seulement: utile pour un nom propre (« onshape » → « Onshape »), pas pour
            // une majuscule de début de phrase.
            guard written.contains(where: \.isUppercase) else { return nil }
            if removed.first?.sentenceStart == true,
               heard.dropFirst() == written.dropFirst() { return nil }
        } else if requireSoundAlike {
            let ka = PhoneticKey.of(heard), kb = PhoneticKey.of(written)
            let longest = max(ka.count, kb.count)
            guard longest > 0, Double(PhoneticKey.cost(ka, kb)) / 2 / Double(longest) <= 0.5 else { return nil }
        }
        return LearnedPair(heard: heard, written: written)
    }

    /// « l'on chèpe » → « l'Onshape »: l'article élidé commun ne fait pas partie du mot appris.
    private static func stripSharedElision(_ a: String, _ b: String) -> (String, String) {
        let pattern = "^[\\p{L}]{1,2}['’]"
        guard let ra = a.range(of: pattern, options: .regularExpression),
              let rb = b.range(of: pattern, options: .regularExpression),
              a[ra].lowercased() == b[rb].lowercased()
        else { return (a, b) }
        return (String(a[ra.upperBound...]), String(b[rb.upperBound...]))
    }

    private static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        var sentenceStart = true
        for raw in text.split(whereSeparator: \.isWhitespace) {
            let core = raw.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
            if !core.isEmpty { result.append(Token(core: core, sentenceStart: sentenceStart)) }
            if let last = raw.last { sentenceStart = ".!?…:".contains(last) } else { sentenceStart = false }
        }
        return result
    }

    /// Whether what the field holds now is still the dictation, possibly corrected. In a chat app the
    /// field is emptied when the message is sent, then shows a placeholder or the next message: none of
    /// that may replace the corrections already seen.
    public static func isStillDictation(_ current: String, original: String) -> Bool {
        let words = tokens(original).map { $0.core.lowercased() }
        let now = Set(tokens(current).map { $0.core.lowercased() })
        guard !words.isEmpty, !now.isEmpty else { return false }
        if words.count(where: now.contains) * 2 >= words.count { return true }
        // Very short dictation: the corrected words can be most of it.
        return !pairs(original: original, corrected: current).isEmpty
    }

    /// Dans le contenu actuel d'un champ, la portion entre les deux repères pris autour du texte
    /// collé. Nil si un repère a disparu, ou si la portion a trop grossi pour être la même dictée.
    public static func region(in value: String, before: String, after: String, expectedStart: Int, originalLength: Int) -> String? {
        let ns = value as NSString
        var start = 0
        if !before.isEmpty {
            var best: NSRange?
            var search = NSRange(location: 0, length: ns.length)
            while true {
                let found = ns.range(of: before, options: [], range: search)
                guard found.location != NSNotFound else { break }
                if best == nil || abs(NSMaxRange(found) - expectedStart) < abs(NSMaxRange(best!) - expectedStart) {
                    best = found
                }
                let next = found.location + 1
                guard next < ns.length else { break }
                search = NSRange(location: next, length: ns.length - next)
            }
            guard let best else { return nil }
            start = NSMaxRange(best)
        }
        var end = ns.length
        if !after.isEmpty {
            let found = ns.range(of: after, options: [], range: NSRange(location: start, length: ns.length - start))
            guard found.location != NSNotFound else { return nil }
            end = found.location
        }
        guard end >= start, end - start <= originalLength * 2 + 200 else { return nil }
        return ns.substring(with: NSRange(location: start, length: end - start))
    }
}
