import AppKit
import IslandKit
import MurmureKit
import Observation
import UniformTypeIdentifiers
import os

package enum SettingsKey {
    package static let showMenuBarIcon = "showMenuBarIcon"
    package static let triggerKey = "triggerKey"
    package static let triggerKeyCodes = "triggerKeyCodes"
    package static let translateKeyCode = "translateKeyCode"
    package static let translateKey = "translateKey"
    package static let translateLanguage = "translateLanguage"
    package static let outputLanguage = "outputLanguage"
    package static let lastUpdateCheck = "lastUpdateCheck"
    package static let engine = "engine"
    package static let keepAudio = "keepAudioForBench"
    package static let cleanupEnabled = "cleanupEnabled"
    package static let defaultStyle = "defaultStyle"
    package static let pauseMedia = "pauseMedia"
    package static let sounds = "sounds"
    package static let microphoneUID = "microphoneUID"
    package static let avoidBluetoothMic = "avoidBluetoothMic"
    package static let historyRetention = "historyRetention"
    package static let pasteLastCombo = "pasteLastCombo"
    package static let paletteCombo = "paletteCombo"
    package static let notchWaveform = "notchWaveform"
    package static let islandSize = "islandSize"
    package static let structureText = "structureText"
    package static let onboardingDone = "onboardingDone"
    package static let learnFromEdits = "learnFromEdits"
    package static let learningMode = "learningMode"
    package static let learningSince = "learningSince"
    package static let approximateMatching = "approximateMatching"
}

let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "murmure", category: "dictation")

package enum EngineStatus: Equatable {
    case loading
    case ready
    case failed(String)
}

/// Une ligne du journal de diagnostic: les délais d'une dictée.
package struct DiagnosticEntry: Identifiable {
    package let id = UUID()
    package let date = Date()
    package let metrics: DictationMetrics
    package let words: Int
}

/// Audio de la dernière dictée, gardé en mémoire seulement (jamais sur le disque) pour la réessayer.
struct LastAudio {
    let samples: [Float]
    let translate: Bool
}

/// Ce que l'app hôte (canif ou Murmure) apporte à la dictée.
public struct DictationHost {
    /// Le nom écrit dans la palette et les textes.
    public var appName: String
    public var folder: URL
    /// Devant chaque clé de réglage: vide pour Murmure, « dictation. » pour canif.
    public var prefix: String
    /// L'app offre les sons de début et de fin.
    public var offersSounds: Bool
    /// Touche de traduction et raccourcis proposés d'office.
    public var suggestsShortcuts: Bool
    public var openSettings: @MainActor () -> Void
    /// Met la musique en pause (vrai si elle jouait), puis la relance. Sans eux, ou quand l'app ne
    /// sait pas (nil), la touche Lecture/Pause est simulée.
    public var pauseMusic: (@MainActor () -> Bool?)?
    public var resumeMusic: (@MainActor () -> Void)?

    public init(
        appName: String, folder: URL, prefix: String = "", offersSounds: Bool = true, suggestsShortcuts: Bool = true,
        openSettings: @escaping @MainActor () -> Void,
        pauseMusic: (@MainActor () -> Bool?)? = nil, resumeMusic: (@MainActor () -> Void)? = nil
    ) {
        self.appName = appName
        self.folder = folder
        self.prefix = prefix
        self.offersSounds = offersSounds
        self.suggestsShortcuts = suggestsShortcuts
        self.openSettings = openSettings
        self.pauseMusic = pauseMusic
        self.resumeMusic = resumeMusic
    }
}

/// La dictée au complet, partagée par canif et Murmure: touches, moteur, pipeline, stockage,
/// palette, et ce que l'île en montre.
@MainActor
@Observable
public final class DictationCenter {
    @ObservationIgnored public let host: DictationHost
    package let permissions = Permissions()
    package let dictation: DictationController
    /// Une dictée ou une transcription est en cours.
    public var isBusy: Bool { dictation.phase != .idle }
    package let history: HistoryStore
    package let dictionary: DictionaryStore
    package let stats: StatsStore
    package let appModes: AppModeStore
    package let learning: LearningStore

