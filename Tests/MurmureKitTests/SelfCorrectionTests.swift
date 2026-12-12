import Testing
@testable import MurmureKit

@Test func correctionCuesAreDetected() {
    #expect(SelfCorrection.hasCue("je parlais du projet A là je me suis trompé je parlais du projet B"))
    #expect(SelfCorrection.hasCue("on se voit lundi non je veux dire mardi"))
    #expect(SelfCorrection.hasCue("envoie-le à Marc en fait non à Julie"))
    #expect(SelfCorrection.hasCue("ten screws scratch that twelve screws"))
    #expect(!SelfCorrection.hasCue("on a testé la lame A pis après la lame B"))
    #expect(!SelfCorrection.hasCue("le correctionnel est fermé"))
}

@Test func correctedDictationMayShrink() {
    let input = "envoie le rapport à Marc en fait non envoie-le à Julie"
    #expect(LLMCleaner.isPlausible("Envoie le rapport à Julie.", for: input, task: .clean(.standard)))
}

@Test func correctedDictationMustKeepDictatedWords() {
    let input = "envoie le rapport à Marc en fait non envoie-le à Julie"
    #expect(!LLMCleaner.isPlausible("Voici le rapport demandé.", for: input, task: .clean(.standard)))
}

@Test func plainDictationStillRejectsBigCuts() {
    let input = "on a testé la lame A pis après on a testé la lame B qui coupait mieux"
    #expect(!LLMCleaner.isPlausible("On a testé la lame B.", for: input, task: .clean(.standard)))
}
