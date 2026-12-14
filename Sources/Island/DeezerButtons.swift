import AppKit

/// Deezer tel qu'il est, sans le relancer : les boutons de son lecteur, lus et pressés par
/// l'accès Accessibilité (comme PagePause dans un navigateur). La file d'attente et l'ajout
/// n'y sont pas : il faut pour ça le pilotage (voir DeezerPilot), coupé par défaut.
enum DeezerButtons {
    struct Found {
        var favorite: AXUIElement?, shuffle: AXUIElement?, play: AXUIElement?, repeatMode: AXUIElement?
        var isFavorite = false, isShuffled = false, isPlaying = false
        var repeating = 0                   // 0 : non, 1 : toute la liste, 2 : le titre
    }

    /// Cherche la barre du lecteur (nil : Deezer fermé, fenêtre fermée ou pas d'accès).
    static func find() -> Found? {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: DeezerPilot.bundle).first else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // Deezer ne décrit sa fenêtre que si on le lui demande.
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        var buttons: [(element: AXUIElement, name: String)] = []
        var seen = 0
        func visit(_ element: AXUIElement, depth: Int) {
            seen += 1
            guard seen < 20000, depth < 60 else { return }
            if value(element, kAXRoleAttribute) as? String == kAXButtonRole as String {
                let name = [kAXDescriptionAttribute, kAXTitleAttribute]
                    .compactMap { value(element, $0) as? String }.first { !$0.isEmpty } ?? ""
                buttons.append((element, name.lowercased()))
            }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { visit(child, depth: depth + 1) }
        }
        for window in value(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] { visit(window, depth: 0) }

        // Dans la barre, dans cet ordre : cœur, aléatoire, précédent, lecture, répétition, …
        // Les listes ont aussi des cœurs : on part du bouton « aléatoire » du lecteur.
        func has(_ name: String, _ words: [String]) -> Bool { words.contains { name.contains($0) } }
        let toggles = ["turn on", "turn off", "enable", "disable", "activer", "désactiver"]
        guard let at = buttons.lastIndex(where: { has($0.name, ["shuffle", "aléatoire"]) && has($0.name, toggles) }) else { return nil }
        var found = Found()
        found.shuffle = buttons[at].element
        found.isShuffled = has(buttons[at].name, ["turn off", "disable", "désactiver"])
        if let heart = buttons[..<at].last(where: { has($0.name, ["favourite", "favorite", "favoris", "coup"]) }) {
            found.favorite = heart.element
            found.isFavorite = has(heart.name, ["remove", "retirer", "supprimer", "enlever"])
        }
        for button in buttons[(at + 1)...].prefix(6) {
            if found.play == nil, has(button.name, ["play", "pause", "lecture", "écouter"]) {
                found.play = button.element
                found.isPlaying = button.name.hasPrefix("pause") || button.name.hasPrefix("mettre en pause")
            } else if found.repeatMode == nil, has(button.name, ["repeat", "répét", "répéter"]) {
                found.repeatMode = button.element
                // Le nom dit ce que fera le PROCHAIN clic.
                if has(button.name, ["all", "tous", "toute", "liste"]) { found.repeating = 0 }
                else if has(button.name, ["current", "one", "titre", "morceau"]) { found.repeating = 1 }
                else { found.repeating = 2 }
            }
        }
        return found
    }

    static func press(_ element: AXUIElement?) -> Bool {
        element.map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }
}
