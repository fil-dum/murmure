import SwiftUI

private struct GeometryKey: EnvironmentKey { static let defaultValue = IslandGeometry.notch }
private struct TallKey: EnvironmentKey { static let defaultValue = false }
private struct DropPositionKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private struct HoversTrailingKey: EnvironmentKey { static let defaultValue = false }

public extension EnvironmentValues {
    /// L'écran où se dessine l'île: les contenus y adaptent leurs tailles et leurs libellés.
    var islandGeometry: IslandGeometry {
        get { self[GeometryKey.self] }
        set { self[GeometryKey.self] = newValue }
    }

    /// Vrai dans la grande taille: les contenus y sont plus gros.
    var islandIsTall: Bool {
        get { self[TallKey.self] }
        set { self[TallKey.self] = newValue }
    }

    /// La souris est sur l'aile droite d'une activité qui y a une action (`trailingAction`).
    var islandHoversTrailing: Bool {
        get { self[HoversTrailingKey.self] }
        set { self[HoversTrailingKey.self] = newValue }
    }

    /// Où se trouve un glisser de fichiers dans le panneau, de 0 à 1; nil sans glisser.
    var islandDropPosition: CGFloat? {
        get { self[DropPositionKey.self] }
        set { self[DropPositionKey.self] = newValue }
    }
}

/// L'île au complet: la forme noire, les deux ailes et le panneau.
public struct IslandView: View {
    let model: IslandModel
    let screen: IslandScreen

    public init(model: IslandModel, screen: IslandScreen) {
        self.model = model
        self.screen = screen
    }

    public var body: some View {
        let geometry = screen.geometry
        let frame = screen.frame(model)
        let shape = IslandShape(flare: frame.flare, bottomRadius: frame.bottomRadius, isPill: geometry.isPill)
        ZStack(alignment: .top) {
            shape
                .fill(.black)
                .frame(width: frame.width + 2 * frame.flare, height: frame.height)
                .shadow(color: .black.opacity(frame.shadow ? 0.45 : 0), radius: 14, y: 7)
                // Seule la forme se décale: un contenu qui arrive ne suivrait pas le mouvement de son
                // parent, et paraîtrait de travers dans son aile (constaté au film le 2026-12-21).
                .offset(x: frame.offset)
            contents(frame)
                .clipShape(PlacedShape(
                    shape: shape, size: CGSize(width: frame.width + 2 * frame.flare, height: frame.height), offset: frame.offset))
        }
        // Dans l'encoche, l'île au repos se confond avec elle; la pilule, elle, doit s'effacer.
        .opacity(model.isConcealed(on: screen) ? 0 : 1)
        .scaleEffect(model.isConcealed(on: screen) && geometry.isPill ? 0.6 : 1, anchor: .top)
        .padding(.top, geometry.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.islandGeometry, geometry)
        .environment(\.islandHoversTrailing, screen.isHoveringTrailing)
        .environment(\.colorScheme, .dark)
    }

