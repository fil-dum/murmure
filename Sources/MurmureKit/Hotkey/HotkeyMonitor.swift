import AppKit
import CoreGraphics

/// Touche modificatrice qui déclenche la dictée.
public enum TriggerKey: String, CaseIterable, Identifiable, Sendable {
    case fn, rightOption, rightCommand, rightControl

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fn: "Fn (Globe)"
        case .rightOption: "Option droite"
        case .rightCommand: "Commande droite"
        case .rightControl: "Contrôle droite"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .fn: 63
        case .rightOption: 61
        case .rightCommand: 54
        case .rightControl: 62
        }
    }

    var flag: CGEventFlags {
        switch self {
        case .fn: .maskSecondaryFn
        case .rightOption: .maskAlternate
        case .rightCommand: .maskCommand
        case .rightControl: .maskControl
        }
    }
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
        return text + keyLabel
    }
}

/// Écoute la touche de dictée partout dans macOS, par une tape d'événements.
/// Exige la permission Accessibilité.
public final class HotkeyMonitor {
    public enum Event: Sendable { case down, up, escape }

    public var trigger: TriggerKey = .fn
    /// Appelé sur le fil principal.
    public var onEvent: ((Event) -> Void)?
    /// Quand vrai, Échap est intercepté (et retiré du flux) pour annuler la dictée.
    public var capturesEscape: () -> Bool = { false }
    /// Deuxième touche, pour la dictée traduite. Nil = désactivée.
    public var secondaryTrigger: TriggerKey?
    public var onSecondaryEvent: ((Event) -> Void)?
    /// Raccourcis globaux. La frappe est retirée du flux quand elle correspond.
    public var combos: [KeyCombo: () -> Void] = [:]

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false
    private var secondaryDown = false

    public init() {}

    public var isRunning: Bool { tap != nil }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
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
        isDown = false
        secondaryDown = false
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == trigger.keyCode {
                let nowDown = event.flags.contains(trigger.flag)
                if nowDown != isDown {
                    isDown = nowDown
                    onEvent?(nowDown ? .down : .up)
                }
            } else if let secondary = secondaryTrigger, secondary != trigger, code == secondary.keyCode {
                let nowDown = event.flags.contains(secondary.flag)
                if nowDown != secondaryDown {
                    secondaryDown = nowDown
                    onSecondaryEvent?(nowDown ? .down : .up)
                }
            }
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == 53, capturesEscape() {
                onEvent?(.escape)
                return nil
            }
            if !combos.isEmpty, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                let modifiers = event.flags.rawValue & KeyCombo.modifierMask
                if let action = combos.first(where: { $0.key.keyCode == UInt16(code) && $0.key.modifiers == modifiers })?.value {
                    action()
                    return nil
                }
            }
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

private func hotkeyCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handle(type: type, event: event)
}
