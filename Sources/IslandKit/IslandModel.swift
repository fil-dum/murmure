import Observation
import SwiftUI

/// Une minuterie qu'on peut annuler. Les tests en fournissent une à la main.
@MainActor
public protocol IslandTimer: AnyObject { func cancel() }

@MainActor
private final class TaskTimer: IslandTimer {
    private var task: Task<Void, Never>?
    init(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        task = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { action() }
        }
    }
    func cancel() { task?.cancel() }
}

/// Ce que l'île montre. Les modules y déposent des activités, qui durent, et des avis, qui
/// passent. Une seule chose s'affiche à la fois:
/// 1. la dictée, tant qu'elle dure;
/// 2. un avis bref (volume, batterie, appareil…);
/// 3. l'activité de plus haute priorité, ou la plus récente si c'est le réglage.
@MainActor
@Observable
public final class IslandModel {
    public typealias Scheduler = @MainActor (Double, @escaping @MainActor () -> Void) -> any IslandTimer

    private struct Ongoing { var activity: IslandActivity; var order: Int }
    private struct Notice { var activity: IslandActivity; var duration: Double; var isDirect = false }

    /// L'activité à l'écran; nil au repos.
    public private(set) var presented: IslandActivity?
    /// L'activité qui pousse un bord de l'île, et lequel.
    private var strained: (id: String, edge: HorizontalEdge)?
    /// Vrai pendant que l'île se resserre entre deux activités de largeurs différentes.
    /// Vrai quand le contenu qui arrive en remplace un autre de la même activité.
    public private(set) var swapsContent = false
    /// Une activité en remplace une autre: son contenu entre tout de suite, en fondu croisé.
    public private(set) var replacesContent = false
    /// Le signe de la Tablette.
    public private(set) var badge: IslandBadge?

    /// Le panneau qu'ouvre un clic quand aucune activité n'est à l'écran.
    @ObservationIgnored public var restPanel: (@MainActor () -> IslandPanel?)?
    /// Réglages.
    public var opensOnHover = false
    public var blursAroundPanel = true
    @ObservationIgnored public var prefersMostRecent = false { didSet { reconcile() } }
    /// L'île ne paraît que pour montrer quelque chose: au repos, rien à l'écran ni à cliquer.
    public var hidesAtRest = false
    /// Reçoit les fichiers glissés sur l'île.
    @ObservationIgnored public weak var dropTarget: (any IslandDropTarget)?
    /// Gardé ouvert même si la souris s'en va (un glisser parti du panneau).
    @ObservationIgnored public var keepsPanelOpen = false

    @ObservationIgnored private var ongoing: [Ongoing] = []
    @ObservationIgnored private var order = 0
    @ObservationIgnored private var notice: Notice?
    @ObservationIgnored private var waiting: [Notice] = []
    @ObservationIgnored private var noticeTimer: (any IslandTimer)?
    @ObservationIgnored private var openScreens: [IslandScreen] = []
    /// Un panneau vient de se refermer: les avis en attente laissent finir le repli. Un contenu qui
    /// arriverait pendant ce mouvement ne suivrait pas le bord de l'île comme celui d'en face.
    @ObservationIgnored private var folding: (any IslandTimer)?
    @ObservationIgnored private let schedule: Scheduler

    public init(schedule: Scheduler? = nil) {
        self.schedule = schedule ?? { TaskTimer($0, $1) }
    }

    // MARK: Activités

    /// Ajoute ou met à jour une activité qui dure.
    public func set(_ activity: IslandActivity) {
        if let index = ongoing.firstIndex(where: { $0.activity.id == activity.id }) {
            ongoing[index].activity = activity
        } else {
            order += 1
            ongoing.append(Ongoing(activity: activity, order: order))
        }
        reconcile()
    }

    public func remove(_ id: String) {
        ongoing.removeAll { $0.activity.id == id }
        reconcile()
    }

    public func setBadge(_ badge: IslandBadge?) {
        withAnimation(IslandMotion.wings) { self.badge = badge }
    }

    private var current: IslandActivity? {
        let held = ongoing.filter(\.activity.holdsNotices)
        let pool = held.isEmpty ? ongoing : held
        if prefersMostRecent { return pool.max { $0.order < $1.order }?.activity }
        return pool.max { ($0.activity.priority, $0.order) < ($1.activity.priority, $1.order) }?.activity
    }

    // MARK: Avis

