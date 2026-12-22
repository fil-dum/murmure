import MurmureKit
import SwiftUI
import UniformTypeIdentifiers

/// Les quatre onglets de la dictée, partagés par canif (une page) et Murmure (la barre latérale).
public enum DictationTab: String, CaseIterable, Identifiable, Sendable {
    case dictation, text, dictionary, history

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dictation: tr("Dictée", "Dictation")
        case .text: tr("Texte", "Text")
        case .dictionary: tr("Dictionnaire", "Dictionary")
        case .history: tr("Historique", "History")
        }
    }

    public var symbol: String {
        switch self {
        case .dictation: "mic"
        case .text: "wand.and.sparkles"
        case .dictionary: "character.book.closed"
        case .history: "clock"
        }
    }
}

/// Les réglages d'un onglet, à mettre dans un `Form` groupé.
public struct DictationSettings: View {
    private let center: DictationCenter
    private let tab: DictationTab
    private let isActive: Bool

    /// `isActive`: faux quand le module est éteint dans canif.
    public init(center: DictationCenter, tab: DictationTab, isActive: Bool = true) {
        self.center = center
        self.tab = tab
        self.isActive = isActive
    }

    public var body: some View {
        Group {
            switch tab {
            case .dictation:
                StateSettings(isActive: isActive)
                KeySettings()
                MicrophoneSettings()
                SessionSettings()
                TranscriptionSettings()
            case .text: CleanupSettings()
            case .dictionary: DictionarySettings()
            case .history: HistorySettings()
            }
        }
        .environment(center)
    }
}

// MARK: - Dictée

/// Mettre en pause, et ce qui empêche de dicter.
private struct StateSettings: View {
    let isActive: Bool
    @Environment(DictationCenter.self) private var state

    var body: some View {
        @Bindable var state = state
        Section {
            Toggle(tr("Mettre la dictée en pause", "Pause dictation"), isOn: $state.isPaused)
                .disabled(!isActive)
            if isActive {
                ForEach(PermissionKind.allCases.filter { state.permissions.status($0) != .granted }) { kind in
                    PermissionRow(kind: kind, status: state.permissions.status(kind)) { state.permissions.request(kind) }
                }
            }
        }
        .onAppear { state.permissions.startPolling() }
        .onDisappear { state.permissions.stopPolling() }
    }
}

private struct KeySettings: View {
    @Environment(DictationCenter.self) private var state

    /// Valeur gardée en français: elle entre telle quelle dans la consigne de traduction.
    private let languages: [(value: String, title: String)] = [
        ("anglais", tr("Anglais", "English")),
        ("français", tr("Français", "French")),
        ("espagnol", tr("Espagnol", "Spanish")),
        ("allemand", tr("Allemand", "German")),
        ("italien", tr("Italien", "Italian")),
        ("portugais", tr("Portugais", "Portuguese")),
    ]

    var body: some View {
        @Bindable var state = state
        Section {
            ForEach(Array(state.triggers.enumerated()), id: \.element.id) { index, key in
                LabeledContent(index == 0 ? tr("Dicter", "Dictate") : "") {
                    HStack(spacing: 6) {
                        Text(key.title)
                        RemoveButton(help: tr("Retirer cette touche", "Remove this key")) {
                            state.triggers.removeAll { $0 == key }
                        }
                        .disabled(state.triggers.count == 1)
                    }
                }
            }
            LabeledContent(tr("Autre touche pour dicter", "Another dictation key")) {
                TriggerKeyRecorder(idleTitle: tr("Ajouter…", "Add…")) { key in
                    if state.triggers.contains(key) { return tr("\(key.title) est déjà dans la liste.", "\(key.title) is already in the list.") }
                    if state.translateTrigger == key { return tr("\(key.title) sert déjà à la dictée traduite.", "\(key.title) is already used for translated dictation.") }
                    state.triggers.append(key)
                    return nil
                }
            }
            LabeledContent(tr("Dicter et traduire", "Dictate and translate")) {
                HStack(spacing: 6) {
                    TriggerKeyRecorder(idleTitle: state.translateTrigger?.title ?? tr("Aucune", "None")) { key in
                        if state.triggers.contains(key) { return tr("\(key.title) sert déjà à la dictée.", "\(key.title) is already used for dictation.") }
                        state.translateTrigger = key
                        return nil
                    }
                    if state.translateTrigger != nil {
                        RemoveButton(help: tr("Désactiver la dictée traduite", "Turn off translated dictation")) { state.translateTrigger = nil }
                    }
                }
            }
            Picker(tr("Traduire vers", "Translate to"), selection: $state.translateLanguage) {
                ForEach(languages, id: \.value) { Text($0.title).tag($0.value) }
            }
            .disabled(state.translateTrigger == nil)
            LabeledContent(tr("Recoller la dernière dictée", "Paste last dictation again")) {
                KeyComboRecorder(combo: $state.pasteLastCombo)
            }
            LabeledContent(tr("Ouvrir l'historique", "Open history")) {
                KeyComboRecorder(combo: $state.paletteCombo)
            }
            if state.triggers.contains(.fn) || state.translateTrigger == .fn {
                GlobeKeyWarning()
            }
        } header: {
            Text(tr("Touches", "Keys"))
        } footer: {
            Text(tr(
                "Tiens la touche pour parler, relâche pour coller. Deux tapes rapides: mains libres, une tape pour finir. Échap annule.",
                "Hold the key to speak, release to paste. Double-tap: hands-free, tap once to finish. Esc cancels."))
        }
    }
}

