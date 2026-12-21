import AppKit

/// macOS ne montre aucune fenêtre d'app sur l'écran verrouillé. SkyLight, le serveur de fenêtres,
/// a des espaces à niveau fixe: celui du centre de notifications passe au-dessus du verrouillage.
/// Ses fonctions sont privées; elles sont cherchées à l'exécution, et si l'une manque, l'île reste
/// simplement sous l'écran verrouillé.
@MainActor
enum IslandLockScreen {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias RemoveWindows = @convention(c) (Int32, CFArray, CFArray) -> Int32

    /// Le niveau du centre de notifications pendant le verrouillage.
    private static let level: Int32 = 400

    private struct Space {
        let connection: Int32
        let id: UInt64
        let add: AddWindows
        let remove: RemoveWindows
    }

    /// Créé une fois, au premier verrouillage.
    private static let space: Space? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let main = dlsym(skyLight, "SLSMainConnectionID"),
              let create = dlsym(skyLight, "SLSSpaceCreate"),
              let setLevel = dlsym(skyLight, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(skyLight, "SLSShowSpaces"),
              let add = dlsym(skyLight, "SLSSpaceAddWindowsAndRemoveFromSpaces"),
              let remove = dlsym(skyLight, "SLSRemoveWindowsFromSpaces")
        else { return nil }
        let connection = unsafeBitCast(main, to: MainConnection.self)()
        let id = unsafeBitCast(create, to: SpaceCreate.self)(connection, 1, 0)
        guard id != 0 else { return nil }
        _ = unsafeBitCast(setLevel, to: SpaceSetAbsoluteLevel.self)(connection, id, level)
        _ = unsafeBitCast(show, to: ShowSpaces.self)(connection, [NSNumber(value: id)] as CFArray)
        return Space(
            connection: connection, id: id,
            add: unsafeBitCast(add, to: AddWindows.self), remove: unsafeBitCast(remove, to: RemoveWindows.self))
    }()

    /// La fenêtre passe au-dessus de l'écran verrouillé.
    static func raise(_ window: NSWindow) {
        guard let space, window.windowNumber > 0 else { return }
        _ = space.add(space.connection, space.id, [window.windowNumber] as CFArray, 7)
    }

    /// La fenêtre revient dans les espaces ordinaires (essayé: elle y retrouve sa place seule).
    static func lower(_ window: NSWindow) {
        guard let space, window.windowNumber > 0 else { return }
        _ = space.remove(space.connection, [window.windowNumber] as CFArray, [NSNumber(value: space.id)] as CFArray)
    }
}
