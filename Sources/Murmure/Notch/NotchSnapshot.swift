import AppKit
import SwiftUI

/// Rend quelques images fixes de l'île dans des PNG (`--snapshot <dossier>`), pour juger
/// le dessin sans capture d'écran.
@MainActor
enum NotchSnapshot {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shots: [(String, IslandKind, CGFloat)] = [
            ("1-ecoute-faible", .listening(handsFree: false), 0.3),
            ("2-ecoute-forte", .listening(handsFree: false), 0.95),
            ("3-mains-libres", .listening(handsFree: true), 0.6),
            ("4-traitement", .processing, 0),
            ("5-colle", .done, 0),
            ("6-erreur", .failed, 0),
        ]
        save(MenuBarPreview(), as: "7-icone-barre", in: folder)
        for (name, kind, level) in shots {
            save(SnapshotScene(kind: kind, level: level), as: name, in: folder)
        }
    }

    private static func save(_ view: some View, as name: String, in folder: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

/// L'icône de la barre de menus, en thème clair et sombre.
private struct MenuBarPreview: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 14) {
                    Image(systemName: "wifi")
                    Image(nsImage: MurmureMark.menuBarImage)
                        .renderingMode(.template)
                    Image(systemName: "battery.75percent")
                    Text("Ven. 19:58").font(.system(size: 13))
                }
                .foregroundStyle(dark ? .white : .black)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(dark ? Color(white: 0.16) : Color(white: 0.9))
            }
        }
    }
}

private struct SnapshotScene: View {
    let kind: IslandKind
    let level: CGFloat
    private let geometry = NotchGeometry(width: 185, height: 32)

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.78, green: 0.70, blue: 0.58), Color(red: 0.50, green: 0.42, blue: 0.33)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.white.opacity(0.10)).frame(height: geometry.height)
            NotchIsland(kind: kind, geometry: geometry, level: level, staticTime: 2.9)
            // Le notch physique.
            NotchShape(topRadius: 6, bottomRadius: 10)
                .fill(.black)
                .frame(width: geometry.width, height: geometry.height)
        }
        .frame(width: 300, height: 110)
        .clipped()
    }
}
