import AppKit
import ApplicationServices

/// Après un collage, relit le champ texte de l'app pendant un moment pour voir ce que
/// l'utilisateur y a corrigé. Passe par l'API Accessibilité (même permission que le collage).
/// Rien n'est gardé du champ: seulement deux repères de 40 caractères autour du texte collé,
/// en mémoire, le temps de la surveillance.
///
/// Marche dans les apps qui exposent leur texte (Notes, Mail, Messages, TextEdit, Pages…);
/// ailleurs (beaucoup d'apps web, le terminal), le champ est illisible et rien n'est appris.
@MainActor
public final class CorrectionWatcher {
    /// Corrections trouvées à la fin d'une surveillance.
    public var onPairs: (([LearnedPair]) -> Void)?

    /// Short: in a chat app, the message is often sent right after the correction.
    public var pollInterval: Duration = .milliseconds(500)
    public var watchDuration: Duration = .seconds(120)

    private struct Session {
        let element: AXUIElement
        let pid: pid_t
        let pasted: String
        let before: String
        let after: String
        let start: Int
        var latest: String
    }

    private var session: Session?
    private var task: Task<Void, Never>?

    public init() {}

    /// Commence à surveiller le champ où `text` vient d'être collé. Termine la surveillance
    /// précédente, s'il y en a une.
    public func watch(pasted text: String, in pid: pid_t) {
        finish()
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        task = Task { [weak self] in
            // Le temps que l'app ait intégré le collage.
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            let element = await Task.detached { Self.focusedTextElement(pid: pid) }.value
            guard !Task.isCancelled, let element, self.begin(text, element: element, pid: pid) else { return }
            let clock = ContinuousClock()
            let deadline = clock.now + self.watchDuration
            while clock.now < deadline {
                try? await Task.sleep(for: self.pollInterval)
                guard !Task.isCancelled else { return }
                guard self.poll() else { break }
            }
            self.finish()
        }
    }

    /// Arrête la surveillance et rend les corrections vues jusque-là.
    public func finish() {
        task?.cancel()
        task = nil
        guard let session else { return }
        self.session = nil
        guard session.latest != session.pasted else { return }
        let pairs = CorrectionLearner.pairs(original: session.pasted, corrected: session.latest)
        if !pairs.isEmpty { onPairs?(pairs) }
    }

    /// Demande à une app Electron ou Chromium (Claude, Slack, VS Code) de montrer son texte aux
    /// outils d'accessibilité. À faire dès le début de la dictée: l'app met un moment à le préparer.
    /// Sans effet sur les autres apps.
    public static func prepare(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    /// Le champ texte actif de l'app. Les apps Electron ne le donnent pas toujours par la voie
    /// normale: on cherche alors, dans la fenêtre active, la zone de texte qui a le focus.
    nonisolated static func focusedTextElement(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            return (focused as! AXUIElement)
        }
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return nil }
        var queue = [window as! AXUIElement]
        var visited = 0
        while !queue.isEmpty, visited < 4000 {
            let element = queue.removeFirst()
            visited += 1
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            if let role = role as? String, role == "AXTextArea" || role == "AXTextField" {
                var isFocused: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXFocusedAttribute as CFString, &isFocused)
                if (isFocused as? Bool) == true { return element }
            }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
            queue += (children as? [AXUIElement]) ?? []
        }
        return nil
    }

    private func begin(_ text: String, element: AXUIElement, pid: pid_t) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.3)
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if let role = role as? String, role == "AXSecureTextField" { return false }
        guard let value = Self.value(of: element) else { return false }

        // Le texte collé finit au curseur; à défaut, on prend sa dernière occurrence.
        let ns = value as NSString
        let caret = Self.caret(of: element) ?? ns.length
        var best: NSRange?
        var search = NSRange(location: 0, length: ns.length)
        while true {
            let found = ns.range(of: text, options: [], range: search)
            guard found.location != NSNotFound else { break }
            if best == nil || abs(NSMaxRange(found) - caret) < abs(NSMaxRange(best!) - caret) { best = found }
            let next = found.location + 1
            guard next < ns.length else { break }
            search = NSRange(location: next, length: ns.length - next)
        }
        guard let range = best else { return false }
        let beforeLength = min(40, range.location)
        let afterLength = min(40, ns.length - NSMaxRange(range))
        session = Session(
            element: element, pid: pid, pasted: text,
            before: ns.substring(with: NSRange(location: range.location - beforeLength, length: beforeLength)),
            after: ns.substring(with: NSRange(location: NSMaxRange(range), length: afterLength)),
            start: range.location, latest: text)
        return true
    }

    /// Relit le champ. Faux quand il n'est plus lisible ou que la dictée n'y est plus repérable.
    private func poll() -> Bool {
        guard var session, let value = Self.value(of: session.element),
              let region = CorrectionLearner.region(
                in: value, before: session.before, after: session.after,
                expectedStart: session.start, originalLength: (session.pasted as NSString).length)
        else { return false }
        let text = region.trimmingCharacters(in: .whitespacesAndNewlines)
        // Emptied or replaced (message sent): keep the last version of the dictation.
        guard CorrectionLearner.isStillDictation(text, original: session.pasted) else { return true }
        session.latest = text
        self.session = session
        return true
    }

    private static func value(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
              let string = value as? String, (string as NSString).length <= 200_000
        else { return nil }
        return string
    }

    /// Position du curseur, en unités UTF-16 comme NSString.
    private static func caret(of element: AXUIElement) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range.location + range.length
    }
}