    package private(set) var hotkeyActive = false
    package private(set) var engineStatus: EngineStatus = .loading
    package private(set) var diagnostics: [DiagnosticEntry] = []
    /// Dernière dictée réessayable (réussie, vide, échouée ou annulée).
    private(set) var lastAudio: LastAudio?
    package var canRetry: Bool { lastAudio != nil }
    /// L'île montre un fichier en cours de transcription, pas une dictée.
    private(set) var isTranscribingFile = false
    /// Le dernier texte est au presse-papiers au lieu d'être collé.
    private(set) var wasCopied = false
    /// La dictée en cours sera traduite.
    private(set) var translating = false
    /// Incrémenté à chaque changement de réglage stocké dans UserDefaults, pour rafraîchir les vues.
    private var settingsRevision = 0

    @ObservationIgnored private let hotkey = HotkeyMonitor()
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private let cleaner = LLMCleaner()
    @ObservationIgnored private let media = MediaPauser()
    @ObservationIgnored private let watcher = CorrectionWatcher()
    @ObservationIgnored private var retryTimer: Timer?
    @ObservationIgnored private var palette: PaletteWindowController?
    @ObservationIgnored weak var island: IslandModel?
    package private(set) var isRunning = false
    @ObservationIgnored private var didPauseMusic = false
    @ObservationIgnored private var fileTask: Task<Void, Never>?
    /// Change à chaque démarrage et arrêt: une ancienne boucle d'observation s'éteint d'elle-même.
    @ObservationIgnored private var session = 0
    /// Prévenu quand les réglages enregistrent une touche, pour que l'app hôte se taise aussi.
    @ObservationIgnored public var onRecordingKey: ((Bool) -> Void)?
    @ObservationIgnored private var engineLoad: Task<Void, Never>?
    /// Contexte de la dictée en cours.
    @ObservationIgnored private var targetApp: NSRunningApplication?

    @ObservationIgnored let defaults: PrefixedDefaults

    public init(host: DictationHost) {
        self.host = host
        let folder = DictationFolder(url: host.folder)
        defaults = PrefixedDefaults(prefix: host.prefix)
        dictation = DictationController(capture: recorder)
        // Le temps de cliquer l'île pour ouvrir la dernière dictée.
        dictation.resultDisplayTime = 1.6
        defaults.register(defaults: [
            SettingsKey.learnFromEdits: true,
            SettingsKey.approximateMatching: true,
            SettingsKey.cleanupEnabled: true,
            SettingsKey.structureText: true,
            SettingsKey.avoidBluetoothMic: true,
            SettingsKey.sounds: false,
            SettingsKey.pauseMedia: false,
            SettingsKey.notchWaveform: true,
            SettingsKey.translateLanguage: "anglais",
        ])
        history = HistoryStore(folder: folder, defaults: defaults)
        dictionary = DictionaryStore(folder: folder)
        stats = StatsStore(folder: folder)
        appModes = AppModeStore(folder: folder)
        learning = LearningStore(folder: folder, defaults: defaults)
        watcher.onPairs = { [weak self] pairs in
            guard let self else { return }
            self.learning.record(pairs, dictionary: self.dictionary)
        }
    }

    /// Démarre la dictée et la montre dans cette île.
    public func start(in island: IslandModel) {
        guard !isRunning else { return }
        isRunning = true
        session += 1
        self.island = island
        dictation.isEnabled = true
        applyMicrophone()
        hotkey.triggers = triggers
        hotkey.secondaryTrigger = translateTrigger
        hotkey.onEvent = { [weak self] event in
            MainActor.assumeIsolated { self?.keyEvent(event, translate: false) }
        }
        hotkey.onSecondaryEvent = { [weak self] event in
            MainActor.assumeIsolated { self?.keyEvent(event, translate: true) }
        }
        hotkey.capturesEscape = { [weak self] in
            MainActor.assumeIsolated { self?.dictation.phase.isListening ?? false }
        }
        installCombos()

        dictation.onStart = { [weak self] in self?.dictationStarted() }
        dictation.onEnd = { [weak self] in self?.dictationEnded() }
        dictation.onResult = { [weak self] result in self?.record(result) }
        dictation.insert = { [weak self] text in self?.insert(text) ?? .pasted }
        dictation.onCancel = { [weak self] samples in self?.keepForRetry(samples) }
        dictation.onFailure = { [weak self] reason, samples in
            self?.keepForRetry(samples)
            let seconds = Double(samples.count) / AudioConstants.sampleRate
            // error: conservé par macOS (info ne l'est pas), pour diagnostiquer après coup.
            log.error("Dictée sans résultat: \(reason, privacy: .public), \(seconds, format: .fixed(precision: 2)) s d'audio")
            if let self, self.keepsAudio, !samples.isEmpty {
                BenchRecorder.save(samples, in: self.benchFolder, prefix: "echec-")
            }
        }

        palette = palette ?? PaletteWindowController(state: self)
        startHotkeyWhenAllowed()
        loadEngine()
        if permissions.microphone == .granted { recorder.prepare() }
        followPhase(session)
    }

