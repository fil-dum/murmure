import AppKit
import Carbon.HIToolbox

/// Colle du texte dans l'app active: presse-papiers temporaire + Cmd+V synthétisé.
/// Exige la permission Accessibilité.
@MainActor
public enum TextInserter {
    public enum Outcome: Sendable {
        case pasted
        /// Champ sécurisé (mot de passe) actif: rien n'a été collé.
        case blockedBySecureInput
    }

    /// Marqueur reconnu par les gestionnaires de presse-papiers: contenu passager, à ignorer.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    @discardableResult
    public static func paste(_ text: String, restoreClipboard: Bool = true) -> Outcome {
        guard !IsSecureEventInputEnabled() else { return .blockedBySecureInput }

        let pasteboard = NSPasteboard.general
        let saved = restoreClipboard ? snapshot(pasteboard) : []

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: transientType)
        let ours = pasteboard.changeCount

        postCommandV()

        if restoreClipboard {
            // L'app cible lit le presse-papiers de façon asynchrone: on attend avant de le remettre.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard pasteboard.changeCount == ours else { return }
                pasteboard.clearContents()
                if !saved.isEmpty { pasteboard.writeObjects(saved) }
            }
        }
        return .pasted
    }

    /// Met le texte dans le presse-papiers sans le coller.
    public static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
