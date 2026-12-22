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

/// L'app autonome: la dictée commune à canif et à Murmure, son île, l'accueil et la mise à jour.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let center: DictationCenter
    let island = IslandModel()
    let islandWindow: IslandWindowController
    let updates = AppUpdates(updater: .murmure, lastCheckKey: SettingsKey.lastUpdateCheck)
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
        updates.start { [center] in center.isBusy }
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
