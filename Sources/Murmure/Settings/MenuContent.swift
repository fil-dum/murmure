import MurmureKit
import SwiftUI

/// Menu de l'icône dans la barre de menus.
struct MenuContent: View {
    @Environment(AppState.self) private var state
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var state = state
        Text(statusLine)
        Toggle("Mettre Murmure en pause", isOn: $state.isPaused)

        Divider()

        if let last = state.lastText {
            Text(last.count > 60 ? String(last.prefix(60)) + "…" : last)
            Button("Recoller la dernière dictée") { state.pasteLast() }
            Button("Copier la dernière dictée") { TextInserter.copy(last) }
            Divider()
        }

        Button("Historique…") { state.palette?.show() }
        Button("Réglages…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button("Quitter Murmure") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var statusLine: String {
        if !state.permissions.allGranted { return "Permissions manquantes" }
        if !state.hotkeyActive { return "Touche de dictée inactive" }
        switch state.engineStatus {
        case .loading: return "Chargement du modèle…"
        case .failed: return "Modèle en échec"
        case .ready: break
        }
        if state.isPaused { return "En pause" }
        if state.dictation.phase.isListening { return "Écoute…" }
        return "Prêt: tenir \(state.trigger.title)"
    }
}
