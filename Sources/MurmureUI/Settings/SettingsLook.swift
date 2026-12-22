import AppKit
import SwiftUI

/// L'allure commune des fenêtres de réglages de murmure et de canif.

/// L'icône d'une page, sans couleur ni fond: la même dans la barre latérale et le titre.
public struct PageIcon: View {
    private let symbol: String
    private let image: NSImage?
    private let size: CGFloat

    @Environment(\.backgroundProminence) private var prominence
    /// Une couleur fixe: un style prendrait la couleur d'accent dans la barre latérale.
    private var ink: Color { prominence == .increased ? .white : .primary }

    /// `image` remplace le symbole.
    public init(symbol: String, image: NSImage? = nil, size: CGFloat = 20) {
        self.symbol = symbol
        self.image = image
        self.size = size
    }

    public var body: some View {
        Group {
            if let image {
                Image(nsImage: image).renderingMode(.template).resizable().frame(width: size * 0.85, height: size * 0.85)
            } else {
                Image(systemName: symbol).symbolVariant(.fill).font(.system(size: size * 0.7, weight: .medium))
            }
        }
        .foregroundStyle(ink)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

public extension View {
    /// La barre latérale: toujours ouverte, à la même largeur dans les deux apps.
    func settingsSidebar() -> some View {
        toolbar(removing: .sidebarToggle).navigationSplitViewColumnWidth(216)
    }

    /// L'icône de la page, à gauche de son titre.
    func titleIcon(_ icon: some View) -> some View {
        toolbar {
            ToolbarItem(placement: .navigation) { icon }
                .sharedBackgroundVisibility(.hidden)
        }
    }
}

/// La fenêtre des réglages, gardée d'une ouverture à l'autre.
@MainActor
public final class SettingsWindow {
    private var window: NSWindow?

    public init() {}

    public var isCreated: Bool { window != nil }

    /// `title`: le titre avant que la page donne le sien. `content` ne sert qu'à la première ouverture.
    public func show(title: String, content: () -> some View) {
        if window == nil {
            let hosting = NSHostingController(rootView: content())
            hosting.sceneBridgingOptions = [.title, .toolbars]  // le titre et l'icône suivent la page
            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.title = title
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 760, height: 650))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
