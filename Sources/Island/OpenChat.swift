import AppKit

/// Ouvre une app de messages sur une conversation. Une notification ne donne pas l'identifiant du chat, mais celui
/// qui vient d'écrire est en haut de la liste : on cherche son nom dans la colonne de gauche et on appuie dessus,
/// par l'accès Accessibilité. Jamais de frappe au clavier (elle pourrait partir en message). Pas trouvé : l'app est ouverte, c'est tout.
enum OpenChat {
    private static var turn = 0

    static func open(_ app: URL, conversation: String) {
        turn += 1
        let mine = turn
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { running, _ in
            guard let pid = running?.processIdentifier, AXIsProcessTrusted() else { return }
            let wanted = plain(conversation)
            guard !wanted.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)   // Electron n'expose ses pages qu'à la demande
                for _ in 0..<10 {
                    Thread.sleep(forTimeInterval: 0.35)
                    guard mine == turn else { return }
                    if press(root, wanted) { return }
                }
                OneAtATime.log("notification : conversation pas trouvée dans \(app.deletingPathExtension().lastPathComponent)")
            }
        }
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func press(_ root: AXUIElement, _ wanted: String) -> Bool {
        for window in value(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            guard let bounds = frame(window) else { continue }
            var queue = [window], at = 0
            while at < queue.count, at < 12_000 {
                let element = queue[at]
                at += 1
                let role = value(element, kAXRoleAttribute) as? String
                if role == kAXStaticTextRole, let text = value(element, kAXValueAttribute) as? String, plain(text) == wanted,
                   let place = frame(element), place.minX < bounds.minX + bounds.width * 0.45 {
                    // Le nom, puis ses parents jusqu'à la ligne qui se laisse toucher.
                    var target: AXUIElement? = element
                    for _ in 0..<7 {
                        guard let now = target else { break }
                        var actions: CFArray?
                        AXUIElementCopyActionNames(now, &actions)
                        if (actions as? [String] ?? []).contains(kAXPressAction),
                           AXUIElementPerformAction(now, kAXPressAction as CFString) == .success { return true }
                        target = value(now, kAXParentAttribute).map { $0 as! AXUIElement }
                    }
                }
                queue += value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            }
        }
        return false
    }
}
