import Foundation
import NaturalLanguage

/// Langue d'une phrase dictée. Murmure distingue le français et l'anglais.
public enum SpokenLanguage: String, CaseIterable, Sendable {
    case french, english

    /// Nom en français: il entre tel quel dans la consigne de traduction.
    public var promptName: String {
        switch self {
        case .french: "français"
        case .english: "anglais"
        }
    }

    var whisperCode: String {
        switch self {
        case .french: "fr"
        case .english: "en"
        }
    }

    var locale: Locale {
        switch self {
        case .french: Locale(identifier: "fr_CA")
        case .english: Locale(identifier: "en_US")
        }
    }

    public var other: SpokenLanguage { self == .french ? .english : .french }
}

/// Langue du texte collé (réglage « Langue de sortie »).
public enum OutputLanguage: String, CaseIterable, Identifiable, Sendable {
    /// Le texte sort dans la langue parlée, phrase par phrase.
    case auto
    /// Toujours en français: une phrase dite en anglais est traduite.
    case french
    /// Toujours en anglais: une phrase dite en français est traduite.
    case english

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: tr("Automatique", "Automatic")
        case .french: "Français"
        case .english: "English"
        }
    }

    /// La langue imposée; nil = suivre la langue parlée.
    public var fixed: SpokenLanguage? {
        switch self {
        case .auto: nil
        case .french: .french
        case .english: .english
        }
    }
}

/// Reconnaît la langue de chaque phrase d'un texte dicté (français ou anglais).
public enum LanguageDetector {
    /// Une suite de phrases de même langue.
    public struct Run: Equatable, Sendable {
        public var text: String
        public var language: SpokenLanguage

        public init(text: String, language: SpokenLanguage) {
            self.text = text
            self.language = language
        }
    }

    /// Sous ce nombre de mots, une phrase ne dit pas sa langue de façon fiable (« OK. »,
    /// « Let's go. » au milieu d'un message en français): elle suit ses voisines.
    static let minimumWords = 4
    /// Sous cette certitude, la phrase suit ses voisines.
    static let minimumConfidence = 0.7

    /// Langue d'une phrase; nil si elle est trop courte ou que la langue est incertaine.
    public static func language(of sentence: String) -> SpokenLanguage? {
        guard sentence.split(whereSeparator: \.isWhitespace).count >= minimumWords else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.french, .english]
        recognizer.processString(sentence)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
              confidence >= minimumConfidence
        else { return nil }
        switch language {
        case .french: return .french
        case .english: return .english
        default: return nil
        }
    }

    /// Découpe le texte en suites de phrases de même langue, dans l'ordre. Une phrase dont la
    /// langue est incertaine prend celle de la phrase d'avant (ou de la première phrase sûre);
    /// si aucune phrase n'est sûre, tout le texte est dans `fallback`.
    public static func runs(in text: String, fallback: SpokenLanguage) -> [Run] {
        let sentences = TextFormatter.sentences(text)
        guard !sentences.isEmpty else { return [] }
        let detected = sentences.map(language(of:))
        var current = detected.compactMap { $0 }.first ?? fallback
        var runs: [Run] = []
        for (sentence, language) in zip(sentences, detected) {
            current = language ?? current
            if let last = runs.last, last.language == current {
                runs[runs.count - 1].text += " " + sentence
            } else {
                runs.append(Run(text: sentence, language: current))
            }
        }
        return runs
    }

    /// Langue de la plus grande partie du texte (en mots).
    public static func dominantLanguage(of text: String, fallback: SpokenLanguage) -> SpokenLanguage {
        var words: [SpokenLanguage: Int] = [:]
        for run in runs(in: text, fallback: fallback) {
            words[run.language, default: 0] += run.text.split(whereSeparator: \.isWhitespace).count
        }
        let other = fallback.other
        return (words[other] ?? 0) > (words[fallback] ?? 0) ? other : fallback
    }
}
