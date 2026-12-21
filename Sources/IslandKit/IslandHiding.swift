import AppKit

/// Quand l'île se cache.
public struct IslandHidingRules: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let fullscreen = IslandHidingRules(rawValue: 1)
    public static let missionControl = IslandHidingRules(rawValue: 2)
    public static let games = IslandHidingRules(rawValue: 4)
    public static let screenCapture = IslandHidingRules(rawValue: 8)
}

enum IslandSurroundings {
    /// Les écrans (identifiants stables) dont l'espace actif est en plein écran. macOS n'offre pas
    /// d'API publique pour le savoir: on lit la liste des espaces du serveur de fenêtres.
    static func fullscreenDisplays(main: String?) -> Set<String> {
        typealias Connection = @convention(c) () -> Int32
        typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
        let handle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let connection = dlsym(handle, "CGSMainConnectionID"),
              let copy = dlsym(handle, "CGSCopyManagedDisplaySpaces"),
              let list = unsafeBitCast(copy, to: Spaces.self)(unsafeBitCast(connection, to: Connection.self)())?
                  .takeRetainedValue() as? [[String: Any]]
        else { return [] }
        return fullscreenDisplays(in: list, main: main)
    }

    /// Le type 4 est un espace en plein écran. Quand les écrans partagent leurs espaces,
    /// l'écran s'appelle « Main ».
    static func fullscreenDisplays(in list: [[String: Any]], main: String?) -> Set<String> {
        Set(list.compactMap { entry in
            guard let id = entry["Display Identifier"] as? String,
                  let space = entry["Current Space"] as? [String: Any],
                  space["type"] as? Int == 4
            else { return nil }
            return id == "Main" ? main : id
        })
    }

    /// L'app au premier plan se déclare comme un jeu (catégorie de son `Info.plist`).
    static func isGame(_ info: [String: Any]?) -> Bool {
        guard let category = info?["LSApplicationCategoryType"] as? String else { return false }
        return category == "public.app-category.games" || category.hasSuffix("-games")
    }

    static var gameInFront: Bool {
        guard let url = NSWorkspace.shared.frontmostApplication?.bundleURL else { return false }
        return isGame(Bundle(url: url)?.infoDictionary)
    }
}
