import AppKit
import SwiftUI

/// Les fenêtres de l'île: une par écran choisi. Chacune est un panneau transparent au-dessus de
/// la barre de menus, qui ne prend jamais le focus et laisse passer la souris partout, sauf sur
/// l'île elle-même.
@MainActor
public final class IslandWindowController {
    public let model: IslandModel
    public var display: IslandDisplayChoice = .main { didSet { if oldValue != display { layout() } } }
    /// Seulement les écrans à encoche (vraie ou simulée): pas de pilule.
    public var notchOnly = false { didSet { if oldValue != notchOnly { layout() } } }
    public var simulatesNotch = false { didSet { if oldValue != simulatesNotch { layout() } } }

    public var hiding: IslandHidingRules = [] { didSet { if oldValue != hiding { updateHiding() } } }

    /// L'île passe au-dessus de l'écran verrouillé, et n'y est cachée par aucune règle.
    public var aboveLockScreen = false {
        didSet {
            guard oldValue != aboveLockScreen else { return }
            for window in windows.values { window.setAboveLockScreen(aboveLockScreen) }
            updateHiding()
        }
    }

    private var windows: [String: IslandWindow] = [:]
    private var observers: [NSObjectProtocol] = []
    private var monitors: [Any] = []
    /// Tant que la souris est sur l'île, sa fenêtre capte les événements: on relit la position.
    private var tracking: Timer?
    private var dragWatch: Timer?
    /// Le compteur du presse-papiers de glisser au moment du clic: s'il change pendant que le
    /// bouton reste enfoncé, un glisser a commencé.
    private var dragChangeCount = 0

    public init(model: IslandModel) {
        self.model = model
    }

    public func start() {
        layout()
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.layout() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observe(workspace, name) { [weak self] in self?.updateHiding() }
        }

        // Les événements de souris des autres apps se lisent sans permission.
        watch([.mouseMoved, .leftMouseDragged]) { [weak self] in self?.update() }
        watch(.leftMouseDown) { [weak self] in self?.mouseDown() }
    }

    public var screens: [IslandScreen] { windows.values.map(\.screen) }
    public func screen(for id: String) -> IslandScreen? { windows[id]?.screen }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated(action)
        })
    }

    private func watch(_ mask: NSEvent.EventTypeMask, _ action: @escaping @MainActor () -> Void) {
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in MainActor.assumeIsolated(action) }) {
            monitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated(action)
            return event
        }) { monitors.append(m) }
    }

    // MARK: Écrans

    private func layout() {
        let available = Dictionary(NSScreen.screens.map { ($0.stableID, $0) }, uniquingKeysWith: { a, _ in a })
        let wanted = display.resolve(NSScreen.screens.map(\.stableID), main: NSScreen.screens.first?.stableID)
            .filter { !notchOnly || available[$0]?.islandGeometry(simulated: simulatesNotch).isPill == false }
        for (id, window) in windows where !wanted.contains(id) {
            window.screen.close()
            window.orderOut()
            windows[id] = nil
        }
        for id in wanted {
            guard let screen = available[id] else { continue }
            let geometry = screen.islandGeometry(simulated: simulatesNotch)
            let window = windows[id] ?? IslandWindow(model: model, geometry: geometry)
            windows[id] = window
            window.place(on: screen, geometry: geometry)
            window.setAboveLockScreen(aboveLockScreen)
        }
        updateHiding()
    }

    private func updateHiding() {
        let fullscreen = hiding.contains(.fullscreen)
            ? IslandSurroundings.fullscreenDisplays(main: NSScreen.screens.first?.stableID) : []
        let game = hiding.contains(.games) && IslandSurroundings.gameInFront
        for (id, window) in windows {
            window.setHidden(!aboveLockScreen && (game || fullscreen.contains(id)))
            window.setSharing(hidden: hiding.contains(.screenCapture))
            window.setHiddenInMissionControl(hiding.contains(.missionControl))
        }
    }

    // MARK: Souris

    private func update() {
        let mouse = NSEvent.mouseLocation
        var active = false
        for window in windows.values { if window.mouseMoved(to: mouse) { active = true } }
        if active, tracking == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
            RunLoop.main.add(timer, forMode: .common)
            tracking = timer
        } else if !active {
            tracking?.invalidate()
            tracking = nil
        }
    }

    private func mouseDown() {
        guard model.dropTarget != nil else { return }
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        guard dragWatch == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchDrag() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragWatch = timer
    }

    /// Un glisser de fichiers est en cours: les fenêtres se préparent à le recevoir.
    private func watchDrag() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            dragWatch?.invalidate()
            dragWatch = nil
            for window in windows.values { window.expectsDrop = false }
            update()
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != dragChangeCount, !model.keepsPanelOpen else { return }
        dragChangeCount = pasteboard.changeCount
        if pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            for window in windows.values { window.expectsDrop = true }
        }
    }
}

