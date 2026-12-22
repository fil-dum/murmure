import Foundation
import Security

/// Une version publiée sur GitHub.
public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var notes: String
    public var archiveURL: URL
    public var pageURL: URL

    public init(version: String, notes: String, archiveURL: URL, pageURL: URL) {
        self.version = version
        self.notes = notes
        self.archiveURL = archiveURL
        self.pageURL = pageURL
    }
}

public enum UpdateError: LocalizedError, Equatable {
    case noRelease
    case download
    /// Avec le nom de l'app.
    case badArchive(String)
    case signatureMismatch
    case notNewer
    case translocated(String)
    case notWritable(String)

    public var errorDescription: String? {
        switch self {
        case .noRelease: tr("Aucune version publiée n'a été trouvée.", "No published version was found.")
        case .download: tr("Téléchargement impossible. La connexion est peut-être coupée.", "Download failed. The connection may be down.")
        case .badArchive(let app): tr("L'archive téléchargée ne contient pas \(app).", "The downloaded archive does not contain \(app).")
        case .signatureMismatch: tr("La version téléchargée n'est pas signée comme celle-ci: rien n'a été installé.", "The downloaded version is not signed like this one: nothing was installed.")
        case .notNewer: tr("La version téléchargée n'est pas plus récente.", "The downloaded version is not newer.")
        case .translocated(let app): tr("\(app) doit être dans le dossier Applications. Une fois déplacé et rouvert, la mise à jour marchera.", "\(app) must be in the Applications folder. Once moved and reopened, the update will work.")
        case .notWritable(let app): tr("\(app) ne peut pas se remplacer à cet endroit. La nouvelle version se télécharge à la main, sur GitHub.", "\(app) cannot replace itself at this location. Download the new version from GitHub.")
        }
    }
}

/// Mise à jour d'une app depuis ses releases GitHub: la dernière version, son archive zip, le contrôle
/// de signature, puis le remplacement sur place. Commune à Murmure et à canif.
public struct AppUpdater: Sendable {
    /// Le nom montré dans les messages.
    public let appName: String
    /// « propriétaire/dépôt » sur GitHub.
    public let repository: String
    public let archiveName: String

    public init(appName: String, repository: String, archiveName: String) {
        self.appName = appName
        self.repository = repository
        self.archiveName = archiveName
    }

    public static let murmure = AppUpdater(appName: "murmure", repository: "fil-dum/murmure", archiveName: "Murmure.zip")

    /// La dernière release publiée.
    public func latest() async throws -> AppRelease {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { throw UpdateError.download }
        let status = (response as? HTTPURLResponse)?.statusCode
        // Aucune release publiée, ou dépôt encore privé.
        if status == 404 { throw UpdateError.noRelease }
        guard status == 200 else { throw UpdateError.download }
        guard let release = parse(data) else { throw UpdateError.noRelease }
        return release
    }

    /// Lit la réponse de GitHub. Nil s'il manque la version ou l'archive.
    func parse(_ data: Data) -> AppRelease? {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let body: String?
            let html_url: URL
            let assets: [Asset]
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let asset = payload.assets.first(where: { $0.name == archiveName }),
              asset.browser_download_url.scheme == "https"
        else { return nil }
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        guard !Self.numbers(version).isEmpty else { return nil }
        return AppRelease(
            version: version, notes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            archiveURL: asset.browser_download_url, pageURL: payload.html_url)
    }

    /// Vrai si `version` est plus récente que `current` (« 0.10.0 » > « 0.9.2 »).
    public static func isNewer(_ version: String, than current: String) -> Bool {
        let a = numbers(version), b = numbers(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").compactMap { Int($0) }
    }

    /// Télécharge la release, vérifie qu'elle est signée comme l'app installée et plus récente
    /// qu'elle, puis la met à sa place. L'app qui tourne continue jusqu'à sa relance.
    public func install(_ release: AppRelease, over installed: URL) async throws {
        guard !installed.path.contains("/AppTranslocation/") else { throw UpdateError.translocated(appName) }
        let files = FileManager.default
        guard files.isWritableFile(atPath: installed.deletingLastPathComponent().path) else {
            throw UpdateError.notWritable(appName)
        }
        // Dossier de travail sur le même volume que l'app, pour un remplacement sans copie.
        guard let work = try? files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true)
        else { throw UpdateError.notWritable(appName) }
        defer { try? files.removeItem(at: work) }

        guard let (downloaded, response) = try? await URLSession.shared.download(from: release.archiveURL),
              // Une archive du disque sert aux essais; `latest` n'accepte que https.
              release.archiveURL.isFileURL || (response as? HTTPURLResponse)?.statusCode == 200
        else { throw UpdateError.download }
        let archive = work.appendingPathComponent(archiveName)
        do { try files.moveItem(at: downloaded, to: archive) } catch { throw UpdateError.download }

        let unpacked = work.appendingPathComponent("contenu")
        guard Self.run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path]) else { throw UpdateError.badArchive(appName) }
        let candidate = unpacked.appendingPathComponent(installed.lastPathComponent)
        guard files.fileExists(atPath: candidate.appendingPathComponent("Contents/Info.plist").path) else {
            throw UpdateError.badArchive(appName)
        }
        guard Self.isSigned(candidate, like: installed) else { throw UpdateError.signatureMismatch }
        guard let found = Self.version(of: candidate), let current = Self.version(of: installed),
              Self.isNewer(found, than: current)
        else { throw UpdateError.notNewer }

        do {
            _ = try files.replaceItemAt(installed, withItemAt: candidate)
        } catch {
            throw UpdateError.notWritable(appName)
        }
    }

    /// Version (`CFBundleShortVersionString`) d'une app sur le disque.
    public static func version(of app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    /// Vrai si `candidate` a une signature valide qui satisfait l'exigence désignée de
    /// `installed` (même identifiant, même certificat). Une app signée ad hoc ne satisfait
    /// que sa propre empreinte: elle ne se met pas à jour.
    public static func isSigned(_ candidate: URL, like installed: URL) -> Bool {
        var installedCode: SecStaticCode?
        var candidateCode: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(installed as CFURL, [], &installedCode) == errSecSuccess,
              let installedCode,
              SecCodeCopyDesignatedRequirement(installedCode, [], &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCreateWithPath(candidate as CFURL, [], &candidateCode) == errSecSuccess,
              let candidateCode
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(candidateCode, flags, requirement) == errSecSuccess
    }

    /// Vrai si l'app est signée avec un certificat, et non ad hoc.
    public static func hasCertificate(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [Any]
        else { return false }
        return !certificates.isEmpty
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
