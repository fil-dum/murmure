import MurmureKit
import MurmureUI
import SwiftUI

/// Menu de l'icône dans la barre de menus.
struct MenuContent: View {
    @Environment(AppState.self) private var state
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var center = state.center
        // Quand tout va bien, pas de ligne d'état: le menu reste court.
        if let problem {
            Text(problem)
        }
        if let update = state.updates.available {
            Button(tr("Installer la version \(update.version)…", "Install Version \(update.version)…")) {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
        }
        Toggle(tr("Mettre murmure en pause", "Pause murmure"), isOn: $center.isPaused)

        Divider()

        if let last = center.lastText {
            Button(tr("Recoller la dernière dictée", "Paste Last Dictation Again")) { center.pasteLast() }
            Button(tr("Copier la dernière dictée", "Copy Last Dictation")) { TextInserter.copy(last) }
        }
        if center.canRetry {
            Button(tr("Réessayer la dernière dictée", "Retry Last Dictation")) { center.retryLast() }
        }
        if center.lastText != nil || center.canRetry {
            Divider()
        }

        Button(tr("Historique…", "History…")) { center.showHistory() }
        Button(tr("Réglages…", "Settings…")) {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button(tr("Quitter murmure", "Quit murmure")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    /// Ce qui empêche de dicter, s'il y a lieu.
    private var problem: String? {
        if !state.center.permissions.allGranted { return tr("Permissions manquantes", "Missing permissions") }
        if !state.center.hotkeyActive { return tr("Touche de dictée inactive", "Dictation key inactive") }
        switch state.center.engineStatus {
        case .loading: return tr("Chargement du modèle…", "Loading model…")
        case .failed: return tr("Modèle en échec", "Model failed")
        case .ready: return nil
        }
    }
}
