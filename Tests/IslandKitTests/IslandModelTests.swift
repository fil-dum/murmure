import SwiftUI
import Testing
@testable import IslandKit

/// Une horloge que le test avance à la main.
@MainActor
private final class Clock {
    final class Entry: IslandTimer {
        var at: Double, action: (() -> Void)?
        init(at: Double, action: @escaping () -> Void) { self.at = at; self.action = action }
        func cancel() { action = nil }
    }
    private var now = 0.0
    private var entries: [Entry] = []

    func schedule(_ delay: Double, _ action: @escaping @MainActor () -> Void) -> any IslandTimer {
        let entry = Entry(at: now + delay) { action() }
        entries.append(entry)
        return entry
    }

    func advance(_ seconds: Double) {
        let end = now + seconds
        while let next = entries.filter({ $0.action != nil && $0.at <= end }).min(by: { $0.at < $1.at }) {
            now = next.at
            let action = next.action
            next.action = nil
            action?()
        }
        now = end
    }
}

@MainActor
@Suite struct IslandModelTests {
    fileprivate let clock: Clock
    fileprivate let model: IslandModel

    init() {
        let clock = Clock()
        self.clock = clock
        model = IslandModel(schedule: { clock.schedule($0, $1) })
    }

    fileprivate func activity(_ id: String, _ priority: Int = 0, _ wings: IslandWings = .small) -> IslandActivity {
        IslandActivity(id: id, priority: priority, wings: wings) { EmptyView() } trailing: { EmptyView() }
    }
    fileprivate func panel(_ id: String) -> IslandPanel { IslandPanel(id: id) { EmptyView() } }

    @Test func highestPriorityWins() {
        model.set(activity("musique", 10))
        model.set(activity("evenement", 50))
        #expect(model.presented?.id == "evenement")
        model.remove("evenement")
        #expect(model.presented?.id == "musique")
        model.remove("musique")
        #expect(model.presented == nil)
    }

    @Test func mostRecentWinsWhenPreferred() {
        model.set(activity("evenement", 50))
        model.set(activity("musique", 10))
        model.prefersMostRecent = true
        #expect(model.presented?.id == "musique")
        // Mettre à jour une activité ne la rend pas plus récente.
        model.set(activity("evenement", 50))
        #expect(model.presented?.id == "musique")
    }

    @Test func noticePassesThenActivityReturns() {
        model.set(activity("musique", 10))
        model.notify(activity("appareil"), for: 5)
        #expect(model.presented?.id == "appareil")
        clock.advance(5)
        #expect(model.presented?.id == "musique")
    }

    @Test func differentWidthsChangeDirectly() {
        model.set(activity("musique", 10))
        model.notify(activity("volume", 0, .tight(37, 91)), for: 1.5, direct: true)
        #expect(model.presented?.id == "volume")
        #expect(model.wings(.notch) == .tight(37, 91))
    }

    @Test func wingsTakeTheMeasuredContentAndTwoMargins() {
        let screen = IslandScreen(geometry: .notch, model: model)
        model.set(activity("volume", 0, .tight(37, 91)))
        #expect(screen.frame(model).width == CGFloat(185 + 37 + 91))
        screen.measured("L:volume", 16)
        screen.measured("R:volume", 30)
        let frame = screen.frame(model)
        #expect(frame.width == CGFloat(185 + 38 + 52))
        // L'espace au repos reste centré sur l'encoche.
        #expect(frame.offset == CGFloat(7))
    }

    @Test func repeatedNoticeRestartsItsDuration() {
        model.notify(activity("volume"), for: 1.5, direct: true)
        clock.advance(1)
        model.notify(activity("volume"), for: 1.5, direct: true)
        clock.advance(1)
        #expect(model.presented?.id == "volume")
        clock.advance(0.6)
        #expect(model.presented == nil)
    }

    @Test func noticesWaitTheirTurnButDirectOnesDoNot() {
        model.notify(activity("charge"), for: 5)
        model.notify(activity("appareil"), for: 5)
        #expect(model.presented?.id == "charge")
        model.notify(activity("volume"), for: 1.5, direct: true)
        #expect(model.presented?.id == "volume")
        clock.advance(1.5)
        #expect(model.presented?.id == "appareil")
        clock.advance(5)
        #expect(model.presented == nil)
    }

    @Test func dictationHoldsNotices() {
        var dictation = activity("dictee", 100)
        dictation.holdsNotices = true
        model.set(activity("musique", 10))
        model.set(dictation)
        model.notify(activity("appareil"), for: 5)
        #expect(model.presented?.id == "dictee")
        clock.advance(20)
        #expect(model.presented?.id == "dictee")
        model.remove("dictee")
        #expect(model.presented?.id == "appareil")
        clock.advance(5)
        #expect(model.presented?.id == "musique")
    }

