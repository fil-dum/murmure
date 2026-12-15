import AppKit
import MurmureKit
import SwiftUI

/// Bouton qui enregistre un raccourci clavier: cliquer, puis taper la combinaison.
struct KeyComboRecorder: View {
    @Binding var combo: KeyCombo?
    @Environment(DictationCenter.self) private var state
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(recording ? tr("Tape le raccourci…", "Type the shortcut…") : (combo?.display ?? tr("Aucun", "None"))) {
                recording ? stop() : start()
            }
            .frame(minWidth: 110)
            if combo != nil, !recording {
                Button {
                    combo = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .help(tr("Désactiver ce raccourci", "Turn off this shortcut"))
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        state.isRecordingKey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {  // Échap: annuler
                stop()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            // Un raccourci global sans modificateur avalerait la touche partout.
            guard !flags.subtracting(.shift).isEmpty else { return nil }
            var modifiers: UInt64 = 0
            if flags.contains(.command) { modifiers |= CGEventFlags.maskCommand.rawValue }
            if flags.contains(.option) { modifiers |= CGEventFlags.maskAlternate.rawValue }
            if flags.contains(.control) { modifiers |= CGEventFlags.maskControl.rawValue }
            if flags.contains(.shift) { modifiers |= CGEventFlags.maskShift.rawValue }
            combo = KeyCombo(keyCode: event.keyCode, modifiers: modifiers, keyLabel: Self.label(for: event))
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

    private static func label(for event: NSEvent) -> String {
        switch event.keyCode {
        case 49: return tr("Espace", "Space")
        case 36: return tr("Retour", "Return")
        case 48: return "Tab"
        case 51: return tr("Suppr", "Delete")
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            return event.charactersIgnoringModifiers?.uppercased() ?? tr("Touche \(event.keyCode)", "Key \(event.keyCode)")
        }
    }
}
