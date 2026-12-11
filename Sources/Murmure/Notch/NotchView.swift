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
private enum Island: Equatable {
    case hidden
    case listening(handsFree: Bool)
    case processing
    case done
    case message(String, symbol: String)
}

/// Le contenu qui descend du notch pendant une dictée.
struct NotchView: View {
    let dictation: DictationController
    let model: NotchModel
    let geometry: NotchGeometry

    @AppStorage(SettingsKey.notchScale) private var scale = 1.0
    @AppStorage(SettingsKey.notchWaveform) private var showWaveform = true
    @AppStorage(SettingsKey.showWithoutNotch) private var showWithoutNotch = true

    private var island: Island {
        if model.dropHover { return .message("Déposer pour transcrire", symbol: "waveform.badge.plus") }
        if !geometry.hasNotch, !showWithoutNotch { return .hidden }
        switch dictation.phase {
        case .idle: return .hidden
        case .listening(let handsFree): return .listening(handsFree: handsFree)
        case .processing: return .processing
        case .done: return .done
        case .failed(let message): return .message(message, symbol: "exclamationmark.triangle.fill")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            islandView
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: island)
    }

    private var islandView: some View {
        ZStack(alignment: .bottom) {
            shape.fill(.black)
            content
                .frame(height: contentHeight)
                .padding(.bottom, geometry.hasNotch ? 6 : 0)
                .opacity(isActive ? 1 : 0)
                .blur(radius: isActive ? 0 : 6)
        }
        .frame(width: size.width, height: size.height)
        .opacity(geometry.hasNotch || isActive ? 1 : 0)
        .scaleEffect(geometry.hasNotch || isActive ? 1 : 0.6, anchor: .top)
        .padding(.top, geometry.hasNotch ? 0 : 8)
    }

    private var shape: AnyShape {
        geometry.hasNotch
            ? AnyShape(NotchShape(topRadius: isActive ? 8 : 6, bottomRadius: isActive ? 18 : 10))
            : AnyShape(Capsule())
    }

    // MARK: - Tailles

    private var isActive: Bool { island != .hidden }
    private var contentHeight: CGFloat { 30 * scale }

    private var size: CGSize {
        guard isActive else {
            return geometry.hasNotch
                ? CGSize(width: geometry.width, height: geometry.height)
                : CGSize(width: 120, height: 36)
        }
        let extraWidth: CGFloat = switch island {
        case .message: 170
        default: 56 * scale
        }
        if geometry.hasNotch {
            return CGSize(width: geometry.width + extraWidth, height: geometry.height + contentHeight + 8)
        }
        return CGSize(width: 150 * scale + extraWidth, height: contentHeight + 8)
    }

    // MARK: - Contenu

    @ViewBuilder private var content: some View {
        switch island {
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
                    Waveform(level: CGFloat(dictation.level), mode: .listening, scale: scale)
                } else {
                    Circle()
                        .fill(.white)
                        .frame(width: 8 * scale, height: 8 * scale)
                        .scaleEffect(0.8 + 0.6 * CGFloat(dictation.level))
                        .animation(.easeOut(duration: 0.12), value: dictation.level)
                }
            }
            .transition(.opacity)
        case .processing:
            Waveform(level: 0, mode: .processing, scale: scale)
                .transition(.opacity)
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 14 * scale, weight: .bold))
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

/// Barres d'onde sonore: suivent le niveau du micro à l'écoute, ondulent pendant le traitement.
struct Waveform: View {
    enum Mode { case listening, processing }

    let level: CGFloat
    let mode: Mode
    var scale: CGFloat = 1

    private let barCount = 9
    private var barWidth: CGFloat { 3 * scale }
    private var spacing: CGFloat { 3 * scale }
    private var minHeight: CGFloat { 3 * scale }
    private var maxHeight: CGFloat { 22 * scale }

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: spacing) {
                ForEach(0..<barCount, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(mode == .processing ? 0.55 : 1))
                        .frame(width: barWidth, height: height(index, time))
                }
            }
            .frame(height: maxHeight)
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }

    private func height(_ index: Int, _ time: TimeInterval) -> CGFloat {
        let position = Double(index)
        switch mode {
        case .listening:
            // Enveloppe en cloche (le centre bouge plus) + ondulation propre à chaque barre.
            let center = Double(barCount - 1) / 2
            let bell = 1 - abs(position - center) / (center + 1.5)
            let wobble = 0.6 + 0.4 * sin(time * (7 + position * 0.9) + position * 1.7)
            return minHeight + (maxHeight - minHeight) * level * bell * wobble
        case .processing:
            let wave = 0.5 + 0.5 * sin(time * 6 - position * 0.7)
            return minHeight + 9 * scale * wave
        }
    }
}
