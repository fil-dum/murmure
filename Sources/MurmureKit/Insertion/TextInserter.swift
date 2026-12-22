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

    private static let loan = ClipboardLoan(pasteboard: .general)

    @discardableResult
    public static func paste(_ text: String, restoreClipboard: Bool = true) -> Outcome {
        guard !IsSecureEventInputEnabled() else { return .blockedBySecureInput }

        if restoreClipboard { loan.lend(text) } else { copy(text) }
        postCommandV()
        return .pasted
    }

    /// Met le texte dans le presse-papiers sans le coller.
    public static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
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
