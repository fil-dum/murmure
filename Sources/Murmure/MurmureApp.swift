import MurmureKit
import SwiftUI

@main
struct MurmureApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(SettingsKey.showMenuBarIcon) private var showMenuBarIcon = true

    var body: some Scene {
        MenuBarExtra("Murmure", systemImage: "waveform", isInserted: $showMenuBarIcon) {
            MenuContent()
                .environment(AppState.shared)
        }

        Settings {
            SettingsView()
                .environment(AppState.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Aucune icône dans le Dock ni dans Cmd+Tab, même lancé hors du bundle.
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.start()
        if CommandLine.arguments.contains("--demo-notch") {
            runNotchDemo()
        }
    }

    /// Fait défiler les états du notch en boucle, sans micro: pour juger l'animation.
    private func runNotchDemo() {
        let dictation = AppState.shared.dictation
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
                try? await Task.sleep(for: .seconds(1.5))
                dictation.preview(.done("Texte collé"))
                try? await Task.sleep(for: .seconds(1.2))
                dictation.preview(.failed("Rien entendu"))
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
