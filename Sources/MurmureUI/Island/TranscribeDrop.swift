import IslandKit
import MurmureKit
import SwiftUI

/// Une zone de l'île qui reçoit un fichier audio. Dans canif, la
/// Tablette a la sienne, à côté de « Ranger ».
struct TranscribeZone: View {
    let isActive: Bool, width: CGFloat

    init(isActive: Bool, width: CGFloat) {
        self.isActive = isActive
        self.width = width
    }

    var body: some View {
        VStack(spacing: 7) {
            IslandSymbol("waveform", size: 19, color: isActive ? .white : IslandColor.button, weight: .medium)
            Text(tr("Transcrire", "Transcribe"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? .white : IslandColor.secondary)
        }
        .frame(width: width, height: 74)
        .background(isActive ? IslandColor.selected : Color(white: 0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Le dépôt d'un fichier audio sur l'île, pour Murmure.
@MainActor
package final class TranscribeDrop: IslandDropTarget {
    private let center: DictationCenter

    package init(center: DictationCenter) { self.center = center }

    package func islandPanel(forDropping files: [URL]) -> IslandPanel? {
        guard files.contains(where: DictationCenter.canTranscribe) else { return nil }
        return IslandPanel(id: "drop", height: { 132 }) { DropPanel() }
    }

    package func islandDrop(_ files: [URL], at position: CGFloat) -> Bool {
        guard let file = files.first(where: DictationCenter.canTranscribe) else { return false }
        center.island?.closePanels()
        return center.transcribeFile(file)
    }

    package func islandDropCancelled() {}

    private struct DropPanel: View {
        @Environment(\.islandGeometry) private var geometry
        var body: some View {
            TranscribeZone(isActive: true, width: geometry.panelWidth - 37)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 18)
        }
    }
}