    /// Montre un avis un moment. Un avis de même identifiant se met à jour et repart pour sa
    /// durée. `direct`: il répond à un geste (volume, pipette) et passe tout de suite; les
    /// autres attendent leur tour, la fin de la dictée et la fermeture du panneau.
    public func notify(_ activity: IslandActivity, for seconds: Double, direct: Bool = false) {
        let new = Notice(activity: activity, duration: seconds, isDirect: direct)
        // Observé: une touche de volume referme le panneau ouvert et montre le niveau.
        if direct, !openScreens.isEmpty, !keepsPanelOpen, current?.holdsNotices != true {
            for screen in openScreens { screen.close(keepingHover: true) }
        }
        if notice?.activity.id == activity.id {
            start(new)
        } else if mustWait || (!direct && (notice != nil || folding != nil)) {
            waiting.removeAll { $0.activity.id == activity.id }
            if !(direct && mustWait) { waiting.append(new) }
        } else {
            start(new)
        }
    }

    /// Retire un avis avant la fin de sa durée.
    public func dismissNotice(_ id: String) {
        waiting.removeAll { $0.activity.id == id }
        if notice?.activity.id == id { endNotice() }
    }

    private var mustWait: Bool { !openScreens.isEmpty || current?.holdsNotices == true }

    private func start(_ new: Notice) {
        notice = new
        noticeTimer?.cancel()
        noticeTimer = schedule(new.duration) { [weak self] in self?.endNotice() }
        reconcile()
    }

    private func endNotice() {
        noticeTimer?.cancel()
        noticeTimer = nil
        notice = nil
        startWaiting()
        reconcile()
    }

    private func startWaiting() {
        if notice == nil, !mustWait, folding == nil, !waiting.isEmpty { start(waiting.removeFirst()) }
    }

    // MARK: Affichage

    /// Les ailes de ce qui est à l'écran, signe de la Tablette compris; nil au repos.
    public func wings(_ geometry: IslandGeometry) -> IslandWings? {
        wings(presented, geometry)
    }

    /// La distance entre le contenu d'une aile et chacun de ses bords; la même des deux côtés.
    func margin(_ geometry: IslandGeometry) -> CGFloat {
        presented?.margin?(geometry) ?? IslandWings.margin(geometry)
    }

    /// Ce qui se montre de chaque côté, pour retrouver sa largeur mesurée; nil si ce côté est vide.
    var leadingKey: String? { presented.map { "L:" + ($0.leadingKey ?? $0.id) } }
    var trailingKey: String? {
        if let presented { return "R:" + (presented.trailingKey ?? presented.id) }
        return showsBadge(with: nil) ? "R:repos" : nil
    }

    private func wings(_ activity: IslandActivity?, _ geometry: IslandGeometry) -> IslandWings? {
        guard let activity else { return badge.map { _ in IslandBadge.wings(geometry) } }
        return showsBadge(with: activity) ? .smallWithBadge : activity.wings
    }

    /// La largeur de la grande taille, si ce qui est à l'écran la demande.
    func tallWidth(_ geometry: IslandGeometry) -> CGFloat? {
        presented?.tallWidth?(geometry)
    }

    /// Le nombre de fichiers accompagne une activité qui dure; un avis garde ses ailes à lui.
    func showsBadge(with activity: IslandActivity?) -> Bool {
        guard badge != nil else { return false }
        guard let activity else { return true }
        return activity.wings == .small && activity.tallWidth == nil && !activity.holdsNotices
            && ongoing.contains { $0.activity.id == activity.id }
    }

    var currentArrival: Animation { arrival(presented) }

    private func arrival(_ target: IslandActivity?) -> Animation {
        if let arrival = target?.arrival { return arrival }
        if target?.tallWidth != nil { return IslandMotion.open }
        return notice?.isDirect == true ? IslandMotion.directWings : IslandMotion.wings
    }

    private func reconcile() {
        if current?.holdsNotices == true, notice != nil {
            // La dictée commence pendant un avis: il cède la place et ne revient pas.
            noticeTimer?.cancel()
            noticeTimer = nil
            notice = nil
        }
        if notice == nil, !mustWait, folding == nil, !waiting.isEmpty {
            start(waiting.removeFirst())
            return
        }
        let target = notice?.activity ?? current
        if presented == nil, target == nil { return }
        // D'un état à l'autre sans passer par le repos: la forme change de taille d'un seul ressort,
        // le contenu qui part s'efface pendant que l'autre arrive.
        swapsContent = presented != nil && presented?.id == target?.id
        replacesContent = presented != nil && target != nil
        let leavesTall = presented?.tallWidth != nil && target?.tallWidth == nil
        let motion = target == nil || leavesTall
            ? (leavesTall ? IslandMotion.close : presented?.departure ?? IslandMotion.rest) : arrival(target)
        withAnimation(motion) { presented = target }
    }

