import Foundation
import Observation

/// Source audio de la dictée (le micro, ou un faux pour les tests).
public protocol AudioCapturing: AnyObject {
    var onLevel: ((Float) -> Void)? { get set }
    func start() throws
    @discardableResult func stop() -> [Float]
    /// Copie de l'audio accumulé à partir d'un index, sans arrêter la capture.
    func snapshot(from index: Int) -> [Float]
}

extension AudioRecorder: AudioCapturing {}

/// Délais mesurés d'une dictée, en secondes.
public struct DictationMetrics: Codable, Sendable, Equatable {
    public var audioSeconds: Double
    public var transcribeSeconds: Double
    public var cleanupSeconds: Double
    /// Du relâchement de la touche au collage: la cible est 1 s.
    public var totalSeconds: Double
}

public struct DictationResult: Sendable {
    public let rawText: String
    public let text: String
    public let metrics: DictationMetrics
    public let samples: [Float]
    public let pasted: Bool
}

/// Machine à états de la dictée: touche > micro > transcription > nettoyage > collage.
@MainActor
@Observable
public final class DictationController {
    public enum Phase: Equatable, Sendable {
        case idle
        case listening(handsFree: Bool)
        case processing
        case done(String)
        case failed(String)

        public var isListening: Bool {
            if case .listening = self { return true }
            return false
        }
    }

    public private(set) var phase: Phase = .idle
    /// Niveau du micro 0…1 pendant l'écoute.
    public private(set) var level: Float = 0
    public private(set) var lastMetrics: DictationMetrics?

    /// Faux = Murmure en pause: la touche est ignorée.
    public var isEnabled = true
    public var transcriber: (any Transcriber)?
    /// Nettoyage du texte brut (règles, puis LLM). Nil = texte brut.
    public var cleanup: (@Sendable (String) async -> String)?
    /// Mise en paragraphes et en listes du texte complet, une fois les segments recollés.
    public var format: (@Sendable (String) async -> String)?
    /// Collage dans l'app active. Rend faux si le collage a été refusé (champ sécurisé).
    public var insert: @MainActor (String) -> Bool = { TextInserter.paste($0) == .pasted }
    public var onStart: (@MainActor () -> Void)?
    public var onEnd: (@MainActor () -> Void)?
    public var onResult: (@MainActor (DictationResult) -> Void)?
    /// Dictée sans résultat: la raison, et la durée d'audio captée.
    public var onFailure: (@MainActor (String, [Float]) -> Void)?

    /// Une pression plus courte que ça est un « tap », pas une dictée.
    public var tapThreshold: TimeInterval = 0.3
    /// Fenêtre pour le deuxième tap du mode mains libres.
    public var doubleTapWindow: TimeInterval = 0.35
    /// Durée d'affichage de l'état final avant le retour au repos.
    public var resultDisplayTime: TimeInterval = 1.2
    /// Une dictée plus longue que ça est coupée aux pauses, et chaque segment est traité
    /// pendant que la personne continue de parler. Nil = jamais de coupe.
    public var segmentMinSeconds: TimeInterval? = 6
    /// Silence minimal pour couper un segment.
    public var segmentPause: TimeInterval = 0.6

    @ObservationIgnored private let capture: any AudioCapturing
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var downAt: Date?
    @ObservationIgnored private var awaitingSecondTap = false
    @ObservationIgnored private var tapTimeout: Task<Void, Never>?
    @ObservationIgnored private var resetTask: Task<Void, Never>?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var segments: [Task<Segment, Error>] = []
    @ObservationIgnored private var committed = 0

    private struct Segment: Sendable {
        var raw = ""
        var text = ""
        var transcribeSeconds = 0.0
        var cleanupSeconds = 0.0
    }

    public init(capture: any AudioCapturing, now: @escaping () -> Date = Date.init) {
        self.capture = capture
        self.now = now
        capture.onLevel = { [weak self] level in
            MainActor.assumeIsolated { self?.level = level }
        }
    }

    public func handle(_ event: HotkeyMonitor.Event) {
        switch event {
        case .down: keyDown()
        case .up: keyUp()
        case .escape: cancel()
        }
    }

    /// Force un état sans micro ni modèle: pour les démos et l'assistant de premier lancement.
    public func preview(_ phase: Phase, level: Float = 0) {
        self.phase = phase
        self.level = level
    }

    // MARK: - Touche

    private func keyDown() {
        guard isEnabled else { return }
        switch phase {
        case .idle, .done, .failed:
            startListening()
        case .listening(let handsFree):
            if awaitingSecondTap {
                // Deuxième tap: la dictée continue en mains libres.
                awaitingSecondTap = false
                tapTimeout?.cancel()
                phase = .listening(handsFree: true)
            } else if handsFree {
                finish()
            }
        case .processing:
            break
        }
    }