/// Une fenêtre de l'île, sur un écran.
@MainActor
final class IslandWindow {
    let screen: IslandScreen
    private let model: IslandModel
    private let panel: NSPanel
    private let container: IslandContainerView
    /// Assez grande pour le panneau le plus haut, son rebond, son ombre et son flou.
    static let size = CGSize(width: 620, height: 320)

    /// Un glisser de fichiers est en cours quelque part: la fenêtre doit capter la souris.
    var expectsDrop = false { didSet { if expectsDrop { panel.ignoresMouseEvents = false } } }

    init(model: IslandModel, geometry: IslandGeometry) {
        self.model = model
        screen = IslandScreen(geometry: geometry, model: model)
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true

        container = IslandContainerView(model: model, screen: screen)
        container.registerForDraggedTypes([.fileURL])
        let view = ZStack(alignment: .top) {
            IslandBlurLayer(model: model, screen: screen)
            IslandView(model: model, screen: screen)
        }
        let hosting = IslandHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: Self.size)
        hosting.autoresizingMask = [.width, .height]
        container.frame = hosting.frame
        container.addSubview(hosting)
        panel.contentView = container
        container.owner = self
    }

    func place(on target: NSScreen, geometry: IslandGeometry) {
        if screen.geometry != geometry {
            screen.close()
            screen.geometry = geometry
        }
        panel.setFrame(
            CGRect(
                x: target.frame.midX - Self.size.width / 2, y: target.frame.maxY - Self.size.height,
                width: Self.size.width, height: Self.size.height),
            display: true)
        panel.orderFrontRegardless()
    }

    private(set) var isHidden = false

    func setHidden(_ hidden: Bool) {
        guard hidden != isHidden else { return }
        isHidden = hidden
        if hidden {
            screen.close()
            panel.ignoresMouseEvents = true
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = hidden ? 0 : 1
        }
    }

    func setSharing(hidden: Bool) {
        let type: NSWindow.SharingType = hidden ? .none : .readOnly
        if panel.sharingType != type { panel.sharingType = type }
    }

    /// Une fenêtre « passagère » disparaît dans Mission Control; une fenêtre « fixe » y reste.
    func setHiddenInMissionControl(_ hidden: Bool) {
        let behavior: NSWindow.CollectionBehavior = [
            .canJoinAllSpaces, hidden ? .transient : .stationary, .fullScreenAuxiliary, .ignoresCycle]
        if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
    }

    private var isAboveLockScreen = false

    func setAboveLockScreen(_ above: Bool) {
        guard above != isAboveLockScreen else { return }
        isAboveLockScreen = above
        if above {
            IslandLockScreen.raise(panel)
        } else {
            IslandLockScreen.lower(panel)
            panel.orderFrontRegardless()
        }
    }

    func orderOut() { panel.orderOut(nil) }

    /// L'île en coordonnées d'écran, telle qu'elle est à l'instant.
    var islandRect: CGRect { screenRect(screen.frame(model)) }

    private func screenRect(_ frame: IslandFrame) -> CGRect {
        CGRect(
            x: panel.frame.midX + frame.offset - frame.width / 2,
            y: panel.frame.maxY - screen.geometry.topInset - frame.height,
            width: frame.width, height: frame.height)
    }

    /// Vrai tant que la souris est sur l'île: il faut alors relire sa position.
    func mouseMoved(to mouse: CGPoint) -> Bool {
        guard !expectsDrop, !isHidden else { return false }
        if model.keepsPanelOpen { return true }
        let inside = Self.contains(islandRect, mouse) && !model.isConcealed(on: screen)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if screen.openPanel != nil {
            if !inside { screen.close() }
        } else {
            // Seulement à l'arrivée sur l'île: un panneau refermé par un avis ne se rouvre pas seul.
            let arrives = inside && !screen.isHovering
            screen.setHovering(inside)
            let onAction = inside && isOnTrailingAction(mouse)
            if screen.isHoveringTrailing != onAction { screen.isHoveringTrailing = onAction }
            // L'aile qui porte un bouton ne l'ouvre pas: on vient y cliquer.
            if arrives, !onAction, model.opensOnHover, let target = model.panelForClick() { screen.open(target) }
        }
        return inside
    }

    /// Comme `CGRect.contains`, mais jusqu'au bord de l'écran: la souris bute contre le haut, et
    /// la pilule s'en détache de 2,5 pt.
    private static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY + 4
    }

    /// La souris est sur l'aile droite d'une activité qui y a une action.
    private func isOnTrailingAction(_ mouse: CGPoint) -> Bool {
        guard screen.openPanel == nil, model.presented?.trailingAction != nil,
              let trailing = screen.wingWidths(model)?.trailing, trailing > 0 else { return false }
        // Le nombre de fichiers, au bout de l'aile, garde son clic.
        if model.showsBadge(with: model.presented), mouse.x >= islandRect.maxX - 26 { return false }
        return mouse.x >= islandRect.maxX - trailing
    }

    /// Un clic sur l'île fermée: le nombre de fichiers ouvre la Tablette, l'aile droite fait son
    /// action s'il y en a une, le reste ouvre l'activité.
    func clickedClosedIsland(at mouse: CGPoint) {
        if isOnTrailingAction(mouse), let action = model.presented?.trailingAction {
            action()
            return
        }
        let onBadge = model.showsBadge(with: model.presented) && mouse.x >= islandRect.maxX - 26
        let target = onBadge ? model.badge?.panel : model.panelForClick()
        if let target { screen.open(target) }
    }

    /// Près de l'île: où un glisser de fichiers l'ouvre.
    var dropZone: CGRect {
        screen.openPanel == nil ? islandRect.insetBy(dx: -50, dy: -36) : islandRect
    }
}

