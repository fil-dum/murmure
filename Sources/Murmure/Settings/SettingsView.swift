import MurmureKit
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, shortcuts, microphone, transcription, cleanup, dictionary, notch, history,
         permissions, statistics, diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Général"
        case .shortcuts: "Raccourcis"
        case .microphone: "Micro"
        case .transcription: "Transcription"
        case .cleanup: "Nettoyage"
        case .dictionary: "Dictionnaire"
        case .notch: "Notch"
        case .history: "Historique"
        case .permissions: "Permissions"
        case .statistics: "Statistiques"
        case .diagnostics: "Diagnostic"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "keyboard"
        case .microphone: "mic"
        case .transcription: "waveform"
        case .cleanup: "wand.and.sparkles"
        case .dictionary: "character.book.closed"
        case .notch: "macbook"
        case .history: "clock.arrow.circlepath"
        case .permissions: "lock.shield"
        case .statistics: "chart.bar"
        case .diagnostics: "stethoscope"
        }
    }
}

/// Fenêtre Réglages: barre latérale + formulaire groupé, comme Réglages Système.
struct SettingsView: View {
    @State private var selection: SettingsSection = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            Group {
                switch selection {
                case .general: GeneralSettings()
                case .shortcuts: ShortcutSettings()
                case .microphone: MicrophoneSettings()
                case .transcription: TranscriptionSettings()
                case .cleanup: CleanupSettings()
                case .dictionary: DictionarySettings()
                case .notch: NotchSettings()
                case .history: HistorySettings()
                case .permissions: PermissionsSettings()
                case .statistics: StatisticsSettings()
                case .diagnostics: DiagnosticSettings()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(selection.title)
        }
        .frame(width: 780, height: 540)
    }
}

// MARK: - Général

struct GeneralSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage(SettingsKey.showMenuBarIcon) private var showMenuBarIcon = true

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                Toggle("Ouvrir Murmure à l'ouverture de session", isOn: $state.launchAtLogin)
                Toggle("Afficher l'icône dans la barre de menus", isOn: $showMenuBarIcon)
            } footer: {
                if !showMenuBarIcon {
                    Text("Sans l'icône, ouvre les réglages par la palette (\(state.paletteCombo?.display ?? "raccourci désactivé")).")
                }
            }
            Section {
                Toggle("Jouer un son au début et à la fin d'une dictée", isOn: $state.sounds)
                Toggle("Mettre la lecture audio en pause pendant la dictée", isOn: $state.pauseMedia)
            } footer: {
                Text("La pause simule la touche Lecture/Pause quand une autre app émet du son. Une app qui garde la sortie audio ouverte sans rien jouer peut être prise pour un lecteur actif.")
            }
        }
    }
}

// MARK: - Raccourcis

struct ShortcutSettings: View {
    @Environment(AppState.self) private var state