    private func keyUp() {
        guard case .listening(let handsFree) = phase, !handsFree, !awaitingSecondTap else { return }
        let held = downAt.map { now().timeIntervalSince($0) } ?? 0
        if held >= tapThreshold {
            finish()
            return
        }
        // Tap court: on attend un deuxième tap, sinon on jette.
        awaitingSecondTap = true
        tapTimeout = Task { [weak self, doubleTapWindow] in
            try? await Task.sleep(for: .seconds(doubleTapWindow))
            guard !Task.isCancelled, let self, self.awaitingSecondTap else { return }
            self.onFailure?("tape courte sans deuxième tape", [])
            self.cancel()
        }
    }

    // MARK: - Étapes

    private func startListening() {
        resetTask?.cancel()
        do {
            try capture.start()
        } catch {
            fail("Micro indisponible")
            return
        }
        downAt = now()
        awaitingSecondTap = false
        level = 0
        segments = []
        committed = 0
        phase = .listening(handsFree: false)
        startMonitor()
        onStart?()
    }

    /// Pendant l'écoute: coupe aux pauses et lance le traitement de chaque segment fini.
    private func startMonitor() {
        monitor?.cancel()
        guard let minSeconds = segmentMinSeconds, transcriber != nil else { return }
        monitor = Task { [weak self, segmentPause] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.phase.isListening else { return }
                let tail = self.capture.snapshot(from: self.committed)
                guard let cut = PauseDetector.cutPoint(in: tail, minLeading: minSeconds, pause: segmentPause)
                else { continue }
                self.committed += cut
                self.enqueue(Array(tail[..<cut]))
            }
        }
    }

    /// Transcrit et nettoie un segment, après ceux qui le précèdent.
    private func enqueue(_ samples: [Float]) {
        guard let transcriber else { return }
        let cleanup = cleanup
        let previous = segments.last
        segments.append(Task {
            _ = try? await previous?.value
            guard !PauseDetector.isSilent(samples) else { return Segment() }
            let clock = ContinuousClock()
            let start = clock.now
            let raw = try await transcriber.transcribe(samples)
            let transcribed = clock.now
            var text = raw
            if let cleanup, !raw.isEmpty { text = await cleanup(raw) }
            return Segment(
                raw: raw, text: text,
                transcribeSeconds: (transcribed - start).seconds,
                cleanupSeconds: (clock.now - transcribed).seconds)
        })
    }

    public func cancel() {
        guard phase.isListening || phase == .processing else { return }
        tapTimeout?.cancel()
        awaitingSecondTap = false
        monitor?.cancel()
        work?.cancel()
        segments.forEach { $0.cancel() }
        segments = []
        if phase.isListening {
            capture.stop()
            onEnd?()
        }
        level = 0
        phase = .idle
    }

    private func finish() {
        let releasedAt = now()
        monitor?.cancel()
        let samples = capture.stop()
        onEnd?()
        level = 0
        let audioSeconds = Double(samples.count) / AudioConstants.sampleRate
        guard audioSeconds >= 0.25 else {
            onFailure?("audio trop court", samples)
            phase = .idle
            return
        }
        guard transcriber != nil else {
            fail("Modèle pas encore chargé")
            return
        }
        phase = .processing
        // Il ne reste que la fin de la dictée à traiter: les segments d'avant sont déjà en route.
        if committed < samples.count {
            enqueue(Array(samples[committed...]))
        }
        let pending = segments
        work = Task { [weak self] in
            do {
                var parts: [Segment] = []
                for task in pending { parts.append(try await task.value) }
                guard !Task.isCancelled, let self else { return }
                let raw = parts.map(\.raw).filter { !$0.isEmpty }.joined(separator: " ")
                var text = parts.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
                var formatSeconds = 0.0
                if let format = self.format, !text.isEmpty {
                    let clock = ContinuousClock()
                    let start = clock.now
                    text = await format(text)
                    formatSeconds = (clock.now - start).seconds
                    guard !Task.isCancelled else { return }
                }
                guard !text.isEmpty else {
                    self.onFailure?("transcription vide", samples)
                    self.fail("Rien entendu")
                    return
                }
                let pasted = self.insert(text)
                let last = parts.last ?? Segment()
                let metrics = DictationMetrics(
                    audioSeconds: audioSeconds,
                    transcribeSeconds: last.transcribeSeconds,
                    cleanupSeconds: last.cleanupSeconds + formatSeconds,
                    totalSeconds: self.now().timeIntervalSince(releasedAt))
                self.lastMetrics = metrics
                self.onResult?(DictationResult(
                    rawText: raw, text: text, metrics: metrics, samples: samples, pasted: pasted))
                if pasted {
                    self.phase = .done(text)
                    self.scheduleReset()
                } else {
                    self.fail("Champ sécurisé: texte copié")
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.onFailure?("erreur: \(error.localizedDescription)", samples)
                self?.fail("Transcription échouée")
            }
        }
    }

    private func fail(_ message: String) {
        phase = .failed(message)
        scheduleReset()
    }

    private func scheduleReset() {
        resetTask?.cancel()
        resetTask = Task { [weak self, resultDisplayTime] in
            try? await Task.sleep(for: .seconds(resultDisplayTime))
            guard !Task.isCancelled, let self else { return }
            switch self.phase {
            case .done, .failed: self.phase = .idle
            default: break
            }
        }
    }
}

extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
