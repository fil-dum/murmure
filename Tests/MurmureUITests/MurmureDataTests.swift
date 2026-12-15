import Foundation
import MurmureKit
import Testing
@testable import MurmureUI

/// canif reprend une seule fois les données de Murmure, sans toucher aux originaux.
@Suite struct MurmureDataTests {
    private let source: URL, target: URL, defaults: UserDefaults, suite = "murmure-data-\(UUID().uuidString)"

    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        source = root.appendingPathComponent("source")
        target = root.appendingPathComponent("target")
        defaults = try #require(UserDefaults(suiteName: suite))
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("[1]".utf8).write(to: source.appendingPathComponent("history.json"))
    }

    private func copy(_ settings: [String: Any] = [:]) {
        MurmureData.copy(from: source, settings: settings, to: target, defaults: defaults, prefix: "d.")
    }

    private func history() throws -> String {
        try String(contentsOf: target.appendingPathComponent("history.json"), encoding: .utf8)
    }

    @Test func copiesFilesAndSettingsOnce() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        copy(["engine": "whisper", "triggerKeyCodes": [63, 105], "sounds": true])
        #expect(try history() == "[1]")
        #expect(defaults.string(forKey: "d.engine") == "whisper")
        #expect(defaults.array(forKey: "d.triggerKeyCodes") as? [Int] == [63, 105])
        // Aucun son dans canif.
        #expect(defaults.object(forKey: "d.sounds") == nil)

        try Data("[2]".utf8).write(to: source.appendingPathComponent("history.json"))
        copy(["engine": "apple"])
        #expect(try history() == "[1]")
        #expect(defaults.string(forKey: "d.engine") == "whisper")
        #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("history.json").path))
    }

    @Test func keepsTheKeysMurmureSuggests() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        copy()
        #expect(defaults.integer(forKey: "d.translateKeyCode") == 61)
        let data = try #require(defaults.data(forKey: "d.paletteCombo"))
        #expect(try JSONDecoder().decode(KeyCombo.self, from: data).keyCode == 49)
    }

    @Test func keepsExistingData() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("[9]".utf8).write(to: target.appendingPathComponent("history.json"))
        copy(["translateKeyCode": -1])
        #expect(try history() == "[9]")
        #expect(defaults.integer(forKey: "d.translateKeyCode") == -1)
    }
}
