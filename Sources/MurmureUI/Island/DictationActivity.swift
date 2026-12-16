import IslandKit
import MurmureKit
import SwiftUI

extension DictationCenter {
    static let activityID = "dictation"

    /// Ce que l'île montre de la dictée; nil au repos.
    var activity: IslandActivity? {
        let look: DictationLook
        switch dictation.phase {
        case .idle: return nil
        case .listening(let handsFree): look = .listening(handsFree ? .handsFree : translating ? .translated : .plain)
        case .processing: look = .processing(isFile: isTranscribingFile)
        case .done: look = wasCopied ? .copied : .done(translated: translating)
        case .failed(let message): look = wasCopied && !isTranscribingFile ? .copied : .failed(message)
        }
        return look.activity(
            level: { [weak self] in CGFloat(self?.dictation.level ?? 0) }, showsWaveform: showsWaveform,
            isTall: islandSize == .standard, panel: history.items.isEmpty ? nil : panel)
    }

    /// La dernière dictée et ce qu'on peut en faire.
    public var panel: IslandPanel {
        IslandPanel(id: "dictation") { [weak self] in
            if let self { LastDictationPanel(center: self) }
        }
    }
}

/// La taille de l'île pendant la dictée.
package enum DictationIslandSize: String, CaseIterable {
    /// De chaque côté de l'encoche.
    case compact
    /// Plus grande: une rangée sous l'encoche, ou une pilule plus haute.
    case standard
}

/// Un état de la dictée dans l'île (design approuvé par Félix le 2026-12-14).
enum DictationLook: Equatable {
    enum Voice { case plain, translated, handsFree }

    case listening(Voice)
    case processing(isFile: Bool)
    case done(translated: Bool)
    case copied
    case failed(String)

    @MainActor
    func activity(level: @escaping @MainActor () -> CGFloat, showsWaveform: Bool = true, isTall: Bool = false, panel: IslandPanel? = nil) -> IslandActivity {
        var activity: IslandActivity
        switch self {
        case .listening(let voice):
            // Toujours la même sorte de vue: sans ça, le micro disparaîtrait un instant au traitement.
            let symbol = switch voice { case .plain: "mic.fill"; case .translated: "translate"; case .handsFree: "lock.fill" }
            activity = IslandActivity(id: DictationCenter.activityID) {
                LookSymbol(symbol, size: voice == .handsFree ? 12 : 13)
            } trailing: {
                VoiceWave(level: level, showsBars: showsWaveform)
            }
        case .processing(let isFile):
            activity = IslandActivity(id: DictationCenter.activityID) {
                LookSymbol(isFile ? "waveform" : "mic.fill", color: IslandColor.secondary)
            } trailing: {
                WaitingDots()
            }
        case .done(let translated):
            activity = IslandActivity(id: DictationCenter.activityID) {
                LookSymbol(translated ? "translate" : "mic.fill")
            } trailing: {
                CheckMark()
            }
        case .copied:
            activity = Self.label(tr("Copié", "Copied"), "doc.on.clipboard", .white)
        case .failed(let message):
            activity = Self.label(message, "exclamationmark.triangle.fill", IslandColor.lowPower)
        }
        let keys = keys
        activity.leadingKey = keys.leading
        activity.trailingKey = keys.trailing
        if isTall {
            let label = label
            activity.margins = { _ in (18, 18) }
            activity.tallWidth = { geometry in
                let text = label.map { Self.width($0, size: 14) } ?? 0
                // Sur la pilule, le texte s'arrête avant l'espace au repos, qui reste vierge.
                return geometry.isPill
                    ? max(206, geometry.rest.width + 2 * (text + 18 + 3))
                    : max(geometry.rest.width + 56, text + 2 * 18 + 16 + 24)
            }
        }
        activity.priority = 100
        activity.holdsNotices = true
        activity.panel = panel
        return activity
    }

    /// Ce qui distingue un contenu du suivant, de chaque côté: le micro reste en place de l'écoute
    /// au crochet, seul le côté droit change.
    private var keys: (leading: String, trailing: String) {
        switch self {
        case .listening(.plain): ("mic", "onde")
        case .listening(.translated): ("traduction", "onde")
        case .listening(.handsFree): ("cadenas", "onde")
        case .processing(let isFile): (isFile ? "fichier" : "mic", "points")
        case .done(let translated): (translated ? "traduction" : "mic", "crochet")
        case .copied: ("copié", "copié")
        case .failed(let message): (message, "échec")
        }
    }