/// Le flou, sous l'île, seulement quand le panneau est ouvert.
private struct IslandBlurLayer: View {
    let model: IslandModel
    let screen: IslandScreen

    var body: some View {
        let height = screen.openPanel?.height() ?? 175
        let width = screen.geometry.panelWidth
        let size = IslandWindow.size
        IslandBackdropBlur(mask: model.blursAroundPanel ? IslandBlurMasks.mask(
            size: size,
            panel: CGRect(x: (size.width - width) / 2, y: screen.geometry.topInset, width: width, height: height),
            radius: screen.geometry.isPill ? 38 : 34) : nil)
            .opacity(model.blursAroundPanel && screen.openPanel != nil ? 1 : 0)
            .allowsHitTesting(false)
    }
}

/// Garde les masques du flou déjà calculés (un par hauteur de panneau).
@MainActor
enum IslandBlurMasks {
    private static var cache: [String: CGImage] = [:]

    static func mask(size: CGSize, panel: CGRect, radius: CGFloat) -> CGImage? {
        let key = "\(panel)"
        if let known = cache[key] { return known }
        let image = IslandBackdropBlur.mask(size: size, panel: panel, radius: radius)
        cache[key] = image
        return image
    }
}

private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    // La fenêtre n'est jamais active: le premier clic doit compter.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Le fond de la fenêtre: les clics sur l'île fermée, et les glisser de fichiers.
@MainActor
final class IslandContainerView: NSView {
    private let model: IslandModel
    private let screen: IslandScreen
    weak var owner: IslandWindow?
    private var files: [URL] = []
    private var accepted = false

    init(model: IslandModel, screen: IslandScreen) {
        self.model = model
        self.screen = screen
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Un balayage à deux doigts sur le panneau ouvert. Le sens est celui des doigts, que le défilement
    /// « naturel » soit activé ou non. La molette d'une souris et l'élan ne comptent pas (relevé).
    override func scrollWheel(with event: NSEvent) {
        guard screen.openPanel != nil, !event.phase.isEmpty else { return }
        if event.phase.contains(.changed), abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            screen.swiped(by: event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY)
        } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            screen.swipeEnded()
        }
    }

    /// Fermée, l'île est un seul bouton; ouverte, le panneau reçoit ses clics.
    override func hitTest(_ point: NSPoint) -> NSView? {
        screen.openPanel == nil ? self : super.hitTest(point)
    }

    /// Le panneau s'ouvre au relâchement, comme l'original.
    override func mouseDown(with event: NSEvent) {
        if screen.openPanel == nil { screen.setPressed(true) }
    }

    override func mouseUp(with event: NSEvent) {
        guard screen.isPressed else { return }
        owner?.clickedClosedIsland(at: NSEvent.mouseLocation)
        screen.setPressed(false)
    }

    // MARK: Glisser entrant

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Un glisser parti de l'île elle-même ne s'y redépose pas.
        files = sender.draggingSource == nil
            ? sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            : []
        return track(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { track(sender) }

    private func track(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files.isEmpty, let owner else { return [] }
        let mouse = NSEvent.mouseLocation
        guard owner.dropZone.contains(mouse) || (mouse.y >= owner.dropZone.maxY && accepted) else {
            leave()
            return []
        }
        if !accepted {
            guard let panel = model.dropTarget?.islandPanel(forDropping: files) else { return [] }
            accepted = true
            screen.dropPosition = position(mouse)
            screen.open(panel)
        }
        screen.dropPosition = position(mouse)
        let mask = sender.draggingSourceOperationMask
        return [.copy, .link, .generic, .move].first { mask.contains($0) } ?? []
    }

    private func position(_ mouse: CGPoint) -> CGFloat {
        let width = screen.geometry.panelWidth
        guard let frame = window?.frame else { return 0.5 }
        return min(1, max(0, (mouse.x - frame.midX) / width + 0.5))
    }

    private func leave() {
        guard accepted else { return }
        accepted = false
        screen.close()
        model.dropTarget?.islandDropCancelled()
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        leave()
        files = []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accepted }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let position = screen.dropPosition ?? 0.5
        accepted = false
        screen.dropPosition = nil
        defer { files = [] }
        return model.dropTarget?.islandDrop(files, at: position) ?? false
    }
}
