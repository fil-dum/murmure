import AppKit
import IslandKit
import MurmureKit
import MurmureUI
import Observation
import ServiceManagement
import os

/// Les réglages propres à l'app autonome; ceux de la dictée sont dans `SettingsKey` (MurmureUI).
enum AppSettingsKey {
    static let showWithoutNotch = "showWithoutNotch"
}

private let log = Logger(subsystem: "com.dumelix.murmure", category: "app")

/// Où en est la mise à jour de l'app.
enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppRelease)
    case installing(AppRelease)
    case failed(String)
}

/// L'app autonome: la dictée commune à canif et à Murmure, son île, l'accueil et la mise à jour.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let center: DictationCenter
    let island = IslandModel()
    let islandWindow: IslandWindowController
    private(set) var updateStatus: UpdateStatus = .idle
    private var revision = 0

    @ObservationIgnored private let drop: TranscribeDrop
    @ObservationIgnored private var onboarding: OnboardingWindowController?

    private init() {
        UserDefaults.standard.register(defaults: [SettingsKey.showMenuBarIcon: true, AppSettingsKey.showWithoutNotch: true])
        // Les aperçus ne touchent ni aux données ni aux réglages de l'utilisateur.
        let isSnapshot = CommandLine.arguments.contains("--snapshot")
        center = DictationCenter(host: DictationHost(
            appName: "murmure",
            folder: (isSnapshot ? FileManager.default.temporaryDirectory : URL.applicationSupportDirectory)
                .appendingPathComponent("Murmure", isDirectory: true),
            prefix: isSnapshot ? "dictation-samples." : "",
            openSettings: { SettingsOpener.open() }))
        islandWindow = IslandWindowController(model: island)
        drop = TranscribeDrop(center: center)
        // L'île ne sert qu'à la dictée: elle ne paraît que pendant ce temps.
        island.hidesAtRest = true
        island.dropTarget = drop
        islandWindow.display = .all
        islandWindow.notchOnly = !showsWithoutNotch
    }

    func start() {
        islandWindow.start()
        center.start(in: island)
        checkForUpdateIfDue()
        // L'assistant ne s'ouvre seul qu'au tout premier lancement. Ensuite, une permission
        // manquante se voit dans le menu et dans les réglages.
        if !UserDefaults.standard.bool(forKey: SettingsKey.onboardingDone) { showOnboarding() }
    }

    /// Une pilule sur les écrans sans encoche.
    var showsWithoutNotch: Bool {
        get { _ = revision; return UserDefaults.standard.bool(forKey: AppSettingsKey.showWithoutNotch) }
        set {
            UserDefaults.standard.set(newValue, forKey: AppSettingsKey.showWithoutNotch)
            islandWindow.notchOnly = !newValue
            revision += 1
        }
    }

    var launchAtLogin: Bool {
        get { _ = revision; return SMAppService.mainApp.status == .enabled }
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
            revision += 1
        }
    }

    // MARK: - Accueil

    func showOnboarding() {
        if onboarding == nil { onboarding = OnboardingWindowController(state: self) }
        onboarding?.show()
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: SettingsKey.onboardingDone)
        onboarding?.close()
        onboarding = nil
    }

    // MARK: - Mise à jour

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// La version plus récente trouvée sur GitHub, s'il y en a une.
    var availableUpdate: AppRelease? {
        if case .available(let release) = updateStatus { return release }
        return nil
    }

    /// Une fois par jour, au lancement: regarde s'il y a une version plus récente. N'installe rien.
    private func checkForUpdateIfDue() {
        let last = UserDefaults.standard.object(forKey: SettingsKey.lastUpdateCheck) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 86_400 else { return }
        checkForUpdate(manual: false)
    }

    /// `manual` faux: un échec (pas de réseau) reste silencieux.
    func checkForUpdate(manual: Bool) {
        switch updateStatus {
        case .checking, .installing: return
        default: break
        }
        if manual { updateStatus = .checking }
        let current = currentVersion
        Task { [weak self] in
            do {
                let release = try await AppUpdater.latest()
                guard let self else { return }
                UserDefaults.standard.set(Date(), forKey: SettingsKey.lastUpdateCheck)
                if AppUpdater.isNewer(release.version, than: current) {
                    self.updateStatus = .available(release)
                } else if manual {
                    self.updateStatus = .upToDate
                }
            } catch {
                guard let self, manual else { return }
                self.updateStatus = .failed(error.localizedDescription)
            }
        }
    }

    /// Télécharge la version offerte, vérifie sa signature, remplace l'app et la relance.
    func installUpdate() {
        guard case .available(let release) = updateStatus else { return }
        updateStatus = .installing(release)
        let installed = Bundle.main.bundleURL
        Task { [weak self] in
            do {
                try await AppUpdater.install(release, over: installed)
                log.info("Mise à jour installée: \(release.version, privacy: .public)")
                self?.relaunch(installed)
            } catch {
                log.error("Mise à jour en échec: \(error.localizedDescription, privacy: .public)")
                self?.updateStatus = .failed(error.localizedDescription)
            }
        }
    }

    /// Rouvre l'app une fois ce processus terminé, puis quitte.
    private func relaunch(_ app: URL) {
        let script = #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; open "$2""#
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

enum SettingsOpener {
    /// Ouvre la fenêtre Settings de SwiftUI hors d'une vue SwiftUI. `showSettingsWindow:` ne répond plus
    /// depuis macOS 14: on déclenche plutôt l'élément « Réglages… » (Cmd+,) du menu d'app que SwiftUI
    /// crée pour la scène Settings, même en mode accessoire.
    @MainActor
    static func open() {
        NSApp.activate(ignoringOtherApps: true)
        if let menu = NSApp.mainMenu?.items.first?.submenu,
           let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command }) {
            menu.performActionForItem(at: index)
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }
}

/// canif contient déjà la dictée: sur un Mac où il est installé, Murmure ne sert plus à rien.
@MainActor
enum CanifCheck {
    static let bundleID = "com.dumelix.canif"

    /// Vrai si l'utilisateur a choisi de quitter Murmure.
    static func warn() -> Bool {
        guard let canif = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let alert = NSAlert()
        alert.messageText = tr("Murmure est inutile avec canif", "Murmure is not needed with canif")
        alert.informativeText = tr(
            "canif est installé sur ce Mac et contient déjà la dictée. Les deux apps ensemble écoutent la même touche et collent le texte deux fois: il est déconseillé de garder Murmure ouvert.",
            "canif is installed on this Mac and already includes dictation. Together, both apps listen to the same key and paste the text twice: keeping Murmure open is not recommended.")
        alert.addButton(withTitle: tr("Quitter Murmure et ouvrir canif", "Quit Murmure and Open canif"))
        alert.addButton(withTitle: tr("Continuer quand même", "Continue Anyway"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        NSWorkspace.shared.openApplication(at: canif, configuration: .init()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }
}
