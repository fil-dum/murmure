import AppKit
import MurmureKit
import SwiftUI

@MainActor
final class OnboardingWindowController {
    private let window: NSWindow

    init(state: AppState) {
        window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 520, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = "Bienvenue dans Murmure"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: OnboardingView().environment(state))
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }
}

/// Assistant de premier lancement: bienvenue, permissions, modèle, dictée d'essai.
struct OnboardingView: View {
    @Environment(AppState.self) private var state
    @State private var step = 0
    @State private var trial = ""
    @FocusState private var trialFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case 0: welcome
                case 1: permissions
                case 2: model
                default: tryIt
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 36)
            .padding(.top, 44)

            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(index == step ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
                            .frame(width: 6, height: 6)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Retour") { step -= 1 }
                }
                Button(step == 3 ? "Terminer" : "Continuer") {
                    if step == 3 {
                        state.finishOnboarding()
                    } else {
                        step += 1
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canContinue)
            }
            .padding(16)
        }
        .frame(width: 520, height: 480)
        .onAppear { state.permissions.startPolling() }
        .onDisappear { state.permissions.stopPolling() }
    }

    private var canContinue: Bool {
        switch step {
        case 1: state.permissions.allGranted
        case 2: state.engineStatus == .ready
        default: true
        }
    }

    // MARK: - Écrans

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 52, weight: .medium))
            Text("Murmure")
                .font(.largeTitle.bold())
            Text("Tiens une touche, parle, relâche: ton texte apparaît là où est ton curseur.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                Label("Tout roule sur ce Mac. Rien ne sort de l'ordinateur.", systemImage: "lock")
                Label("Aucune limite d'usage.", systemImage: "infinity")
                Label("Aucune icône dans le Dock: Murmure vit dans le notch.", systemImage: "macbook")
            }
            .padding(.top, 10)
            Spacer()
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Deux permissions")
                .font(.title.bold())
            Text("macOS demande ton accord pour chacune. Tu peux les retirer en tout temps dans Réglages Système.")
                .foregroundStyle(.secondary)
            ForEach(PermissionKind.allCases) { kind in
                GroupBox {
                    PermissionRow(kind: kind, status: state.permissions.status(kind)) {
                        state.permissions.request(kind)
                    }
                    .padding(6)
                }
            }
            Spacer()
        }
    }

    private var model: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Le modèle de transcription")
                .font(.title.bold())
            Text("Murmure télécharge une fois le modèle (\(state.engine.title)), puis fonctionne hors ligne.")
                .foregroundStyle(.secondary)
            GroupBox {
                HStack {
                    switch state.engineStatus {
                    case .loading:
                        ProgressView().controlSize(.small)
                        Text("Téléchargement et chargement en cours…")
                    case .ready:
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("Modèle prêt")
                    case .failed(let message):
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(message)
                    }
                    Spacer()
                }
                .padding(6)
            }
            if let reason = LLMCleaner.unavailableReason {
                Label("\(reason) Le nettoyage par IA restera désactivé; la dictée fonctionne quand même.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Essaie")
                .font(.title.bold())
            Text("Clique dans la zone, tiens **\(state.triggers.map(\.title).joined(separator: " ou "))**, dis une phrase, puis relâche.")
                .foregroundStyle(.secondary)
            TextEditor(text: $trial)
                .font(.title3)
                .focused($trialFocused)
                .frame(height: 120)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Label("Deux tapes rapides: mode mains libres.", systemImage: "lock")
                Label("Échap: annuler la dictée.", systemImage: "escape")
                if let combo = state.paletteCombo {
                    Label("\(combo.display): historique et commandes.", systemImage: "magnifyingglass")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Spacer()
        }
        .onAppear { trialFocused = true }
    }
}