    private let languages = ["anglais", "français", "espagnol", "allemand", "italien", "portugais"]

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                ForEach(state.triggers) { key in
                    HStack {
                        Text(key.title)
                        Spacer()
                        Button {
                            state.triggers.removeAll { $0 == key }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .disabled(state.triggers.count == 1)
                        .help(state.triggers.count == 1 ? "Il faut au moins une touche" : "Retirer cette touche")
                    }
                }
                TriggerKeyRecorder(idleTitle: "Ajouter une touche…") { key in
                    if state.triggers.contains(key) { return "\(key.title) est déjà dans la liste." }
                    if state.translateTrigger == key { return "\(key.title) sert déjà à la dictée traduite." }
                    state.triggers.append(key)
                    return nil
                }
                if state.triggers.contains(.fn) || state.translateTrigger == .fn {
                    GlobeKeyWarning()
                }
            } header: {
                Text("Touches de dictée")
            } footer: {
                Text("Tenir une de ces touches pour parler, relâcher pour coller. Deux tapes rapides: mode mains libres, une tape pour terminer. Échap annule. Ajoute une touche par clavier si ton clavier externe n'a pas la même: clique « Ajouter une touche », puis appuie dessus.")
            }
            Section {
                LabeledContent("Touche de dictée traduite") {
                    HStack(spacing: 6) {
                        TriggerKeyRecorder(idleTitle: state.translateTrigger?.title ?? "Désactivée") { key in
                            if state.triggers.contains(key) { return "\(key.title) sert déjà à la dictée." }
                            state.translateTrigger = key
                            return nil
                        }
                        if state.translateTrigger != nil {
                            Button {
                                state.translateTrigger = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .help("Désactiver la dictée traduite")
                        }
                    }
                }
                Picker("Traduire vers", selection: $state.translateLanguage) {
                    ForEach(languages, id: \.self) { language in
                        Text(language.capitalized).tag(language)
                    }
                }
                .disabled(state.translateTrigger == nil)
            } header: {
                Text("Dictée traduite")
            } footer: {
                Text("Parler dans ta langue, coller la traduction. La traduction se fait sur ce Mac.")
            }
            Section("Raccourcis globaux") {
                LabeledContent("Recoller la dernière dictée") {
                    KeyComboRecorder(combo: $state.pasteLastCombo)
                }
                LabeledContent("Ouvrir la palette") {
                    KeyComboRecorder(combo: $state.paletteCombo)
                }
            }
        }
    }
}

// MARK: - Micro

struct MicrophoneSettings: View {
    @Environment(AppState.self) private var state
    @State private var devices: [AudioInputDevice] = []
    @State private var tester = MicrophoneTester()

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                Picker("Entrée", selection: $state.microphoneUID) {
                    Text("Automatique").tag(String?.none)
                    ForEach(devices) { device in
                        Text(device.name).tag(String?.some(device.uid))
                    }
                }
                Toggle("Éviter les micros Bluetooth", isOn: $state.avoidBluetoothMic)
                    .disabled(state.microphoneUID != nil)
                LabeledContent("Micro utilisé", value: state.activeMicrophoneName)
            } footer: {
                Text("Automatique suit l'entrée du système. Un micro Bluetooth (AirPods) met jusqu'à une seconde à s'allumer et le début de la dictée est perdu: avec l'option activée, Murmure prend alors le micro intégré du Mac. Le son continue de jouer dans les écouteurs.")
            }
            Section("Test") {
                LabeledContent("Niveau") {
                    ProgressView(value: Double(tester.level))
                        .frame(width: 220)
                }
                Button(tester.isRunning ? "Arrêter le test" : "Tester le micro") {
                    tester.toggle(deviceUID: state.microphoneUID)
                }
            }
        }
        .onAppear { devices = AudioDevices.inputs() }
        .onDisappear { tester.stop() }
    }
}

@MainActor
@Observable
final class MicrophoneTester {
    private(set) var level: Float = 0
    private(set) var isRunning = false
    @ObservationIgnored private let recorder = AudioRecorder()

    func toggle(deviceUID: String?) {
        if isRunning {
            stop()
            return
        }
        recorder.deviceUID = deviceUID
        recorder.onLevel = { [weak self] level in
            MainActor.assumeIsolated { self?.level = level }
        }
        do {
            try recorder.start()
            isRunning = true
        } catch {
            isRunning = false
        }
    }

    func stop() {
        guard isRunning else { return }
        recorder.stop()
        isRunning = false
        level = 0
    }
}

// MARK: - Transcription

