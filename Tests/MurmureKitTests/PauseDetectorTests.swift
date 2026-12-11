import Foundation
import Testing
@testable import MurmureKit

private func speech(_ seconds: Double) -> [Float] {
    (0..<Int(seconds * 16_000)).map { Float(sin(Double($0) * 0.2)) * 0.2 }
}

private func silence(_ seconds: Double) -> [Float] {
    [Float](repeating: 0.0005, count: Int(seconds * 16_000))
}

@Test func findsPauseAfterEnoughSpeech() throws {
    let audio = speech(7) + silence(1) + speech(2)
    let cut = try #require(PauseDetector.cutPoint(in: audio, minLeading: 6, pause: 0.6))
    let seconds = Double(cut) / 16_000
    #expect(seconds > 7 && seconds < 8)
}

@Test func ignoresPauseTooEarly() {
    let audio = speech(2) + silence(1) + speech(2)
    #expect(PauseDetector.cutPoint(in: audio, minLeading: 6, pause: 0.6) == nil)
}

@Test func ignoresShortGaps() {
    let audio = speech(7) + silence(0.2) + speech(2)
    #expect(PauseDetector.cutPoint(in: audio, minLeading: 6, pause: 0.6) == nil)
}

@Test func pureSilenceHasNoCut() {
    #expect(PauseDetector.cutPoint(in: silence(10), minLeading: 6, pause: 0.6) == nil)
    #expect(PauseDetector.isSilent(silence(1)))
    #expect(!PauseDetector.isSilent(speech(1)))
}
