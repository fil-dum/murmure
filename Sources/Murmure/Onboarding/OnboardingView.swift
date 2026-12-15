import AppKit
import MurmureKit
import MurmureUI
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
        window.title = tr("Bienvenue dans murmure", "Welcome to murmure")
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
                    Button(tr("Retour", "Back")) { step -= 1 }
                }
                Button(step == 3 ? tr("Terminer", "Done") : tr("Continuer", "Continue")) {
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
        .onAppear { state.center.permissions.startPolling() }
        .onDisappear { state.center.permissions.stopPolling() }
    }

    private var canContinue: Bool {
        switch step {
        case 1: state.center.permissions.allGranted
        case 2: state.center.engineStatus == .ready
        default: true
        }
    }

    // MARK: - Écrans

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 52, weight: .medium))
            Text("murmure")
                .font(.largeTitle.bold())
            Text(tr("Tiens une touche, parle, relâche: ton texte apparaît là où est ton curseur.", "Hold a key, speak, release: your text appears where your cursor is."))
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                Label(tr("Tout roule sur ce Mac. Rien ne sort de l'ordinateur.", "Everything runs on this Mac. Nothing leaves the computer."), systemImage: "lock")
                Label(tr("Aucune limite d'usage.", "No usage limits."), systemImage: "infinity")
                Label(tr("Aucune icône dans le Dock: murmure vit dans le notch.", "No Dock icon: murmure lives in the notch."), systemImage: "macbook")
            }
            .padding(.top, 10)
            Spacer()
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Deux permissions", "Two Permissions"))
                .font(.title.bold())
            Text(tr("macOS demande ton accord pour chacune. Tu peux les retirer en tout temps dans Réglages Système.", "macOS asks for your approval for each one. You can revoke them anytime in System Settings."))
                .foregroundStyle(.secondary)
            ForEach(PermissionKind.allCases) { kind in
                GroupBox {
                    PermissionRow(kind: kind, status: state.center.permissions.status(kind)) {
                        state.center.permissions.request(kind)
                    }
                    .padding(6)
                }
            }
            Spacer()
        }
    }

    private var model: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Le modèle de transcription", "The Transcription Model"))
                .font(.title.bold())
            Text(tr("murmure télécharge une fois le modèle (\(state.center.engine.title)), puis fonctionne hors ligne.", "murmure downloads the model once (\(state.center.engine.title)), then works offline."))
                .foregroundStyle(.secondary)
            GroupBox {
                HStack {
                    switch state.center.engineStatus {
                    case .loading:
                        ProgressView().controlSize(.small)
                        Text(tr("Téléchargement et chargement en cours…", "Downloading and loading…"))
                    case .ready:
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(tr("Modèle prêt", "Model ready"))
                    case .failed(let message):
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(message)
                    }
                    Spacer()
                }
                .padding(6)
            }
            if let reason = LLMCleaner.unavailableReason {
                Label(tr("\(reason) Le nettoyage par IA restera désactivé; la dictée fonctionne quand même.", "\(reason) AI cleanup will stay off; dictation still works."), systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Essaie", "Try It"))
                .font(.title.bold())
            let keys = state.center.triggers.map(\.title).joined(separator: tr(" ou ", " or "))
            Text(LocalizedStringKey(tr(
                "Clique dans la zone, tiens **\(keys)**, dis une phrase, puis relâche.",
                "Click in the box, hold **\(keys)**, say a sentence, then release.")))
                .foregroundStyle(.secondary)
            TextEditor(text: $trial)
                .font(.title3)
                .focused($trialFocused)
                .frame(height: 120)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Label(tr("Deux tapes rapides: mode mains libres.", "Double-tap: hands-free mode."), systemImage: "lock")
                Label(tr("Échap: annuler la dictée.", "Esc: cancel dictation."), systemImage: "escape")
                if let combo = state.center.paletteCombo {
                    Label(tr("\(combo.display): historique et commandes.", "\(combo.display): history and commands."), systemImage: "magnifyingglass")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Spacer()
        }
        .onAppear { trialFocused = true }
    }
}
