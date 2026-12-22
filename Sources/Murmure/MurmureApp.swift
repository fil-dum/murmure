import MurmureKit
import MurmureUI
import SwiftUI

@main
struct MurmureApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(SettingsKey.showMenuBarIcon) private var showMenuBarIcon = true

    var body: some Scene {
        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuContent()
                .environment(AppState.shared)
        } label: {
            Image(nsImage: MurmureMark.menuBarImage)
                .accessibilityLabel("Murmure")
        }

        // Scène vide: elle garde l'app en vie quand l'icône de la barre est masquée. La vraie fenêtre
        // des réglages est celle de `SettingsOpener`, aussi pour Cmd+,.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button(tr("Réglages…", "Settings…")) { SettingsOpener.open() }.keyboardShortcut(",")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Aucune icône dans le Dock ni dans Cmd+Tab, même lancé hors du bundle.
        NSApp.setActivationPolicy(.accessory)
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            AppSnapshot.write(to: URL(fileURLWithPath: arguments[index + 1]))
            exit(0)
        }
        // Diagnostic: `--ax-probe <bundle id> <fichier> [délai en s]` écrit ce que Murmure peut lire du champ
        // actif de cette app, puis quitte.
        if let index = arguments.firstIndex(of: "--ax-probe"), index + 2 < arguments.count {
            let bundleID = arguments[index + 1], output = arguments[index + 2]
            let delay = index + 3 < arguments.count ? Double(arguments[index + 3]) ?? 0 : 0
            Task {
                let report = await AccessibilityProbe.report(bundleID: bundleID, delay: delay)
                try? report.write(toFile: output, atomically: true, encoding: .utf8)
                exit(0)
            }
            return
        }
        if CanifCheck.warn() { return }
        AppState.shared.start()
        if CommandLine.arguments.contains("--demo-notch") {
            runNotchDemo()
        }
    }

    /// Fait défiler les états du notch en boucle, sans micro: pour juger l'animation.
    private func runNotchDemo() {
        let dictation = AppState.shared.center.dictation
        Task { @MainActor in
            while true {
                dictation.preview(.idle)
                try? await Task.sleep(for: .seconds(1.5))
                for step in 0..<60 {
                    let level = 0.35 + 0.45 * abs(sin(Double(step) / 6))
                    dictation.preview(.listening(handsFree: step >= 40), level: Float(level))
                    try? await Task.sleep(for: .milliseconds(50))
                }
                dictation.preview(.processing)
                try? await Task.sleep(for: .seconds(1.6))
                dictation.preview(.done(tr("Texte collé", "Text pasted")))
                try? await Task.sleep(for: .seconds(1.3))
                dictation.preview(.idle)
                try? await Task.sleep(for: .seconds(1.0))
                for step in 0..<30 {
                    dictation.preview(.listening(handsFree: false), level: Float(0.2 + 0.3 * abs(sin(Double(step) / 5))))
                    try? await Task.sleep(for: .milliseconds(50))
                }
                dictation.preview(.failed(tr("Rien entendu", "Nothing heard")))
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    /// Rouvrir l'app (Finder, Spotlight, `open`) alors qu'elle tourne: comme elle n'a pas de
    /// Dock, on montre l'assistant tant que le premier lancement n'est pas fini, sinon la palette.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let state = AppState.shared
        if !UserDefaults.standard.bool(forKey: SettingsKey.onboardingDone) {
            state.showOnboarding()
        } else {
            state.center.showHistory()
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