    /// Rien à montrer sur cet écran, et le réglage veut une île invisible au repos.
    func isConcealed(on screen: IslandScreen) -> Bool {
        hidesAtRest && presented == nil && badge == nil && screen.openPanel == nil
    }

    // MARK: Butée

    /// Un niveau déjà au bout qu'on pousse encore: l'île s'étire de ce côté tant que la touche est
    /// enfoncée, et revient quand `edge` est nil.
    public func strain(_ id: String, toward edge: HorizontalEdge?) {
        guard strained?.edge != edge || strained?.id != id else { return }
        withAnimation(edge == nil ? IslandMotion.unstrain : IslandMotion.strain) { strained = edge.map { (id, $0) } }
    }

    /// Le déplacement du bord étiré: 5 points à droite, −5 à gauche (relevé).
    var strain: CGFloat {
        guard let strained, strained.id == presented?.id else { return 0 }
        return strained.edge == .trailing ? 5 : -5
    }

    // MARK: Panneau

    /// Le panneau qu'ouvre un clic sur l'île, hors du nombre de fichiers.
    public func panelForClick() -> IslandPanel? {
        if let presented { return presented.panel ?? restPanel?() }
        return badge?.panel ?? restPanel?()
    }

    /// Les panneaux qu'un balayage à deux doigts vers le bas fait défiler, dans l'ordre.
    @ObservationIgnored public var panelCycle: (@MainActor () -> [IslandPanel])?

    /// Referme le panneau ouvert, pour un bouton dont l'effet se voit ailleurs.
    public func closePanels() {
        for screen in openScreens { screen.close() }
    }

    func panelChanged(_ screen: IslandScreen) {
        openScreens.removeAll { $0 === screen }
        folding?.cancel()
        folding = nil
        if screen.openPanel != nil {
            openScreens.append(screen)
        } else {
            folding = schedule(IslandMotion.closeDuration) { [weak self] in
                self?.folding = nil
                self?.startWaiting()
            }
        }
    }
}

/// L'île sur un écran: sa géométrie, le survol et le panneau ouvert.
@MainActor
@Observable
public final class IslandScreen {
    public internal(set) var geometry: IslandGeometry
    public internal(set) var isHovering = false
    /// La souris est sur l'aile droite et l'activité y a une action.
    public internal(set) var isHoveringTrailing = false
    /// Le bouton de la souris est enfoncé sur l'île fermée.
    public internal(set) var isPressed = false
    public internal(set) var openPanel: IslandPanel?
    /// Dernier panneau ouvert: il reste dessiné pendant que l'île se referme.
    private(set) var lastPanel: IslandPanel?
    /// La taille du contenu du panneau au départ: la forme fermée sur la forme ouverte.
    private(set) var panelScale = 1.0
    /// Vrai quand un panneau en remplace un autre: le contenu se croise dans le flou, sans changer de taille.
    private(set) var isSwapping = false
    /// L'étirement du panneau sous un balayage à deux doigts, en points; négatif vers le haut.
    private(set) var stretch: CGFloat = 0
    @ObservationIgnored private var swipe: CGFloat = 0
    /// Où se trouve un glisser de fichiers, de 0 (gauche du panneau) à 1; nil sans glisser.
    public internal(set) var dropPosition: CGFloat?

    @ObservationIgnored weak var model: IslandModel?

    /// La largeur mesurée du contenu de chaque aile, par clé de contenu.
    private(set) var contentWidths: [String: CGFloat] = [:]

    public init(geometry: IslandGeometry, model: IslandModel? = nil) {
        self.geometry = geometry
        self.model = model
    }

    // MARK: Balayage

    /// Les doigts avancent sur l'île ouverte, vers le bas si `distance` est positif.
    func swiped(by distance: CGFloat) {
        guard openPanel != nil else { return }
        swipe += distance
        withAnimation(IslandMotion.stretch) { stretch = Self.stretch(for: swipe) }
    }

