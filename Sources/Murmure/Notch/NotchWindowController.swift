import AppKit
import MurmureKit
import SwiftUI

/// Panneau transparent posé sur le notch, au-dessus de la barre de menus.
/// Il ne prend jamais le focus et laisse passer la souris. Un second panneau, de la
/// taille du notch, reçoit les fichiers audio qu'on y glisse.
@MainActor
final class NotchWindowController {
    private let panel: NSPanel
    private let dropPanel: NSPanel
    private let dropView = DropView()
    private let model = NotchModel()
    private unowned let state: AppState
    private var observer: NSObjectProtocol?
    private var notchRect: CGRect = .zero

    /// Zone du panneau: assez grande pour l'île ouverte et son rebond d'animation.
    private let panelSize = CGSize(width: 560, height: 150)

    init(state: AppState) {
        self.state = state
        panel = Self.makePanel(levelOffset: 3)
        panel.ignoresMouseEvents = true

        dropPanel = Self.makePanel(levelOffset: 4)
        dropPanel.ignoresMouseEvents = false
        dropView.wantsLayer = true
        // Presque invisible, mais assez opaque pour recevoir le glisser-déposer.
        dropView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        dropPanel.contentView = dropView

        dropView.onHover = { [weak self] hovering in self?.setHover(hovering) }
        dropView.onDrop = { [weak self] url in self?.state.transcribeFile(url) }

        layout()
        panel.orderFrontRegardless()

        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
    }

    private static func makePanel(levelOffset: Int) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + levelOffset)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// L'écran à notch s'il y en a un, sinon l'écran principal.
    private var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func layout() {
        guard let screen = targetScreen else { return }
        let geometry = Self.geometry(of: screen)
        let frame = CGRect(
            x: screen.frame.midX - panelSize.width / 2,
            y: screen.frame.maxY - panelSize.height,
            width: panelSize.width,
            height: panelSize.height)
        panel.setFrame(frame, display: true)
        panel.contentView = NSHostingView(
            rootView: NotchView(dictation: state.dictation, model: model, geometry: geometry))

        if geometry.hasNotch {
            notchRect = CGRect(
                x: screen.frame.midX - geometry.width / 2,
                y: screen.frame.maxY - geometry.height,
                width: geometry.width,
                height: geometry.height)
            dropPanel.setFrame(notchRect, display: true)
            dropPanel.orderFrontRegardless()
        } else {
            dropPanel.orderOut(nil)
        }
    }

    /// Pendant le survol, la zone de dépôt s'agrandit pour couvrir l'île ouverte.
    private func setHover(_ hovering: Bool) {
        model.dropHover = hovering
        let frame = hovering ? notchRect.insetBy(dx: -90, dy: 0).offsetBy(dx: 0, dy: -44).union(notchRect) : notchRect
        dropPanel.setFrame(frame, display: true)
    }

    static func geometry(of screen: NSScreen) -> NotchGeometry {
        let height = screen.safeAreaInsets.top
        guard height > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea
        else { return NotchGeometry(width: 0, height: 0) }
        let width = screen.frame.width - left.width - right.width
        return NotchGeometry(width: width, height: height)
    }
}

/// Reçoit les fichiers audio glissés sur le notch.
final class DropView: NSView {
    var onHover: ((Bool) -> Void)?
    var onDrop: ((URL) -> Void)?

    private static let audioExtensions: Set<String> = ["wav", "m4a", "mp3", "aiff", "aif", "caf", "flac", "mp4", "mov"]

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) non utilisé")
    }

    private func audioURL(_ sender: NSDraggingInfo) -> URL? {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        return urls?.first { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard audioURL(sender) != nil else { return [] }
        onHover?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        audioURL(sender) != nil ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onHover?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onHover?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = audioURL(sender) else { return false }
        onHover?(false)
        onDrop?(url)
        return true
    }
}
