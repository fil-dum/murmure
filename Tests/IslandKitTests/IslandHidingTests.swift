import Testing
@testable import IslandKit

@Suite struct IslandHidingTests {
    @Test func onlyFullscreenSpacesCount() {
        let list: [[String: Any]] = [
            ["Display Identifier": "A", "Current Space": ["type": 4]],
            ["Display Identifier": "B", "Current Space": ["type": 0]],
        ]
        #expect(IslandSurroundings.fullscreenDisplays(in: list, main: "B") == ["A"])
    }

    @Test func sharedSpacesUseTheMainDisplay() {
        let list: [[String: Any]] = [["Display Identifier": "Main", "Current Space": ["type": 4]]]
        #expect(IslandSurroundings.fullscreenDisplays(in: list, main: "B") == ["B"])
    }

    @Test func gamesAreKnownByTheirCategory() {
        #expect(IslandSurroundings.isGame(["LSApplicationCategoryType": "public.app-category.games"]))
        #expect(IslandSurroundings.isGame(["LSApplicationCategoryType": "public.app-category.puzzle-games"]))
        #expect(!IslandSurroundings.isGame(["LSApplicationCategoryType": "public.app-category.music"]))
        #expect(!IslandSurroundings.isGame(nil))
    }
}
