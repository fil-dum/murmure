import AppKit
import MurmureKit
import Observation
import ServiceManagement
import os

enum SettingsKey {
    static let showMenuBarIcon = "showMenuBarIcon"
    static let triggerKey = "triggerKey"
    static let triggerKeyCodes = "triggerKeyCodes"
    static let translateKeyCode = "translateKeyCode"
    static let translateKey = "translateKey"
    static let translateLanguage = "translateLanguage"
    static let engine = "engine"
    static let keepAudio = "keepAudioForBench"
    static let cleanupEnabled = "cleanupEnabled"
    static let defaultStyle = "defaultStyle"
    static let pauseMedia = "pauseMedia"
    static let sounds = "sounds"
    static let microphoneUID = "microphoneUID"
    static let avoidBluetoothMic = "avoidBluetoothMic"
    static let historyRetention = "historyRetention"
    static let pasteLastCombo = "pasteLastCombo"
    static let paletteCombo = "paletteCombo"
    static let notchScale = "notchScale"
    static let notchWaveform = "notchWaveform"
    static let structureText = "structureText"
    static let showWithoutNotch = "showWithoutNotch"
    static let onboardingDone = "onboardingDone"
}

let log = Logger(subsystem: "com.dumelix.murmure", category: "app")

enum EngineStatus: Equatable {
    case loading
    case ready
    case failed(String)
}

/// Une ligne du journal de diagnostic: les délais d'une dictée.
struct DiagnosticEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let metrics: DictationMetrics
    let words: Int
}