    /// Arrête tout: touches, micro, palette, île. Le modèle de transcription quitte la mémoire.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        session += 1
        fileTask?.cancel()
        fileTask = nil
        dictation.cancel()
        dictation.isEnabled = false
        dictation.preview(.idle)
        hotkey.stop()
        hotkeyActive = false
        retryTimer?.invalidate()
        retryTimer = nil
        watcher.finish()
        palette?.hide()
        engineLoad?.cancel()
        dictation.transcriber = nil
        engineStatus = .loading
        recorder.release()
        lastAudio = nil
        isTranscribingFile = false
        wasCopied = false
        translating = false
        island?.remove(Self.activityID)
    }

    /// Le panneau de l'île montre la dictée tant qu'elle n'est pas finie.
    private func followPhase(_ session: Int) {
        guard isRunning, session == self.session else { return }
        let activity = withObservationTracking { self.activity } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.followPhase(session) } }
        }
        if let activity { island?.set(activity) } else { island?.remove(Self.activityID) }
    }

    // MARK: - Dictée

    private func keyEvent(_ event: HotkeyMonitor.Event, translate: Bool) {
        if event == .down, dictation.isEnabled, canStart {
            translating = translate
            isTranscribingFile = false
            wasCopied = false
        }
        dictation.handle(event)
    }

    /// Vrai quand une touche lancerait une dictée: ni écoute, ni traitement en cours.
    private var canStart: Bool {
        switch dictation.phase {
        case .idle, .done, .failed: true
        default: false
        }
    }

    /// Au début de l'écoute: fige le contexte et prépare la suite.
    private func dictationStarted() {
        // La dictée précédente est close: ses corrections comptent maintenant.
        watcher.finish()
        prepareContext()
        if pauseMedia {
            if let paused = host.pauseMusic?() { didPauseMusic = paused } else { media.pauseIfPlaying() }
        }
        log.info("Micro utilisé: \(self.activeMicrophoneName, privacy: .public)")
        if sounds, host.offersSounds { NSSound(named: "Tink")?.play() }
    }

    /// Fige l'app cible et le ton, et prépare le nettoyage.
    private func prepareContext() {
        targetApp = NSWorkspace.shared.frontmostApplication
        if learning.enabled, let pid = targetApp?.processIdentifier { CorrectionWatcher.prepare(pid: pid) }
        let rules = RuleCleaner(dictionary: dictionary.entries, approximate: approximateMatching)
        let cleaner = cleaner
        let task = currentTask()
        let output = outputLanguage
        // Langue imposée: une phrase dite dans l'autre langue sera traduite, quel que soit le ton.
        let runTranslation = translating ? nil : output.fixed.map { LLMCleaner.Task.translate(to: $0.promptName, from: $0.other) }
        Task {
            if let task { await cleaner.prewarm(task, language: output.fixed) }
            if let runTranslation { await cleaner.prewarm(runTranslation) }
        }
        if case .translate = task {
            // Dictée traduite (touche à part): tout le texte, vers la langue choisie pour cette touche.
            dictation.cleanup = { raw in
                let ruled = rules.clean(raw)
                guard let task else { return ruled }
                return await cleaner.run(task, on: ruled)
            }
        } else {
            var style: CleanupStyle?
            if case .clean(let chosen) = task { style = chosen }
            let cleanup = DictationCleanup(rules: rules, cleaner: cleaner, style: style, output: output)
            dictation.cleanup = { raw in await cleanup(raw) }
        }
        // Paragraphes et listes: sur le texte complet, seulement quand l'IA nettoie déjà
        // (pas en ton Brut: un retour à la ligne collé dans un terminal lance la commande).
        if structureText, case .clean = task {
            Task { await cleaner.prewarmStructure() }
            dictation.format = { text in await cleaner.structure(text) }
        } else {
            dictation.format = nil
        }
    }

    /// Colle seulement dans l'app où la dictée a commencé. Si une autre app est passée devant,
    /// le texte n'y est pas tapé: il reste au presse-papiers (voir `record`).
    private func insert(_ text: String) -> InsertOutcome {
        if let target = targetApp, let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != target.processIdentifier {
            log.info("App changée pendant la dictée: texte copié, pas collé")
            return .held(tr("Copié: l'app a changé", "Copied: app changed"))
        }
        return TextInserter.paste(text) == .pasted
            ? .pasted : .held(tr("Champ sécurisé: texte copié", "Secure field: text copied"))
    }

    private func keepForRetry(_ samples: [Float]) {
        guard Double(samples.count) / AudioConstants.sampleRate >= 0.25 else { return }
        lastAudio = LastAudio(samples: samples, translate: translating)
    }

    /// Retranscrit la dernière dictée avec le moteur et les réglages actuels, et colle le
    /// résultat dans l'app au premier plan.
    package func retryLast() {
        guard let last = lastAudio, dictation.phase != .processing, !dictation.phase.isListening else { return }
        translating = last.translate
        isTranscribingFile = false
        wasCopied = false
        prepareContext()
        log.info("Réessai de la dernière dictée")
        dictation.retry(last.samples)
    }

    /// Ajoute une correction au dictionnaire (ou remplace celle du même terme entendu).
    /// Elle vaut dès la dictée suivante; les dictées passées ne changent pas.
    func addCorrection(heard: String, written: String) {
        dictionary.add(heard: heard, written: written)
    }

    /// Reconnaît aussi les mots qui se prononcent comme un terme du dictionnaire.
    package var approximateMatching: Bool {
        get { value { defaults.bool(forKey: SettingsKey.approximateMatching) } }
        set { defaults.set(newValue, forKey: SettingsKey.approximateMatching); changed() }
    }

    private func dictationEnded() {
        let latency = recorder.startLatency.map { Int($0 * 1000) } ?? -1
        log.info("Micro: premier son capté \(latency) ms après la touche")
        media.resumeIfPaused()
        if didPauseMusic {
            didPauseMusic = false
            host.resumeMusic?()
        }
        prepareMicrophone()
    }

    /// Tâche du modèle de langage pour cette dictée; nil = règles seulement.
    private func currentTask() -> LLMCleaner.Task? {
        if translating { return .translate(to: translateLanguage) }
        guard cleanupEnabled else { return nil }
        let style = appModes.style(for: targetApp?.bundleIdentifier) ?? defaultStyle
        return style == .raw ? nil : .clean(style)
    }

    private func record(_ result: DictationResult) {
        let m = result.metrics
        let words = result.text.split(whereSeparator: \.isWhitespace).count
        log.info("""
            Dictée: \(m.audioSeconds, format: .fixed(precision: 1)) s d'audio, \
            transcription \(m.transcribeSeconds * 1000, format: .fixed(precision: 0)) ms, \
            nettoyage \(m.cleanupSeconds * 1000, format: .fixed(precision: 0)) ms, \
            total \(m.totalSeconds * 1000, format: .fixed(precision: 0)) ms
            """)
        lastAudio = LastAudio(samples: result.samples, translate: translating)
        wasCopied = !result.pasted
        if !result.pasted { TextInserter.copy(result.text) }
        // Apprentissage: on regarde ce que l'utilisateur retouche dans le texte collé.
        if result.pasted, learning.enabled, let pid = targetApp?.processIdentifier {
            watcher.watch(pasted: result.text, in: pid)
        }
        if sounds, host.offersSounds, result.pasted { NSSound(named: "Pop")?.play() }

        history.add(HistoryItem(
            text: result.text, raw: result.rawText, appName: targetApp?.localizedName, words: words,
            audioSeconds: m.audioSeconds, totalSeconds: m.totalSeconds,
            kind: translating ? "translation" : "dictation"))
        stats.record(words: words, audioSeconds: m.audioSeconds, latency: m.totalSeconds)
        diagnostics.insert(DiagnosticEntry(metrics: m, words: words), at: 0)
        if diagnostics.count > 50 { diagnostics.removeLast() }

        if keepsAudio {
            BenchRecorder.save(result.samples, in: benchFolder)
        }
    }

    /// L'audio des dictées est gardé pour le banc d'essai des moteurs (Murmure seulement).
    package var keepsAudio: Bool {
        get { value { defaults.bool(forKey: SettingsKey.keepAudio) } }
        set { defaults.set(newValue, forKey: SettingsKey.keepAudio); changed() }
    }
    package var benchFolder: URL { host.folder.appendingPathComponent("bench", isDirectory: true) }

    /// Le dernier texte produit (dictée, traduction ou fichier).
    package var lastText: String? { history.items.first?.text }

    package func pasteLast() {
        guard let lastText else { return }
        TextInserter.paste(lastText)
    }

    /// Transcrit un fichier audio déposé sur l'île; le texte va au presse-papiers et à l'historique.
    /// Faux quand une dictée ou un autre fichier est en cours.
    @discardableResult
    public func transcribeFile(_ url: URL) -> Bool {
        guard isRunning, canStart else { return false }
        isTranscribingFile = true
        wasCopied = true
        guard let transcriber = dictation.transcriber else {
            finishPreview(.failed(tr("Modèle pas encore chargé", "Model not loaded yet")))
            return true
        }
        dictation.preview(.processing)
        let session = session
        let rules = RuleCleaner(dictionary: dictionary.entries, approximate: approximateMatching)
        fileTask = Task {
            do {
                let clock = ContinuousClock()
                let start = clock.now
                let samples = try await Task.detached { try AudioFileLoader.load(url) }.value
                let raw = HallucinationGuard.filter(
                    try await transcriber.transcribe(samples),
                    audioSeconds: Double(samples.count) / AudioConstants.sampleRate)
                guard session == self.session else { return }
                let text = rules.clean(raw)
                guard !text.isEmpty else {
                    self.finishPreview(.failed(tr("Rien entendu", "Nothing heard")))
                    return
                }
                TextInserter.copy(text)
                let elapsed = clock.now - start
                self.history.add(HistoryItem(
                    text: text, raw: raw, appName: url.lastPathComponent,
                    words: text.split(whereSeparator: \.isWhitespace).count,
                    audioSeconds: Double(samples.count) / AudioConstants.sampleRate,
                    totalSeconds: Double(elapsed.components.seconds), kind: "file"))
                self.finishPreview(.done(tr("Copié", "Copied")))
            } catch {
                guard session == self.session else { return }
                self.finishPreview(.failed(tr("Fichier illisible", "Unreadable file")))
            }
        }
        return true
    }

    private func finishPreview(_ phase: DictationController.Phase) {
        dictation.preview(phase)
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if self.dictation.phase == phase { self.dictation.preview(.idle) }
        }
    }

    /// Un fichier que la dictée sait transcrire.
    public static func canTranscribe(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .audio) || type.conforms(to: .audiovisualContent)
    }

    public func showHistory() { palette?.show() }
    package func correctLast() {
        if let last = history.items.first { palette?.show(correcting: last) }
    }

    // MARK: - Réglages

    private func value<T>(_ read: () -> T) -> T {
        _ = settingsRevision
        return read()
    }

    private func changed() {
        settingsRevision += 1
    }

    /// Anciens réglages (une seule touche, par son nom) vers les codes de touche.
    private static let legacyKeys: [String: TriggerKey] = [
        "fn": .fn, "rightOption": .rightOption, "rightCommand": .rightCommand, "rightControl": .rightControl,
    ]

    /// Touches de dictée: n'importe laquelle démarre l'écoute. Jamais vide.
    package var triggers: [TriggerKey] {
        get {
            value {
                if let codes = defaults.array(forKey: SettingsKey.triggerKeyCodes) as? [Int], !codes.isEmpty {
                    return codes.map { TriggerKey(keyCode: UInt16($0)) }
                }
                let legacy = defaults.string(forKey: SettingsKey.triggerKey).flatMap { Self.legacyKeys[$0] }
                return [legacy ?? .fn]
            }
        }
        set {
            guard !newValue.isEmpty else { return }
            defaults.set(newValue.map { Int($0.keyCode) }, forKey: SettingsKey.triggerKeyCodes)
            hotkey.triggers = newValue
            changed()
        }
    }

    /// Touche de la dictée traduite. Nil = désactivée.
    package var translateTrigger: TriggerKey? {
        get {
            value {
                if let code = defaults.object(forKey: SettingsKey.translateKeyCode) as? Int {
                    return code < 0 ? nil : TriggerKey(keyCode: UInt16(code))
                }
                guard let raw = defaults.string(forKey: SettingsKey.translateKey) else { return host.suggestsShortcuts ? .rightOption : nil }
                return Self.legacyKeys[raw]
            }
        }
        set {
            defaults.set(newValue.map { Int($0.keyCode) } ?? -1, forKey: SettingsKey.translateKeyCode)
            hotkey.secondaryTrigger = newValue
            changed()
        }
    }

    /// Vrai pendant que les réglages enregistrent une touche: la dictée ne doit pas partir.
    var isRecordingKey = false {
        didSet {
            hotkey.isSuspended = isRecordingKey
            onRecordingKey?(isRecordingKey)
        }
    }

    /// Vrai pendant que l'app hôte enregistre un raccourci.
    public var isSuspended: Bool {
        get { hotkey.isSuspended }
        set { hotkey.isSuspended = newValue }
    }

    package var translateLanguage: String {
        get { value { defaults.string(forKey: SettingsKey.translateLanguage) ?? "anglais" } }
        set {
            defaults.set(newValue, forKey: SettingsKey.translateLanguage)
            changed()
        }
    }

    /// Langue du texte collé: celle qu'on parle (automatique), ou toujours la même.
    package var outputLanguage: OutputLanguage {
        get { value { defaults.string(forKey: SettingsKey.outputLanguage).flatMap(OutputLanguage.init) ?? .auto } }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.outputLanguage)
            changed()
            if isRunning, engine.dependsOnOutputLanguage { loadEngine() }
        }
    }

    package var engine: EngineID {
        get { value { defaults.string(forKey: SettingsKey.engine).flatMap(EngineID.init) ?? .parakeetUltra } }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.engine)
            changed()
            if isRunning { loadEngine() }
        }
    }

    package var cleanupEnabled: Bool {
        get { value { defaults.bool(forKey: SettingsKey.cleanupEnabled) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.cleanupEnabled)
            changed()
        }
    }

    package var structureText: Bool {
        get { value { defaults.bool(forKey: SettingsKey.structureText) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.structureText)
            changed()
        }
    }

    package var defaultStyle: CleanupStyle {
        get { value { defaults.string(forKey: SettingsKey.defaultStyle).flatMap(CleanupStyle.init) ?? .standard } }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.defaultStyle)
            changed()
        }
    }

    package var pauseMedia: Bool {
        get { value { defaults.bool(forKey: SettingsKey.pauseMedia) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.pauseMedia)
            changed()
        }
    }

    package var sounds: Bool {
        get { value { defaults.bool(forKey: SettingsKey.sounds) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.sounds)
            changed()
        }
    }

    /// Identifiant du micro choisi. Nil = entrée par défaut du système.
    package var microphoneUID: String? {
        get { value { defaults.string(forKey: SettingsKey.microphoneUID) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.microphoneUID)
            changed()
            prepareMicrophone()
        }
    }

    /// En mode automatique, préférer le micro intégré quand l'entrée du système est Bluetooth.
    package var avoidBluetoothMic: Bool {
        get { value { defaults.bool(forKey: SettingsKey.avoidBluetoothMic) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.avoidBluetoothMic)
            changed()
            prepareMicrophone()
        }
    }

    /// Le micro choisi dans les réglages, sinon le choix automatique.
    private func applyMicrophone() {
        recorder.deviceUID = defaults.string(forKey: SettingsKey.microphoneUID)
            ?? AudioDevices.preferredInputUID(avoidingBluetooth: defaults.bool(forKey: SettingsKey.avoidBluetoothMic))
    }

    /// Le micro reste prêt entre deux dictées, seulement pendant que la dictée tourne.
    private func prepareMicrophone() {
        applyMicrophone()
        if isRunning { recorder.prepare() }
    }

    /// Nom du micro qui servira à la prochaine dictée.
    package var activeMicrophoneName: String {
        _ = settingsRevision
        if let uid = recorder.deviceUID, let device = AudioDevices.device(uid: uid) { return device.name }
        return AudioDevices.defaultInput()?.name ?? tr("Entrée du système", "System input")
    }

    package var isPaused: Bool {
        get { isRunning && !dictation.isEnabled }
        set { dictation.isEnabled = !newValue }
    }

    /// L'onde suit la voix; sinon un point qui grossit.
    package var showsWaveform: Bool {
        get { value { defaults.bool(forKey: SettingsKey.notchWaveform) } }
        set { defaults.set(newValue, forKey: SettingsKey.notchWaveform); changed() }
    }

    /// Compacte par défaut.
    package var islandSize: DictationIslandSize {
        get { value { defaults.string(forKey: SettingsKey.islandSize).flatMap(DictationIslandSize.init) ?? .compact } }
        set { defaults.set(newValue.rawValue, forKey: SettingsKey.islandSize); changed() }
    }

    // MARK: - Raccourcis

    nonisolated static let defaultPasteLast = KeyCombo(
        keyCode: 9, modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue,
        keyLabel: "V")
    nonisolated static let defaultPalette = KeyCombo(
        keyCode: 49, modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue,
        keyLabel: tr("Espace", "Space"))

    package var pasteLastCombo: KeyCombo? {
        get { value { combo(SettingsKey.pasteLastCombo, default: host.suggestsShortcuts ? Self.defaultPasteLast : nil) } }
        set { setCombo(newValue, SettingsKey.pasteLastCombo) }
    }

    package var paletteCombo: KeyCombo? {
        get { value { combo(SettingsKey.paletteCombo, default: host.suggestsShortcuts ? Self.defaultPalette : nil) } }
        set { setCombo(newValue, SettingsKey.paletteCombo) }
    }

    /// Une valeur vide enregistrée signifie « raccourci désactivé ».
    private func combo(_ key: String, default fallback: KeyCombo?) -> KeyCombo? {
        guard let data = defaults.data(forKey: key) else { return fallback }
        return try? JSONDecoder().decode(KeyCombo.self, from: data)
    }

    private func setCombo(_ combo: KeyCombo?, _ key: String) {
        defaults.set(combo.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: key)
        changed()
        installCombos()
    }

    private func installCombos() {
        var combos: [KeyCombo: () -> Void] = [:]
        if let combo = pasteLastCombo {
            combos[combo] = { [weak self] in MainActor.assumeIsolated { self?.pasteLast() } }
        }
        if let combo = paletteCombo {
            combos[combo] = { [weak self] in MainActor.assumeIsolated { self?.palette?.toggle() } }
        }
        hotkey.combos = combos
    }

    // MARK: - Moteur

    private func loadEngine() {
        engineLoad?.cancel()
        dictation.transcriber = nil
        engineStatus = .loading
        let id = engine
        let transcriber = id.make(output: outputLanguage)
        engineLoad = Task { [weak self] in
            do {
                try await transcriber.prepare()
                guard !Task.isCancelled, let self else { return }
                self.dictation.transcriber = transcriber
                self.engineStatus = .ready
                log.info("Moteur prêt: \(id.rawValue, privacy: .public)")
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.engineStatus = .failed(error.localizedDescription)
                log.error("Moteur en échec: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Touche

    /// La tape exige Accessibilité: on réessaie jusqu'à ce que la permission soit donnée.
    private func startHotkeyWhenAllowed() {
        guard isRunning else { return }
        permissions.refresh()
        if permissions.accessibility == .granted, hotkey.start() {
            hotkeyActive = true
            retryTimer?.invalidate()
            retryTimer = nil
            return
        }
        hotkeyActive = false
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.startHotkeyWhenAllowed() }
        }
    }
}

/// Garde l'audio des dictées pour le banc d'essai des moteurs (réglage désactivé par défaut).
enum BenchRecorder {
    static func save(_ samples: [Float], in folder: URL, prefix: String = "") {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try AudioFileLoader.write(samples, to: folder.appendingPathComponent("\(prefix)\(stamp).wav"))
        } catch {
            log.error("Sauvegarde audio impossible: \(error.localizedDescription, privacy: .public)")
        }
    }
}
