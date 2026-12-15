import AppKit
import MurmureKit
import SwiftUI

/// Avertissement affiché tant que la touche Globe déclenche autre chose que la dictée.
package struct GlobeKeyWarning: View {
    package init() {}

    @State private var isFree = GlobeKey.isFree

    package var body: some View {
        Group {
            if !isFree {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("La touche Globe ouvre encore autre chose", "The Globe key still opens something else"))
                        Text(tr("Dans Réglages Système > Clavier, mets « Appuyer sur la touche Globe pour » à « Ne rien faire ». Sinon, deux tapes sur Fn ouvrent le sélecteur d'emojis et le texte ne se colle pas.", "In System Settings > Keyboard, set “Press Globe key to” to “Do Nothing”. Otherwise, double-tapping Fn opens the emoji picker and the text is not pasted."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button(tr("Ouvrir Clavier", "Open Keyboard Settings")) { GlobeKey.openKeyboardSettings() }
                        .fixedSize()
                }
            }
        }
        .onAppear { isFree = GlobeKey.isFree }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isFree = GlobeKey.isFree
        }
    }
}


/// Réglage macOS « Appuyer sur la touche Globe pour ». Tant qu'il n'est pas à « Ne rien
/// faire », une tape rapide sur Fn ouvre le sélecteur d'emojis (ou change de clavier), ce
/// qui vole le focus du champ de texte et fait rater le collage.
enum GlobeKey {
    /// Vrai si macOS ne fait rien sur une tape de la touche Globe.
    static var isFree: Bool {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesAppSynchronize(domain)
        let value = CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, domain) as? Int
        return value == 0
    }

    static func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
