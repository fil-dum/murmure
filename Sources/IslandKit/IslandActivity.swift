import SwiftUI

/// Un panneau: ce que l'île montre quand on l'ouvre. Son contenu lit lui-même ses données
/// (modèles observables), donc il n'a pas à être renvoyé à chaque changement.
@MainActor
public struct IslandPanel {
    public let id: String
    /// La hauteur peut changer pendant que le panneau est ouvert (curseur de volume).
    public let height: @MainActor () -> CGFloat
    public let content: @MainActor () -> AnyView

    public init(id: String, height: @escaping @MainActor () -> CGFloat = { 175 }, @ViewBuilder content: @escaping @MainActor () -> some View) {
        self.id = id
        self.height = height
        self.content = { AnyView(content()) }
    }
}

/// Ce que l'île montre fermée: un contenu à gauche, un à droite, et le panneau qu'un clic ouvre.
@MainActor
public struct IslandActivity {
    public let id: String
    /// La plus haute l'emporte. Dictée 100, événement 50, musique 10.
    public var priority: Int
    public var wings: IslandWings
    /// La distance entre le contenu et les bords de son aile, la même des deux côtés et des deux
    /// ailes; sinon celle de l'écran.
    public var margin: (@MainActor (IslandGeometry) -> CGFloat)?
    /// Dans la grande taille: la marge entre le contenu et chaque bord extérieur.
    public var margins: (@MainActor (IslandGeometry) -> (leading: CGFloat, trailing: CGFloat))?
    /// Vrai pour la dictée: les avis attendent qu'elle finisse.
    public var holdsNotices = false
    public var panel: IslandPanel?
    /// La grande taille: l'île descend sous l'encoche (ou la pilule s'épaissit) et le contenu
    /// occupe cette rangée. La largeur dépend de l'écran; nil pour la taille compacte.
    public var tallWidth: (@MainActor (IslandGeometry) -> CGFloat)?
    /// Quand l'une change, ce côté de l'île passe d'un contenu à l'autre par un flou, sur place.
    public var leadingKey: String?
    public var trailingKey: String?
    /// Le ressort des ailes quand cette activité arrive, et quand elle part vers le repos;
    /// nil: ceux de l'île.
    public var arrival: Animation?
    public var departure: Animation?
    /// Un clic sur l'aile droite fait cette action au lieu d'ouvrir le panneau; survolée, l'aile
    /// le dit à son contenu (`islandHoversTrailing`), qui montre alors un bouton.
    public var trailingAction: (@MainActor () -> Void)?
    public let leading: @MainActor () -> AnyView
    public let trailing: @MainActor () -> AnyView

    public init(
        id: String, priority: Int = 0, wings: IslandWings = .small, panel: IslandPanel? = nil,
        @ViewBuilder leading: @escaping @MainActor () -> some View,
        @ViewBuilder trailing: @escaping @MainActor () -> some View
    ) {
        self.id = id
        self.priority = priority
        self.wings = wings
        self.panel = panel
        self.leading = { AnyView(leading()) }
        self.trailing = { AnyView(trailing()) }
    }

    /// Dit ce qui est montré de chaque côté. Deux avis de même identifiant qui se suivent passent alors
    /// de l'un à l'autre par le fondu de l'île, et non d'un coup.
    public func showing(_ leading: String, _ trailing: String) -> IslandActivity {
        var activity = self
        activity.leadingKey = "\(id) \(leading)"
        activity.trailingKey = "\(id) \(trailing)"
        return activity
    }
}

/// Le nombre de fichiers en attente dans la Tablette, à droite de l'île.
@MainActor
public struct IslandBadge {
    public var count: Int
    public var panel: IslandPanel

    public init(count: Int, panel: IslandPanel) {
        self.count = count
        self.panel = panel
    }

    static func wings(_ geometry: IslandGeometry) -> IslandWings { .tight(0, geometry.isPill ? 24 : 30) }
}
