import CoreGraphics
import Testing
@testable import MurmureKit

/// Fabrique l'événement clavier que la tape recevrait.
private func keyEvent(_ type: CGEventType, code: UInt16, flags: CGEventFlags = [], isRepeat: Bool = false) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: type != .keyUp)!
    event.type = type
    event.flags = flags
    event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
    return event
}

private final class Recorder {
    var events: [HotkeyMonitor.Event] = []
    var secondary: [HotkeyMonitor.Event] = []
}

private func monitor(triggers: [TriggerKey], secondary: TriggerKey? = nil) -> (HotkeyMonitor, Recorder) {
    let monitor = HotkeyMonitor()
    let recorder = Recorder()
    monitor.triggers = triggers
    monitor.secondaryTrigger = secondary
    monitor.onEvent = { recorder.events.append($0) }
    monitor.onSecondaryEvent = { recorder.secondary.append($0) }
    return (monitor, recorder)
}

@Test func allowedTriggerKeys() {
    #expect(TriggerKey.fn.title == "Fn (Globe)")
    #expect(TriggerKey(keyCode: 105).title == "F13")
    #expect(TriggerKey.isAllowed(keyCode: 63))   // Fn
    #expect(TriggerKey.isAllowed(keyCode: 105))  // F13
    #expect(!TriggerKey.isAllowed(keyCode: 0))   // A
    #expect(!TriggerKey.isAllowed(keyCode: 56))  // Maj
    #expect(!TriggerKey.isAllowed(keyCode: 55))  // Commande gauche
}

@Test func anyTriggerStartsAndStopsDictation() {
    let (monitor, recorder) = monitor(triggers: [.fn, .rightCommand])
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 63, flags: .maskSecondaryFn))
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 63))
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 54, flags: .maskCommand))
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 54))
    #expect(recorder.events == [.down, .up, .down, .up])
}

@Test func otherModifiersAreIgnored() {
    let (monitor, recorder) = monitor(triggers: [.rightOption])
    // Option gauche (58) lève le même drapeau, mais ce n'est pas la touche choisie.
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 58, flags: .maskAlternate))
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 58))
    #expect(recorder.events.isEmpty)
}

@Test func releaseIsSeenEvenIfTheTwinKeyIsHeld() {
    let (monitor, recorder) = monitor(triggers: [.rightOption])
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 61, flags: .maskAlternate))
    // Option droite relâchée pendant qu'Option gauche est tenue: le drapeau reste levé.
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 61, flags: .maskAlternate))
    #expect(recorder.events == [.down, .up])
}

@Test func functionKeyTriggerIsSwallowedAndIgnoresRepeats() {
    let (monitor, recorder) = monitor(triggers: [.fn, TriggerKey(keyCode: 105)])
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 105)) == nil)
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 105, isRepeat: true)) == nil)
    #expect(monitor.handle(type: .keyUp, event: keyEvent(.keyUp, code: 105)) == nil)
    #expect(recorder.events == [.down, .up])
    // Une touche qui n'est pas une touche de dictée passe sans être touchée.
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 0)) != nil)
}

@Test func secondaryTriggerHasItsOwnEvents() {
    let (monitor, recorder) = monitor(triggers: [.fn], secondary: .rightOption)
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 61, flags: .maskAlternate))
    _ = monitor.handle(type: .flagsChanged, event: keyEvent(.flagsChanged, code: 61))
    #expect(recorder.events.isEmpty)
    #expect(recorder.secondary == [.down, .up])
}

@Test func suspendedMonitorLetsEverythingThrough() {
    let (monitor, recorder) = monitor(triggers: [TriggerKey(keyCode: 105)])
    monitor.isSuspended = true
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 105)) != nil)
    #expect(recorder.events.isEmpty)
}
