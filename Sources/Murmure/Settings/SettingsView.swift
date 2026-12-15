import MurmureKit
import MurmureUI
import SwiftUI

/// Fenêtre Réglages: barre latérale + formulaire groupé. Les quatre pages de la dictée sont celles
/// de canif; Général et Avancé sont propres à l'app autonome.
struct SettingsView: View {
    enum Page: Hashable { case general, dictation(DictationTab), advanced }

    @Environment(AppState.self) private var state
    @State private var selection: Page

    init(selection: Page = .general) { _selection = State(initialValue: selection) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section { Label(tr("Général", "General"), systemImage: "gearshape").tag(Page.general) }
                Section {
                    ForEach(DictationTab.allCases) { tab in
                        Label(tab.title, systemImage: tab.symbol).tag(Page.dictation(tab))
                    }
                }
                Section { Label(tr("Avancé", "Advanced"), systemImage: "wrench.and.screwdriver").tag(Page.advanced) }
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Form {
                switch selection {
                case .general: GeneralSettings()
                case .dictation(let tab): DictationSettings(center: state.center, tab: tab)
                case .advanced: DiagnosticSettings()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
        }
        .frame(width: 780, height: 540)
    }

    private var title: String {
        switch selection {
        case .general: tr("Général", "General")
        case .dictation(let tab): tab.title
        case .advanced: tr("Avancé", "Advanced")
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppState.self) private var state
    private var center: DictationCenter { state.center }
    @AppStorage(SettingsKey.showMenuBarIcon) private var showMenuBarIcon = true

    var body: some View {
        @Bindable var state = state
        Group {
            Section {
                Toggle(tr("Ouvrir murmure à l'ouverture de session", "Open murmure at login"), isOn: $state.launchAtLogin)
                Toggle(tr("Montrer l'île sur les écrans sans encoche", "Show the island on displays without a notch"), isOn: $state.showsWithoutNotch)
                Toggle(tr("Afficher l'icône dans la barre de menus", "Show icon in menu bar"), isOn: $showMenuBarIcon)
            } footer: {
                if !showMenuBarIcon {
                    Text(tr("Sans l'icône, ouvre les réglages par la palette (\(center.paletteCombo?.display ?? "raccourci désactivé")).", "Without the icon, open settings from the palette (\(center.paletteCombo?.display ?? "shortcut off"))."))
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
        }
    }
}

struct DiagnosticSettings: View {
    @Environment(AppState.self) private var state
    @State private var memory = DiagnosticSettings.memoryFootprint()

    var body: some View {
        @Bindable var center = state.center
        Group {
            Section(tr("Dernières dictées", "Recent Dictations")) {
                if center.diagnostics.isEmpty {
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
                        ForEach(center.diagnostics.prefix(12)) { entry in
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
                Toggle(tr("Garder l'audio des dictées pour le banc d'essai", "Keep dictation audio for the benchmark"), isOn: $center.keepsAudio)
                Button(tr("Afficher le dossier du banc d'essai", "Show Benchmark Folder")) {
                    try? FileManager.default.createDirectory(at: center.benchFolder, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([center.benchFolder])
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
