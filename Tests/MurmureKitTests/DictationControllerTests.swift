import Foundation
import Testing
@testable import MurmureKit

final class FakeCapture: AudioCapturing {
    var onLevel: ((Float) -> Void)?
    var started = 0
    var stopped = 0
    var audio = [Float](repeating: 0.1, count: 16_000)

    func start() throws { started += 1 }
    func stop() -> [Float] {
        stopped += 1
        return audio
    }
    func snapshot(from index: Int) -> [Float] {
        index < audio.count ? Array(audio[index...]) : []
    }
}

struct FakeTranscriber: Transcriber {
    var text = "bonjour le monde"
    func prepare() async throws {}
    func transcribe(_ samples: [Float]) async throws -> String { text }
}

@MainActor
final class Harness {
    let capture = FakeCapture()
    var time = Date(timeIntervalSince1970: 0)
    var pasted: [String] = []
    lazy var controller: DictationController = {
        let controller = DictationController(capture: capture, now: { [unowned self] in self.time })
        controller.transcriber = FakeTranscriber()
        controller.insert = { [unowned self] text in
            self.pasted.append(text)
            return .pasted
        }
        controller.doubleTapWindow = 0.05
        controller.resultDisplayTime = 0.05
        return controller
    }()

    func advance(_ seconds: TimeInterval) { time = time.addingTimeInterval(seconds) }

    func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
@Test func holdThenReleasePastesTranscript() async {
    let h = Harness()
    h.controller.handle(.down)
    #expect(h.controller.phase == .listening(handsFree: false))
    h.advance(1.0)
    h.controller.handle(.up)
    #expect(h.controller.phase == .processing)
    await h.waitUntil { !h.pasted.isEmpty }
    #expect(h.pasted == ["bonjour le monde"])
    #expect(h.controller.phase == .done("bonjour le monde"))
    await h.waitUntil { h.controller.phase == .idle }
    #expect(h.controller.phase == .idle)
}

@MainActor
@Test func shortTapAloneIsDiscarded() async {
    let h = Harness()
    h.controller.handle(.down)
    h.advance(0.1)
    h.controller.handle(.up)
    await h.waitUntil { h.controller.phase == .idle }
    #expect(h.controller.phase == .idle)
    #expect(h.pasted.isEmpty)
    #expect(h.capture.stopped == 1)
}

@MainActor
@Test func doubleTapLocksHandsFreeUntilNextPress() async {
    let h = Harness()
    h.controller.handle(.down)
    h.advance(0.1)
    h.controller.handle(.up)
    h.controller.handle(.down)
    #expect(h.controller.phase == .listening(handsFree: true))
    h.advance(0.1)
    h.controller.handle(.up)
    #expect(h.controller.phase == .listening(handsFree: true))
    h.advance(5)
    h.controller.handle(.down)
    await h.waitUntil { !h.pasted.isEmpty }
    #expect(h.pasted == ["bonjour le monde"])
    #expect(h.capture.started == 1)
}

@MainActor
@Test func escapeCancelsWithoutPasting() async {
    let h = Harness()
    h.controller.handle(.down)
    h.advance(1)
    h.controller.handle(.escape)
    #expect(h.controller.phase == .idle)
    try? await Task.sleep(for: .milliseconds(30))
    #expect(h.pasted.isEmpty)
}

@MainActor
@Test func cleanupRunsBeforePaste() async {
    let h = Harness()
    h.controller.cleanup = { $0.uppercased() }
    h.controller.handle(.down)
    h.advance(1)
    h.controller.handle(.up)
    await h.waitUntil { !h.pasted.isEmpty }
    #expect(h.pasted == ["BONJOUR LE MONDE"])
}

@MainActor
@Test func pausedControllerIgnoresTheKey() {
    let h = Harness()
    h.controller.isEnabled = false
    h.controller.handle(.down)
    #expect(h.controller.phase == .idle)
    #expect(h.capture.started == 0)
}

@MainActor
@Test func heldTextIsNotReportedAsPasted() async {
    let h = Harness()
    var results: [DictationResult] = []
    h.controller.insert = { _ in .held("Copié: l'app a changé") }
    h.controller.onResult = { results.append($0) }
    h.controller.handle(.down)
    h.advance(1)
    h.controller.handle(.up)
    await h.waitUntil { !results.isEmpty }
    #expect(results.first?.pasted == false)
    #expect(h.controller.phase == .failed("Copié: l'app a changé"))
}

@MainActor
@Test func escapeHandsBackTheAudio() {
    let h = Harness()
    var kept: [Float] = []
    h.controller.onCancel = { kept = $0 }
    h.controller.handle(.down)
    h.advance(1)
    h.controller.handle(.escape)
    #expect(kept.count == h.capture.audio.count)
}

@MainActor
@Test func retryTranscribesKeptAudioAgain() async {
    let h = Harness()
    h.controller.retry(h.capture.audio)
    #expect(h.controller.phase == .processing)
    await h.waitUntil { !h.pasted.isEmpty }
    #expect(h.pasted == ["bonjour le monde"])
    #expect(h.capture.started == 0)
}