/// État central de l'app: permissions, touches, moteur, pipeline, stockage.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let permissions = Permissions()
    let dictation: DictationController
    let history = HistoryStore()
    let dictionary = DictionaryStore()
    let stats = StatsStore()
    let appModes = AppModeStore()

    private(set) var hotkeyActive = false
    private(set) var engineStatus: EngineStatus = .loading
    private(set) var diagnostics: [DiagnosticEntry] = []
    /// Incrémenté à chaque changement de réglage stocké dans UserDefaults, pour rafraîchir les vues.
    private var settingsRevision = 0

    @ObservationIgnored private let hotkey = HotkeyMonitor()
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private let cleaner = LLMCleaner()
    @ObservationIgnored private let media = MediaPauser()
    @ObservationIgnored private var retryTimer: Timer?
    @ObservationIgnored private var notch: NotchWindowController?
    @ObservationIgnored private(set) var palette: PaletteWindowController?
    @ObservationIgnored private var onboarding: OnboardingWindowController?
    @ObservationIgnored private var engineLoad: Task<Void, Never>?
    /// Contexte de la dictée en cours.
    @ObservationIgnored private var translating = false
    @ObservationIgnored private var targetApp: NSRunningApplication?

    private let defaults = UserDefaults.standard

    private init() {
        dictation = DictationController(capture: recorder)
        defaults.register(defaults: [
            SettingsKey.showMenuBarIcon: true,
            SettingsKey.cleanupEnabled: true,
            SettingsKey.structureText: true,
            SettingsKey.avoidBluetoothMic: true,
            SettingsKey.sounds: false,
            SettingsKey.pauseMedia: false,
            SettingsKey.notchWaveform: true,
            SettingsKey.showWithoutNotch: true,
            SettingsKey.notchScale: 1.0,
            SettingsKey.translateLanguage: "anglais",
        ])
    }

    func start() {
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
        dictation.onFailure = { reason, samples in
            let seconds = Double(samples.count) / AudioConstants.sampleRate
            log.info("Dictée sans résultat: \(reason, privacy: .public), \(seconds, format: .fixed(precision: 2)) s d'audio")
            if UserDefaults.standard.bool(forKey: SettingsKey.keepAudio), !samples.isEmpty {
                BenchRecorder.save(samples, prefix: "echec-")
            }
        }

        notch = NotchWindowController(state: self)
        palette = PaletteWindowController(state: self)
        startHotkeyWhenAllowed()
        loadEngine()
        if permissions.microphone == .granted { recorder.prepare() }

        if !defaults.bool(forKey: SettingsKey.onboardingDone) || !permissions.allGranted {
            showOnboarding()
        }
    }

    // MARK: - Dictée

    private func keyEvent(_ event: HotkeyMonitor.Event, translate: Bool) {
        if event == .down, !dictation.phase.isListening {
            translating = translate
        }
        dictation.handle(event)
    }

    /// Au début de l'écoute: fige le contexte (app cible, ton) et prépare le nettoyage.
    private func dictationStarted() {
        targetApp = NSWorkspace.shared.frontmostApplication
        let rules = RuleCleaner(dictionary: dictionary.entries)
        let cleaner = cleaner
        let task = currentTask()
        if let task {
            Task { await cleaner.prewarm(task) }
        }
        dictation.cleanup = { raw in
            let ruled = rules.clean(raw)
            guard let task else { return ruled }
            // Une dictée de quelques mots n'a rien à nettoyer: on évite le délai du modèle.
            if case .clean = task, ruled.split(separator: " ").count < 4 { return ruled }
            return await cleaner.run(task, on: ruled)
        }
        // Paragraphes et listes: sur le texte complet, seulement quand l'IA nettoie déjà
        // (pas en ton Brut: un retour à la ligne collé dans un terminal lance la commande).
        if structureText, case .clean = task {
            Task { await cleaner.prewarmStructure() }
            dictation.format = { text in await cleaner.structure(text) }
        } else {
            dictation.format = nil
        }
        if pauseMedia { media.pauseIfPlaying() }
        log.info("Micro utilisé: \(self.activeMicrophoneName, privacy: .public)")
        if sounds { NSSound(named: "Tink")?.play() }
    }

    private func dictationEnded() {
        let latency = recorder.startLatency.map { Int($0 * 1000) } ?? -1
        log.info("Micro: premier son capté \(latency) ms après la touche")
        media.resumeIfPaused()
        applyMicrophone()
        recorder.prepare()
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
        if !result.pasted { TextInserter.copy(result.text) }
        if sounds, result.pasted { NSSound(named: "Pop")?.play() }

        history.add(HistoryItem(
            text: result.text, raw: result.rawText, appName: targetApp?.localizedName, words: words,
            audioSeconds: m.audioSeconds, totalSeconds: m.totalSeconds,
            kind: translating ? "translation" : "dictation"))
        stats.record(words: words, audioSeconds: m.audioSeconds, latency: m.totalSeconds)
        diagnostics.insert(DiagnosticEntry(metrics: m, words: words), at: 0)
        if diagnostics.count > 50 { diagnostics.removeLast() }

        if defaults.bool(forKey: SettingsKey.keepAudio) {
            BenchRecorder.save(result.samples)
        }
    }

    /// Le dernier texte produit (dictée, traduction ou fichier).
    var lastText: String? { history.items.first?.text }

    func pasteLast() {
        guard let lastText else { return }
        TextInserter.paste(lastText)
    }

    /// Transcrit un fichier audio déposé sur le notch; le texte va au presse-papiers et à l'historique.
    func transcribeFile(_ url: URL) {
        guard dictation.phase == .idle, let transcriber = dictation.transcriber else { return }
        dictation.preview(.processing)
        let rules = RuleCleaner(dictionary: dictionary.entries)
        Task {
            do {
                let clock = ContinuousClock()
                let start = clock.now
                let samples = try await Task.detached { try AudioFileLoader.load(url) }.value
                let raw = try await transcriber.transcribe(samples)
                let text = rules.clean(raw)
                guard !text.isEmpty else {
                    self.finishPreview(.failed("Rien entendu"))
                    return
                }
                TextInserter.copy(text)
                let elapsed = clock.now - start
                self.history.add(HistoryItem(
                    text: text, raw: raw, appName: url.lastPathComponent,
                    words: text.split(whereSeparator: \.isWhitespace).count,
                    audioSeconds: Double(samples.count) / AudioConstants.sampleRate,
                    totalSeconds: Double(elapsed.components.seconds), kind: "file"))
                self.finishPreview(.done("Copié"))
            } catch {
                self.finishPreview(.failed("Fichier illisible"))
            }
        }
    }

    private func finishPreview(_ phase: DictationController.Phase) {
        dictation.preview(phase)
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if self.dictation.phase == phase { self.dictation.preview(.idle) }
        }
    }

    // MARK: - Fenêtres

    func showOnboarding() {
        if onboarding == nil { onboarding = OnboardingWindowController(state: self) }
        onboarding?.show()
    }

    func finishOnboarding() {
        defaults.set(true, forKey: SettingsKey.onboardingDone)
        onboarding?.close()
        onboarding = nil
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
    var triggers: [TriggerKey] {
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
    var translateTrigger: TriggerKey? {
        get {
            value {
                if let code = defaults.object(forKey: SettingsKey.translateKeyCode) as? Int {
                    return code < 0 ? nil : TriggerKey(keyCode: UInt16(code))
                }
                guard let raw = defaults.string(forKey: SettingsKey.translateKey) else { return .rightOption }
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
        didSet { hotkey.isSuspended = isRecordingKey }
    }

    var translateLanguage: String {
        get { value { defaults.string(forKey: SettingsKey.translateLanguage) ?? "anglais" } }
        set {
            defaults.set(newValue, forKey: SettingsKey.translateLanguage)
            changed()
        }
    }

    var engine: EngineID {
        get { value { defaults.string(forKey: SettingsKey.engine).flatMap(EngineID.init) ?? .parakeetUltra } }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.engine)
            changed()
            loadEngine()
        }
    }

    var cleanupEnabled: Bool {
        get { value { defaults.bool(forKey: SettingsKey.cleanupEnabled) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.cleanupEnabled)
            changed()
        }
    }

    var structureText: Bool {
        get { value { defaults.bool(forKey: SettingsKey.structureText) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.structureText)
            changed()
        }
    }

    var defaultStyle: CleanupStyle {
        get { value { defaults.string(forKey: SettingsKey.defaultStyle).flatMap(CleanupStyle.init) ?? .standard } }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.defaultStyle)
            changed()
        }
    }

    var pauseMedia: Bool {
        get { value { defaults.bool(forKey: SettingsKey.pauseMedia) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.pauseMedia)
            changed()
        }
    }

    var sounds: Bool {
        get { value { defaults.bool(forKey: SettingsKey.sounds) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.sounds)
            changed()
        }
    }

    /// Identifiant du micro choisi. Nil = entrée par défaut du système.
    var microphoneUID: String? {
        get { value { defaults.string(forKey: SettingsKey.microphoneUID) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.microphoneUID)
            changed()
            applyMicrophone()
            recorder.prepare()
        }
    }

    /// En mode automatique, préférer le micro intégré quand l'entrée du système est Bluetooth.
    var avoidBluetoothMic: Bool {
        get { value { defaults.bool(forKey: SettingsKey.avoidBluetoothMic) } }
        set {
            defaults.set(newValue, forKey: SettingsKey.avoidBluetoothMic)
            changed()
            applyMicrophone()
            recorder.prepare()
        }
    }

    /// Le micro choisi dans les réglages, sinon le choix automatique.
    private func applyMicrophone() {
        recorder.deviceUID = defaults.string(forKey: SettingsKey.microphoneUID)
            ?? AudioDevices.preferredInputUID(avoidingBluetooth: defaults.bool(forKey: SettingsKey.avoidBluetoothMic))
    }

    /// Nom du micro qui servira à la prochaine dictée.
    var activeMicrophoneName: String {
        _ = settingsRevision
        if let uid = recorder.deviceUID, let device = AudioDevices.device(uid: uid) { return device.name }
        return AudioDevices.defaultInput()?.name ?? "Entrée du système"
    }

    var isPaused: Bool {
        get { !dictation.isEnabled }
        set { dictation.isEnabled = !newValue }
    }

    var launchAtLogin: Bool {
        get { value { SMAppService.mainApp.status == .enabled } }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                log.error("Lancement à l'ouverture de session: \(error.localizedDescription, privacy: .public)")
            }
            changed()
        }
    }

    // MARK: - Raccourcis

    static let defaultPasteLast = KeyCombo(
        keyCode: 9, modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue,
        keyLabel: "V")
    static let defaultPalette = KeyCombo(
        keyCode: 49, modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue,
        keyLabel: "Espace")

    var pasteLastCombo: KeyCombo? {
        get { value { combo(SettingsKey.pasteLastCombo, default: Self.defaultPasteLast) } }
        set { setCombo(newValue, SettingsKey.pasteLastCombo) }
    }

    var paletteCombo: KeyCombo? {
        get { value { combo(SettingsKey.paletteCombo, default: Self.defaultPalette) } }
        set { setCombo(newValue, SettingsKey.paletteCombo) }
    }

    /// Une valeur vide enregistrée signifie « raccourci désactivé ».
    private func combo(_ key: String, default fallback: KeyCombo) -> KeyCombo? {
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
        let transcriber = id.make()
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
    static var folder: URL {
        AppFolder.url.appendingPathComponent("bench", isDirectory: true)
    }

    static func save(_ samples: [Float], prefix: String = "") {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try AudioFileLoader.write(samples, to: folder.appendingPathComponent("\(prefix)\(stamp).wav"))
        } catch {
            log.error("Sauvegarde audio impossible: \(error.localizedDescription, privacy: .public)")
        }
    }
}
