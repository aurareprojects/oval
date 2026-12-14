import AppKit

/// Met en pause une page web comme un clic : on cherche dans ses fenêtres le bouton
/// « Pause » du lecteur (YouTube, Netflix…) et on appuie, par l'accès Accessibilité.
/// Sans extension. Ne voit que l'onglet affiché de chaque fenêtre.
enum PagePause {
    static let browsers = ["company.thebrowser.dia", "com.google.Chrome", "com.apple.Safari"]
    private static let queue = DispatchQueue(label: "island.pagepause")

    /// Demande à l'avance aux navigateurs ouverts de décrire leurs pages : le premier
    /// appui, sur une description toute neuve, peut être ignoré.
    static func prepare() {
        guard AXIsProcessTrusted() else { return }
        for bundle in browsers {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { continue }
            wake(AXUIElementCreateApplication(app.processIdentifier))
        }
    }

    private static func wake(_ root: AXUIElement) {
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    static func press(_ bundle: String) {
        guard browsers.contains(bundle) else { return }
        guard AXIsProcessTrusted() else { return OneAtATime.log("pause de page : accès Accessibilité non accordé à Island") }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // Chromium ne décrit le contenu des pages que si on le lui demande.
        wake(root)
        queue.async { search(root, tries: 3) }
    }

    private static func search(_ root: AXUIElement, tries: Int) {
        var seen = 0, pages = 0, pressed = 0
        func visit(_ element: AXUIElement, depth: Int, inPage: Bool) {
            seen += 1
            guard seen < 20000, depth < 60 else { return }
            let role = value(element, kAXRoleAttribute) as? String ?? ""
            let page = inPage || role == "AXWebArea"
            if role == "AXWebArea" && !inPage { pages += 1 }
            // Jamais les boutons du navigateur lui-même : seulement ceux de la page.
            if page && role == (kAXButtonRole as String) {
                let name = [kAXDescriptionAttribute, kAXTitleAttribute]
                    .compactMap { value(element, $0) as? String }.first { !$0.isEmpty } ?? ""
                // « Pause », « Pause (k) » : jamais « Lecture », donc jamais de relance.
                if name == "Pause" || name.hasPrefix("Pause (") {
                    if AXUIElementPerformAction(element, kAXPressAction as CFString) == .success { pressed += 1 }
                }
            }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                visit(child, depth: depth + 1, inPage: page)
            }
        }
        for window in value(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] { visit(window, depth: 0, inPage: false) }
        OneAtATime.log("pause de page : \(pages) pages, \(seen) éléments, \(pressed) boutons pressés")
        // La première fois, la page met un instant à se décrire.
        if pressed == 0 && tries > 1 {
            queue.asyncAfter(deadline: .now() + 0.7) { search(root, tries: tries - 1) }
        }
    }

    /// Reprend la vidéo en pause : un seul bouton « Lecture », dans la fenêtre qui porte
    /// son titre d'abord.
    static func play(_ bundle: String, title: String, onlyTitled: Bool = false, tries: Int = 1,
                     then: @escaping (Bool) -> Void) {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return then(false) }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        wake(root)
        queue.async {
            var windows = value(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
            let named = { (w: AXUIElement) in !title.isEmpty && (value(w, kAXTitleAttribute) as? String ?? "").contains(title) }
            windows = windows.filter(named) + (onlyTitled ? [] : windows.filter { !named($0) })
            var seen = 0
            func visit(_ element: AXUIElement, depth: Int, inPage: Bool) -> Bool {
                seen += 1
                guard seen < 20000, depth < 60 else { return false }
                let role = value(element, kAXRoleAttribute) as? String ?? ""
                let page = inPage || role == "AXWebArea"
                if page && role == (kAXButtonRole as String) {
                    let name = [kAXDescriptionAttribute, kAXTitleAttribute]
                        .compactMap { value(element, $0) as? String }.first { !$0.isEmpty } ?? ""
                    // Avec le raccourci entre parenthèses : le bouton du lecteur, pas une vignette.
                    if ["Lecture (", "Lire (", "Play ("].contains(where: name.hasPrefix) {
                        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
                    }
                }
                return (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [])
                    .contains { visit($0, depth: depth + 1, inPage: page) }
            }
            let done = windows.contains { visit($0, depth: 0, inPage: false) }
            OneAtATime.log("reprise de page : \(done ? "bouton pressé" : "bouton Lecture introuvable")")
            // Un onglet qu'on vient d'afficher met un instant à se décrire.
            if !done && tries > 1 {
                return queue.asyncAfter(deadline: .now() + 0.4) {
                    play(bundle, title: title, onlyTitled: onlyTitled, tries: tries - 1, then: then)
                }
            }
            DispatchQueue.main.async { then(done) }
        }
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }
}