    @Test func dictationWinsEvenOverMostRecent() {
        var dictation = activity("dictee", 100)
        dictation.holdsNotices = true
        model.prefersMostRecent = true
        model.set(dictation)
        model.set(activity("musique", 10))
        #expect(model.presented?.id == "dictee")
    }

    @Test func noticesWaitForThePanelToClose() {
        let screen = IslandScreen(geometry: .notch, model: model)
        screen.open(panel("musique"))
        model.notify(activity("charge"), for: 5)
        #expect(model.presented == nil)
        screen.close()
        clock.advance(IslandMotion.closeDuration)
        #expect(model.presented?.id == "charge")
    }

    @Test func badgeWidensAnActivityButNotANotice() {
        model.setBadge(IslandBadge(count: 3, panel: panel("tablette")))
        #expect(model.wings(.notch) == .tight(0, 30))
        #expect(model.panelForClick()?.id == "tablette")
        model.set(activity("musique", 10))
        clock.advance(1)
        #expect(model.wings(.notch) == .smallWithBadge)
        model.notify(activity("appareil"), for: 5)
        clock.advance(1)
        #expect(model.wings(.notch) == .small)
    }

    @Test func swipingCyclesThroughThePanelsThenCloses() {
        let model = IslandModel(), screen = IslandScreen(geometry: .notch, model: model)
        model.panelCycle = { [self] in [panel("a"), panel("b")] }
        func swipe(_ distance: CGFloat) { screen.swiped(by: distance); screen.swipeEnded() }
        swipe(200)
        #expect(screen.openPanel == nil)
        screen.open(panel("a"))
        // Trop court: le panneau s'étire, puis revient.
        screen.swiped(by: 75)
        #expect(screen.stretch > 2 && screen.stretch < 4)
        #expect(screen.frame(model).height == 175 + screen.stretch)
        screen.swipeEnded()
        #expect(screen.openPanel?.id == "a" && screen.stretch == 0)
        swipe(90)
        #expect(screen.openPanel?.id == "b" && screen.isSwapping)
        swipe(90)
        #expect(screen.openPanel?.id == "a")
        swipe(-90)
        #expect(screen.openPanel == nil && !screen.isSwapping)
    }

    @Test func clickOpensTheActivityThenTheRestPanel() {
        model.restPanel = { IslandPanel(id: "repos") { EmptyView() } }
        #expect(model.panelForClick()?.id == "repos")
        var music = activity("musique", 10)
        music.panel = panel("p-musique")
        model.set(music)
        #expect(model.panelForClick()?.id == "p-musique")
    }
}

/// Les mesures de l'inventaire.
@Suite struct IslandLayoutTests {
    private func frame(_ g: IslandGeometry, _ w: IslandWings? = nil, hover: Bool = false, panel: CGFloat? = nil) -> IslandFrame {
        IslandLayout.frame(g, wings: w, hovering: hover, panelHeight: panel)
    }

    @Test func widthsMatchTheMeasurements() {
        #expect(frame(.notch).width == 185)
        #expect(frame(.notch, .small).width == 260)
        #expect(frame(.notch, .wide).width == 354)
        #expect(frame(.notch, .smallWithBadge).width == 306)
        #expect(frame(.pill, .small).width == 136)
        #expect(frame(.pill, .wide).width == 230)
        #expect(frame(.notch, panel: 175).width == 345)
        #expect(frame(.pill, panel: 175).width == 321)
    }

    @Test func pressingTightensTheIsland() {
        let pressed = IslandLayout.frame(.notch, wings: .small, hovering: true, pressed: true, panelHeight: nil)
        #expect(abs(pressed.width / frame(.notch, .small, hover: true).width - 0.984) < 0.001)
    }

    /// La grande taille descend sous l'encoche, sans ailes.
    @Test func theTallSizeHangsUnderTheNotch() {
        let notch = IslandLayout.frame(.notch, wings: .wide, hovering: false, tallWidth: 241, panelHeight: nil)
        #expect(notch.width == 241)
        #expect(notch.height == IslandGeometry.notch.rest.height + IslandGeometry.tallRow)
        let pill = IslandLayout.frame(.pill, wings: .wide, hovering: false, tallWidth: 206, panelHeight: nil)
        #expect(pill.width == 206)
        #expect(pill.height == IslandGeometry.tallRow)
    }

