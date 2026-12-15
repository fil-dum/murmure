import AppKit
import Foundation
import MurmureKit
import Observation

/// Le dossier où l'app hôte garde les données de la dictée.
struct DictationFolder {
    let url: URL

    init(url: URL) {
        self.url = url
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent(name)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let value = try? decoder.decode(type, from: data) { return value }
        // Fichier abîmé: on en garde une copie avant que l'app écrive par-dessus.
        let copy = url.appendingPathComponent(name + ".bak")
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: url.appendingPathComponent(name), to: copy)
        return nil
    }

    func save<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url.appendingPathComponent(name), options: .atomic)
    }
}

/// Les réglages de l'app, chaque clé précédée du préfixe de l'hôte.
struct PrefixedDefaults {
    let prefix: String
    private var store: UserDefaults { .standard }

    func register(defaults: [String: Any]) {
        store.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { (prefix + $0.key, $0.value) }))
    }
    func object(forKey key: String) -> Any? { store.object(forKey: prefix + key) }
    func string(forKey key: String) -> String? { store.string(forKey: prefix + key) }
    func bool(forKey key: String) -> Bool { store.bool(forKey: prefix + key) }
    func data(forKey key: String) -> Data? { store.data(forKey: prefix + key) }
    func array(forKey key: String) -> [Any]? { store.array(forKey: prefix + key) }
    func set(_ value: Any?, forKey key: String) { store.set(value, forKey: prefix + key) }
}

// MARK: - Historique