    private var label: String? {
        switch self {
        case .copied: tr("Copié", "Copied")
        case .failed(let message): message
        default: nil
        }
    }

    private static func width(_ text: String, size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]).width)
    }

    /// Un mot à gauche, collé à l'espace au repos; un symbole à droite.
    @MainActor
    private static func label(_ text: String, _ symbol: String, _ color: Color) -> IslandActivity {
        IslandActivity(id: DictationCenter.activityID, wings: .tight(width(text, size: 12) + 19, 33)) {
            Text(text)
        } trailing: {
            LookSymbol(symbol, size: 12, color: color)
        }
    }
}

/// Un symbole de la dictée, plus gros dans la grande taille.
private struct LookSymbol: View {
    let name: String, size: CGFloat, color: Color
    @Environment(\.islandIsTall) private var isTall

    init(_ name: String, size: CGFloat = 13, color: Color = .white) {
        self.name = name
        self.size = size
        self.color = color
    }

    var body: some View { IslandSymbol(name, size: isTall ? size + 3 : size, color: color) }
}

/// L'onde de la voix: six barres blanches, le centre bouge plus que les bords.
struct VoiceWave: View {
    let level: @MainActor () -> CGFloat
    var showsBars = true
    private static let count = 6
    @Environment(\.islandIsTall) private var isTall

    var body: some View {
        // Seulement pendant l'écoute: l'animation s'arrête avec la dictée.
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate, level = min(1, max(0, level()))
            if showsBars {
                let scale: CGFloat = isTall ? 1.45 : 1
                HStack(spacing: 1.7 * scale) {
                    ForEach(0..<Self.count, id: \.self) { index in
                        Capsule().fill(.white).frame(width: 2 * scale, height: Self.height(index, time, level) * scale)
                    }
                }
                .frame(height: 17 * scale)
                .animation(.easeOut(duration: 0.1), value: level)
            } else {
                Circle().fill(.white).frame(width: 7, height: 7)
                    .scaleEffect(0.8 + 0.7 * level)
                    .animation(.easeOut(duration: 0.12), value: level)
                    .frame(width: 24, height: 17)
            }
        }
    }

    /// Enveloppe en cloche, et une ondulation propre à chaque barre.
    static func height(_ index: Int, _ time: Double, _ level: CGFloat) -> CGFloat {
        let position = Double(index), center = Double(count - 1) / 2
        let bell = 1 - abs(position - center) / (center + 1.5)
        let wobble = 0.6 + 0.4 * sin(time * (7 + position * 0.9) + position * 1.7)
        return 2 + 15 * level * bell * wobble
    }
}

/// Cinq points que traverse une lueur: le texte arrive.
struct WaitingDots: View {
    @Environment(\.islandIsTall) private var isTall

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let head = (context.date.timeIntervalSinceReferenceDate * 1.1).truncatingRemainder(dividingBy: 1) * 7 - 1
            let scale: CGFloat = isTall ? 1.4 : 1
            HStack(spacing: 1.8 * scale) {
                ForEach(0..<5, id: \.self) { index in
                    Circle().fill(.white.opacity(max(0.3, 1 - abs(Double(index) - head) * 0.4))).frame(width: 2.8 * scale, height: 2.8 * scale)
                }
            }
        }
        .frame(height: 17)
    }
}

/// Le crochet de fin: le trait se dessine à l'apparition.
struct CheckMark: View {
    @State private var drawn = false
    @Environment(\.islandIsTall) private var isTall

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 5.5))
            path.addLine(to: CGPoint(x: 4.3, y: 10))
            path.addLine(to: CGPoint(x: 12, y: 0))
        }
        .trim(from: 0, to: drawn ? 1 : 0.001)
        .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 12, height: 10)
        .scaleEffect(isTall ? 1.3 : 1, anchor: .trailing)
        .onAppear { withAnimation(.easeOut(duration: 0.28).delay(0.08)) { drawn = true } }
    }
}

// MARK: Panneau

