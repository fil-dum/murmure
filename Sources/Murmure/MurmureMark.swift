import AppKit
import MurmureKit
import SwiftUI

/// Le « m » de Murmure, sans son fond: deux arches, la seconde plus basse.
/// Géométrie reprise de design/logo/1-m-onde.svg.
struct MurmureMark: Shape {
    func path(in rect: CGRect) -> Path {
        // Boîte du tracé dans le SVG: x 292 à 732, y 340 à 655 (pattes raccourcies le 2026-12-11).
        let scale = min(rect.width / 440, rect.height / 315)
        let origin = CGPoint(
            x: rect.midX - 220 * scale - 292 * scale,
            y: rect.midY - 157.5 * scale - 340 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        var path = Path()
        path.move(to: point(292, 655))
        path.addLine(to: point(292, 450))
        path.addArc(
            center: point(402, 450), radius: 110 * scale,
            startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        path.addLine(to: point(512, 655))
        path.move(to: point(512, 520))
        path.addArc(
            center: point(622, 520), radius: 110 * scale,
            startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        path.addLine(to: point(732, 655))
        return path
    }

    /// Image modèle pour la barre de menus: macOS la teinte selon le thème.
    @MainActor static let menuBarImage: NSImage = {
        let lineWidth: CGFloat = 2.5
        let size = CGSize(width: 17, height: 12.9)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let inset = rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            context.addPath(MurmureMark().path(in: inset).cgPath)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }()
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

/// Avertissement affiché tant que la touche Globe déclenche autre chose que Murmure.
struct GlobeKeyWarning: View {
    @State private var isFree = GlobeKey.isFree

    var body: some View {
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
