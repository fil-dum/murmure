import MurmureKit
import Observation
import SwiftUI

/// Géométrie du notch de l'écran cible. Sans notch: largeur et hauteur nulles.
struct NotchGeometry: Equatable {
    var width: CGFloat
    var height: CGFloat
    var hasNotch: Bool { width > 0 && height > 0 }
}

@MainActor
@Observable
final class NotchModel {
    /// Vrai pendant qu'un fichier audio est glissé au-dessus du notch.
    var dropHover = false
}

/// Ce que l'île affiche.
enum IslandKind: Equatable {
    case hidden
    case listening(handsFree: Bool)
    case processing
    case done
    case failed
    case message(String, symbol: String)
}

/// Le panneau du notch: suit l'état de la dictée.
struct NotchView: View {
    let dictation: DictationController
    let model: NotchModel
    let geometry: NotchGeometry

    @AppStorage(SettingsKey.notchScale) private var scale = 1.0
    @AppStorage(SettingsKey.notchWaveform) private var showWaveform = true
    @AppStorage(SettingsKey.showWithoutNotch) private var showWithoutNotch = true

    private var island: IslandKind {
        if model.dropHover { return .message(tr("Déposer pour transcrire", "Drop to transcribe"), symbol: "waveform.badge.plus") }
        if !geometry.hasNotch, !showWithoutNotch { return .hidden }
        switch dictation.phase {
        case .idle: return .hidden
        case .listening(let handsFree): return .listening(handsFree: handsFree)
        case .processing: return .processing
        case .done: return .done
        case .failed: return .failed
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NotchIsland(
                kind: island, geometry: geometry, scale: scale,
                level: CGFloat(dictation.level), showWaveform: showWaveform)
                .padding(.top, geometry.hasNotch ? 0 : 8)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Ouverture à ressort; fermeture sans rebond, pour que l'île rentre net dans le notch.
        .animation(
            island == .hidden ? .easeInOut(duration: 0.28) : .spring(response: 0.42, dampingFraction: 0.78),
            value: island)
    }
}

/// L'île: une forme noire qui prolonge le notch, un peu plus large que lui, avec le contenu
/// centré dessous (barres d'onde, anneau de traitement, crochet ou triangle d'erreur).
struct NotchIsland: View {
    let kind: IslandKind
    let geometry: NotchGeometry
    var scale: CGFloat = 1
    var level: CGFloat = 0
    var showWaveform = true
    /// Instant figé pour les aperçus hors écran; nil = animation en direct.
    var staticTime: Double?

    /// Dernier contenu affiché: il reste en place pendant que l'île rentre dans le notch,
    /// au lieu de s'effacer en fondu.
    @State private var lastKind = IslandKind.hidden

    private var isActive: Bool { kind != .hidden }
    private var shownKind: IslandKind { isActive ? kind : lastKind }
    private var contentHeight: CGFloat { 30 * scale }

    private var size: CGSize {
        guard isActive else {
            // Fermée, l'île a une hauteur nulle: elle remonte entièrement sous le notch.
            return geometry.hasNotch
                ? CGSize(width: geometry.width, height: 0)
                : CGSize(width: 120, height: 36)
        }
        let extraWidth: CGFloat = switch kind {
        case .message: 170
        default: 56 * scale
        }
        if geometry.hasNotch {
            return CGSize(width: geometry.width + extraWidth, height: geometry.height + contentHeight + 8)
        }
        return CGSize(width: 150 * scale + extraWidth, height: contentHeight + 8)
    }