struct LastDictationPanel: View {
    let center: DictationCenter
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        let width = geometry.panelWidth, last = center.history.items.first
        ZStack(alignment: .topLeading) {
            Color.clear
            Text(title(last)).font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandColor.secondary).islandAt(20, 15)
            if let last {
                Text(Self.time(last.date))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(IslandColor.secondary).islandAt(right: width - 20, 15)
                Text(last.text)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .frame(width: width - 40, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .alignmentGuide(.leading) { _ in -20 }
                    .alignmentGuide(.top) { _ in geometry.isPill ? -38 : -42 }
            }
            HStack(spacing: 0) {
                button("arrow.turn.down.left", tr("Recoller", "Paste")) { center.pasteLast() }
                button("doc.on.doc", tr("Copier", "Copy")) { if let text = center.lastText { TextInserter.copy(text) } }
                button("arrow.clockwise", tr("Réessayer", "Retry"), isEnabled: center.canRetry && last?.kind != "file") { center.retryLast() }
                button("pencil", tr("Corriger", "Fix")) { center.correctLast() }
                button("clock", tr("Historique", "History")) { center.showHistory() }
            }
            .frame(width: width)
            .alignmentGuide(.top) { _ in -114 }
        }
        .frame(width: width, height: 175, alignment: .topLeading)
    }

    private func title(_ item: HistoryItem?) -> String {
        switch item?.kind {
        case "translation": tr("Traduction", "Translation")
        case "file": item?.appName ?? tr("Fichier", "File")
        default: tr("Dictée", "Dictation")
        }
    }

    static func time(_ date: Date) -> String {
        guard UILanguage.isFrench else { return date.formatted(date: .omitted, time: .shortened) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%d\u{a0}h\u{a0}%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private func button(_ symbol: String, _ label: String, isEnabled: Bool = true, _ action: @escaping @MainActor () -> Void) -> some View {
        PanelAction(symbol: symbol, label: label) {
            // Le résultat se voit dans l'app ou dans la palette: le panneau s'efface.
            center.island?.closePanels()
            action()
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

private struct PanelAction: View {
    let symbol: String, label: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                IslandSymbol(symbol, size: 15, weight: .medium).frame(height: 17)
                Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(IslandColor.secondary).lineLimit(1)
            }
            .frame(width: 61, height: 45)
            .background(IslandColor.hover.opacity(isHovering ? 1 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }
}

// MARK: Exemples

/// Les états de la dictée avec des données d'exemple, pour les aperçus et le test de l'espace au repos.
@MainActor
public enum DictationSamples {
    public static var closed: [(name: String, activity: IslandActivity)] {
        let looks: [(String, DictationLook)] = [
            ("d-ecoute", .listening(.plain)), ("d-traduction", .listening(.translated)), ("d-mains-libres", .listening(.handsFree)),
            ("d-traitement", .processing(isFile: false)), ("d-fichier", .processing(isFile: true)), ("d-fini", .done(translated: false)),
            ("d-copie", .copied), ("d-echec", .failed(tr("Rien entendu", "Nothing heard"))),
        ]
        return looks.map { ($0.0, $0.1.activity(level: { 0.9 })) } + looks.map { ($0.0 + "-standard", $0.1.activity(level: { 0.9 }, isTall: true)) }
    }

    /// Un centre avec des dictées d'exemple, sans touche, micro ni moteur.
    public static func center(appName: String) -> DictationCenter {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-samples-\(UUID().uuidString)")
        defer { UserDefaults.standard.removeObject(forKey: "dictation-samples." + SettingsKey.learningSince) }
        let center = DictationCenter(host: DictationHost(
            appName: appName, folder: folder, prefix: "dictation-samples.", offersSounds: false, suggestsShortcuts: false, openSettings: {}))
        let samples: [(String, String?, String, Double)] = [
            (tr("Transcription d'un fichier audio déposé sur l'île.", "Transcript of an audio file dropped on the island."), nil, "file", 86_400),
            ("Here is a sentence translated while dictating.", "Messages", "translation", 3600),
            (tr("Voici la dernière phrase dictée. Elle tient sur trois lignes dans le panneau, puis elle est coupée si elle est plus longue que ça.",
                "This is the last dictated sentence. It fits on three lines in the panel, then gets cut if it is longer than that."), "Mail", "dictation", 120),
        ]
        for (text, app, kind, age) in samples {
            center.history.add(HistoryItem(
                date: Date().addingTimeInterval(-age), text: text, raw: text, appName: app, words: 8, audioSeconds: 4, totalSeconds: 0.5, kind: kind))
        }
        return center
    }

    /// La palette de l'historique, telle qu'elle s'ouvre.
    public static func palette(_ center: DictationCenter) -> some View {
        let model = PaletteModel(state: center)
        model.selection = 1
        return PaletteView(model: model) { _ in }
    }
}
