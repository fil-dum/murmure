import MurmureKit
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, shortcuts, dictation, text, history, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: tr("Général", "General")
        case .shortcuts: tr("Raccourcis", "Shortcuts")
        case .dictation: tr("Dictée", "Dictation")
        case .text: tr("Texte", "Text")
        case .history: tr("Historique", "History")
        case .advanced: tr("Avancé", "Advanced")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "keyboard"
        case .dictation: "mic"
        case .text: "wand.and.sparkles"
        case .history: "clock.arrow.circlepath"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}

/// Fenêtre Réglages: barre latérale + formulaire groupé, comme Réglages Système.
/// Chaque catégorie réunit plusieurs blocs (`…Settings`), qui rendent chacun leurs sections.
struct SettingsView: View {
    @State private var selection: SettingsSection = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            Form {
                switch selection {
                case .general:
                    GeneralSettings()
                    NotchSettings()
                case .shortcuts:
                    ShortcutSettings()
                case .dictation:
                    MicrophoneSettings()
                    TranscriptionSettings()
                case .text:
                    CleanupSettings()
                    DictionarySettings()
                case .history:
                    HistorySettings()
                    StatisticsSettings()
                case .advanced:
                    PermissionsSettings()
                    DiagnosticSettings()
                    ModelSettings()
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
        Group {
            Section {
                Toggle(tr("Ouvrir murmure à l'ouverture de session", "Open murmure at login"), isOn: $state.launchAtLogin)
                Toggle(tr("Afficher l'icône dans la barre de menus", "Show icon in menu bar"), isOn: $showMenuBarIcon)
            } footer: {
                if !showMenuBarIcon {
                    Text(tr("Sans l'icône, ouvre les réglages par la palette (\(state.paletteCombo?.display ?? "raccourci désactivé")).", "Without the icon, open settings from the palette (\(state.paletteCombo?.display ?? "shortcut off"))."))
                }
            }
            Section {
                LabeledContent("Version") {
                    HStack(spacing: 8) {
                        Text(state.currentVersion).foregroundStyle(.secondary)
                        switch state.updateStatus {
                        case .checking, .installing:
                            ProgressView().controlSize(.small)
                        case .available(let release):
                            Button(tr("Installer la \(release.version) et relancer", "Install \(release.version) and Relaunch")) {
                                state.installUpdate()
                            }
                        case .idle, .upToDate, .failed:
                            Button(tr("Rechercher une mise à jour", "Check for Updates")) {
                                state.checkForUpdate(manual: true)
                            }
                        }
                    }
                }
                if case .available(let release) = state.updateStatus, !release.notes.isEmpty {
                    Text(release.notes)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text(tr("Mise à jour", "Updates"))
            } footer: {
                switch state.updateStatus {
                case .idle, .checking:
                    Text(tr("murmure regarde une fois par jour s'il y a une version plus récente sur GitHub. Rien ne s'installe sans ton clic.", "murmure checks GitHub once a day for a newer version. Nothing installs without your click."))
                case .upToDate:
                    Text(tr("Tu as la dernière version.", "You have the latest version."))
                case .available(let release):
                    Text(tr("La version \(release.version) est offerte.", "Version \(release.version) is available."))
                case .installing(let release):
                    Text(tr("Téléchargement et installation de la \(release.version)…", "Downloading and installing \(release.version)…"))
                case .failed(let message):
                    Text(message).foregroundStyle(.red)
                }
            }
            Section {
                Toggle(tr("Jouer un son au début et à la fin d'une dictée", "Play a sound when dictation starts and ends"), isOn: $state.sounds)
                Toggle(tr("Mettre la lecture audio en pause pendant la dictée", "Pause audio playback while dictating"), isOn: $state.pauseMedia)
            } footer: {
                Text(tr("La pause simule la touche Lecture/Pause quand une autre app émet du son. Une app qui garde la sortie audio ouverte sans rien jouer, comme un navigateur avec une vidéo en pause, peut être prise pour un lecteur actif: la touche relance alors la musique au lieu de l'arrêter.", "Pausing simulates the Play/Pause key when another app is playing sound. An app that keeps audio output open without playing anything, like a browser with a paused video, may be mistaken for an active player: the key then starts the music instead of stopping it."))
            }
        }
    }
}

// MARK: - Raccourcis

struct ShortcutSettings: View {
    @Environment(AppState.self) private var state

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
        Group {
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
                        .help(state.triggers.count == 1 ? tr("Il faut au moins une touche", "At least one key is required") : tr("Retirer cette touche", "Remove this key"))
                    }
                }
                TriggerKeyRecorder(idleTitle: tr("Ajouter une touche…", "Add a Key…")) { key in
                    if state.triggers.contains(key) { return tr("\(key.title) est déjà dans la liste.", "\(key.title) is already in the list.") }
                    if state.translateTrigger == key { return tr("\(key.title) sert déjà à la dictée traduite.", "\(key.title) is already used for translated dictation.") }
                    state.triggers.append(key)
                    return nil
                }
                if state.triggers.contains(.fn) || state.translateTrigger == .fn {
                    GlobeKeyWarning()
                }
            } header: {
                Text(tr("Touches de dictée", "Dictation Keys"))
            } footer: {
                Text(tr("Tenir une de ces touches pour parler, relâcher pour coller. Deux tapes rapides: mode mains libres, une tape pour terminer. Échap annule. Ajoute une touche par clavier si ton clavier externe n'a pas la même: clique « Ajouter une touche », puis appuie dessus.", "Hold one of these keys to speak, release to paste. Double-tap: hands-free mode, tap once to finish. Esc cancels. Add one key per keyboard if your external keyboard doesn't have the same one: click “Add a Key”, then press it."))
            }
            Section {
                LabeledContent(tr("Touche de dictée traduite", "Translated dictation key")) {
                    HStack(spacing: 6) {
                        TriggerKeyRecorder(idleTitle: state.translateTrigger?.title ?? tr("Désactivée", "Off")) { key in
                            if state.triggers.contains(key) { return tr("\(key.title) sert déjà à la dictée.", "\(key.title) is already used for dictation.") }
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
                            .help(tr("Désactiver la dictée traduite", "Turn off translated dictation"))
                        }
                    }
                }
                Picker(tr("Traduire vers", "Translate to"), selection: $state.translateLanguage) {
                    ForEach(languages, id: \.value) { language in
                        Text(language.title).tag(language.value)
                    }
                }
                .disabled(state.translateTrigger == nil)
            } header: {
                Text(tr("Dictée traduite", "Translated Dictation"))
            } footer: {
                Text(tr("Parler dans ta langue, coller la traduction. La traduction se fait sur ce Mac.", "Speak in your language, paste the translation. Translation happens on this Mac."))
            }
            Section(tr("Raccourcis globaux", "Global Shortcuts")) {
                LabeledContent(tr("Recoller la dernière dictée", "Paste last dictation again")) {
                    KeyComboRecorder(combo: $state.pasteLastCombo)
                }
                LabeledContent(tr("Ouvrir la palette", "Open palette")) {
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
        Group {
            Section {
                Picker(tr("Entrée", "Input"), selection: $state.microphoneUID) {
                    Text(tr("Automatique", "Automatic")).tag(String?.none)
                    ForEach(devices) { device in
                        Text(device.name).tag(String?.some(device.uid))
                    }
                }
                Toggle(tr("Éviter les micros Bluetooth", "Avoid Bluetooth microphones"), isOn: $state.avoidBluetoothMic)
                    .disabled(state.microphoneUID != nil)
                LabeledContent(tr("Micro utilisé", "Microphone in use"), value: state.activeMicrophoneName)
            } header: {
                Text(tr("Micro", "Microphone"))
            } footer: {
                Text(tr("Automatique suit l'entrée du système. Un micro Bluetooth (AirPods) met jusqu'à une seconde à s'allumer et le début de la dictée est perdu: avec l'option activée, murmure prend alors le micro intégré du Mac. Le son continue de jouer dans les écouteurs.", "Automatic follows the system input. A Bluetooth microphone (AirPods) takes up to a second to turn on and the start of the dictation is lost: with this option on, murmure uses the Mac's built-in microphone instead. Sound keeps playing in your headphones."))
            }
            Section(tr("Test du micro", "Microphone Test")) {
                LabeledContent(tr("Niveau", "Level")) {
                    ProgressView(value: Double(tester.level))
                        .frame(width: 220)
                }
                Button(tester.isRunning ? tr("Arrêter le test", "Stop Test") : tr("Tester le micro", "Test Microphone")) {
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

    /// Ce que fait la langue de sortie choisie, et ses limites avec le moteur choisi.
    private var outputLanguageNote: String {
        var note = switch state.outputLanguage {
        case .auto:
            tr("Le texte sort dans la langue que tu parles, phrase par phrase.",
               "Text comes out in the language you speak, sentence by sentence.")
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
        Group {
            Section {
                Picker(tr("Moteur", "Engine"), selection: $state.engine) {
                    ForEach(EngineID.allCases) { engine in
                        Text(engine.title).tag(engine)
                    }
                }
                LabeledContent(tr("État", "Status")) {
                    switch state.engineStatus {
                    case .loading:
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(tr("Chargement…", "Loading…")).foregroundStyle(.secondary)
                        }
                    case .ready:
                        Text(tr("Prêt", "Ready")).foregroundStyle(.secondary)
                    case .failed(let message):
                        Text(message).foregroundStyle(.red)
                    }
                }
            } header: {
                Text("Transcription")
            } footer: {
                Text(tr("Changer de moteur télécharge son modèle au besoin. Tout roule sur ce Mac.", "Switching engines downloads its model if needed. Everything runs on this Mac."))
            }
            Section {
                Picker(tr("Langue de sortie", "Output language"), selection: $state.outputLanguage) {
                    ForEach(OutputLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
            } footer: {
                Text(outputLanguageNote)
            }
        }
    }
}

/// Un dossier de modèle sur le disque (Parakeet par FluidAudio, Whisper par WhisperKit).
/// Modèles de transcription sur le disque, avec leur taille; on peut les supprimer.
struct ModelSettings: View {
    @Environment(AppState.self) private var state
    @State private var models: [ModelFolder] = []

    var body: some View {
        Group {
            Section(tr("Modèles téléchargés", "Downloaded Models")) {
                if models.isEmpty {
                    Text(tr("Aucun modèle sur le disque.", "No models on disk.")).foregroundStyle(.secondary)
                }
                ForEach(models) { model in
                    LabeledContent {
                        HStack {
                            Text(model.sizeText).foregroundStyle(.secondary)
                            Button(tr("Supprimer", "Delete"), role: .destructive) {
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
        Group {
            Section {
                Toggle(tr("Nettoyer le texte avec l'IA locale", "Clean up text with local AI"), isOn: $state.cleanupEnabled)
                Picker(tr("Ton par défaut", "Default tone"), selection: $state.defaultStyle) {
                    ForEach(CleanupStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .disabled(!state.cleanupEnabled)
            } header: {
                Text(tr("Nettoyage", "Cleanup"))
            } footer: {
                if let reason = LLMCleaner.unavailableReason {
                    Text(tr("\(reason) Sans lui, seules les règles s'appliquent (hésitations, dictionnaire).", "\(reason) Without it, only the rules apply (filler words, dictionary)."))
                        .foregroundStyle(.red)
                } else {
                    Text(tr("Le nettoyage ajoute la ponctuation, retire les hésitations et applique tes corrections (« non, je veux dire… »). Il utilise le modèle d'Apple Intelligence, sur ce Mac. Les dictées de moins de quatre mots ne passent pas par l'IA.", "Cleanup adds punctuation, removes filler words and applies your corrections (“no, I mean…”). It uses the Apple Intelligence model, on this Mac. Dictations under four words skip the AI."))
                }
            }
            Section {
                Toggle(tr("Mettre en paragraphes et en listes", "Format as paragraphs and lists"), isOn: $state.structureText)
                    .disabled(!state.cleanupEnabled)
            } footer: {
                Text(tr("Quand tu énumères des éléments, le texte devient une liste à puces. Quand tu numérotes (« premièrement », « un, deux ») ou décris des étapes, une liste numérotée. Quand tu annonces un autre sujet (« sinon », « autre chose », « en passant »), un nouveau paragraphe. Ces dictées-là prennent environ une seconde de plus. Ne s'applique pas au ton Brut.", "When you list items, the text becomes a bulleted list. When you number them (“first”, “one, two”) or describe steps, a numbered list. When you bring up another topic (“also”, “another thing”, “by the way”), a new paragraph. These dictations take about one second longer. Does not apply to the Raw tone."))
            }
            Section {
                ForEach($modes.modes) { $mode in
                    Picker(mode.name, selection: $mode.style) {
                        ForEach(CleanupStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .contextMenu {
                        Button(tr("Retirer \(mode.name)", "Remove \(mode.name)"), role: .destructive) {
                            let id = mode.id  // même piège que le dictionnaire
                            modes.modes.removeAll { $0.id == id }
                        }
                    }
                }
                Menu(tr("Ajouter une app…", "Add an App…")) {
                    ForEach(runningApps, id: \.bundleID) { app in
                        Button(app.name) {
                            modes.modes.append(AppMode(bundleID: app.bundleID, name: app.name, style: .standard))
                        }
                    }
                }
            } header: {
                Text(tr("Modes par app", "Per-App Modes"))
            } footer: {
                Text(tr("Le ton change selon l'app où tu dictes. Clic droit sur une app pour la retirer.", "The tone changes with the app you dictate in. Right-click an app to remove it."))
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
        @Bindable var learning = state.learning
        @Bindable var app = state
        Group {
            Section {
                Toggle(tr("Apprendre de mes corrections", "Learn from my corrections"), isOn: $learning.enabled)
                Picker(tr("Mots appris", "Learned words"), selection: $learning.mode) {
                    ForEach(LearningMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .disabled(!learning.enabled)
            } header: {
                Text(tr("Apprentissage", "Learning"))
            } footer: {
                Text(tr("Après chaque dictée, murmure relit le champ pendant 2 minutes pour voir les mots que tu corriges. Un mot corrigé \(LearningStore.threshold) fois de la même façon devient un terme du dictionnaire. Tout reste sur ce Mac. Marche dans les apps qui laissent lire leur texte (Notes, Mail, Messages…); ailleurs, corrige dans la palette (⌘E).", "After each dictation, murmure rereads the field for 2 minutes to see which words you fix. A word fixed the same way \(LearningStore.threshold) times becomes a dictionary term. Everything stays on this Mac. Works in apps that expose their text (Notes, Mail, Messages…); elsewhere, fix it in the palette (⌘E)."))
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
                            Button(tr("Ignorer", "Ignore")) { learning.ignore(candidate) }
                            Button(tr("Ajouter", "Add")) { learning.accept(candidate, into: dictionary) }
                                .keyboardShortcut(.defaultAction)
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
                            // Lire l'id avant: `entry` passe par le binding vers
                            // `dictionary.entries`; le lire pendant removeAll = conflit
                            // d'exclusivité (crash).
                            let id = entry.id
                            dictionary.entries.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help(tr("Retirer ce terme", "Remove this term"))
                    }
                    .labelsHidden()
                }
                HStack {
                    Button(tr("Ajouter un terme", "Add Term")) {
                        dictionary.entries.append(DictionaryEntry(heard: "", written: ""))
                    }
                    Button(tr("Importer…", "Import…")) { importFile() }
                    if let importMessage {
                        Text(importMessage).foregroundStyle(.secondary)
                    }
                }
                Toggle(tr("Reconnaître les variantes qui sonnent pareil", "Match variants that sound alike"), isOn: $app.approximateMatching)
            } header: {
                Text(tr("Termes", "Terms"))
            } footer: {
                Text(tr("Quand la transcription produit le texte de gauche, murmure écrit celui de droite. Avec les variantes, « on chèpe » ou « onshap » deviennent aussi « Onshape ». Les petits mots courants (le, de, on…) ne sont jamais changés. Import: un fichier texte, une ligne par terme, « entendu = écrit ».", "When the transcription produces the text on the left, murmure writes the one on the right. With variants, “on chèpe” or “onshap” also become “Onshape”. Short common words (the, of, on…) are never changed. Import: a text file, one term per line, “heard = written”."))
            }
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let added = state.dictionary.importFile(url)
        importMessage = added == 0 ? tr("Aucun terme ajouté", "No terms added") : tr("\(added) terme(s) ajouté(s)", "\(added) term(s) added")
    }
}

// MARK: - Notch

struct NotchSettings: View {
    @Environment(AppState.self) private var state
    @AppStorage(SettingsKey.notchScale) private var scale = 1.0
    @AppStorage(SettingsKey.notchWaveform) private var showWaveform = true
    @AppStorage(SettingsKey.showWithoutNotch) private var showWithoutNotch = true

    var body: some View {
        Group {
            Section("Notch") {
                Picker(tr("Taille", "Size"), selection: $scale) {
                    Text(tr("Compacte", "Compact")).tag(0.85)
                    Text(tr("Normale", "Normal")).tag(1.0)
                    Text(tr("Grande", "Large")).tag(1.25)
                }
                Toggle(tr("Afficher l'onde sonore", "Show waveform"), isOn: $showWaveform)
                Button(tr("Voir un aperçu", "Preview")) { preview() }
                    .disabled(state.dictation.phase != .idle)
            }
            Section {
                Toggle(tr("Afficher une pastille sur un écran sans notch", "Show a pill on displays without a notch"), isOn: $showWithoutNotch)
            } footer: {
                Text(tr("Sur un écran externe, la pastille apparaît en haut au centre. Le dépôt de fichiers audio exige un écran à notch.", "On an external display, the pill appears at the top center. Dropping audio files requires a display with a notch."))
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
            dictation.preview(.done(tr("Aperçu", "Preview")))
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
        Group {
            Section {
                Picker(tr("Garder les dictées", "Keep dictations"), selection: $history.retention) {
                    ForEach(HistoryRetention.allCases) { retention in
                        Text(retention.title).tag(retention)
                    }
                }
                LabeledContent(tr("Dictées gardées", "Dictations kept"), value: "\(state.history.items.count)")
            } header: {
                Text(tr("Historique", "History"))
            } footer: {
                Text(tr("L'historique reste sur ce Mac. Il sert à la palette et au raccourci « Recoller la dernière dictée ».", "History stays on this Mac. It powers the palette and the “Paste last dictation again” shortcut."))
            }
            Section {
                Button(tr("Ouvrir la palette", "Open palette")) { state.palette?.show() }
                Button(tr("Effacer tout l'historique…", "Clear All History…"), role: .destructive) { confirmClear = true }
                    .disabled(state.history.items.isEmpty)
                    .confirmationDialog(tr("Effacer tout l'historique?", "Clear all history?"), isPresented: $confirmClear) {
                        Button(tr("Effacer", "Clear"), role: .destructive) { state.history.clear() }
                    } message: {
                        Text(tr("Les \(state.history.items.count) dictées gardées seront supprimées. Les statistiques ne changent pas.", "The \(state.history.items.count) saved dictations will be deleted. Statistics are not affected."))
                    }
            }
        }
    }
}

// MARK: - Permissions

struct PermissionsSettings: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Group {
            Section {
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind, status: state.permissions.status(kind)) {
                        state.permissions.request(kind)
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text(tr("murmure fonctionne entièrement sur ce Mac. Aucun audio ni texte ne sort de l'ordinateur.", "murmure runs entirely on this Mac. No audio or text ever leaves the computer."))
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
                    Label(tr("Accordée", "Granted"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button(status == .notDetermined ? tr("Autoriser", "Allow") : tr("Ouvrir", "Open"), action: action)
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
        Group {
            Section {
                LabeledContent(tr("Dictées", "Dictations"), value: "\(stats.dictations)")
                LabeledContent(tr("Mots dictés", "Words dictated"), value: stats.words.formatted())
                LabeledContent(tr("Temps de parole", "Speaking time"), value: duration(stats.audioSeconds))
                LabeledContent(tr("Débit moyen", "Average pace"), value: stats.dictations > 0 ? tr("\(Int(stats.wordsPerMinute)) mots/min", "\(Int(stats.wordsPerMinute)) words/min") : "—")
            } header: {
                Text(tr("Statistiques depuis le \(stats.since.formatted(date: .long, time: .omitted))", "Statistics since \(stats.since.formatted(date: .long, time: .omitted))"))
            }
            Section {
                LabeledContent(tr("Délai moyen avant le collage", "Average time to paste"), value: stats.dictations > 0 ? String(format: "%.2f s", stats.averageLatency) : "—")
                LabeledContent(tr("Temps gagné (estimation)", "Time saved (estimate)"), value: duration(stats.savedSeconds))
            } footer: {
                Text(tr("Temps gagné: le temps qu'il aurait fallu pour taper ces mots à \(Int(Stats.typingWordsPerMinute)) mots/min, moins le temps passé à les dicter.", "Time saved: the time it would have taken to type these words at \(Int(Stats.typingWordsPerMinute)) words/min, minus the time spent dictating them."))
            }
            Section {
                Button(tr("Remettre les statistiques à zéro…", "Reset Statistics…"), role: .destructive) { confirmReset = true }
                    .disabled(stats.dictations == 0)
                    .confirmationDialog(tr("Remettre les statistiques à zéro?", "Reset statistics?"), isPresented: $confirmReset) {
                        Button(tr("Remettre à zéro", "Reset"), role: .destructive) { state.stats.reset() }
                    }
            }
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
        Group {
            Section(tr("Dernières dictées", "Recent Dictations")) {
                if state.diagnostics.isEmpty {
                    Text(tr("Aucune dictée depuis le lancement.", "No dictations since launch.")).foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 6) {
                        GridRow {
                            Text(tr("Heure", "Time")).gridColumnAlignment(.leading)
                            Text("Audio")
                            Text("Transcription")
                            Text(tr("Nettoyage", "Cleanup"))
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
                LabeledContent(tr("Mémoire utilisée", "Memory used"), value: ByteCountFormatter.string(fromByteCount: memory, countStyle: .memory))
            }
            Section {
                Toggle(tr("Garder l'audio des dictées pour le banc d'essai", "Keep dictation audio for the benchmark"), isOn: $keepAudio)
                Button(tr("Afficher le dossier du banc d'essai", "Show Benchmark Folder")) {
                    try? FileManager.default.createDirectory(at: BenchRecorder.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([BenchRecorder.folder])
                }
                Button(tr("Revoir l'assistant de premier lancement", "Show Welcome Assistant Again")) { state.showOnboarding() }
            } footer: {
                Text(tr("Le total va du relâchement de la touche au collage. Il passe en rouge au-delà de 1 s.", "Total runs from key release to paste. It turns red above 1 s."))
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