struct TranscriptionSettings: View {
    @Environment(AppState.self) private var state
    @State private var models: [ModelFolder] = []

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                Picker("Moteur", selection: $state.engine) {
                    ForEach(EngineID.allCases) { engine in
                        Text(engine.title).tag(engine)
                    }
                }
                LabeledContent("État") {
                    switch state.engineStatus {
                    case .loading:
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Chargement…").foregroundStyle(.secondary)
                        }
                    case .ready:
                        Text("Prêt").foregroundStyle(.secondary)
                    case .failed(let message):
                        Text(message).foregroundStyle(.red)
                    }
                }
                LabeledContent("Langue", value: "Français, avec mots anglais")
            } footer: {
                Text("Changer de moteur télécharge son modèle au besoin. Tout roule sur ce Mac.")
            }
            Section("Modèles téléchargés") {
                if models.isEmpty {
                    Text("Aucun modèle sur le disque.").foregroundStyle(.secondary)
                }
                ForEach(models) { model in
                    LabeledContent {
                        HStack {
                            Text(model.sizeText).foregroundStyle(.secondary)
                            Button("Supprimer", role: .destructive) {
                                try? FileManager.default.trashItem(at: model.url, resultingItemURL: nil)
                                models = ModelFolder.all()
                            }
                        }
                    } label: {
                        Text(model.name)
                    }
                }
            }
        }
        .onAppear { models = ModelFolder.all() }
        .onChange(of: state.engineStatus) { models = ModelFolder.all() }
    }
}

/// Un dossier de modèle sur le disque (Parakeet par FluidAudio, Whisper par WhisperKit).
struct ModelFolder: Identifiable {
    let url: URL
    let size: Int64

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }

    static func all() -> [ModelFolder] {
        let manager = FileManager.default
        let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let roots = [
            support.appendingPathComponent("FluidAudio/Models"),
            documents.appendingPathComponent("huggingface/models/argmaxinc/whisperkit-coreml"),
        ]
        return roots.flatMap { root in
            ((try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map { ModelFolder(url: $0, size: folderSize($0)) }
        }
    }

    private static func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])
        else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

// MARK: - Nettoyage

