import Testing
@testable import MurmureKit

@Test func removesFillers() {
    let cleaner = RuleCleaner()
    #expect(cleaner.clean("Euh, je pense que, euh, ça marche.") == "Je pense que, ça marche.")
    #expect(cleaner.clean("so um we ship it") == "So we ship it")
}

@Test func fillersInsideWordsAreKept() {
    let cleaner = RuleCleaner()
    #expect(cleaner.clean("Un heureux humain.") == "Un heureux humain.")
}

@Test func collapsesStutters() {
    let cleaner = RuleCleaner()
    #expect(cleaner.clean("je je veux le le fichier") == "Je veux le fichier")
}

@Test func keepsIntendedRepetitions() {
    let cleaner = RuleCleaner()
    #expect(cleaner.clean("Nous nous voyons demain, c'est très très bon.") == "Nous nous voyons demain, c'est très très bon.")
}

@Test func appliesDictionaryOnWholeWords() {
    let cleaner = RuleCleaner(dictionary: [
        DictionaryEntry(heard: "on shape", written: "Onshape"),
        DictionaryEntry(heard: "orca", written: "ORCA"),
    ])
    #expect(cleaner.clean("le modèle on shape du projet orca") == "Le modèle Onshape du projet ORCA")
    #expect(cleaner.clean("une orcade") == "Une orcade")
}

@Test func plausibilityGuardRejectsAnswers() {
    let input = "Est-ce que tu peux m'envoyer le fichier demain?"
    #expect(LLMCleaner.isPlausible("Est-ce que tu peux m'envoyer le fichier demain?", for: input, task: .clean(.standard)))
    #expect(!LLMCleaner.isPlausible("", for: input, task: .clean(.standard)))
    let answer = String(repeating: "Bien sûr, voici une longue réponse. ", count: 4)
    #expect(!LLMCleaner.isPlausible(answer, for: input, task: .clean(.standard)))
}

@Test func unwrapStripsQuotes() {
    #expect(LLMCleaner.unwrap("« Bonjour. »") == "Bonjour.")
    #expect(LLMCleaner.unwrap("\"Hello.\"") == "Hello.")
}
