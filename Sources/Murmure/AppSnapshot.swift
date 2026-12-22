import AppKit
import IslandKit
import MurmureUI
import SwiftUI

/// Rend l'île, la palette, l'icône et les réglages dans des PNG (`--snapshot <dossier>`), pour juger
/// le dessin sans capture d'écran.
@MainActor
enum AppSnapshot {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let center = DictationSamples.center(appName: "murmure")
        for (suffix, geometry) in [("", IslandGeometry.notch), ("-p", .pill)] {
            for sample in DictationSamples.closed {
                let model = IslandModel()
                model.hidesAtRest = true
                model.set(sample.activity)
                save(
                    IslandView(model: model, screen: IslandScreen(geometry: geometry, model: model)),
                    as: sample.name + suffix, size: NSSize(width: 460, height: 74), in: folder)
            }
            let model = IslandModel(), screen = IslandScreen(geometry: geometry, model: model)
            screen.open(center.panel)
            save(IslandView(model: model, screen: screen), as: "p-dictee" + suffix, size: NSSize(width: 460, height: 221), in: folder)
        }
        save(DictationSamples.palette(center), as: "palette", size: NSSize(width: 756, height: 556), in: folder)
        save(MenuBarPreview(), as: "icone-barre", size: NSSize(width: 420, height: 32), in: folder)
        let pages: [(String, SettingsView.Page)] =
            [("general", .general)] + DictationTab.allCases.map { ($0.rawValue, .dictation($0)) } + [("avance", .advanced), ("apropos", .about)]
        for (name, page) in pages {
            save(
                SettingsView(selection: page).environment(AppState.shared), as: "r-" + name,
                size: NSSize(width: 760, height: 650), in: folder)
        }
    }

    /// Dans une fenêtre hors écran: ImageRenderer ne dessine pas les vues AppKit.
    private static func save(_ view: some View, as name: String, size: NSSize, in folder: URL) {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(white: 0.62)))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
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
