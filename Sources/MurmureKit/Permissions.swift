import AVFoundation
import AppKit
import ApplicationServices
import Observation

public enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case microphone
    case accessibility

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .microphone: "Microphone"
        case .accessibility: tr("Accessibilité", "Accessibility")
        }
    }

    public var reason: String {
        switch self {
        case .microphone: tr("Pour entendre ta dictée. L'audio reste sur ce Mac.", "To hear your dictation. Audio stays on this Mac.")
        case .accessibility: tr("Pour détecter la touche de dictée et coller le texte dans l'app active.", "To detect the dictation key and paste text into the active app.")
        }
    }

    public var symbol: String {
        switch self {
        case .microphone: "mic"
        case .accessibility: "accessibility"
        }
    }

    var settingsURL: URL {
        let anchor = switch self {
        case .microphone: "Privacy_Microphone"
        case .accessibility: "Privacy_Accessibility"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

public enum PermissionStatus: Sendable {
    case granted, denied, notDetermined
}

/// État des permissions macOS dont Murmure a besoin.
/// Une tape d'événements active (détection de la touche) et le collage synthétisé
/// passent tous deux par Accessibilité: pas besoin de « Surveillance de l'entrée ».
@MainActor
@Observable
public final class Permissions {
    public private(set) var microphone: PermissionStatus = .notDetermined
    public private(set) var accessibility: PermissionStatus = .notDetermined

    private var timer: Timer?

    public init() {
        refresh()
    }

    public var allGranted: Bool {
        microphone == .granted && accessibility == .granted
    }

    public func status(_ kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .microphone: microphone
        case .accessibility: accessibility
        }
    }

    public func refresh() {
        microphone = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
        accessibility = AXIsProcessTrusted() ? .granted : .denied
    }

    /// Demande la permission. Pour Accessibilité, macOS n'offre qu'un renvoi vers Réglages Système.
    public func request(_ kind: PermissionKind) {
        switch kind {
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in
                    Task { @MainActor in self.refresh() }
                }
            } else {
                openSystemSettings(kind)
            }
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
    }

    public func openSystemSettings(_ kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }

    /// Rafraîchit l'état tant qu'une fenêtre qui l'affiche est ouverte
    /// (macOS n'envoie aucune notification quand l'utilisateur coche la case).
    public func startPolling() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }
}