private struct RemoveButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "xmark.circle.fill") }
            .buttonStyle(.borderless)
            .help(help)
    }
}

private struct MicrophoneSettings: View {
    @Environment(DictationCenter.self) private var state
    @State private var devices: [AudioInputDevice] = []
    @State private var tester = MicrophoneTester()

    var body: some View {
        @Bindable var state = state
        Section(tr("Micro", "Microphone")) {
            Picker(tr("Entrée", "Input"), selection: $state.microphoneUID) {
                Text(tr("Micro du système", "System microphone")).tag(String?.none)
                ForEach(devices) { Text($0.name).tag(String?.some($0.uid)) }
            }
            Toggle(isOn: $state.avoidBluetoothMic) {
                Text(tr("Éviter les micros Bluetooth", "Avoid Bluetooth microphones"))
                Text(tr(
                    "Ils mettent jusqu'à une seconde à s'allumer. Le micro du Mac prend leur place; le son reste dans les écouteurs.",
                    "They take up to a second to turn on. The Mac's microphone takes over; sound stays in your headphones."))
            }
            .disabled(state.microphoneUID != nil)
            LabeledContent(tr("Test du micro", "Microphone test")) {
                HStack(spacing: 10) {
                    if tester.isRunning { ProgressView(value: Double(tester.level)).frame(width: 120) }
                    Button(tester.isRunning ? tr("Arrêter", "Stop") : tr("Tester", "Test")) {
                        tester.toggle(deviceUID: state.microphoneUID)
                    }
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

private struct SessionSettings: View {
    @Environment(DictationCenter.self) private var state

    var body: some View {
        @Bindable var state = state
        Section(tr("Pendant la dictée", "While Dictating")) {
            Toggle(tr("Mettre la musique en pause", "Pause music"), isOn: $state.pauseMedia)
            Picker(tr("Taille de l'île", "Island size"), selection: $state.islandSize) {
                Text(tr("Compacte", "Compact")).tag(DictationIslandSize.compact)
                Text("Standard").tag(DictationIslandSize.standard)
            }
            Toggle(tr("Afficher l'onde sonore", "Show waveform"), isOn: $state.showsWaveform)
            if state.host.offersSounds {
                Toggle(tr("Jouer un son au début et à la fin", "Play a sound at start and end"), isOn: $state.sounds)
            }
        }
    }
}

private struct TranscriptionSettings: View {
    @Environment(DictationCenter.self) private var state
    @State private var showsModels = false

    /// Ce que fait la langue de sortie choisie, et ses limites avec le moteur choisi.
    private var outputLanguageNote: String {
        var note = switch state.outputLanguage {
        case .auto:
            tr("Le texte sort dans la langue que tu parles. Tout se fait sur ce Mac.",
               "Text comes out in the language you speak. Everything runs on this Mac.")
        case .french:
            tr("Toujours en français: une phrase dite en anglais est traduite sur ce Mac.",
               "Always in French: a sentence spoken in English is translated on this Mac.")
        case .english:
            tr("Toujours en anglais: une phrase dite en français est traduite sur ce Mac.",
               "Always in English: a sentence spoken in French is translated on this Mac.")
        }
        if state.outputLanguage.fixed != nil, let reason = LLMCleaner.unavailableReason {
            note += " " + tr("La traduction passe par Apple Intelligence. \(reason)",
                             "Translation relies on Apple Intelligence. \(reason)")
        }
        if !state.engine.followsSpokenLanguage {
            note += " " + tr("Le moteur Apple n'écoute qu'une langue: le français, ou l'anglais si la sortie est en anglais.",
                             "The Apple engine listens for one language only: French, or English when the output is English.")
        }
        return note
    }

    var body: some View {
        @Bindable var state = state
        Section {
            Picker(tr("Moteur", "Engine"), selection: $state.engine) {
                ForEach(EngineID.allCases) { Text($0.title).tag($0) }
            }
            if state.isRunning, state.engineStatus != .ready {
                LabeledContent(tr("État", "Status")) {
                    if case .failed(let message) = state.engineStatus {
                        Text(message).foregroundStyle(.red)
                    } else {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(tr("Chargement…", "Loading…")).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Picker(tr("Langue de sortie", "Output language"), selection: $state.outputLanguage) {
                ForEach(OutputLanguage.allCases) { Text($0.title).tag($0) }
            }
            LabeledContent(tr("Modèles téléchargés", "Downloaded models")) {
                Button(tr("Gérer…", "Manage…")) { showsModels = true }
            }
        } header: {
            Text("Transcription")
        } footer: {
            Text(outputLanguageNote)
        }
        .sheet(isPresented: $showsModels) { ModelSheet() }
    }
}

/// Modèles de transcription sur le disque, avec leur taille; on peut les mettre à la corbeille.
private struct ModelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var models: [ModelFolder] = []

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if models.isEmpty {
                        Text(tr("Aucun modèle sur le disque.", "No models on disk.")).foregroundStyle(.secondary)
                    }
                    ForEach(models) { model in
                        LabeledContent(model.name) {
                            HStack {
                                Text(model.sizeText).foregroundStyle(.secondary)
                                Button(tr("Supprimer", "Delete"), role: .destructive) {
                                    try? FileManager.default.trashItem(at: model.url, resultingItemURL: nil)
                                    models = ModelFolder.all()
                                }
                            }
                        }
                    }
                } header: {
                    Text(tr("Modèles téléchargés", "Downloaded Models"))
                } footer: {
                    Text(tr("Un modèle supprimé va à la corbeille; il se télécharge de nouveau au besoin.", "A deleted model goes to the Trash; it downloads again when needed."))
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(tr("Terminé", "Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460, height: 300)
        .onAppear { models = ModelFolder.all() }
    }
}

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

// MARK: - Texte

private struct CleanupSettings: View {
    @Environment(DictationCenter.self) private var state

    var body: some View {
        @Bindable var state = state
        @Bindable var modes = state.appModes
        Section {
            Toggle(tr("Nettoyer le texte avec l'IA locale", "Clean up text with local AI"), isOn: $state.cleanupEnabled)
            Picker(tr("Ton par défaut", "Default tone"), selection: $state.defaultStyle) {
                ForEach(CleanupStyle.allCases) { Text($0.title).tag($0) }
            }
            .disabled(!state.cleanupEnabled)
            Toggle(isOn: $state.structureText) {
                Text(tr("Mettre en paragraphes et en listes", "Format as paragraphs and lists"))
                Text(tr(
                    "Une énumération devient une liste, un autre sujet un nouveau paragraphe. Ajoute environ une seconde.",
                    "Enumerations become lists, a new topic a new paragraph. Adds about one second."))
            }
            .disabled(!state.cleanupEnabled)
        } header: {
            Text(tr("Nettoyage", "Cleanup"))
        } footer: {
            if let reason = LLMCleaner.unavailableReason {
                Text(tr("\(reason) Sans lui, seules les règles s'appliquent (hésitations, dictionnaire).", "\(reason) Without it, only the rules apply (filler words, dictionary)."))
                    .foregroundStyle(.red)
            } else {
                Text(tr(
                    "Ajoute la ponctuation, retire les hésitations et applique tes corrections (« non, je veux dire… »), sur ce Mac.",
                    "Adds punctuation, removes filler words and applies your corrections (“no, I mean…”), on this Mac."))
            }
        }
        Section {
            ForEach($modes.modes) { $mode in
                HStack {
                    Image(nsImage: icon(of: mode)).resizable().frame(width: 20, height: 20)
                    Picker(mode.name, selection: $mode.style) {
                        ForEach(CleanupStyle.allCases) { Text($0.title).tag($0) }
                    }
                    Button {
                        let id = mode.id  // même piège que le dictionnaire
                        modes.modes.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(tr("Retirer \(mode.name)", "Remove \(mode.name)"))
                }
            }
            HStack {
                Spacer()
                Menu(tr("Ajouter une app…", "Add an App…")) {
                    ForEach(runningApps, id: \.bundleID) { app in
                        Button(app.name) {
                            modes.modes.append(AppMode(bundleID: app.bundleID, name: app.name, style: .standard))
                        }
                    }
                }
                .fixedSize()
            }
        } header: {
            Text(tr("Ton par application", "Tone by App"))
        }
    }

    /// L'icône de l'app, ou celle d'une app quelconque si elle n'est plus là.
    private func icon(of mode: AppMode) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: mode.bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
    }

    /// Apps ouvertes qui n'ont pas encore de ton.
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

private struct DictionarySettings: View {
    @Environment(DictationCenter.self) private var state
    @State private var importMessage: String?

    var body: some View {
        @Bindable var dictionary = state.dictionary
        @Bindable var learning = state.learning
        @Bindable var app = state
        Section {
            Toggle(tr("Apprendre de mes corrections", "Learn from my corrections"), isOn: $learning.enabled)
            Picker(tr("Mots appris", "Learned words"), selection: $learning.mode) {
                ForEach(LearningMode.allCases) { Text($0.title).tag($0) }
            }
            .disabled(!learning.enabled)
            Toggle(tr("Reconnaître les variantes qui sonnent pareil", "Match variants that sound alike"), isOn: $app.approximateMatching)
        } header: {
            Text(tr("Apprentissage", "Learning"))
        } footer: {
            Text(tr(
                "Le champ est relu pendant 2 minutes après une dictée. Un mot corrigé \(LearningStore.threshold) fois de la même façon est retenu. Tout reste sur ce Mac.",
                "The field is reread for 2 minutes after a dictation. A word fixed the same way \(LearningStore.threshold) times is learned. Everything stays on this Mac."))
        }
        if !learning.proposals.isEmpty {
            Section(tr("Proposés", "Suggested")) {
                ForEach(learning.proposals) { candidate in
                    HStack {
                        Text(candidate.pair.heard)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(candidate.pair.written).fontWeight(.medium)
                        Text(tr("\(candidate.count) fois", "\(candidate.count) times")).foregroundStyle(.secondary)
                        Spacer()
                        Button(tr("Ajouter", "Add")) { learning.accept(candidate, into: dictionary) }
                        Button(tr("Ignorer", "Ignore")) { learning.ignore(candidate) }
                    }
                }
            }
        }
        Section {
            ForEach($dictionary.entries) { $entry in
                HStack {
                    TextField(tr("Entendu", "Heard"), text: $entry.heard, prompt: Text("on shape"))
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField(tr("Écrit", "Written"), text: $entry.written, prompt: Text("Onshape"))
                    if entry.learned {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.secondary)
                            .help(tr("Appris de tes corrections", "Learned from your corrections"))
                    }
                    Button {
                        // Lire l'id avant: `entry` passe par le binding vers `dictionary.entries`;
                        // le lire pendant removeAll = conflit d'exclusivité (crash).
                        let id = entry.id
                        dictionary.entries.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(tr("Retirer ce mot", "Remove this word"))
                }
                .labelsHidden()
            }
            HStack {
                if let importMessage { Text(importMessage).foregroundStyle(.secondary) }
                Spacer()
                Button(tr("Importer…", "Import…")) { importFile() }
                Button(tr("Ajouter un mot…", "Add a Word…")) {
                    dictionary.entries.append(DictionaryEntry(heard: "", written: ""))
                }
            }
        } header: {
            Text(tr("Mots", "Words"))
        } footer: {
            Text(tr(
                "À gauche ce que la transcription entend, à droite ce qui s'écrit. Import: un fichier texte, une ligne par mot, « entendu = écrit ».",
                "On the left what the transcription hears, on the right what gets written. Import: a text file, one word per line, “heard = written”."))
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let added = state.dictionary.importFile(url)
        importMessage = added == 0 ? tr("Aucun mot ajouté", "No words added") : tr("\(added) mot(s) ajouté(s)", "\(added) word(s) added")
    }
}

// MARK: - Historique

private struct HistorySettings: View {
    @Environment(DictationCenter.self) private var state
    @State private var confirmClear = false
    @State private var confirmReset = false

    var body: some View {
        @Bindable var history = state.history
        let stats = state.stats.stats
        Section {
            Picker(tr("Garder les dictées", "Keep dictations"), selection: $history.retention) {
                ForEach(HistoryRetention.allCases) { Text($0.title).tag($0) }
            }
            LabeledContent(tr("Toutes les dictées", "All dictations")) {
                HStack {
                    Button(tr("Tout effacer…", "Clear All…"), role: .destructive) { confirmClear = true }
                        .disabled(history.items.isEmpty)
                    Button(tr("Ouvrir l'historique", "Open History")) { state.showHistory() }
                        .disabled(!state.isRunning)
                }
            }
        }
        .confirmationDialog(tr("Effacer tout l'historique?", "Clear all history?"), isPresented: $confirmClear) {
            Button(tr("Effacer", "Clear"), role: .destructive) { history.clear() }
        } message: {
            Text(tr("Les \(history.items.count) dictées gardées seront supprimées. Les statistiques ne changent pas.", "The \(history.items.count) saved dictations will be deleted. Statistics are not affected."))
        }
        if !history.items.isEmpty {
            Section(tr("Dernières dictées", "Recent Dictations")) {
                ForEach(history.items.prefix(5)) { item in
                    LabeledContent {
                        Text(Calendar.current.isDateInToday(item.date)
                            ? LastDictationPanel.time(item.date) : item.date.formatted(.relative(presentation: .named)))
                    } label: {
                        Text(item.text.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                    }
                }
            }
        }
        Section {
            LabeledContent(tr("Dictées", "Dictations"), value: stats.dictations.formatted())
            LabeledContent(tr("Mots dictés", "Words dictated"), value: stats.words.formatted())
            LabeledContent(tr("Temps de parole", "Speaking time"), value: duration(stats.audioSeconds))
            LabeledContent(tr("Débit moyen", "Average pace"), value: stats.dictations > 0 ? tr("\(Int(stats.wordsPerMinute)) mots/min", "\(Int(stats.wordsPerMinute)) words/min") : "—")
            LabeledContent(tr("Délai moyen avant le collage", "Average time to paste"), value: stats.dictations > 0 ? stats.averageLatency.formatted(.number.precision(.fractionLength(2))) + " s" : "—")
            LabeledContent(tr("Temps gagné", "Time saved"), value: duration(stats.savedSeconds))
            HStack {
                Spacer()
                Button(tr("Remettre à zéro…", "Reset…"), role: .destructive) { confirmReset = true }
                    .disabled(stats.dictations == 0)
            }
        } header: {
            Text(tr("Statistiques", "Statistics"))
        } footer: {
            Text(tr(
                "Depuis le \(stats.since.formatted(date: .long, time: .omitted)). Temps gagné par rapport à \(Int(Stats.typingWordsPerMinute)) mots tapés par minute.",
                "Since \(stats.since.formatted(date: .long, time: .omitted)). Time saved compared with typing \(Int(Stats.typingWordsPerMinute)) words per minute."))
        }
        .confirmationDialog(tr("Remettre les statistiques à zéro?", "Reset statistics?"), isPresented: $confirmReset) {
            Button(tr("Remettre à zéro", "Reset"), role: .destructive) { state.stats.reset() }
        }
    }

    private func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        return formatter.string(from: seconds) ?? "—"
    }
}

// MARK: - Permissions

package struct PermissionRow: View {
    let kind: PermissionKind
    let status: PermissionStatus
    let action: () -> Void

    package init(kind: PermissionKind, status: PermissionStatus, action: @escaping () -> Void) {
        self.kind = kind
        self.status = status
        self.action = action
    }

    package var body: some View {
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
                    Label(tr("Accordée", "Granted"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Button(status == .notDetermined ? tr("Autoriser", "Allow") : tr("Ouvrir", "Open"), action: action)
                }
            }
            .fixedSize()
        }
    }
}
