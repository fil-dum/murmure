import AppKit
import SwiftUI

/// Les couleurs de l'île, lues sur des captures.
public enum IslandColor {
    public static let secondary = hex(0x818185)
    public static let tertiary = hex(0x454547)
    /// Reste d'une barre de progression, dans un panneau.
    public static let track = hex(0x262626)
    /// Reste d'une barre de niveau, dans l'île.
    public static let level = hex(0x3D3C3F)
    public static let button = hex(0x7A7A7C)
    public static let off = hex(0x5C5B5E)
    public static let charge = hex(0x8FE291)
    public static let lowPower = hex(0xFFD60A)
    public static let alert = hex(0xFF6961)
    /// Fond d'un bouton survolé et d'une cellule choisie.
    public static let hover = Color(white: 0.11)
    public static let selected = Color(white: 0.16)
    public static let separator = Color(white: 0.13)

    static func hex(_ value: Int) -> Color {
        Color(.sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// Un symbole du système aux tailles de l'île.
public struct IslandSymbol: View {
    let name: String, size: CGFloat, color: Color, weight: Font.Weight

    public init(_ name: String, size: CGFloat = 13, color: Color = .white, weight: Font.Weight = .semibold) {
        self.name = name
        self.size = size
        self.color = color
        self.weight = weight
    }

    public var body: some View {
        Group {
            if let image = Self.privateImage(name, size: size) {
                Image(nsImage: image).renderingMode(.template)
            } else {
                Image(systemName: name).font(.system(size: size, weight: weight))
            }
        }
        .foregroundStyle(color)
    }

    /// Certains pictogrammes de macOS (le mode Concentration Travail) ne sont pas dans la liste
    /// publique des symboles; nil pour un symbole public.
    private static func privateImage(_ name: String, size: CGFloat) -> NSImage? {
        guard NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil else { return nil }
        let load = NSSelectorFromString("imageWithPrivateSystemSymbolName:accessibilityDescription:")
        guard NSImage.responds(to: load),
              let image = NSImage.perform(load, with: name, with: nil)?.takeUnretainedValue() as? NSImage
        else { return nil }
        return image.withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
    }
}

/// Une barre à bouts ronds: niveau, progression.
public struct IslandBar: View {
    let value: CGFloat, width: CGFloat, height: CGFloat, track: Color, color: Color

    public init(_ value: CGFloat, width: CGFloat = 72, height: CGFloat = 5, track: Color = IslandColor.level, color: Color = .white) {
        self.value = min(1, max(0, value))
        self.width = width
        self.height = height
        self.track = track
        self.color = color
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(track)
            Rectangle().fill(color).frame(width: width * value)
        }
        .frame(width: width, height: height)
        .clipShape(Capsule())
    }
}

/// Un anneau qui se remplit: batterie d'un appareil, événement en cours.
public struct IslandRing: View {
    let value: CGFloat, color: Color, diameter: CGFloat

    public init(_ value: CGFloat, color: Color = IslandColor.charge, diameter: CGFloat = 15) {
        self.value = min(1, max(0, value))
        self.color = color
        self.diameter = diameter
    }

    public var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2.4)
            Circle().trim(from: 0, to: value)
                .stroke(color, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter, height: diameter)
        .padding(1)
    }
}

/// Le pictogramme de batterie, à la couleur de son état.
public struct IslandBattery: View {
    let level: CGFloat, color: Color

    public init(_ level: CGFloat, color: Color = IslandColor.charge) {
        self.level = min(1, max(0, level))
        self.color = color
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        HStack(spacing: 1.2) {
            ZStack(alignment: .leading) {
                shape.fill(color.opacity(0.3))
                Rectangle().fill(color).frame(width: 22 * level)
            }
            .frame(width: 22, height: 11.5)
            .clipShape(shape)
            Capsule().fill(color.opacity(level > 0.98 ? 1 : 0.4)).frame(width: 1.6, height: 4.5)
        }
    }
}

public extension View {
    /// Pose une vue à un point d'un panneau (`ZStack(alignment: .topLeading)`).
    func islandAt(_ x: CGFloat, _ y: CGFloat) -> some View {
        fixedSize().alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { _ in -y }
    }

    /// Pose une vue par son bord droit.
    func islandAt(right x: CGFloat, _ y: CGFloat) -> some View {
        fixedSize().frame(width: x, alignment: .trailing).alignmentGuide(.top) { _ in -y }
    }
}
