import Foundation

/// Nettoyage d'un bout de dictée: règles, puis modèle de langage, selon le ton et la langue
/// de sortie. Chaque suite de phrases est traitée dans sa langue.
public struct DictationCleanup: Sendable {
    public var rules: RuleCleaner
    public var cleaner: LLMCleaner
    /// Ton du nettoyage; nil = règles seulement.
    public var style: CleanupStyle?
    public var output: OutputLanguage

    public init(rules: RuleCleaner, cleaner: LLMCleaner, style: CleanupStyle?, output: OutputLanguage) {
        self.rules = rules
        self.cleaner = cleaner
        self.style = style
        self.output = output
    }

    public func callAsFunction(_ raw: String) async -> String {
        let ruled = rules.clean(raw)
        guard !ruled.isEmpty else { return ruled }
        // Langue imposée: ce qu'on ne sait pas reconnaître est tenu pour déjà dans cette langue.
        let runs = LanguageDetector.runs(in: ruled, fallback: output.fixed ?? .french)
        var parts: [String] = []
        for run in runs {
            parts.append(await process(run))
        }
        return parts.joined(separator: " ")
    }

    private func process(_ run: LanguageDetector.Run) async -> String {
        // Dit dans l'autre langue que celle de sortie: on traduit (la traduction nettoie aussi).
        if let target = output.fixed, run.language != target {
            return await cleaner.run(.translate(to: target.promptName, from: run.language), on: run.text)
        }
        guard let style, style.usesModel else { return run.text }
        // Quelques mots n'ont rien à nettoyer: on évite le délai du modèle.
        guard run.text.split(separator: " ").count >= 4 else { return run.text }
        return await cleaner.run(.clean(style), on: run.text, language: run.language)
    }
}
