import AppKit
import MurmureKit
import Observation
import SwiftUI

/// Une ligne de la palette: une commande rapide ou une dictée de l'historique.
enum PaletteRow: Identifiable {
    case command(PaletteCommand)
    case history(HistoryItem)

    var id: String {
        switch self {
        case .command(let command): "c-\(command.id)"
        case .history(let item): "h-\(item.id.uuidString)"
        }
    }
}

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let action: @MainActor () -> Void
}

@MainActor
@Observable
final class PaletteModel {
    var query = "" {
        didSet { selection = 0 }
    }
    var selection = 0
    /// Dictée en cours de correction (« Corriger… »): la palette montre le formulaire.
    var correcting: HistoryItem?
    var heard = ""
    var written = ""
    /// Message passager du bas de la palette.
    var notice: String?
    @ObservationIgnored unowned let state: AppState
    @ObservationIgnored var openSettings: (() -> Void)?

    init(state: AppState) {
        self.state = state
    }

    var rows: [PaletteRow] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let commands = commands.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        let history = state.history.search(query).prefix(query.isEmpty ? 6 : 30)
        // Sans recherche: les dictées récentes d'abord. Avec: les commandes qui correspondent d'abord.
        return query.isEmpty
            ? history.map(PaletteRow.history) + commands.map(PaletteRow.command)
            : commands.map(PaletteRow.command) + history.map(PaletteRow.history)
    }

    var selectedHistory: HistoryItem? {
        let rows = rows
        guard rows.indices.contains(selection), case .history(let item) = rows[selection] else { return nil }
        return item
    }

    func startCorrection(_ item: HistoryItem) {
        heard = ""
        written = ""
        notice = nil
        correcting = item
    }

    func cancelCorrection() {
        correcting = nil
    }

    func saveCorrection() {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !written.isEmpty else { return }
        state.addCorrection(heard: heard, written: written)
        correcting = nil
        let message = tr("Ajouté au dictionnaire: \(heard) → \(written)", "Added to dictionary: \(heard) → \(written)")
        notice = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.notice == message { self?.notice = nil }
        }
    }

    private var commands: [PaletteCommand] {
        var list: [PaletteCommand] = []
        if state.lastAudio != nil {
            list.append(PaletteCommand(id: "retry", title: tr("Réessayer la dernière dictée", "Retry Last Dictation"), symbol: "arrow.clockwise") { [weak self] in
                self?.state.retryLast()
            })
        }
        list += [
            PaletteCommand(id: "settings", title: tr("Ouvrir les réglages", "Open Settings"), symbol: "gearshape") { [weak self] in
                self?.openSettings?()
            },
            PaletteCommand(
                id: "pause", title: state.isPaused ? tr("Reprendre murmure", "Resume murmure") : tr("Mettre murmure en pause", "Pause murmure"),
                symbol: state.isPaused ? "play" : "pause"
            ) { [weak self] in
                self?.state.isPaused.toggle()
            },
        ]
        let current = state.microphoneUID
        if current != nil {
            list.append(PaletteCommand(id: "mic-default", title: tr("Micro: entrée par défaut du système", "Microphone: system default input"), symbol: "mic") { [weak self] in
                self?.state.microphoneUID = nil
            })
        }
        for device in AudioDevices.inputs() where device.uid != current {
            list.append(PaletteCommand(id: "mic-\(device.uid)", title: tr("Micro: \(device.name)", "Microphone: \(device.name)"), symbol: "mic") { [weak self] in
                self?.state.microphoneUID = device.uid
            })
        }
        return list
    }

    func move(_ delta: Int) {
        let count = rows.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }
}

/// Palette flottante au look Spotlight: recherche dans l'historique et commandes rapides.
@MainActor
final class PaletteWindowController: NSObject, NSWindowDelegate {
    private let panel: KeyPanel
    private let model: PaletteModel
    private var monitor: Any?

    init(state: AppState) {
        model = PaletteModel(state: state)
        panel = KeyPanel(
            contentRect: CGRect(x: 0, y: 0, width: 680, height: 460),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PaletteView(model: model, activate: { [weak self] row in
            self?.activate(row, pasteInstead: true)
        }))
        model.openSettings = { [weak self] in
            self?.hide()
            NSApp.activate(ignoringOtherApps: true)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        model.query = ""
        model.selection = 0
        model.correcting = nil
        model.notice = nil
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(CGPoint(
                x: frame.midX - panel.frame.width / 2,
                y: frame.maxY - panel.frame.height - frame.height * 0.16))
        }
        panel.makeKeyAndOrderFront(nil)
        installMonitor()
    }

    func hide() {
        panel.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    /// Flèches, Retour et Échap, interceptés avant le champ de recherche.
    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            if self.model.correcting != nil {
                // Formulaire de correction: Retour enregistre, Échap revient à la liste.
                switch event.keyCode {
                case 53: self.model.cancelCorrection()
                case 36, 76: self.model.saveCorrection()
                default: return event
                }
                return nil
            }
            if event.keyCode == 14, event.modifierFlags.contains(.command) {
                // Commande+E: corriger la dictée choisie.
                if let item = self.model.selectedHistory { self.model.startCorrection(item) }
                return nil
            }
            switch event.keyCode {
            case 53:
                self.hide()
            case 125:
                self.model.move(1)
            case 126:
                self.model.move(-1)
            case 36, 76:
                let rows = self.model.rows
                guard rows.indices.contains(self.model.selection) else { return nil }
                // Retour: coller dans l'app active. Commande+Retour: copier seulement.
                self.activate(rows[self.model.selection], pasteInstead: !event.modifierFlags.contains(.command))
            default:
                return event
            }
            return nil
        }
    }

    private func activate(_ row: PaletteRow, pasteInstead: Bool) {
        switch row {
        case .command(let command):
            hide()
            command.action()
        case .history(let item):
            hide()
            if pasteInstead {
                // La palette n'active pas Murmure: l'app d'avant a gardé le focus.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    TextInserter.paste(item.text)
                }
            } else {
                TextInserter.copy(item.text)
            }
        }
    }
}

/// Panneau sans bordure qui accepte quand même le clavier.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
