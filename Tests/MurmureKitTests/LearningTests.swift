import Testing
@testable import MurmureKit

// MARK: - Clé phonétique

@Test func phoneticKeyGroupsVariants() {
    #expect(PhoneticKey.soundAlike("on shape", "Onshape"))
    #expect(PhoneticKey.soundAlike("on chèpe", "Onshape"))
    #expect(PhoneticKey.soundAlike("Félix", "Felix"))
    #expect(!PhoneticKey.soundAlike("voiture", "auto"))
    #expect(!PhoneticKey.soundAlike("nasale", "NASA"))
}

// MARK: - Variantes dans le dictionnaire

@Test func dictionaryMatchesSoundAlikeVariants() {
    let cleaner = RuleCleaner(dictionary: [DictionaryEntry(heard: "on shape", written: "Onshape")])
    #expect(cleaner.clean("le modèle on chèpe du projet") == "Le modèle Onshape du projet")
    #expect(cleaner.clean("ouvre onshap") == "Ouvre Onshape")
    #expect(cleaner.clean("dans l'onchèpe") == "Dans l'Onshape")
}

@Test func approximateMatchingCanBeTurnedOff() {
    let cleaner = RuleCleaner(dictionary: [DictionaryEntry(heard: "on shape", written: "Onshape")], approximate: false)
    #expect(cleaner.clean("le modèle on chèpe") == "Le modèle on chèpe")
}

@Test func approximateMatchingLeavesOrdinaryTextAlone() {
    let cleaner = RuleCleaner(dictionary: [
        DictionaryEntry(heard: "nasa", written: "NASA"),
        DictionaryEntry(heard: "orque", written: "ORCA"),
        DictionaryEntry(heard: "savier", written: "Xavier"),
    ])
    let text = "Une nasale, or que tu sais, on a vu les orques et Javier avec le savon."
    #expect(cleaner.clean(text) == "Une nasale, or que tu sais, on a vu les orques et Javier avec le savon.")
}

@Test func approximateMatchingDoesNotCrossPunctuation() {
    let cleaner = RuleCleaner(dictionary: [DictionaryEntry(heard: "on shape", written: "Onshape")])
    #expect(cleaner.clean("On. Chape") == "On. Chape")
}

// MARK: - Corrections apprises

@Test func learnsWordReplacements() {
    let pairs = CorrectionLearner.pairs(
        original: "Je travaille dans on chèpe avec savier.",
        corrected: "Je travaille dans Onshape avec Xavier.")
    #expect(pairs == [
        LearnedPair(heard: "on chèpe", written: "Onshape"),
        LearnedPair(heard: "savier", written: "Xavier"),
    ])
}

@Test func ignoresRewordingAndGrammar() {
    // Reformulation: pas une erreur de transcription.
    #expect(CorrectionLearner.pairs(original: "On prend la voiture demain.", corrected: "On prend l'auto demain.").isEmpty)
    // Grammaire sur des petits mots: jamais appris.
    #expect(CorrectionLearner.pairs(original: "Il a dit a Paul.", corrected: "Il a dit à Paul.").isEmpty)
    // Phrase réécrite: trop de mots d'un coup.
    #expect(CorrectionLearner.pairs(
        original: "Je pense que le prototype est prêt pour vendredi.",
        corrected: "Le prototype sera prêt seulement la semaine prochaine, finalement.").isEmpty)
    // Ajout de texte sans rien remplacer.
    #expect(CorrectionLearner.pairs(original: "Bonne idée.", corrected: "Bonne idée. On s'en reparle lundi.").isEmpty)
}

@Test func learnsCapitalizationOfNamesButNotSentenceStarts() {
    #expect(CorrectionLearner.pairs(original: "J'ouvre onshape.", corrected: "J'ouvre Onshape.") == [
        LearnedPair(heard: "onshape", written: "Onshape"),
    ])
    #expect(CorrectionLearner.pairs(original: "fini. ensuite on part.", corrected: "fini. Ensuite on part.").isEmpty)
}

@Test func paletteCorrectionsSkipTheSoundCheck() {
    let pairs = CorrectionLearner.pairs(
        original: "Le projet orque avance.", corrected: "Le projet ORCA avance.", requireSoundAlike: false)
    #expect(pairs == [LearnedPair(heard: "orque", written: "ORCA")])
}

@Test func regionFollowsEditsBetweenAnchors() {
    let before = "Bonjour,\n"
    let after = "\nMerci"
    let value = "Bonjour,\nJe travaille dans Onshape avec Xavier.\nMerci"
    #expect(CorrectionLearner.region(
        in: value, before: before, after: after, expectedStart: 9, originalLength: 40)
        == "Je travaille dans Onshape avec Xavier.")
    // Repère disparu: on abandonne.
    #expect(CorrectionLearner.region(
        in: "Allo\nJe travaille", before: before, after: after, expectedStart: 9, originalLength: 40) == nil)
    // Sans repères (le champ ne contenait que la dictée): tout le champ.
    #expect(CorrectionLearner.region(in: "Texte corrigé", before: "", after: "", expectedStart: 0, originalLength: 12)
        == "Texte corrigé")
}

@Test func sentMessageDoesNotReplaceTheDictation() {
    let original = "Je travaille dans l'on chèpe avec Xavier."
    #expect(CorrectionLearner.isStillDictation("Je travaille dans l'Onshape avec Xavier.", original: original))
    // The field after sending: empty, placeholder, next message.
    #expect(!CorrectionLearner.isStillDictation("", original: original))
    #expect(!CorrectionLearner.isStillDictation("Répondre…", original: original))
    #expect(!CorrectionLearner.isStillDictation("Peux-tu aussi vérifier la facture?", original: original))
}

@Test func veryShortDictationCanBeCorrectedEntirely() {
    #expect(CorrectionLearner.isStillDictation("Onshape", original: "On chèpe"))
    #expect(!CorrectionLearner.isStillDictation("Répondre…", original: "On chèpe"))
}
