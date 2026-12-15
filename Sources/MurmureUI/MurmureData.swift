import Foundation
import MurmureKit

/// Ce que l'app autonome Murmure a enregistré sur ce Mac, repris une seule fois par canif. Tout est
/// copié: rien n'est effacé ni modifié chez Murmure.
public enum MurmureData {
    public static let bundleID = "com.dumelix.murmure"
    static let folder = URL.applicationSupportDirectory.appendingPathComponent("Murmure", isDirectory: true)
    private static let files = ["history.json", "dictionary.json", "learning.json", "stats.json", "app-modes.json"]
    private static let keys = [
        SettingsKey.triggerKey, SettingsKey.triggerKeyCodes, SettingsKey.translateKeyCode, SettingsKey.translateKey,
        SettingsKey.translateLanguage, SettingsKey.outputLanguage, SettingsKey.engine, SettingsKey.cleanupEnabled,
        SettingsKey.defaultStyle, SettingsKey.pauseMedia, SettingsKey.microphoneUID, SettingsKey.avoidBluetoothMic,
        SettingsKey.historyRetention, SettingsKey.pasteLastCombo, SettingsKey.paletteCombo, SettingsKey.notchWaveform,
        SettingsKey.structureText, SettingsKey.learnFromEdits, SettingsKey.learningMode, SettingsKey.learningSince,
        SettingsKey.approximateMatching,
    ]

    /// Copie les données et les réglages vers l'app hôte. Sans effet après la première fois, ou si
    /// l'hôte a déjà ses propres données.
    public static func importOnce(into folder: URL, prefix: String) {
        copy(
            from: self.folder, settings: UserDefaults.standard.persistentDomain(forName: bundleID) ?? [:],
            to: folder, defaults: .standard, prefix: prefix)
    }

    static func copy(from source: URL, settings: [String: Any], to folder: URL, defaults: UserDefaults, prefix: String) {
        let flag = prefix + "importedFromMurmure", manager = FileManager.default
        // Pas de Murmure sur ce Mac: on regardera de nouveau, il peut y arriver plus tard.
        guard !defaults.bool(forKey: flag), manager.fileExists(atPath: source.path) || !settings.isEmpty else { return }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in files {
                let origin = source.appendingPathComponent(file), target = folder.appendingPathComponent(file)
                guard manager.fileExists(atPath: origin.path), !manager.fileExists(atPath: target.path) else { continue }
                try manager.copyItem(at: origin, to: target)
            }
        } catch {
            // Une copie ratée: on recommencera au prochain lancement.
            log.error("Reprise de Murmure: \(error.localizedDescription, privacy: .public)")
            return
        }
        defaults.set(true, forKey: flag)
        for key in keys where defaults.object(forKey: prefix + key) == nil {
            if let value = settings[key] { defaults.set(value, forKey: prefix + key) }
        }
        // Les touches que Murmure propose d'office ne sont pas dans ses réglages: on les garde aussi.
        if settings[SettingsKey.translateKeyCode] == nil, settings[SettingsKey.translateKey] == nil {
            defaults.set(Int(TriggerKey.rightOption.keyCode), forKey: prefix + SettingsKey.translateKeyCode)
        }
        for (key, combo) in [
            (SettingsKey.pasteLastCombo, DictationCenter.defaultPasteLast), (SettingsKey.paletteCombo, DictationCenter.defaultPalette),
        ] where settings[key] == nil {
            defaults.set(try? JSONEncoder().encode(combo), forKey: prefix + key)
        }
    }
}