    /// Le contenu se pose dans un espace fixe, et la forme le découpe. Un contenu qui entre ou sort
    /// pendant que son parent change de taille serait décalé de ce changement.
    private func contents(_ frame: IslandFrame) -> some View {
        ZStack(alignment: .top) {
            // Panneau ouvert, les ailes restent collées aux bords de la forme, floues puis invisibles.
            WingsLayer(model: model, screen: screen, frame: frame)
                .modifier(IslandBlurFade(amount: screen.openPanel == nil ? 0 : 1, radius: 10, scale: 1))
            if let panel = screen.openPanel {
                panel.content()
                    .environment(\.islandDropPosition, screen.dropPosition)
                    .frame(width: screen.geometry.panelWidth, height: panel.height(), alignment: .top)
                    .fixedSize()
                    .offset(y: screen.stretch / 2)
                    .id(panel.id)
                    .transition(.islandPanel(screen))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// La forme de l'île, en haut d'un espace plus grand, décalée du centre.
private struct PlacedShape: Shape {
    var shape: IslandShape
    var size: CGSize
    var offset: CGFloat

    var animatableData: AnimatablePair<IslandShape.AnimatableData, AnimatablePair<CGSize.AnimatableData, CGFloat>> {
        get { AnimatablePair(shape.animatableData, AnimatablePair(size.animatableData, offset)) }
        set {
            shape.animatableData = newValue.first
            size.animatableData = newValue.second.first
            offset = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        shape.path(in: CGRect(x: rect.midX + offset - size.width / 2, y: rect.minY, width: size.width, height: size.height))
    }
}

/// Le contenu des deux ailes. Taille compacte: chacun se tient à une marge du bord de l'espace au
/// repos, qui ne bouge pas, et son aile prend sa largeur mesurée et une marge de plus: il est centré
/// dans son aile, à la même distance de l'encoche des deux côtés. Grande taille: collé aux bords
/// extérieurs de la rangée.
private struct WingsLayer: View {
    let model: IslandModel
    let screen: IslandScreen
    let frame: IslandFrame

    var body: some View {
        let geometry = screen.geometry
        let activity = model.presented
        let badge = model.showsBadge(with: model.presented) ? model.badge : nil
        let tall = model.tallWidth(geometry)
        ZStack {
            if let tall {
                tallRow(activity, badge: badge, width: tall)
            } else {
                compact(activity, badge: badge)
            }
        }
    }

    /// L'espace au repos reste centré sur l'écran, et les contenus avec lui.
    private func compact(_ activity: IslandActivity?, badge: IslandBadge?) -> some View {
        let geometry = screen.geometry, margin = model.margin(geometry)
        let y = frame.height / 2 - WingLayout.size.height / 2
        let outward = margin + WingLayout.size.width / 2
        let limit = WingLayout.size.width / 2 - margin
        return ZStack {
            WingLayout(limit: limit, isTrailing: true) {
                if let activity, let key = model.leadingKey {
                    activity.leading()
                        .modifier(WingText(isTall: false))
                        .modifier(Measured(screen: screen, key: key))
                        .id(activity.leadingKey ?? activity.id)
                        .transition(.islandWing(following: .leading, margin: margin, model: model))
                }
            }
            // En butée, le contenu suit le bord qui s'étire.
            .offset(x: -frame.innerLeading - outward + min(0, model.strain), y: y)
            WingLayout(limit: limit, isTrailing: false) {
                if activity != nil || badge != nil, let key = model.trailingKey {
                    trailing(activity, badge: badge)
                        .modifier(WingText(isTall: false))
                        .modifier(Measured(screen: screen, key: key))
                        .id(activity.map { $0.trailingKey ?? $0.id } ?? "repos")
                        .transition(.islandWing(following: .trailing, margin: margin, model: model))
                }
            }
            .offset(x: frame.innerTrailing + outward + max(0, model.strain), y: y)
        }
    }

    private func tallRow(_ activity: IslandActivity?, badge: IslandBadge?, width: CGFloat) -> some View {
        let geometry = screen.geometry
        let margins = activity?.margins?(geometry) ?? (model.wings(geometry) ?? .small).margins(geometry)
        // La rangée est en bas, sous l'encoche.
        let y = frame.height - IslandGeometry.tallRow / 2 - WingLayout.size.height / 2
        // Ce que parcourt le bord de l'île pendant que le contenu qui part se voit encore.
        let retreat = geometry.isPill ? CGSize(width: 24, height: 5) : CGSize(width: 14, height: 16)
        let x = (frame.width - WingLayout.size.width) / 2
        return ZStack {
            WingLayout(limit: width - margins.trailing, isTrailing: false) {
                if let activity {
                    activity.leading()
                        .padding(.leading, margins.leading)
                        .modifier(WingText(isTall: true))
                        .id(activity.leadingKey ?? activity.id)
                        .transition(.islandWing(.leading, model: model, retreat: retreat))
                }
            }
            .offset(x: -x, y: y)
            WingLayout(limit: width - margins.leading, isTrailing: true) {
                if activity != nil || badge != nil {
                    trailing(activity, badge: badge)
                        .padding(.trailing, activity == nil ? (geometry.isPill ? 10 : 11) : margins.trailing)
                        .modifier(WingText(isTall: true))
                        .id(activity.map { $0.trailingKey ?? $0.id } ?? "repos")
                        .transition(.islandWing(.trailing, model: model, retreat: retreat))
                }
            }
            .offset(x: x, y: y)
        }
    }

    private func trailing(_ activity: IslandActivity?, badge: IslandBadge?) -> some View {
        HStack(spacing: 10) {
            if let activity { activity.trailing() }
            if let badge {
                Text("\(badge.count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(badge.count)))
            }
        }
    }
}

/// Rapporte la largeur d'un contenu d'aile à l'écran, qui en tire la largeur de l'aile.
private struct Measured: ViewModifier {
    let screen: IslandScreen
    let key: String

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { screen.measured(key, $0) }
    }
}

/// Un espace fixe où le contenu d'une aile tient à un bord: c'est l'espace entier qui se déplace.
private struct WingLayout: Layout {
    static let size = CGSize(width: 600, height: IslandGeometry.tallRow)
    let limit: CGFloat
    let isTrailing: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { Self.size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(
                at: CGPoint(x: isTrailing ? bounds.maxX : bounds.minX, y: bounds.midY),
                anchor: isTrailing ? .trailing : .leading,
                proposal: ProposedViewSize(width: limit, height: bounds.height))
        }
    }
}

/// Le texte d'une aile, posé sur le contenu lui-même: celui qui part garde sa taille.
private struct WingText: ViewModifier {
    let isTall: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: isTall ? 14 : 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .environment(\.islandIsTall, isTall)
    }
}
