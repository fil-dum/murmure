import AppKit
import MurmureKit
import Observation
import SwiftUI
import os

private let updateLog = Logger(subsystem: "com.dumelix.murmure", category: "update")

/// La mise à jour de l'app: regarde une fois par jour, n'installe que sur un clic. Commune à Murmure
/// et à canif.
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
    @ObservationIgnored private let lastCheckKey: String
    @ObservationIgnored private var daily: Task<Void, Never>?

    /// - Parameter lastCheckKey: où l'app garde la date de la dernière recherche.
    public init(updater: AppUpdater, lastCheckKey: String) {
        self.updater = updater
        self.lastCheckKey = lastCheckKey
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

    /// Une recherche par jour, même si l'app reste ouverte des semaines. N'installe rien.
    public func start() {
        guard daily == nil else { return }
        daily = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkIfDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        guard Self.isDue(last: last, now: Date()), available == nil else { return }
        check(manual: false)
    }

    nonisolated static func isDue(last: Date, now: Date) -> Bool { now.timeIntervalSince(last) > 86_400 }

    /// `manual` faux: un échec (pas de réseau) reste silencieux.
    public func check(manual: Bool) {
        switch status {
        case .checking, .installing: return
        default: break
        }
        if manual { status = .checking }
        // Un échec compte aussi: sans réseau ou sans release, on ne redemande pas toutes les heures.
        UserDefaults.standard.set(Date(), forKey: lastCheckKey)
        Task {
            do {
                let release = try await updater.latest()
                if AppUpdater.isNewer(release.version, than: currentVersion) {
                    status = .available(release)
                } else if manual {
                    status = .upToDate
                }
            } catch {
                if manual { status = .failed(error.localizedDescription) }
            }
        }
    }

    /// Télécharge la version offerte, vérifie sa signature, remplace l'app et la relance.
    public func install() {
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
                status = .failed(error.localizedDescription)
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
    private let updates: AppUpdates

    public init(_ updates: AppUpdates) { self.updates = updates }

    public var body: some View {
        let name = updates.updater.appName
        Section {
            LabeledContent("Version") {
                HStack(spacing: 8) {
                    Text(updates.currentVersion).foregroundStyle(.secondary)
                    switch updates.status {
                    case .checking, .installing:
                        ProgressView().controlSize(.small)
                    case .available(let release):
                        Button(tr("Installer la \(release.version) et relancer", "Install \(release.version) and Relaunch")) { updates.install() }
                    case .idle, .upToDate, .failed:
                        Button(tr("Rechercher une mise à jour", "Check for Updates")) { updates.check(manual: true) }
                    }
                }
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
            case .idle, .checking:
                Text(tr("\(name) regarde une fois par jour s'il y a une version plus récente sur GitHub. Rien ne s'installe sans un clic.", "\(name) checks GitHub once a day for a newer version. Nothing installs without a click."))
            case .upToDate:
                Text(tr("C'est la dernière version.", "This is the latest version."))
            case .available(let release):
                Text(tr("La version \(release.version) est offerte.", "Version \(release.version) is available."))
            case .installing(let release):
                Text(tr("Téléchargement et installation de la \(release.version)…", "Downloading and installing \(release.version)…"))
            case .failed(let message):
                Text(message).foregroundStyle(.red)
            }
        }
    }
}
