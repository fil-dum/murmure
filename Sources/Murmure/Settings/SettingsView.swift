import MurmureKit
import MurmureUI
import SwiftUI

/// Fenêtre Réglages, à l'image de celle de canif. Les quatre pages de la dictée sont aussi celles de
/// canif; les autres sont propres à l'app autonome.
struct SettingsView: View {
    enum Page: Hashable { case general, dictation(DictationTab), advanced, about }

    /// Demande à la fenêtre déjà ouverte de changer de page; l'objet est la page.
    static let pageRequested = Notification.Name("murmure.settings.page")

    @Environment(AppState.self) private var state
    @State private var selection: Page?

    init(selection: Page = .general) { _selection = State(initialValue: selection) }

    private var page: Page { selection ?? .general }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section { row(.general) }
                Section(tr("Dictée", "Dictation")) {
                    ForEach(DictationTab.allCases) { row(.dictation($0)) }
                }
                Section("murmure") {
                    row(.advanced)
                    row(.about)
                }
            }
            .settingsSidebar()
        } detail: {
            Form {
                switch page {
                case .general: GeneralSettings()
                case .dictation(let tab): DictationSettings(center: state.center, tab: tab)
                case .advanced: DiagnosticSettings()
                case .about: AppUpdateSection(state.updates)
                }
            }
            .formStyle(.grouped)
            .id(page)  // chaque page s'ouvre en haut
            .navigationTitle(title(page))
            .titleIcon(PageIcon(symbol: symbol(page), size: 22))
        }
        .frame(minWidth: 640, minHeight: 420)
        .onReceive(NotificationCenter.default.publisher(for: Self.pageRequested)) { selection = $0.object as? Page ?? selection }
    }

    private func row(_ page: Page) -> some View {
        Label { Text(title(page)) } icon: { PageIcon(symbol: symbol(page)) }.tag(page)
    }

    private func title(_ page: Page) -> String {
        switch page {
        case .general: tr("Général", "General")
        case .dictation(let tab): tab.title
        case .advanced: tr("Avancé", "Advanced")
        case .about: tr("À propos", "About")
        }
    }

    private func symbol(_ page: Page) -> String {
        switch page {
        case .general: "gearshape"
        case .dictation(let tab): tab.symbol
        case .advanced: "wrench.and.screwdriver"
        case .about: "info.circle"
        }
    }
}

/// Ouvre les réglages depuis le menu, la palette ou Cmd+,.
@MainActor
enum SettingsOpener {
    private static let window = SettingsWindow()

    /// `page`: la page à montrer; nil garde celle qui est ouverte.
    static func open(_ page: SettingsView.Page? = nil) {
        if window.isCreated, let page { NotificationCenter.default.post(name: SettingsView.pageRequested, object: page) }
        window.show(title: tr("Général", "General")) {
            SettingsView(selection: page ?? .general).environment(AppState.shared)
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
        }
    }
}

struct DiagnosticSettings: View {
    @Environment(AppState.self) private var state
    @State private var memory = DiagnosticSettings.memoryFootprint()

    var body: some View {
        @Bindable var center = state.center
        Group {
            Section {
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
            } header: {
                Text(tr("Dernières dictées", "Recent Dictations"))
            } footer: {
                Text(tr("Le total va du relâchement de la touche au collage. Il passe en rouge au-delà de 1 s.", "Total runs from key release to paste. It turns red above 1 s."))
            }
            Section {
                LabeledContent(tr("Mémoire utilisée", "Memory used"), value: ByteCountFormatter.string(fromByteCount: memory, countStyle: .memory))
            }
            Section {
                Toggle(tr("Garder l'audio des dictées pour le banc d'essai", "Keep dictation audio for the benchmark"), isOn: $center.keepsAudio)
                LabeledContent(tr("Dossier du banc d'essai", "Benchmark folder")) {
                    Button(tr("Afficher", "Show")) {
                        try? FileManager.default.createDirectory(at: center.benchFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([center.benchFolder])
                    }
                }
                LabeledContent(tr("Assistant de premier lancement", "Welcome assistant")) {
                    Button(tr("Revoir", "Show Again")) { state.showOnboarding() }
                }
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
