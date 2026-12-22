import Foundation
import MurmureKit
import Testing
@testable import MurmureUI

/// La mise à jour automatique: oui par défaut, et jamais pendant que le Mac sert.
@MainActor
@Suite struct AppUpdatesTests {
    @Test func automaticUnlessTurnedOff() throws {
        let suite = "murmure-maj-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = AppUpdates(updater: .murmure, lastCheckKey: "derniere", defaults: defaults)
        #expect(updates.isAutomatic)
        updates.isAutomatic = false
        #expect(!AppUpdates(updater: .murmure, lastCheckKey: "derniere", defaults: defaults).isAutomatic)
    }

    @Test func waitsUntilTheMacIsUnused() {
        #expect(AppUpdates.isQuiet(idle: 130, isBusy: false))
        #expect(!AppUpdates.isQuiet(idle: 30, isBusy: false))
        #expect(!AppUpdates.isQuiet(idle: 3000, isBusy: true))
    }

    @Test func looksOnceADay() {
        let now = Date()
        #expect(AppUpdates.isDue(last: now.addingTimeInterval(-90_000), now: now))
        #expect(!AppUpdates.isDue(last: now.addingTimeInterval(-3600), now: now))
    }
}
