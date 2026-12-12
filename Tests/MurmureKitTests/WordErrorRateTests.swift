import Testing
@testable import MurmureKit

@Test func identicalTextHasZeroError() {
    #expect(WordErrorRate.compute(hypothesis: "Le test, ça marche!", reference: "le test ça marche") == 0)
}

@Test func oneWrongWordOutOfFour() {
    #expect(WordErrorRate.compute(hypothesis: "le test ça roule", reference: "le test ça marche") == 0.25)
}

@Test func missingWordCountsAsError() {
    #expect(WordErrorRate.compute(hypothesis: "le test marche", reference: "le test ça marche") == 0.25)
}

@Test func apostrophesAreKept() {
    #expect(WordErrorRate.normalize("L’outil d'IKEA") == ["l'outil", "d'ikea"])
}
