import Testing
@testable import MurmureKit

@Test func normalSpeechIsKept() {
    let text = "Je vais passer au bureau demain matin pour finir le montage du prototype."
    #expect(HallucinationGuard.filter(text, audioSeconds: 5) == text)
}

@Test func tooMuchTextForTheDurationIsDropped() {
    let text = "Merci d'avoir regardé cette vidéo, n'oubliez pas de vous abonner à la chaîne."
    #expect(HallucinationGuard.filter(text, audioSeconds: 1) == "")
}

@Test func shortTextOnShortAudioIsKept() {
    #expect(HallucinationGuard.filter("Onshape", audioSeconds: 0.3) == "Onshape")
}

@Test func repeatedPhraseCollapsesToOne() {
    #expect(HallucinationGuard.filter("Merci. Merci. Merci. Merci.", audioSeconds: 4) == "Merci.")
    #expect(
        HallucinationGuard.filter("ok on y va, on y va, on y va, on y va.", audioSeconds: 4)
            == "ok on y va.")
}

@Test func shortWordsSaidThreeTimesStay() {
    #expect(HallucinationGuard.filter("non, non, non", audioSeconds: 2) == "non, non, non")
    #expect(HallucinationGuard.filter("c'est très très très bon", audioSeconds: 2) == "c'est très très très bon")
}

@Test func shortWordInRealLoopCollapses() {
    #expect(HallucinationGuard.filter("oui oui oui oui oui oui", audioSeconds: 3) == "oui")
}

@Test func emptyStaysEmpty() {
    #expect(HallucinationGuard.filter("  ", audioSeconds: 1) == "")
}
