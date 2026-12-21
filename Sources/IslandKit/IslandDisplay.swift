import AppKit

/// L'écran où vit l'île.
public enum IslandDisplayChoice: Hashable, Sendable {
    /// Celui de la barre de menus principale.
    case main
    case all
    /// Un écran précis, par son identifiant stable.
    case display(String)

    public init(stored: String?) {
        switch stored {
        case nil, "", "main": self = .main
        case "all": self = .all
        case let id?: self = .display(id)
        }
    }

    public var stored: String {
        switch self {
        case .main: "main"
        case .all: "all"
        case .display(let id): id
        }
    }

    /// Les écrans à couvrir. Un écran choisi puis débranché: l'île passe à l'écran principal.
    public func resolve(_ available: [String], main: String?) -> [String] {
        switch self {
        case .main: return main.map { [$0] } ?? []
        case .all: return available
        case .display(let id): return available.contains(id) ? [id] : (main.map { [$0] } ?? [])
        }
    }
}

public extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Identifiant qui survit au débranchement et au redémarrage.
    var stableID: String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return "\(displayID)" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// La géométrie de l'île sur cet écran. `simulated`: une encoche dessinée à la place de la
    /// pilule, sur un écran qui n'en a pas (sans effet sur un écran à encoche, observé).
    func islandGeometry(simulated: Bool) -> IslandGeometry {
        if safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea {
            let size = CGSize(width: frame.width - left.width - right.width, height: safeAreaInsets.top)
            return IslandGeometry(style: .notch, rest: size)
        }
        guard simulated else { return .pill }
        let bar = frame.maxY - visibleFrame.maxY
        return .simulatedNotch(menuBarHeight: bar > 10 ? bar - 1 : 29)
    }
}
