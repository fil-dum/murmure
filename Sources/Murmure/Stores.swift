import AppKit
import Foundation
import MurmureKit
import Observation

enum AppFolder {
    static var url: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Murmure", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent(name)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url.appendingPathComponent(name), options: .atomic)
    }
}

// MARK: - Historique

struct HistoryItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var text: String
    var raw: String
    var appName: String?
    var words: Int
    var audioSeconds: Double
    var totalSeconds: Double
    /// "dictation", "translation" ou "file".
    var kind: String = "dictation"
}

enum HistoryRetention: Int, CaseIterable, Identifiable {
    case never = 0, day = 1, week = 7, month = 30, forever = -1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .never: tr("Ne rien garder", "Keep nothing")
        case .day: tr("1 jour", "1 day")
        case .week: tr("7 jours", "7 days")
        case .month: tr("30 jours", "30 days")
        case .forever: tr("Toujours", "Forever")
        }
    }
}

@MainActor
@Observable
final class HistoryStore {
    private(set) var items: [HistoryItem] = []
    private let file = "history.json"

    init() {
        items = AppFolder.load([HistoryItem].self, from: file) ?? []
        prune()
    }

    var retention: HistoryRetention {
        get {
            access(keyPath: \.items)
            let raw = UserDefaults.standard.object(forKey: SettingsKey.historyRetention) as? Int
            return raw.flatMap(HistoryRetention.init) ?? .month
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: SettingsKey.historyRetention)
            prune()
        }
    }

    func add(_ item: HistoryItem) {
        guard retention != .never else { return }
        items.insert(item, at: 0)
        save()
    }

    func remove(_ item: HistoryItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func search(_ query: String) -> [HistoryItem] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter { $0.text.localizedStandardContains(query) }
    }

    private func prune() {
        let retention = retention
        switch retention {
        case .forever: return
        case .never: items = []
        default:
            let limit = Date().addingTimeInterval(-Double(retention.rawValue) * 86_400)
            items.removeAll { $0.date < limit }
        }
        save()
    }

    private func save() {
        AppFolder.save(items, to: file)
    }
}

// MARK: - Dictionnaire perso

@MainActor
@Observable
final class DictionaryStore {
    var entries: [DictionaryEntry] = [] {
        didSet { AppFolder.save(entries, to: file) }
    }
    private let file = "dictionary.json"

    init() {
        entries = AppFolder.load([DictionaryEntry].self, from: file) ?? []
    }

    /// Importe un fichier texte: une entrée par ligne, « entendu = écrit » ou « entendu<TAB>écrit ».
    func importFile(_ url: URL) -> Int {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        var added = 0
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.contains("\t")
                ? line.split(separator: "\t", maxSplits: 1)
                : line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let heard = parts[0].trimmingCharacters(in: .whitespaces)
            let written = parts[1].trimmingCharacters(in: .whitespaces)
            guard !heard.isEmpty, !written.isEmpty,
                  !entries.contains(where: { $0.heard.caseInsensitiveCompare(heard) == .orderedSame })
            else { continue }
            entries.append(DictionaryEntry(heard: heard, written: written))
            added += 1
        }
        return added
    }
}

// MARK: - Statistiques

/// Cumul depuis l'installation. Indépendant de l'historique: l'effacer ne remet pas les compteurs à zéro.
struct Stats: Codable {
    var dictations = 0
    var words = 0
    var audioSeconds = 0.0
    var latencySeconds = 0.0
    var since = Date()

    /// Vitesse de frappe de référence pour estimer le temps gagné.
    static let typingWordsPerMinute = 40.0

    var averageLatency: Double { dictations > 0 ? latencySeconds / Double(dictations) : 0 }
    var wordsPerMinute: Double { audioSeconds > 0 ? Double(words) / (audioSeconds / 60) : 0 }
    /// Temps qu'il aurait fallu pour taper ces mots, moins le temps passé à les dicter.
    var savedSeconds: Double {
        max(0, Double(words) / Self.typingWordsPerMinute * 60 - audioSeconds - latencySeconds)
    }
}

@MainActor
@Observable
final class StatsStore {
    private(set) var stats: Stats
    private let file = "stats.json"

    init() {
        stats = AppFolder.load(Stats.self, from: file) ?? Stats()
    }

    func record(words: Int, audioSeconds: Double, latency: Double) {
        stats.dictations += 1
        stats.words += words
        stats.audioSeconds += audioSeconds
        stats.latencySeconds += latency
        AppFolder.save(stats, to: file)
    }

    func reset() {
        stats = Stats()
        AppFolder.save(stats, to: file)
    }
}

// MARK: - Modes par app

struct AppMode: Codable, Identifiable, Hashable {
    var bundleID: String
    var name: String
    var style: CleanupStyle

    var id: String { bundleID }
}

@MainActor
@Observable
final class AppModeStore {
    var modes: [AppMode] = [] {
        didSet { AppFolder.save(modes, to: file) }
    }
    private let file = "app-modes.json"

    /// Modes de départ, modifiables dans Réglages > Nettoyage.
    static let defaults: [AppMode] = [
        AppMode(bundleID: "com.apple.mail", name: "Mail", style: .formal),
        AppMode(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", style: .casual),
        AppMode(bundleID: "com.apple.Terminal", name: "Terminal", style: .raw),
        AppMode(bundleID: "com.anthropic.claudefordesktop", name: "Claude", style: .raw),
    ]

    init() {
        modes = AppFolder.load([AppMode].self, from: file) ?? Self.defaults
    }

    func style(for bundleID: String?) -> CleanupStyle? {
        guard let bundleID else { return nil }
        return modes.first { $0.bundleID == bundleID }?.style
    }
}