    /// Les doigts se lèvent: vers le bas, le panneau suivant; vers le haut, l'île se referme (relevé:
    /// 75 points ne suffisent pas, 90 oui).
    func swipeEnded() {
        let distance = swipe
        swipe = 0
        if openPanel != nil, distance <= -Self.swipeThreshold { return close() }
        if let openPanel, distance >= Self.swipeThreshold, let panels = model?.panelCycle?(), let first = panels.first {
            let index = panels.firstIndex { $0.id == openPanel.id }
            let next = index.map { panels[($0 + 1) % panels.count] } ?? first
            if next.id != openPanel.id { return swap(to: next) }
        }
        withAnimation(IslandMotion.swap) { stretch = 0 }
    }

    static let swipeThreshold: CGFloat = 80

    /// Relevé: 0,5 à 1 point pour 24 points de geste, 2 pour 60, 7 pour 400.
    static func stretch(for distance: CGFloat) -> CGFloat { 10 * distance / (abs(distance) + 170) }

    private func swap(to panel: IslandPanel) {
        lastPanel = panel
        isSwapping = true
        withAnimation(IslandMotion.swap) {
            openPanel = panel
            stretch = 0
        }
        model?.panelChanged(self)
    }

    public func open(_ panel: IslandPanel) {
        lastPanel = panel
        isSwapping = false
        swipe = 0
        if openPanel == nil, let model {
            panelScale = min(1, frame(model).width / geometry.panelWidth)
        } else {
            panelScale = 1
        }
        withAnimation(IslandMotion.open) {
            openPanel = panel
            isPressed = false
        }
        model?.panelChanged(self)
    }

    public func close(keepingHover: Bool = false) {
        guard openPanel != nil else { return }
        isSwapping = false
        swipe = 0
        withAnimation(IslandMotion.close) {
            openPanel = nil
            stretch = 0
            dropPosition = nil
            if !keepingHover { isHovering = false }
        }
        model?.panelChanged(self)
    }

    /// La largeur du contenu d'une aile, mesurée à l'écran: l'aile prend cette largeur et deux marges.
    func measured(_ key: String, _ width: CGFloat) {
        let width = (width * 2).rounded(.up) / 2
        guard contentWidths[key] != width else { return }
        // Mesurée au premier affichage: du même ressort que l'arrivée, sinon la forme traîne derrière le contenu.
        withAnimation(model?.currentArrival ?? IslandMotion.wings) { contentWidths[key] = width }
    }

    /// La largeur des deux ailes: celle du contenu mesuré, sinon celle que l'activité annonce.
    func wingWidths(_ model: IslandModel) -> (leading: CGFloat, trailing: CGFloat)? {
        guard let wings = model.wings(geometry) else { return nil }
        let declared = wings.widths(geometry), margin = model.margin(geometry)
        func side(_ key: String?, _ declared: CGFloat) -> CGFloat {
            guard let key else { return 0 }
            guard let width = contentWidths[key] else { return declared }
            return width < 0.5 ? 0 : width + 2 * margin
        }
        return (side(model.leadingKey, declared.leading), side(model.trailingKey, declared.trailing))
    }

    func setHovering(_ hovering: Bool) {
        guard isHovering != hovering else { return }
        withAnimation(hovering ? IslandMotion.hover : IslandMotion.unhover) {
            isHovering = hovering
            if !hovering { isPressed = false; isHoveringTrailing = false }
        }
    }

    func setPressed(_ pressed: Bool) {
        guard isPressed != pressed else { return }
        withAnimation(IslandMotion.hover) { isPressed = pressed }
    }

    func frame(_ model: IslandModel) -> IslandFrame {
        var frame = IslandLayout.frame(
            geometry, wings: model.wings(geometry), widths: wingWidths(model), hovering: isHovering, pressed: isPressed,
            tallWidth: model.tallWidth(geometry), panelHeight: openPanel.map { $0.height() + stretch })
        if openPanel == nil {
            frame.width += abs(model.strain)
            frame.offset += model.strain / 2
        }
        return frame
    }
}

/// Reçoit les fichiers glissés sur l'île (la Tablette).
@MainActor
public protocol IslandDropTarget: AnyObject {
    /// Le panneau à ouvrir pour ces fichiers; nil s'ils ne sont pas acceptés.
    func islandPanel(forDropping files: [URL]) -> IslandPanel?
    /// `position`: de 0 (gauche du panneau) à 1 (droite).
    func islandDrop(_ files: [URL], at position: CGFloat) -> Bool
    /// Le glisser est reparti sans rien déposer.
    func islandDropCancelled()
}
