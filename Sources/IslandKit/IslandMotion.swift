import SwiftUI

/// Les mouvements de l'île, ajustés image par image sur les vidéos de référence.
public enum IslandMotion {
    /// Ouverture du panneau: sommet 275 ms après le départ, 8 % de dépassement, stable vers 570 ms.
    public static let open = Animation.spring(response: 0.45, dampingFraction: 0.62)
    /// Fermeture du panneau: environ 450 ms, sans dépassement.
    public static let close = Animation.spring(response: 0.4, dampingFraction: 1)
    /// Le repli est alors fini à moins de 1 % près.
    static let closeDuration: Double = 0.45
    /// Un panneau qui en remplace un autre, ou un jour du mois qu'on choisit.
    public static let swap = Animation.spring(response: 0.42, dampingFraction: 0.85)
    /// Le panneau qui suit les doigts pendant un balayage.
    static let stretch = Animation.spring(response: 0.2, dampingFraction: 1)
    /// Un bord poussé en butée: 5 points en ~350 ms, retour en ~200 ms.
    static let strain = Animation.spring(response: 0.46, dampingFraction: 1)
    static let unstrain = Animation.spring(response: 0.4, dampingFraction: 0.8)
    /// Survol: sommet vers 190 ms, environ 10 % de dépassement.
    public static let hover = Animation.spring(response: 0.35, dampingFraction: 0.55)
    public static let unhover = Animation.spring(response: 0.27, dampingFraction: 0.9)
    /// Les ailes sortent: une activité, un avis.
    public static let wings = Animation.spring(response: 0.5, dampingFraction: 1)
    /// Les ailes sortent en réponse à un geste (volume, luminosité).
    static let directWings = Animation.spring(response: 0.44, dampingFraction: 1)
    /// Les ailes rentrent, plus rien à montrer.
    static let rest = Animation.spring(response: 0.46, dampingFraction: 1)
    /// Le cadenas de l'écran verrouillé: les ailes sortent et rentrent vite (relevé au ralenti,
    /// 240 i/s, le 2026-12-21: moitié du chemin en 60 ms, presque au bout en 180 ms).
    public static let lock = Animation.spring(response: 0.22, dampingFraction: 1)
    /// Un tiroir du panneau (curseur de volume).
    public static let drawer = Animation.spring(response: 0.4, dampingFraction: 0.73)

    /// Le contenu des ailes arrive un dixième de seconde après la forme, et part aussitôt. SwiftUI lance
    /// la transition environ 30 ms après la forme: le délai en tient compte.
    static let contentDelay: Double = 0.07
    /// Un contenu en remplace un autre sans que l'île se replie: l'ancien part pendant ce temps.
    static let contentSwapDelay: Double = 0.03
    /// Le contenu part 20 ms après que l'île commence à rentrer (relevé sur vidéo).
    static let contentLeaveDelay: Double = 0.02
}

/// Les effets passent par les modificateurs de SwiftUI (taille, flou, opacité), que SwiftUI anime
/// lui-même: un modificateur `Animatable` maison était bien recalculé à chaque image, mais l'île ne
/// l'affichait qu'à la fin du mouvement de sa forme (constaté le 2026-12-21).

/// Une taille.
private struct IslandScale: ViewModifier {
    let scale: Double
    let anchor: UnitPoint
    func body(content: Content) -> some View { content.scaleEffect(scale, anchor: anchor) }
}

/// Un flou.
private struct IslandBlurRadius: ViewModifier {
    let radius: Double
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

/// Apparition et disparition d'un contenu: flou, transparence, taille, sur une même courbe.
struct IslandBlurFade: ViewModifier {
    /// 0: net; 1: disparu.
    var amount: Double
    var radius: Double = 5
    /// La taille du contenu quand il a disparu.
    var scale: Double = 0.85
    var anchor = UnitPoint.center

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - (1 - scale) * amount, anchor: anchor)
            .blur(radius: amount * radius)
            .opacity(1 - amount)
    }
}

/// L'arrivée et le départ d'un panneau. La taille se lit à l'instant du mouvement: l'île qui s'ouvre
/// grandit avec son contenu, un panneau qui en remplace un autre garde sa taille.
struct IslandPanelFade: ViewModifier, Animatable {
    var amount: Double
    var animatableData: Double { get { amount } set { amount = newValue } }
    let screen: IslandScreen
    /// Combien le contenu monte quand un panneau en remplace un autre.
    let rise: CGFloat

