import Testing
@testable import MurmureKit

@Test func sentencesSplitOnStrongPunctuation() {
    let text = "Le test a bien été. As-tu vu M. Tremblay? Il mesure 3.5 mm! On continue demain."
    #expect(TextFormatter.sentences(text) == [
        "Le test a bien été.", "As-tu vu M. Tremblay?", "Il mesure 3.5 mm!", "On continue demain.",
    ])
}

@Test func listCuesAreDetected() {
    #expect(TextFormatter.hasListCues("Il faut apporter le prototype, les plans, le chargeur pis le rapport."))
    #expect(TextFormatter.hasListCues("Premièrement, tu enlèves la batterie. Deuxièmement, tu dévisses."))
    #expect(TextFormatter.hasListCues("J'ai trois points. Un, le moteur chauffe. Deux, la batterie est faible."))
    #expect(!TextFormatter.hasListCues("J'ai parlé à Marc pis à Julie hier, ils sont d'accord avec le plan."))
    #expect(!TextFormatter.hasListCues("Peux-tu m'écrire une liste des meilleurs moteurs pour le projet?"))
}

@Test func numberCuesTurnBulletsIntoNumbers() {
    #expect(TextFormatter.hasNumberCues("Un, le moteur chauffe. Deux, la batterie est faible."))
    #expect(!TextFormatter.hasNumberCues("Il faut du lait, des œufs pis du pain."))
    let list = "J'ai deux points:\n- le moteur chauffe trop\n- le poids est élevé."
    #expect(TextFormatter.numbered(list) == "J'ai deux points:\n1. Le moteur chauffe trop.\n2. Le poids est élevé.")
}

@Test func topicMarkersOpenParagraphs() {
    #expect(TextFormatter.opensNewTopic("Sinon, pour le budget, il va falloir qu'on se parle."))
    #expect(TextFormatter.opensNewTopic("Pis en passant, as-tu eu des nouvelles du fournisseur?"))
    #expect(TextFormatter.opensNewTopic("Dernière affaire, le budget."))
    #expect(!TextFormatter.opensNewTopic("Je pense que le bruit vient du support."))
    #expect(!TextFormatter.opensNewTopic("On va essayer de le renforcer la semaine prochaine."))
}

@Test func paragraphsAreJoinedAtTheGivenSentences() {
    let sentences = ["Un.", "Deux.", "Trois.", "Quatre."]
    #expect(TextFormatter.join(sentences, startingParagraphsAt: [3]) == "Un. Deux.\n\nTrois. Quatre.")
    #expect(TextFormatter.join(sentences, startingParagraphsAt: []) == "Un. Deux. Trois. Quatre.")
}

@Test func modelAnswersAreParsedDefensively() {
    #expect(TextFormatter.parseStarts("3, 5", sentenceCount: 5) == [3, 5])
    #expect(TextFormatter.parseStarts("0", sentenceCount: 5) == [])
    #expect(TextFormatter.parseStarts("Réponse: 1, 2, 9", sentenceCount: 4) == [2])
    #expect(TextFormatter.parseStarts("2, 3, 4, 5", sentenceCount: 5) == [])
}

@Test func listsMustKeepTheWords() {
    let input = "Voici les étapes. Premièrement, tu enlèves la batterie. Deuxièmement, tu dévisses le capot."
    let good = "Voici les étapes:\n1. Tu enlèves la batterie.\n2. Tu dévisses le capot."
    #expect(TextFormatter.keepsWords(good, of: input))
    let invented = "Voici les étapes:\n- le moteur A\n- le moteur B\n- le moteur C"
    #expect(!TextFormatter.keepsWords(invented, of: input))
    let translated = "Here are the steps:\n1. Remove the battery.\n2. Unscrew the cover."
    #expect(!TextFormatter.keepsWords(translated, of: input))
}
