import AppKit
import CoreGraphics

/// Touche qui déclenche la dictée quand on la tient: une touche modificatrice (Fn, Option,
/// Commande, Contrôle) ou une touche de fonction. Identifiée par son code matériel, donc
/// « Option droite » et « Option gauche » sont deux touches différentes.
public struct TriggerKey: Hashable, Codable, Sendable, Identifiable {
    public let keyCode: UInt16

    public init(keyCode: UInt16) { self.keyCode = keyCode }

    public var id: UInt16 { keyCode }

    public static let fn = TriggerKey(keyCode: 63)
    public static let rightOption = TriggerKey(keyCode: 61)
    public static let rightCommand = TriggerKey(keyCode: 54)
    public static let rightControl = TriggerKey(keyCode: 62)

    private static let modifiers: [UInt16: (title: String, flag: CGEventFlags)] = [
        63: ("Fn (Globe)", .maskSecondaryFn),
        61: (tr("Option droite", "Right Option"), .maskAlternate),
        58: (tr("Option gauche", "Left Option"), .maskAlternate),
        54: (tr("Commande droite", "Right Command"), .maskCommand),
        62: (tr("Contrôle droite", "Right Control"), .maskControl),
        59: (tr("Contrôle gauche", "Left Control"), .maskControl),
    ]

    private static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20", 110: "Menu", 114: tr("Aide", "Help"),
    ]

    /// Maj, Verr. maj et Commande gauche servent trop ailleurs (majuscules, Cmd+C…): les
    /// tenir lancerait une dictée à tout bout de champ. Les touches qui écrivent sont
    /// refusées aussi.
    public static func isAllowed(keyCode: UInt16) -> Bool {
        modifiers[keyCode] != nil || functionKeys[keyCode] != nil
    }

    public var title: String {
        Self.modifiers[keyCode]?.title ?? Self.functionKeys[keyCode] ?? tr("Touche \(keyCode)", "Key \(keyCode)")
    }

    /// Le drapeau de la touche modificatrice; nil pour une touche de fonction.
    var flag: CGEventFlags? { Self.modifiers[keyCode]?.flag }

    public var isModifier: Bool { flag != nil }
}

/// Raccourci clavier global: une touche et ses modificateurs.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    /// Commande, Option, Contrôle, Majuscule (valeurs brutes de CGEventFlags, masquées).
    public var modifiers: UInt64
    /// Nom de la touche pour l'affichage (ex. « V », « Espace »).
    public var keyLabel: String

    public static let modifierMask: UInt64 =
        CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue
        | CGEventFlags.maskControl.rawValue | CGEventFlags.maskShift.rawValue

    public init(keyCode: UInt16, modifiers: UInt64, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.modifierMask
        self.keyLabel = keyLabel
    }

    public var display: String {
        var text = ""
        if modifiers & CGEventFlags.maskControl.rawValue != 0 { text += "⌃" }
        if modifiers & CGEventFlags.maskAlternate.rawValue != 0 { text += "⌥" }
        if modifiers & CGEventFlags.maskShift.rawValue != 0 { text += "⇧" }
        if modifiers & CGEventFlags.maskCommand.rawValue != 0 { text += "⌘" }
        // Le nom retenu peut venir d'une autre langue.
        let names: [UInt16: String] = [
            49: tr("Espace", "Space"), 36: tr("Retour", "Return"), 51: tr("Suppr", "Delete"),
        ]
        return text + (names[keyCode] ?? keyLabel)
    }
}

/// Écoute la touche de dictée partout dans macOS, par une tape d'événements.
/// Exige la permission Accessibilité.
public final class HotkeyMonitor {
    public enum Event: Sendable { case down, up, escape }

    /// Touches de dictée: n'importe laquelle démarre l'écoute.
    public var triggers: [TriggerKey] = [.fn]
    /// Appelé sur le fil principal.
    public var onEvent: ((Event) -> Void)?
    /// Quand vrai, Échap est intercepté (et retiré du flux) pour annuler la dictée.
    public var capturesEscape: () -> Bool = { false }
    /// Deuxième touche, pour la dictée traduite. Nil = désactivée.
    public var secondaryTrigger: TriggerKey?
    public var onSecondaryEvent: ((Event) -> Void)?
    /// Raccourcis globaux. La frappe est retirée du flux quand elle correspond.
    public var combos: [KeyCombo: () -> Void] = [:]
    /// Vrai pendant que les réglages enregistrent une touche: rien n'est intercepté.
    public var isSuspended = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// La touche de dictée tenue en ce moment, s'il y en a une.
    private var held: TriggerKey?
    private var secondaryHeld: TriggerKey?

    public init() {}

    public var isRunning: Bool { tap != nil }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyCallback,
            userInfo: refcon
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        held = nil
        secondaryHeld = nil
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard !isSuspended else { return pass }
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let secondary = secondaryTrigger.flatMap { triggers.contains($0) ? nil : $0 }
        switch type {
        case .flagsChanged:
            if let key = triggers.first(where: { $0.keyCode == code && $0.isModifier }) {
                if let change = Self.modifierChange(key, flags: event.flags, held: &held) { onEvent?(change) }
            } else if let key = secondary, key.isModifier, key.keyCode == code {
                if let change = Self.modifierChange(key, flags: event.flags, held: &secondaryHeld) {
                    onSecondaryEvent?(change)
                }
            }
        case .keyDown:
            if code == 53, capturesEscape() {
                onEvent?(.escape)
                return nil
            }
            // Une touche de fonction choisie comme touche de dictée: retirée du flux, et ses
            // répétitions automatiques ne comptent pas.
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if let key = triggers.first(where: { $0.keyCode == code && !$0.isModifier }) {
                if !isRepeat, held == nil {
                    held = key
                    onEvent?(.down)
                }
                return nil
            }
            if let key = secondary, !key.isModifier, key.keyCode == code {
                if !isRepeat, secondaryHeld == nil {
                    secondaryHeld = key
                    onSecondaryEvent?(.down)
                }
                return nil
            }
            if !combos.isEmpty, !isRepeat {
                let modifiers = event.flags.rawValue & KeyCombo.modifierMask
                if let action = combos.first(where: { $0.key.keyCode == code && $0.key.modifiers == modifiers })?.value {
                    action()
                    return nil
                }
            }
        case .keyUp:
            if let key = triggers.first(where: { $0.keyCode == code && !$0.isModifier }) {
                if held == key {
                    held = nil
                    onEvent?(.up)
                }
                return nil
            }
            if let key = secondary, !key.isModifier, key.keyCode == code {
                if secondaryHeld == key {
                    secondaryHeld = nil
                    onSecondaryEvent?(.up)
                }
                return nil
            }
        default:
            break
        }
        return pass
    }

    /// Un changement d'état d'une touche modificatrice. L'événement porte le code de la
    /// touche: si on la tenait, elle vient d'être relâchée, même si sa jumelle de l'autre
    /// côté du clavier garde le drapeau levé.
    private static func modifierChange(_ key: TriggerKey, flags: CGEventFlags, held: inout TriggerKey?) -> Event? {
        if held == key {
            held = nil
            return .up
        }
        guard held == nil, let flag = key.flag, flags.contains(flag) else { return nil }
        held = key
        return .down
    }
}

private func hotkeyCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handle(type: type, event: event)
}