    private var shape: AnyShape {
        geometry.hasNotch
            ? AnyShape(NotchShape(topRadius: isActive ? 8 : 6, bottomRadius: isActive ? 18 : 10))
            : AnyShape(Capsule())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            shape.fill(.black)
            content
                .frame(height: contentHeight)
                .padding(.bottom, geometry.hasNotch ? 6 : 0)
        }
        .frame(width: size.width, height: size.height)
        // Le contenu suit le bas de l'île et se fait couper par elle: pas de fondu.
        .clipShape(shape)
        // Sans notch, la pastille n'a nulle part où rentrer: elle s'efface.
        .opacity(geometry.hasNotch || isActive ? 1 : 0)
        .scaleEffect(geometry.hasNotch || isActive ? 1 : 0.6, anchor: .top)
        .task(id: kind) {
            if isActive {
                lastKind = kind
            } else {
                // Une fois l'île rentrée, on vide le contenu pour la prochaine ouverture.
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { lastKind = .hidden }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch shownKind {
        case .hidden:
            Color.clear
        case .listening(let handsFree):
            HStack(spacing: 8) {
                if handsFree {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10 * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .transition(.scale.combined(with: .opacity))
                }
                if showWaveform {
                    Waveform(level: level, scale: scale, staticTime: staticTime)
                } else {
                    Circle()
                        .fill(.white)
                        .frame(width: 8 * scale, height: 8 * scale)
                        .scaleEffect(0.8 + 0.6 * level)
                        .animation(.easeOut(duration: 0.12), value: level)
                }
            }
            .transition(.opacity)
        case .processing:
            ProcessingIndicator(scale: scale, staticTime: staticTime)
                .transition(.opacity)
        case .done:
            CheckMark(animated: staticTime == nil)
                .scaleEffect(scale)
                .transition(.opacity)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14 * scale, weight: .semibold))
                .foregroundStyle(.white)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
        case .message(let message, let symbol):
            Label(message, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .transition(.opacity)
        }
    }
}

/// Barres d'onde sonore blanches: suivent le niveau du micro.
struct Waveform: View {
    let level: CGFloat
    var scale: CGFloat = 1
    var staticTime: Double?

    private let barCount = 9
    private var barWidth: CGFloat { 3 * scale }
    private var spacing: CGFloat { 3 * scale }
    private var minHeight: CGFloat { 3 * scale }
    private var maxHeight: CGFloat { 22 * scale }

    var body: some View {
        TimelineView(.animation(paused: staticTime != nil)) { timeline in
            let time = staticTime ?? timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: spacing) {
                ForEach(0..<barCount, id: \.self) { index in
                    Capsule()
                        .fill(.white)
                        .frame(width: barWidth, height: height(index, time))
                }
            }
            .frame(height: maxHeight)
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }

    /// Enveloppe en cloche (le centre bouge plus) + ondulation propre à chaque barre.
    private func height(_ index: Int, _ time: TimeInterval) -> CGFloat {
        let position = Double(index)
        let center = Double(barCount - 1) / 2
        let bell = 1 - abs(position - center) / (center + 1.5)
        let wobble = 0.6 + 0.4 * sin(time * (7 + position * 0.9) + position * 1.7)
        return minHeight + (maxHeight - minHeight) * level * bell * wobble
    }
}

/// Pendant le traitement: les barres au repos. Une dictée se colle en une fraction de
/// seconde, donc rien d'autre à montrer. L'anneau n'apparaît que si l'attente dépasse une
/// seconde (fichier audio long, premier chargement du modèle).
struct ProcessingIndicator: View {
    var scale: CGFloat = 1
    var staticTime: Double?
    @State private var isSlow = false

    var body: some View {
        ZStack {
            Waveform(level: 0, scale: scale, staticTime: staticTime)
                .opacity(isSlow ? 0 : 1)
            if isSlow {
                DotSpinner(staticTime: staticTime)
                    .scaleEffect(scale)
                    .transition(.opacity)
            }
        }
        .task {
            guard staticTime == nil else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) { isSlow = true }
        }
    }
}

/// Anneau de points qui tourne, pour les attentes longues.
struct DotSpinner: View {
    var staticTime: Double?

    var body: some View {
        TimelineView(.animation(paused: staticTime != nil)) { timeline in
            let time = staticTime ?? timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let count = 6
                let radius = min(size.width, size.height) / 2 - 2.4
                for index in 0..<count {
                    let angle = Double(index) / Double(count) * 2 * .pi + time * 2.2
                    let pulse = 0.5 + 0.5 * sin(time * 5 - Double(index) * 1.05)
                    let diameter = 2.3 + 1.4 * pulse
                    let center = CGPoint(
                        x: size.width / 2 + cos(angle) * radius,
                        y: size.height / 2 + sin(angle) * radius)
                    let dot = CGRect(
                        x: center.x - diameter / 2, y: center.y - diameter / 2,
                        width: diameter, height: diameter)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.4 + 0.6 * pulse)))
                }
            }
        }
        .frame(width: 18, height: 18)
    }
}

/// Le crochet de fin: le trait se dessine à l'apparition.
struct CheckMark: View {
    var animated = true
    @State private var drawn = false

    var body: some View {
        CheckShape()
            .trim(from: 0, to: drawn || !animated ? 1 : 0)
            .stroke(.white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .frame(width: 15, height: 12)
            .onAppear {
                withAnimation(.easeOut(duration: 0.3).delay(0.1)) { drawn = true }
            }
    }
}

struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