    @Test func hoverGrowsAsMeasured() {
        #expect(abs(frame(.notch, hover: true).width - 198) < 1)
        #expect(abs(frame(.notch, .small, hover: true).width - 279) < 1)
        #expect(abs(frame(.pill, hover: true).width - 78.5) < 0.5)
        #expect(frame(.notch, hover: true).height == 36)
        #expect(frame(.pill, hover: true).height == 28)
    }

    @Test func tightWingsShiftTheIslandButNotTheRestSpace() {
        let f = frame(.notch, .tight(37, 91))
        #expect(f.width == 313)
        // Le bord de l'aile gauche tombe à 37 pt de l'espace au repos.
        #expect(abs(f.offset - f.width / 2 + 129.5) < 0.01)
    }
}

@Suite struct IslandDisplayChoiceTests {
    @Test func choiceSurvivesStorage() {
        for choice in [IslandDisplayChoice.main, .all, .display("ABC")] {
            #expect(IslandDisplayChoice(stored: choice.stored) == choice)
        }
        #expect(IslandDisplayChoice(stored: nil) == .main)
    }

    @Test func unpluggedDisplayFallsBackToMain() {
        #expect(IslandDisplayChoice.display("B").resolve(["A", "B"], main: "A") == ["B"])
        #expect(IslandDisplayChoice.display("C").resolve(["A", "B"], main: "A") == ["A"])
        #expect(IslandDisplayChoice.all.resolve(["A", "B"], main: "A") == ["A", "B"])
    }
}

extension IslandModelTests {
    @Test func directNoticeClosesThePanel() {
        let screen = IslandScreen(geometry: .notch, model: model)
        screen.open(panel("calendrier"))
        model.notify(activity("volume", 0, .tight(37, 91)), for: 1.5, direct: true)
        #expect(screen.openPanel == nil)
        #expect(model.presented?.id == "volume")
    }

    /// Un avis arrivé pendant qu'un panneau est ouvert attend la fin du repli.
    @Test func waitingNoticeStartsOnceThePanelIsFolded() {
        let screen = IslandScreen(geometry: .notch, model: model)
        model.set(activity("claude"))
        screen.open(panel("claude"))
        model.notify(activity("fini"), for: 3)
        screen.close()
        clock.advance(0.2)
        model.set(activity("claude"))
        #expect(model.presented?.id == "claude")
        clock.advance(0.3)
        #expect(model.presented?.id == "fini")
        clock.advance(3)
        #expect(model.presented?.id == "claude")
    }
}

extension IslandModelTests {
    @Test func pushingPastTheEndStretchesOneSide() {
        let screen = IslandScreen(geometry: .notch, model: model)
        model.notify(activity("volume", 0, .tight(37, 91)), for: 1.5, direct: true)
        let rest = screen.frame(model)
        func sides() -> (left: CGFloat, right: CGFloat) {
            let f = screen.frame(model)
            return (f.offset - f.width / 2 - (rest.offset - rest.width / 2), f.offset + f.width / 2 - (rest.offset + rest.width / 2))
        }
        model.strain("volume", toward: .trailing)
        #expect(sides() == (0, 5))
        model.strain("volume", toward: .leading)
        #expect(sides() == (-5, 0))
        model.strain("volume", toward: nil)
        #expect(screen.frame(model) == rest)
        // Une autre activité à l'écran ne bouge pas.
        model.strain("luminosite", toward: .trailing)
        #expect(screen.frame(model) == rest)
    }
}

extension IslandModelTests {
    /// Murmure: au repos, l'île n'est ni visible ni cliquable; une activité ou un panneau la montre.
    @Test func restingIslandCanHide() {
        let screen = IslandScreen(geometry: .pill, model: model)
        #expect(!model.isConcealed(on: screen))
        model.hidesAtRest = true
        #expect(model.isConcealed(on: screen))
        screen.open(panel("depot"))
        #expect(!model.isConcealed(on: screen))
        screen.close()
        model.set(activity("dictation", 100))
        #expect(!model.isConcealed(on: screen))
    }

    /// Quand l'île s'ouvre ou se referme, le contenu des ailes reste à la même distance du bord noir.
    @Test(arguments: [IslandGeometry.notch, .pill]) func wingsKeepTheirDistanceToTheEdge(_ geometry: IslandGeometry) {
        for widths in [(leading: CGFloat(37.5), trailing: CGFloat(37.5)), (leading: 36, trailing: 78)] {
            for height in [nil, CGFloat(175)] {
                let frame = IslandLayout.frame(geometry, wings: .small, widths: widths, hovering: false, panelHeight: height)
                #expect(abs(frame.width / 2 - frame.offset - frame.innerLeading - widths.leading) < 0.01)
                #expect(abs(frame.width / 2 + frame.offset - frame.innerTrailing - widths.trailing) < 0.01)
            }
        }
    }
}
