import AppKit
import MurmureKit
import Observation
import SwiftUI
import os

private let updateLog = Logger(subsystem: "com.dumelix.murmure", category: "update")

/// La mise à jour de l'app: regarde une fois par jour et installe seule, sauf si on le lui retire; elle
/// attend alors un clic. Commune à Murmure et à canif.
@MainActor
@Observable
public final class AppUpdates {
    public enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppRelease)
        case installing(AppRelease)
        case failed(String)
    }

    public private(set) var status: Status = .idle
    public let updater: AppUpdater
    public let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// Installer sans demander, quand le Mac ne sert pas. Oui par défaut.
    public var isAutomatic: Bool {
        didSet {
            defaults.set(isAutomatic, forKey: Self.automaticKey)
            installWhenQuiet()
        }
    }
    /// Faux pour une app compilée soi-même, sans certificat: aucune version publiée ne peut la remplacer.
    public let canInstallAlone: Bool
    static let automaticKey = "update.automatic"

    @ObservationIgnored private let lastCheckKey: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var daily: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isBusy: @MainActor () -> Bool = { false }

    /// - Parameter lastCheckKey: où l'app garde la date de la dernière recherche.
    public init(updater: AppUpdater, lastCheckKey: String, defaults: UserDefaults = .standard) {
        self.updater = updater
        self.lastCheckKey = lastCheckKey
        self.defaults = defaults
        isAutomatic = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
        canInstallAlone = AppUpdater.hasCertificate(Bundle.main.bundleURL)
    }

    /// Pour une app qui n'importe que MurmureUI.
    public convenience init(appName: String, repository: String, archiveName: String, lastCheckKey: String) {
        self.init(
            updater: AppUpdater(appName: appName, repository: repository, archiveName: archiveName), lastCheckKey: lastCheckKey)
    }

    /// La version plus récente trouvée sur GitHub, s'il y en a une.
    public var available: AppRelease? {
        if case .available(let release) = status { return release }
        return nil
    }

    /// Une recherche par jour, même si l'app reste ouverte des semaines.
    /// - Parameter isBusy: vrai quand relancer l'app interromprait quelque chose.
    public func start(isBusy: @escaping @MainActor () -> Bool = { false }) {
        guard daily == nil else { return }
        self.isBusy = isBusy
        daily = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func checkIfDue() {
        let last = defaults.object(forKey: lastCheckKey) as? Date ?? .distantPast
        guard Self.isDue(last: last, now: Date()) else { return }
        check(manual: false)
    }

    // MARK: Installation automatique

    /// Le temps sans souris ni clavier avant une installation automatique, en secondes.
    #if DEBUG
    nonisolated static let quietTime = ProcessInfo.processInfo.environment["ESSAI_REPOS"].flatMap(Double.init) ?? 120
    #else
    nonisolated static let quietTime: Double = 120
    #endif

    nonisolated static func isQuiet(idle: Double, isBusy: Bool) -> Bool { idle >= quietTime && !isBusy }

    /// Attend que le Mac ne serve pas, puis installe la version offerte et relance l'app.
    private func installWhenQuiet() {
        guard isAutomatic, canInstallAlone, available != nil, waiting == nil else { return }
        waiting = Task { [weak self] in
            while !Task.isCancelled, let self, isAutomatic, available != nil {
                if Self.isQuiet(idle: Self.idleTime, isBusy: isBusy()) {
                    install(manual: false)
                    break
                }
                try? await Task.sleep(for: .seconds(15))
            }
            self?.waiting = nil
        }
    }

    private static var idleTime: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    #if DEBUG
    /// Pour les essais seulement: une archive du disque à la place de GitHub. Absent des versions publiées.
    private static var trial: AppRelease? {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["ESSAI_MISE_A_JOUR"], let version = environment["ESSAI_VERSION"] else { return nil }
        let url = URL(fileURLWithPath: path)
        return AppRelease(version: version, notes: "", archiveURL: url, pageURL: url)
    }
    #else
    private static var trial: AppRelease? { nil }
    #endif

    nonisolated static func isDue(last: Date, now: Date) -> Bool { now.timeIntervalSince(last) > 86_400 }

    /// `manual` faux: un échec (pas de réseau) reste silencieux.
    public func check(manual: Bool) {
        switch status {
        case .checking, .installing: return
        default: break
        }
        if manual { status = .checking }
        // Un échec compte aussi: sans réseau ou sans release, on ne redemande pas toutes les heures.
        defaults.set(Date(), forKey: lastCheckKey)
        Task {
            do {
                let release = if let trial = Self.trial { trial } else { try await updater.latest() }
                if AppUpdater.isNewer(release.version, than: currentVersion) {
                    status = .available(release)
                    installWhenQuiet()
                } else if manual {
                    status = .upToDate
                }
            } catch {
                if manual { status = .failed(error.localizedDescription) }
            }
        }
    }

    /// Télécharge la version offerte, vérifie sa signature, remplace l'app et la relance.
    public func install() { install(manual: true) }

    /// `manual` faux: un échec laisse la version offerte, et l'app réessaie à la recherche suivante.
    private func install(manual: Bool) {
        guard case .available(let release) = status else { return }
        status = .installing(release)
        let installed = Bundle.main.bundleURL
        Task {
            do {
                try await updater.install(release, over: installed)
                updateLog.info("Mise à jour installée: \(release.version, privacy: .public)")
                relaunch(installed)
            } catch {
                updateLog.error("Mise à jour en échec: \(error.localizedDescription, privacy: .public)")
                status = manual ? .failed(error.localizedDescription) : .available(release)
            }
        }
    }

    /// Rouvre l'app une fois ce processus terminé, puis quitte.
    private func relaunch(_ app: URL) {
        let script = #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; open "$2""#
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

/// La section « Mise à jour » des réglages: la version, le bouton, les nouveautés, l'état.
public struct AppUpdateSection: View {
    @Bindable private var updates: AppUpdates

    public init(_ updates: AppUpdates) { self.updates = updates }

    public var body: some View {
        Section {
            LabeledContent("Version") {
                HStack(spacing: 8) {
                    Text(updates.currentVersion).foregroundStyle(.secondary)
                    switch updates.status {
                    case .checking, .installing:
                        ProgressView().controlSize(.small)
                    case .available(let release):
                        Button(tr("Installer la \(release.version)", "Install \(release.version)")) { updates.install() }
                    case .idle, .upToDate, .failed:
                        Button(tr("Rechercher", "Check Now")) { updates.check(manual: true) }
                    }
                }
            }
            if updates.canInstallAlone {
                Toggle(tr("Mises à jour automatiques", "Automatic updates"), isOn: $updates.isAutomatic)
            }
            if let release = updates.available, !release.notes.isEmpty {
                Text(release.notes)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } header: {
            Text(tr("Mise à jour", "Updates"))
        } footer: {
            switch updates.status {
            case .idle, .checking, .available:
                EmptyView()
            case .upToDate:
                Text(tr("C'est la dernière version.", "This is the latest version."))
            case .installing(let release):
                Text(tr("Installation de la \(release.version)…", "Installing \(release.version)…"))
            case .failed(let message):
                Text(message).foregroundStyle(.red)
            }
        }
    }
}
