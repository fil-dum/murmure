import AppKit
import ApplicationServices

/// Diagnostic: Murmure arrive-t-il à lire le champ actif d'une app? Sert à vérifier les apps
/// faites avec Electron ou Chromium (Claude, Slack, VS Code), qui ne montrent leur texte aux
/// outils d'accessibilité que si on le leur demande. Le contenu du champ n'est jamais écrit:
/// seulement son rôle et sa longueur.
public enum AccessibilityProbe {
    public static func report(bundleID: String, delay: Double = 0) async -> String {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return "\(bundleID): pas lancée"
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var lines = ["\(bundleID) (pid \(app.processIdentifier)), Accessibilité accordée: \(AXIsProcessTrusted())"]
        lines.append("avant: " + describeFocused(element))
        let manual = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        lines.append("AXManualAccessibility: \(manual.rawValue)")
        try? await Task.sleep(for: .seconds(1.5))
        lines.append("après: " + describeFocused(element))
        lines.append("zones de texte: " + textAreas(in: element))
        if !lines.last!.contains("lisible,") {
            let enhanced = AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            lines.append("AXEnhancedUserInterface: \(enhanced.rawValue)")
            try? await Task.sleep(for: .seconds(1.5))
            lines.append("après: " + describeFocused(element))
            lines.append("zones de texte: " + textAreas(in: element))
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
        lines.append("champ trouvé par murmure: " + describeWatched(app.processIdentifier))
        return lines.joined(separator: "\n")
    }

    /// Ce que la surveillance des corrections verrait dans cette app.
    static func describeWatched(_ pid: pid_t) -> String {
        guard let element = CorrectionWatcher.focusedTextElement(pid: pid) else { return "aucun" }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        var range: CFTypeRef?
        var caret = "illisible"
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
           let range, CFGetTypeID(range) == AXValueGetTypeID() {
            var cf = CFRange()
            if AXValueGetValue(range as! AXValue, .cfRange, &cf) { caret = "\(cf.location + cf.length)" }
        }
        return (value as? String).map { "texte de \(($0 as NSString).length) caractères, curseur à \(caret)" } ?? "texte illisible"
    }

    /// Parcourt les fenêtres et décrit les zones de texte trouvées (au plus 5000 éléments).
    static func textAreas(in app: AXUIElement) -> String {
        var queue: [AXUIElement] = []
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows)
        queue = (windows as? [AXUIElement]) ?? []
        var visited = 0
        var found: [String] = []
        while !queue.isEmpty, visited < 5000 {
            let element = queue.removeFirst()
            visited += 1
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            if let role = role as? String, role == "AXTextArea" || role == "AXTextField" {
                var value: CFTypeRef?
                let status = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
                var focused: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXFocusedAttribute as CFString, &focused)
                let text = (value as? String).map { "\(($0 as NSString).length) car." } ?? "illisible (\(status.rawValue))"
                found.append("\(role) \(text)\((focused as? Bool) == true ? " [actif]" : "")")
            }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
            queue += (children as? [AXUIElement]) ?? []
        }
        return "\(visited) éléments parcourus, " + (found.isEmpty ? "aucune" : found.prefix(8).joined(separator: "; "))
    }

    static func describeFocused(_ app: AXUIElement) -> String {
        var focused: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused)
        guard status == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            return "aucun élément actif (code \(status.rawValue))"
        }
        let element = focused as! AXUIElement
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        var value: CFTypeRef?
        let valueStatus = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        let valueText = (value as? String).map { "texte lisible, \(($0 as NSString).length) caractères" }
            ?? "texte illisible (code \(valueStatus.rawValue))"
        var range: CFTypeRef?
        let rangeStatus = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range)
        return "rôle \(role as? String ?? "?"), \(valueText), curseur \(rangeStatus == .success ? "lisible" : "illisible")"
    }
}
