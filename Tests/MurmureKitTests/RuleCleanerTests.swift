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
        DictionaryEntry(heard: "nasa", written: "NASA"),
    ])
    #expect(cleaner.clean("le modèle on shape du projet nasa") == "Le modèle Onshape du projet NASA")
    #expect(cleaner.clean("une nasale") == "Une nasale")
}

@Test func plausibilityGuardRejectsAnswers() {
    let input = "Est-ce que tu peux m'envoyer le fichier demain?"
    #expect(LLMCleaner.isPlausible("Est-ce que tu peux m'envoyer le fichier demain?", for: input, task: .clean(.standard)))
    #expect(!LLMCleaner.isPlausible("", for: input, task: .clean(.standard)))
    let answer = String(repeating: "Bien sûr, voici une longue réponse. ", count: 4)
    #expect(!LLMCleaner.isPlausible(answer, for: input, task: .clean(.standard)))
}

/// Cas réels du 2026-12-12: la dictée était une demande en « tu », et le modèle y a répondu
/// avec un texte de la bonne longueur.
@Test func plausibilityGuardRejectsSameLengthAnswers() {
    let clean = LLMCleaner.Task.clean(.standard)
    #expect(!LLMCleaner.isPlausible(
        "Je suis un modèle de langage développé par Apple.",
        for: "Je veux qu'à fin tu me fasses une vue exploser, une petite animation dans Blender.", task: clean))
    #expect(!LLMCleaner.isPlausible(
        "Je ne peux pas générer de vues explosées ou de rendus dans Blender.",
        for: "Puis je veux qu'à la fin de tout ça, tu me fasses une vue explosée, un petit render avec une vue explosée dans le blender.",
        task: clean))
    // Exemple des consignes recopié à la place de la dictée.
    #expect(!LLMCleaner.isPlausible(
        "Faque on a deux affaires à faire, pis après on ferme le ticket.",
        for: "Je veux qu'à la fin tu me fasses une vue explosée dans Blender.", task: clean))
    // Passage du « tu » au « je ».
    #expect(!LLMCleaner.isPlausible(
        "Je veux qu'une fois que j'ai fini le cadre, je fasse une vue explosée dans Blender.",
        for: "Je veux qu'une fois que tu as fini le cadre, tu fasses une vue explosée dans Blender.", task: clean))
}

@Test func plausibilityGuardKeepsSmallCorrections() {
    let clean = LLMCleaner.Task.clean(.standard)
    #expect(LLMCleaner.isPlausible(
        "Je mettrais les pattes aussi un petit peu plus épaisses.",
        for: "Je mettrais les pattes aussi un petit peu plus épaisse.", task: clean))
    #expect(LLMCleaner.isPlausible(
        "Là j'ai fait reset pis là il affiche MKS pas mal longtemps.",
        for: "là j'ai fait reset pi là il affiche MKS pas mal longtemps", task: clean))
    // Le registre soigné peut ajouter des « ne » et changer « pis » en « puis ».
    #expect(LLMCleaner.isPlausible(
        "On a deux choses à faire, puis après, on ne ferme pas le ticket.",
        for: "on a deux choses à faire pis après on ferme pas le ticket", task: .clean(.formal)))
}

@Test func unwrapStripsQuotes() {
    #expect(LLMCleaner.unwrap("« Bonjour. »") == "Bonjour.")
    #expect(LLMCleaner.unwrap("\"Hello.\"") == "Hello.")
}
