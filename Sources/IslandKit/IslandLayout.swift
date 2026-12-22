import CoreGraphics

/// L'écran où l'île se dessine: une vraie encoche, une encoche simulée, ou une pilule détachée
/// du bord (écran sans encoche).
public struct IslandGeometry: Equatable, Sendable {
    public enum Style: Sendable { case notch, simulatedNotch, pill }

    public var style: Style
    /// L'espace de l'île au repos. Il reste vierge dans tous les états sans panneau: le contenu
    /// se place de chaque côté, collé à lui.
    public var rest: CGSize

    public init(style: Style, rest: CGSize) {
        self.style = style
        self.rest = rest
    }

    public static let pill = IslandGeometry(style: .pill, rest: CGSize(width: 74, height: 24.5))
    /// L'encoche d'un MacBook Pro 14 po, pour les aperçus et les tests.
    public static let notch = IslandGeometry(style: .notch, rest: CGSize(width: 185, height: 32))

    public static func simulatedNotch(menuBarHeight: CGFloat) -> IslandGeometry {
        IslandGeometry(style: .simulatedNotch, rest: CGSize(width: 140, height: menuBarHeight))
    }

    public var isPill: Bool { style == .pill }
    /// La pilule ne touche pas le haut de l'écran.
    public var topInset: CGFloat { isPill ? 2.5 : 0 }
    /// Les dates s'écrivent au long sans vraie encoche.
    public var usesLongLabels: Bool { style != .notch }
    public var panelWidth: CGFloat { isPill ? 321 : 345 }
    /// La hauteur de la rangée de contenu, dans la grande taille.
    public static let tallRow: CGFloat = 38
}

/// La largeur des deux ailes, de chaque côté de l'espace au repos.
public enum IslandWings: Equatable, Sendable {
    /// Un symbole ou une miniature de chaque côté (260 sur le notch, 136 sur la pilule).
    case small
    /// Du texte de chaque côté (354 et 230).
    case wide
    /// Une activité et le nombre de fichiers de la Tablette (306 et 182).
    case smallWithBadge
    /// Chaque aile a la largeur de son contenu: l'île est décentrée.
    case tight(CGFloat, CGFloat)

    public func widths(_ geometry: IslandGeometry) -> (leading: CGFloat, trailing: CGFloat) {
        let pill = geometry.isPill
        switch self {
        case .small: return pill ? (31, 31) : (37.5, 37.5)
        case .wide: return pill ? (78, 78) : (84.5, 84.5)
        case .smallWithBadge: return pill ? (54, 54) : (60.5, 60.5)
        case .tight(let leading, let trailing): return (leading, trailing)
        }
    }

    /// La distance entre le contenu d'une aile et chacun de ses bords, par défaut.
    public static func margin(_ geometry: IslandGeometry) -> CGFloat { geometry.isPill ? 9 : 11 }

    /// Dans la grande taille: la marge entre le contenu et le bord extérieur de l'île.
    public func margins(_ geometry: IslandGeometry) -> (leading: CGFloat, trailing: CGFloat) {
        let pill = geometry.isPill
        if case .tight = self { return pill ? (10, 10) : (11.5, 9) }
        return pill ? (8.5, 9) : (11.5, 10)
    }
}

/// La forme de l'île à un instant: ce que la vue anime.
public struct IslandFrame: Equatable, Sendable {
    public var width: CGFloat
    public var height: CGFloat
    /// Décalage du centre, quand les deux ailes n'ont pas la même largeur.
    public var offset: CGFloat
    public var bottomRadius: CGFloat
    /// Le raccord évasé avec le bord de l'écran; nul pour la pilule.
    public var flare: CGFloat
    public var shadow: Bool
    /// Du centre de l'écran au début de chaque aile. Île fermée: le bord de l'espace au repos, que le
    /// survol élargit. Panneau ouvert: chaque aile garde sa largeur contre le bord de la forme, et le
    /// suit quand l'île s'ouvre ou se referme (relevé sur vidéo: la pochette reste à la même distance
    /// du bord noir pendant tout le repli).
    public var innerLeading: CGFloat = 0
    public var innerTrailing: CGFloat = 0
}

public enum IslandLayout {
    /// - Parameters:
    ///   - wings: nil au repos.
    ///   - panelHeight: nil si le panneau est fermé.
    public static func frame(
        _ geometry: IslandGeometry, wings: IslandWings?, widths: (leading: CGFloat, trailing: CGFloat)? = nil, hovering: Bool, pressed: Bool = false, tallWidth: CGFloat? = nil,
        panelHeight: CGFloat?
    ) -> IslandFrame {
        let pill = geometry.isPill
        let row = IslandGeometry.tallRow
        let (leading, trailing) = tallWidth != nil ? (0, 0) : widths ?? wings?.widths(geometry) ?? (0, 0)
        if let panelHeight {
            return IslandFrame(
                width: geometry.panelWidth, height: panelHeight, offset: 0,
                bottomRadius: pill ? 38 : 34, flare: pill ? 0 : 14.5, shadow: true,
                innerLeading: geometry.panelWidth / 2 - leading, innerTrailing: geometry.panelWidth / 2 - trailing)
        }
        let isResting = leading + trailing == 0
        var frame = IslandFrame(
            width: geometry.rest.width + leading + trailing,
            height: geometry.rest.height,
            offset: (trailing - leading) / 2,
            bottomRadius: pill ? 14 : (isResting ? 10 : 11),
            flare: pill ? 0 : (isResting ? 4 : 6.5),
            shadow: false, innerLeading: geometry.rest.width / 2, innerTrailing: geometry.rest.width / 2)
        if let tallWidth {
            frame = IslandFrame(
                width: tallWidth, height: pill ? row : geometry.rest.height + row, offset: 0,
                bottomRadius: pill ? row / 2 : 20, flare: pill ? 0 : 8, shadow: true)
        }
        if hovering {
            // Relevés: 185 vers 198, 260 vers 279, 74 vers 78,5, 126 vers 134,5, 140 vers 150,5.
            frame.width *= pill ? 1.063 : 1.072
            frame.innerLeading *= pill ? 1.063 : 1.072
            frame.innerTrailing *= pill ? 1.063 : 1.072
            frame.height += pill ? 3.5 : 4
            frame.bottomRadius += pill ? 0 : 1.5
            frame.shadow = true
        }
        // Relevé: 280,5 vers 276 tant que le bouton est enfoncé.
        if pressed {
            frame.width *= 0.984
            frame.innerLeading *= 0.984
            frame.innerTrailing *= 0.984
        }
        return frame
    }
}
