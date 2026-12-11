import AppKit
import CoreAudio

/// Met la lecture audio en pause pendant une dictée, puis la reprend.
///
/// macOS n'offre pas d'API publique pour savoir si un média joue. On regarde donc si un
/// autre processus envoie de l'audio vers la sortie, puis on simule la touche Lecture/Pause.
/// Limite connue: une app qui garde la sortie audio ouverte sans rien jouer peut être
/// prise pour un lecteur actif.
@MainActor
public final class MediaPauser {
    private var pausedByUs = false

    public init() {}

    public func pauseIfPlaying() {
        guard !pausedByUs, Self.anotherProcessIsPlaying() else { return }
        Self.pressPlayPause()
        pausedByUs = true
    }

    public func resumeIfPaused() {
        guard pausedByUs else { return }
        pausedByUs = false
        Self.pressPlayPause()
    }

    /// Vrai si un processus autre que Murmure a une sortie audio en marche.
    static func anotherProcessIsPlaying() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else {
            return false
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for process in processes {
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &pid) == noErr,
                  pid != ownPID
            else { continue }

            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(process, &runningAddress, 0, nil, &runningSize, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }

    /// Simule la touche média Lecture/Pause du clavier.
    private static func pressPlayPause() {
        let playKey: Int32 = 16  // NX_KEYTYPE_PLAY
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data = Int((playKey << 16) | ((down ? 0xA : 0xB) << 8))
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: data, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
