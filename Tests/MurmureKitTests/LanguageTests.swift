import Testing
@testable import MurmureKit

@Test func detectsTheLanguageOfASentence() {
    #expect(LanguageDetector.language(of: "Peux-tu regarder le fichier de réglages et corriger la section des raccourcis?") == .french)
    #expect(LanguageDetector.language(of: "Please run the tests and tell me if anything fails.") == .english)
}

@Test func frenchWithEnglishWordsStaysFrench() {
    #expect(LanguageDetector.language(of: "Faque j'ai fait un pull request pour le bug du dashboard, pis le build a passé.") == .french)
    #expect(LanguageDetector.language(of: "Il reste juste à merger avant le meeting de demain.") == .french)
}

@Test func shortSentencesDoNotDecideALanguage() {
    #expect(LanguageDetector.language(of: "OK.") == nil)
    #expect(LanguageDetector.language(of: "Let's go.") == nil)
}

@Test func splitsATextIntoRunsOfTheSameLanguage() {
    let text = "Je commence mon message en français pour expliquer le contexte. Now I am switching to English to describe the second part. Because why not? Et là je termine en français avec la conclusion."
    let runs = LanguageDetector.runs(in: text, fallback: .french)
    #expect(runs.map(\.language) == [.french, .english, .french])
    // La phrase courte suit sa voisine d'avant.
    #expect(runs[1].text == "Now I am switching to English to describe the second part. Because why not?")
    #expect(runs.map(\.text).joined(separator: " ") == text)
}

@Test func uncertainTextTakesTheFallbackLanguage() {
    #expect(LanguageDetector.runs(in: "OK merci.", fallback: .english) == [.init(text: "OK merci.", language: .english)])
    #expect(LanguageDetector.runs(in: "", fallback: .french).isEmpty)
}

@Test func aLeadingShortSentenceFollowsTheFirstSureOne() {
    let runs = LanguageDetector.runs(in: "Okay. So the first thing I want to say is that the build works fine.", fallback: .french)
    #expect(runs.map(\.language) == [.english])
}

@Test func dominantLanguageCountsWords() {
    #expect(LanguageDetector.dominantLanguage(of: "For the release, I need to update the readme and upload the zip file.", fallback: .french) == .english)
    #expect(LanguageDetector.dominantLanguage(of: "Pour la release, il faut mettre à jour le readme.", fallback: .french) == .french)
}

@Test func outputLanguageFixesALanguageOrFollowsSpeech() {
    #expect(OutputLanguage.auto.fixed == nil)
    #expect(OutputLanguage.french.fixed == .french)
    #expect(OutputLanguage.english.fixed == .english)
}

@Test func cleanupInstructionsFollowTheLanguageOfTheText() {
    let french = LLMCleaner.instructions(for: .clean(.standard), language: .french)
    let english = LLMCleaner.instructions(for: .clean(.standard), language: .english)
    #expect(french.contains("Règles:"))
    #expect(english.contains("Rules:"))
    #expect(!english.contains("Règles:"))
}

@Test func translationOfARunNamesItsSourceLanguage() {
    let run = LLMCleaner.instructions(for: .translate(to: "français", from: .english))
    #expect(run.contains("dictée en anglais"))
    #expect(run.contains("entièrement en français"))
    // La dictée traduite (touche à part) part du français québécois.
    #expect(LLMCleaner.instructions(for: .translate(to: "anglais")).contains("dictée en français québécois"))
}

/// Sans modèle (ton Brut ou Léger, sortie automatique), le texte ne change pas au-delà des règles.
@Test func cleanupWithoutModelOnlyAppliesRules() async {
    let rules = RuleCleaner()
    let texts = [
        "Bon, euh, je commence en français. Then I switch to English for the second sentence. Et je reviens.",
        "M. Tremblay arrive à 10 h. On se voit après?",
        "so um I think we should ship on Tuesday",
    ]
    for style in [nil, CleanupStyle.raw, .light] {
        let cleanup = DictationCleanup(rules: rules, cleaner: LLMCleaner(), style: style, output: .auto)
        for text in texts {
            #expect(await cleanup(text) == rules.clean(text))
        }
    }
}

@Test func englishListCuesAreDetected() {
    #expect(TextFormatter.hasListCues("For the release, I need three things. First, update the readme. Second, bump the version."))
    #expect(TextFormatter.hasNumberCues("First, update the readme. Second, bump the version."))
    #expect(TextFormatter.hasListCues("Here are the steps to install the app on a new Mac."))
    #expect(!TextFormatter.hasListCues("That was the first time I saw the new settings window."))
    #expect(!TextFormatter.hasNumberCues("That was the first time I saw the new settings window."))
}

@Test func numberedEnglishListMayDropItsOrdinals() {
    let input = "For the release, I need three things. First, update the readme. Second, bump the version number. Third, upload the zip file to GitHub."
    let list = "For the release:\n- update the readme\n- bump the version number\n- upload the zip file to GitHub"
    #expect(TextFormatter.keepsWords(list, of: input))
}