    func body(content: Content) -> some View {
        let swaps = screen.isSwapping
        content
            .modifier(IslandBlurFade(amount: swaps ? 0 : amount, radius: 10, scale: screen.panelScale, anchor: .top))
            .modifier(IslandRise(amount: swaps ? amount : 0, offset: rise, radius: 10))
    }
}

private struct IslandRise: ViewModifier, Animatable {
    var amount: Double
    // Sans elle, seuls le départ et l'arrivée seraient calculés: un fondu simple entre les deux.
    var animatableData: Double { get { amount } set { amount = newValue } }
    let offset: CGFloat, radius: CGFloat

    func body(content: Content) -> some View {
        // Au carré: à mi-chemin, l'ancien est déjà parti et le nouveau à peine là (relevé).
        content.blur(radius: amount * radius).opacity(pow(max(0, 1 - amount), 2)).offset(y: amount * offset)
    }
}

private extension AnyTransition {
    static func scale(_ scale: Double, anchor: UnitPoint, _ animation: Animation) -> AnyTransition {
        AnyTransition.modifier(active: IslandScale(scale: scale, anchor: anchor), identity: IslandScale(scale: 1, anchor: anchor))
            .animation(animation)
    }

    static func blur(_ radius: Double, _ animation: Animation) -> AnyTransition {
        AnyTransition.modifier(active: IslandBlurRadius(radius: radius), identity: IslandBlurRadius(radius: 0)).animation(animation)
    }

    static func fade(_ animation: Animation) -> AnyTransition { AnyTransition.opacity.animation(animation) }
}

/// Le contenu d'une aile suit la largeur de l'aile (0 à 1), à l'arrivée comme au départ: relevé sur vidéo
/// (volume, 120 i/s, 2026-12-21, écart moyen d'environ 1 niveau de gris sur 255). Son centre reste au milieu
/// de l'aile, sa taille vaut le carré de la largeur, son flou `15,5 × (1 − largeur)` avant la seconde
/// réduction, et il ne se voit qu'à partir du tiers du chemin. Aucune durée à lui: il prend le ressort de la
/// forme. Entre deux contenus, l'aile reste ouverte: un fondu croisé court, sur place.
private struct WingFollow: ViewModifier {
    /// 0: l'aile est sortie; 1: elle est rentrée.
    let amount: Double
    let isArriving: Bool
    let edge: HorizontalAlignment
    /// Entre le contenu et l'encoche.
    let margin: CGFloat
    let model: IslandModel

    func body(content: Content) -> some View {
        // Lu au moment du mouvement: un contenu qui part garde la transition reçue à son arrivée.
        let crossfades = model.swapsContent || model.replacesContent
        let inner: Edge.Set = edge == .leading ? .trailing : .leading
        return content
            // Jamais à zéro: une vue AppKit (l'onde de la musique) fait planter l'app à cette échelle.
            .scaleEffect(1 - amount * (crossfades ? 0.45 : 0.95))
            .blur(radius: amount * (crossfades ? 3.5 : 15.5))
            // Réduit vers l'encoche: le centre reste au milieu de l'aile.
            .padding(inner, margin)
            .scaleEffect(1 - amount * (crossfades ? 0 : 0.95), anchor: edge == .leading ? .trailing : .leading)
            .padding(inner, -margin)
            .opacity(crossfades ? 1 - amount : 1.4 - 1.93 * amount)
            .transaction(value: amount) { transaction in
                guard crossfades else { return }
                transaction.animation = isArriving
                    ? .spring(response: 0.35, dampingFraction: 1).delay(IslandMotion.contentSwapDelay) : .easeOut(duration: 0.12)
            }
    }
}

public extension AnyTransition {
    @MainActor internal static func islandWing(following edge: HorizontalAlignment, margin: CGFloat, model: IslandModel) -> AnyTransition {
        func follow(_ amount: Double, _ isArriving: Bool) -> WingFollow {
            WingFollow(amount: amount, isArriving: isArriving, edge: edge, margin: margin, model: model)
        }
        return .asymmetric(
            insertion: .modifier(active: follow(1, true), identity: follow(0, true)),
            removal: .modifier(active: follow(1, false), identity: follow(0, false)))
    }

    static var islandBlur: AnyTransition {
        .modifier(active: IslandBlurFade(amount: 1), identity: IslandBlurFade(amount: 0))
    }

