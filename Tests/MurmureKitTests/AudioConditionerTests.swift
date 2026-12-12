import Testing
@testable import MurmureKit

@Test func conditionerRaisesQuietAudioAndPads() {
    let quiet = [Float](repeating: 0.05, count: 1600)
    let out = AudioConditioner.condition(quiet)
    #expect(out.count == 1600 + 2 * AudioConditioner.padding)
    #expect(out[0] == 0)
    #expect(abs(out[AudioConditioner.padding] - 0.5) < 0.001)
    #expect(out[out.count - 1] == 0)
}

@Test func conditionerLeavesLoudAudioAndSilenceAlone() {
    let loud = AudioConditioner.condition([0.8, -0.9])
    #expect(loud[AudioConditioner.padding] == 0.8)
    let silence = AudioConditioner.condition([0, 0, 0])
    #expect(silence.allSatisfy { $0 == 0 })
}

@Test func conditionerCapsGain() {
    let out = AudioConditioner.condition([0.001])
    #expect(abs(out[AudioConditioner.padding] - 0.02) < 0.0001)
}
