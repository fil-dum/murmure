import Testing
@testable import MurmureKit

@Test func onlyRewritingTonesUseTheModel() {
    #expect(!CleanupStyle.raw.usesModel)
    #expect(!CleanupStyle.light.usesModel)
    #expect(CleanupStyle.standard.usesModel)
    #expect(CleanupStyle.formal.usesModel)
    #expect(CleanupStyle.casual.usesModel)
}

/// Le ton Léger rend le texte tel quel, sans appeler le modèle (donc sans délai).
@Test func lightToneReturnsTextUntouched() async {
    let text = "Faque on a deux affaires à faire, pis après on ferme le ticket."
    let cleaner = LLMCleaner()
    #expect(await cleaner.run(.clean(.light), on: text) == text)
    #expect(await cleaner.run(.clean(.raw), on: text) == text)
}