    /// Le contenu de la rangée haute (dérivée, non observée: reprend les premiers relevés du volume). Taille et flou
    /// partent du bord intérieur de l'aile, contre l'encoche. Temps depuis le début du mouvement de l'île.
    /// - Arrivée: commence 0,1 s après la forme; l'opacité monte en 75 ms; la taille (de 55 %) et le flou
    ///   (3,5 pt) suivent un ressort sans rebond de 0,35 s, 30 ms plus tard. Net vers 0,32 s.
    /// - Départ: 20 ms d'attente, puis taille réduite à 55 % en 50 ms, flou jusqu'à 3,5 pt en 75 ms, effacé entre 40 et 120 ms;
    ///   il rentre avec le bord de l'île, sauf si un autre contenu prend sa place.
    @MainActor internal static func islandWing(_ edge: HorizontalAlignment, model: IslandModel, retreat: CGSize) -> AnyTransition {
        let anchor = UnitPoint(x: edge == .leading ? 1 : 0, y: 0.5)
        let delay = model.swapsContent || model.replacesContent ? IslandMotion.contentSwapDelay : IslandMotion.contentDelay
        let grow = Animation.spring(response: 0.35, dampingFraction: 1).delay(delay + 0.03)
        let arrival = AnyTransition.fade(.easeInOut(duration: 0.075).delay(delay))
            .combined(with: .scale(0.55, anchor: anchor, grow))
            .combined(with: .blur(3.5, grow))
        let distance: CGFloat = model.swapsContent ? 0 : 1
        let late = IslandMotion.contentLeaveDelay
        let departure = AnyTransition.fade(.linear(duration: 0.08).delay(late + 0.04))
            .combined(with: .scale(0.55, anchor: anchor, .easeInOut(duration: 0.05).delay(late)))
            .combined(with: .blur(3.5, .linear(duration: 0.075).delay(late)))
            .combined(with: AnyTransition.offset(
                x: (edge == .leading ? 1 : -1) * retreat.width * distance, y: -retreat.height * distance)
                .animation(.linear(duration: 0.12)))
        return .asymmetric(insertion: arrival, removal: departure)
    }

    /// Le contenu du panneau grossit avec la forme, du même ressort qu'elle.
    internal static func islandPanel(_ screen: IslandScreen) -> AnyTransition {
        func fade(_ rise: CGFloat) -> AnyTransition {
            .modifier(active: IslandPanelFade(amount: 1, screen: screen, rise: rise), identity: IslandPanelFade(amount: 0, screen: screen, rise: rise))
        }
        return .asymmetric(insertion: fade(13), removal: fade(-13))
    }

    /// Un contenu qui en remplace un autre dans un panneau ouvert: les deux montent en se croisant dans le flou.
    public static func islandRise(_ distance: CGFloat = 13, blur: CGFloat = 9) -> AnyTransition {
        func rise(_ offset: CGFloat) -> AnyTransition {
            .modifier(active: IslandRise(amount: 1, offset: offset, radius: blur), identity: IslandRise(amount: 0, offset: offset, radius: blur))
        }
        return .asymmetric(insertion: rise(distance), removal: rise(-distance))
    }
}

/// Un contenu choisi par `value`: quand elle change, l'ancien et le nouveau se croisent dans un fondu
/// flou, relevé sur vidéo. L'ancien rétrécit à 60 %, se floute (2,5 pt)
/// et s'efface sur un ressort de 0,28 s; le nouveau part de 55 %, flou (3 pt), et devient net sur un
/// ressort de 0,35 s. Le contenu ne dépend que de la valeur reçue: l'ancien garde ainsi son dessin
/// pendant qu'il s'efface (un modificateur le redessinait avec le nouveau contenu).
public struct IslandSwap<Value: Hashable, Content: View>: View {
    private let value: Value
    private let content: (Value) -> Content

    public init(_ value: Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.value = value
        self.content = content
    }

    public var body: some View {
        let arrival = Animation.spring(response: 0.35, dampingFraction: 1)
        let departure = Animation.spring(response: 0.28, dampingFraction: 1)
        ZStack {
            content(value)
                .id(value)
                .transition(.asymmetric(
                    insertion: .fade(arrival).combined(with: .scale(0.55, anchor: .center, arrival)).combined(with: .blur(3, arrival)),
                    removal: .fade(departure).combined(with: .scale(0.6, anchor: .center, departure))
                        .combined(with: .blur(2.5, departure))))
        }
        .animation(arrival, value: value)
    }
}
