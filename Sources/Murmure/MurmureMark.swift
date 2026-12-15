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