package struct HistoryItem: Codable, Identifiable, Hashable {
    package var id = UUID()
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

package enum HistoryRetention: Int, CaseIterable, Identifiable {
    case never = 0, day = 1, week = 7, month = 30, forever = -1

    package var id: Int { rawValue }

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
package final class HistoryStore {
    package private(set) var items: [HistoryItem] = []
    private let file = "history.json"
    private let folder: DictationFolder
    private let defaults: PrefixedDefaults

    init(folder: DictationFolder, defaults: PrefixedDefaults) {
        self.folder = folder
        self.defaults = defaults
        items = folder.load([HistoryItem].self, from: file) ?? []
        prune()
    }

    var retention: HistoryRetention {
        get {
            access(keyPath: \.items)
            let raw = defaults.object(forKey: SettingsKey.historyRetention) as? Int
            return raw.flatMap(HistoryRetention.init) ?? .month
        }
        set {
            defaults.set(newValue.rawValue, forKey: SettingsKey.historyRetention)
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
        let retention = retention, count = items.count
        switch retention {
        case .forever: return
        case .never: items = []
        default:
            let limit = Date().addingTimeInterval(-Double(retention.rawValue) * 86_400)
            items.removeAll { $0.date < limit }
        }
        if items.count != count { save() }
    }

    private func save() {
        folder.save(items, to: file)
    }
}

// MARK: - Dictionnaire perso

@MainActor
@Observable
package final class DictionaryStore {
    var entries: [DictionaryEntry] = [] {
        didSet { folder.save(entries, to: file) }
    }
    private let file = "dictionary.json"
    private let folder: DictationFolder

    init(folder: DictationFolder) {
        self.folder = folder
        entries = folder.load([DictionaryEntry].self, from: file) ?? []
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

    /// Ajoute une correction (ou remplace celle du même terme entendu).
    func add(heard: String, written: String, learned: Bool = false) {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !written.isEmpty else { return }
        if let index = entries.firstIndex(where: { $0.heard.caseInsensitiveCompare(heard) == .orderedSame }) {
            entries[index].written = written
            entries[index].learned = learned
        } else {
            entries.append(DictionaryEntry(heard: heard, written: written, learned: learned))
        }
    }

    func learn(_ pair: LearnedPair) {
        add(heard: pair.heard, written: pair.written, learned: true)
    }
}

// MARK: - Mots appris

/// Une correction vue au moins une fois, pas encore au dictionnaire.
struct LearnedCandidate: Codable, Identifiable, Hashable {
    var id = UUID()
    var pair: LearnedPair
    var count = 1
    var lastSeen = Date()
}

/// Qui décide d'ajouter un mot appris au dictionnaire.
enum LearningMode: String, CaseIterable, Identifiable {
    case propose, automatic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .propose: tr("Me les proposer", "Suggest them to me")
        case .automatic: tr("Les ajouter seuls", "Add them automatically")
        }
    }
}

@MainActor
@Observable
package final class LearningStore {
    /// Vues avant de devenir une proposition (ou d'entrer seules au dictionnaire).
    static let threshold = 2
    /// Sans choix de l'utilisateur, l'app propose les deux premières semaines, puis ajoute seul.
    static let proposalPeriod: TimeInterval = 14 * 86_400

    private(set) var candidates: [LearnedCandidate] = []
    private(set) var ignored: [LearnedPair] = []
    private let file = "learning.json"
    private let folder: DictationFolder
    private let defaults: PrefixedDefaults
    private var revision = 0

    private struct Saved: Codable {
        var candidates: [LearnedCandidate]
        var ignored: [LearnedPair]
    }

    init(folder: DictationFolder, defaults: PrefixedDefaults) {
        self.folder = folder
        self.defaults = defaults
        let saved = folder.load(Saved.self, from: file)
        candidates = saved?.candidates ?? []
        ignored = saved?.ignored ?? []
        if defaults.object(forKey: SettingsKey.learningSince) == nil {
            defaults.set(Date(), forKey: SettingsKey.learningSince)
        }
    }

    var enabled: Bool {
        get { access(keyPath: \.revision); return defaults.bool(forKey: SettingsKey.learnFromEdits) }
        set { defaults.set(newValue, forKey: SettingsKey.learnFromEdits); revision += 1 }
    }

    var mode: LearningMode {
        get {
            access(keyPath: \.revision)
            if let raw = defaults.string(forKey: SettingsKey.learningMode), let mode = LearningMode(rawValue: raw) {
                return mode
            }
            let since = defaults.object(forKey: SettingsKey.learningSince) as? Date ?? Date()
            return Date().timeIntervalSince(since) > Self.proposalPeriod ? .automatic : .propose
        }
        set { defaults.set(newValue.rawValue, forKey: SettingsKey.learningMode); revision += 1 }
    }

    /// Les corrections vues assez souvent pour être proposées.
    var proposals: [LearnedCandidate] {
        candidates.filter { $0.count >= Self.threshold }.sorted { $0.lastSeen > $1.lastSeen }
    }

    /// Compte les corrections d'une surveillance. Celles déjà au dictionnaire ou ignorées sont
    /// laissées de côté; en mode automatique, celles qui atteignent le seuil y entrent.
    func record(_ pairs: [LearnedPair], dictionary: DictionaryStore) {
        for pair in pairs {
            if ignored.contains(where: { $0.matches(pair) }) { continue }
            if dictionary.entries.contains(where: {
                $0.heard.caseInsensitiveCompare(pair.heard) == .orderedSame && $0.written == pair.written
            }) { continue }
            if let index = candidates.firstIndex(where: { $0.pair.matches(pair) }) {
                candidates[index].count += 1
                candidates[index].lastSeen = Date()
            } else {
                candidates.append(LearnedCandidate(pair: pair))
            }
            log.info("Correction vue: \(pair.heard, privacy: .private) → \(pair.written, privacy: .private)")
        }
        if mode == .automatic {
            for candidate in proposals { accept(candidate, into: dictionary) }
        }
        // Les vieilles corrections vues une seule fois s'oublient après 60 jours.
        let limit = Date().addingTimeInterval(-60 * 86_400)
        candidates.removeAll { $0.count < Self.threshold && $0.lastSeen < limit }
        save()
    }

    func accept(_ candidate: LearnedCandidate, into dictionary: DictionaryStore) {
        dictionary.learn(candidate.pair)
        candidates.removeAll { $0.id == candidate.id }
        save()
    }

    func ignore(_ candidate: LearnedCandidate) {
        ignored.append(candidate.pair)
        candidates.removeAll { $0.id == candidate.id }
        save()
    }

    private func save() {
        folder.save(Saved(candidates: candidates, ignored: ignored), to: file)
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
package final class StatsStore {
    private(set) var stats: Stats
    private let file = "stats.json"
    private let folder: DictationFolder

    init(folder: DictationFolder) {
        self.folder = folder
        stats = folder.load(Stats.self, from: file) ?? Stats()
    }

    func record(words: Int, audioSeconds: Double, latency: Double) {
        stats.dictations += 1
        stats.words += words
        stats.audioSeconds += audioSeconds
        stats.latencySeconds += latency
        folder.save(stats, to: file)
    }

    func reset() {
        stats = Stats()
        folder.save(stats, to: file)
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
package final class AppModeStore {
    var modes: [AppMode] = [] {
        didSet { folder.save(modes, to: file) }
    }
    private let file = "app-modes.json"
    private let folder: DictationFolder

    /// Modes de départ, modifiables dans Réglages > Nettoyage.
    static let initialModes: [AppMode] = [
        AppMode(bundleID: "com.apple.mail", name: "Mail", style: .formal),
        AppMode(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", style: .casual),
        AppMode(bundleID: "com.apple.Terminal", name: "Terminal", style: .raw),
        AppMode(bundleID: "com.anthropic.claudefordesktop", name: "Claude", style: .raw),
    ]

    init(folder: DictationFolder) {
        self.folder = folder
        modes = folder.load([AppMode].self, from: file) ?? Self.initialModes
    }

    func style(for bundleID: String?) -> CleanupStyle? {
        guard let bundleID else { return nil }
        return modes.first { $0.bundleID == bundleID }?.style
    }
}