struct CleanupSettings: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        @Bindable var modes = state.appModes
        Form {
            Section {
                Toggle("Nettoyer le texte avec l'IA locale", isOn: $state.cleanupEnabled)
                Picker("Ton par défaut", selection: $state.defaultStyle) {
                    ForEach(CleanupStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .disabled(!state.cleanupEnabled)
            } footer: {
                if let reason = LLMCleaner.unavailableReason {
                    Text("\(reason) Sans lui, seules les règles s'appliquent (hésitations, dictionnaire).")
                        .foregroundStyle(.red)
                } else {
                    Text("Le nettoyage ajoute la ponctuation, retire les hésitations et applique tes corrections (« non, je veux dire… »). Il utilise le modèle d'Apple Intelligence, sur ce Mac. Les dictées de moins de quatre mots ne passent pas par l'IA.")
                }
            }
            Section {
                Toggle("Mettre en paragraphes et en listes", isOn: $state.structureText)
                    .disabled(!state.cleanupEnabled)
            } footer: {
                Text("Quand tu énumères des éléments, le texte devient une liste à puces. Quand tu numérotes (« premièrement », « un, deux ») ou décris des étapes, une liste numérotée. Quand tu annonces un autre sujet (« sinon », « autre chose », « en passant »), un nouveau paragraphe. Ces dictées-là prennent environ une seconde de plus. Ne s'applique pas au ton Brut.")
            }
            Section {
                ForEach($modes.modes) { $mode in
                    Picker(mode.name, selection: $mode.style) {
                        ForEach(CleanupStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .contextMenu {
                        Button("Retirer \(mode.name)", role: .destructive) {
                            modes.modes.removeAll { $0.id == mode.id }
                        }
                    }
                }
                Menu("Ajouter une app…") {
                    ForEach(runningApps, id: \.bundleID) { app in
                        Button(app.name) {
                            modes.modes.append(AppMode(bundleID: app.bundleID, name: app.name, style: .standard))
                        }
                    }
                }
            } header: {
                Text("Modes par app")
            } footer: {
                Text("Le ton change selon l'app où tu dictes. Clic droit sur une app pour la retirer.")
            }
        }
    }

    /// Apps ouvertes qui n'ont pas encore de mode.
    private var runningApps: [(bundleID: String, name: String)] {
        let existing = Set(state.appModes.modes.map(\.bundleID))
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, let name = app.localizedName, !existing.contains(id)
                else { return nil }
                return (id, name)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Dictionnaire

struct DictionarySettings: View {
    @Environment(AppState.self) private var state
    @State private var importMessage: String?

    var body: some View {
        @Bindable var dictionary = state.dictionary
        Form {
            Section {
                ForEach($dictionary.entries) { $entry in
                    HStack {
                        TextField("Entendu", text: $entry.heard, prompt: Text("on shape"))
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Écrit", text: $entry.written, prompt: Text("Onshape"))
                        Button {
                            dictionary.entries.removeAll { $0.id == entry.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Retirer ce terme")
                    }
                    .labelsHidden()
                }
                HStack {
                    Button("Ajouter un terme") {
                        dictionary.entries.append(DictionaryEntry(heard: "", written: ""))
                    }
                    Button("Importer…") { importFile() }
                    if let importMessage {
                        Text(importMessage).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Termes")
            } footer: {
                Text("Quand la transcription produit le texte de gauche, Murmure écrit celui de droite. Utile pour les noms propres et les termes techniques. Import: un fichier texte, une ligne par terme, « entendu = écrit ».")
            }
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let added = state.dictionary.importFile(url)
        importMessage = added == 0 ? "Aucun terme ajouté" : "\(added) terme(s) ajouté(s)"
    }
}

// MARK: - Notch

struct NotchSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage(SettingsKey.notchScale) private var scale = 1.0
    @AppStorage(SettingsKey.notchWaveform) private var showWaveform = true
    @AppStorage(SettingsKey.showWithoutNotch) private var showWithoutNotch = true

    var body: some View {
        Form {
            Section {
                Picker("Taille", selection: $scale) {
                    Text("Compacte").tag(0.85)
                    Text("Normale").tag(1.0)
                    Text("Grande").tag(1.25)
                }
                Toggle("Afficher l'onde sonore", isOn: $showWaveform)
                Button("Voir un aperçu") { preview() }
                    .disabled(state.dictation.phase != .idle)
            }
            Section {
                Toggle("Afficher une pastille sur un écran sans notch", isOn: $showWithoutNotch)
            } footer: {
                Text("Sur un écran externe, la pastille apparaît en haut au centre. Le dépôt de fichiers audio exige un écran à notch.")
            }
        }
    }

    /// Joue les états du notch sans micro, pour juger les réglages.
    private func preview() {
        let dictation = state.dictation
        Task {
            for step in 0..<40 {
                let level = 0.35 + 0.45 * abs(sin(Double(step) / 6))
                dictation.preview(.listening(handsFree: false), level: Float(level))
                try? await Task.sleep(for: .milliseconds(50))
            }
            dictation.preview(.processing)
            try? await Task.sleep(for: .seconds(1))
            dictation.preview(.done("Aperçu"))
            try? await Task.sleep(for: .seconds(1))
            dictation.preview(.idle)
        }
    }
}

// MARK: - Historique

struct HistorySettings: View {
    @Environment(AppState.self) private var state
    @State private var confirmClear = false

    var body: some View {
        @Bindable var history = state.history
        Form {
            Section {
                Picker("Garder les dictées", selection: $history.retention) {
                    ForEach(HistoryRetention.allCases) { retention in
                        Text(retention.title).tag(retention)
                    }
                }
                LabeledContent("Dictées gardées", value: "\(state.history.items.count)")
            } footer: {
                Text("L'historique reste sur ce Mac. Il sert à la palette et au raccourci « Recoller la dernière dictée ».")
            }
            Section {
                Button("Ouvrir la palette") { state.palette?.show() }
                Button("Effacer tout l'historique…", role: .destructive) { confirmClear = true }
                    .disabled(state.history.items.isEmpty)
            }
        }
        .confirmationDialog("Effacer tout l'historique?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { state.history.clear() }
        } message: {
            Text("Les \(state.history.items.count) dictées gardées seront supprimées. Les statistiques ne changent pas.")
        }
    }
}

// MARK: - Permissions

struct PermissionsSettings: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Form {
            Section {
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind, status: state.permissions.status(kind)) {
                        state.permissions.request(kind)
                    }
                }
            } footer: {
                Text("Murmure fonctionne entièrement sur ce Mac. Aucun audio ni texte ne sort de l'ordinateur.")
            }
        }
        .onAppear { state.permissions.startPolling() }
        .onDisappear { state.permissions.stopPolling() }
    }
}

struct PermissionRow: View {
    let kind: PermissionKind
    let status: PermissionStatus
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                Text(kind.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Group {
                if status == .granted {
                    Label("Accordée", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button(status == .notDetermined ? "Autoriser" : "Ouvrir", action: action)
                }
            }
            .fixedSize()
        }
    }
}

// MARK: - Statistiques

struct StatisticsSettings: View {
    @Environment(AppState.self) private var state
    @State private var confirmReset = false

    var body: some View {
        let stats = state.stats.stats
        Form {
            Section {
                LabeledContent("Dictées", value: "\(stats.dictations)")
                LabeledContent("Mots dictés", value: stats.words.formatted())
                LabeledContent("Temps de parole", value: duration(stats.audioSeconds))
                LabeledContent("Débit moyen", value: stats.dictations > 0 ? "\(Int(stats.wordsPerMinute)) mots/min" : "—")
            } header: {
                Text("Depuis le \(stats.since.formatted(date: .long, time: .omitted))")
            }
            Section {
                LabeledContent("Délai moyen avant le collage", value: stats.dictations > 0 ? String(format: "%.2f s", stats.averageLatency) : "—")
                LabeledContent("Temps gagné (estimation)", value: duration(stats.savedSeconds))
            } footer: {
                Text("Temps gagné: le temps qu'il aurait fallu pour taper ces mots à \(Int(Stats.typingWordsPerMinute)) mots/min, moins le temps passé à les dicter.")
            }
            Section {
                Button("Remettre les statistiques à zéro…", role: .destructive) { confirmReset = true }
                    .disabled(stats.dictations == 0)
            }
        }
        .confirmationDialog("Remettre les statistiques à zéro?", isPresented: $confirmReset) {
            Button("Remettre à zéro", role: .destructive) { state.stats.reset() }
        }
    }

    private func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        return formatter.string(from: seconds) ?? "—"
    }
}

// MARK: - Diagnostic

struct DiagnosticSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage(SettingsKey.keepAudio) private var keepAudio = false
    @State private var memory = DiagnosticSettings.memoryFootprint()

    var body: some View {
        Form {
            Section("Dernières dictées") {
                if state.diagnostics.isEmpty {
                    Text("Aucune dictée depuis le lancement.").foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 6) {
                        GridRow {
                            Text("Heure").gridColumnAlignment(.leading)
                            Text("Audio")
                            Text("Transcription")
                            Text("Nettoyage")
                            Text("Total")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        ForEach(state.diagnostics.prefix(12)) { entry in
                            GridRow {
                                Text(entry.date.formatted(date: .omitted, time: .standard))
                                Text(String(format: "%.1f s", entry.metrics.audioSeconds))
                                Text(String(format: "%.0f ms", entry.metrics.transcribeSeconds * 1000))
                                Text(String(format: "%.0f ms", entry.metrics.cleanupSeconds * 1000))
                                Text(String(format: "%.0f ms", entry.metrics.totalSeconds * 1000))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(entry.metrics.totalSeconds > 1 ? .red : .primary)
                            }
                            .monospacedDigit()
                        }
                    }
                }
            }
            Section {
                LabeledContent("Mémoire utilisée", value: ByteCountFormatter.string(fromByteCount: memory, countStyle: .memory))
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
            }
            Section {
                Toggle("Garder l'audio des dictées pour le banc d'essai", isOn: $keepAudio)
                Button("Afficher le dossier du banc d'essai") {
                    try? FileManager.default.createDirectory(at: BenchRecorder.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([BenchRecorder.folder])
                }
                Button("Revoir l'assistant de premier lancement") { state.showOnboarding() }
            } footer: {
                Text("Le total va du relâchement de la touche au collage. Il passe en rouge au-delà de 1 s.")
            }
        }
        .onAppear { memory = Self.memoryFootprint() }
    }

    static func memoryFootprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
