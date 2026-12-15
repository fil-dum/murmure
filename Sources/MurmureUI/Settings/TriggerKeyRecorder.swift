import AppKit
import MurmureKit
import SwiftUI

/// Bouton qui enregistre une touche de dictée: cliquer, puis appuyer sur la touche voulue
/// (Fn, Option, Commande droite, Contrôle, ou une touche de fonction).
struct TriggerKeyRecorder: View {
    let idleTitle: String
    /// Reçoit la touche choisie. Rend un message si elle est refusée, nil si elle est prise.
    let onRecord: (TriggerKey) -> String?

    @Environment(DictationCenter.self) private var state
    @State private var recording = false
    @State private var monitor: Any?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button(recording ? tr("Appuie sur la touche… (Échap pour annuler)", "Press the key… (Esc to cancel)") : idleTitle) {
                recording ? stop() : start()
            }
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        recording = true
        // Pendant l'enregistrement, la touche ne doit pas lancer une dictée.
        state.isRecordingKey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .keyDown, event.keyCode == 53 {  // Échap: annuler
                stop()
                return nil
            }
            // Une touche modificatrice envoie un événement à l'appui et un au relâchement:
            // on ne garde que l'appui.
            if event.type == .flagsChanged, !Self.isPress(event) { return event }
            if event.type == .keyDown, event.isARepeat { return nil }
            let key = TriggerKey(keyCode: event.keyCode)
            if TriggerKey.isAllowed(keyCode: event.keyCode) {
                message = onRecord(key)
            } else {
                message = tr("Cette touche sert trop ailleurs. Choisis Fn, Option, Commande droite, Contrôle ou une touche de fonction.", "This key is used too much elsewhere. Choose Fn, Option, Right Command, Control or a function key.")
            }
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if state.isRecordingKey { state.isRecordingKey = false }
    }

    /// Vrai si l'événement est l'appui (pas le relâchement) d'une touche modificatrice.
    private static func isPress(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        switch event.keyCode {
        case 63: return flags.contains(.function)
        case 58, 61: return flags.contains(.option)
        case 54, 55: return flags.contains(.command)
        case 59, 62: return flags.contains(.control)
        case 56, 60: return flags.contains(.shift)
        case 57: return true  // Verr. maj
        default: return false
        }
    }
}
