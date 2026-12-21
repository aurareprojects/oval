import AppKit
import Combine
import SwiftUI

/// Fenêtre sans bordure, posée par-dessus la barre des menus.
final class IslandPanel: NSPanel {
    /// Faux sauf quand la liste « À suivre » est ouverte : sa barre de recherche a besoin du clavier
    /// (la fenêtre ne rend pas l'app active, Music garde le focus).
    var allowKey = false
    /// Appelé à chaque clic, avec « est-ce tombé dans un champ de texte ? ».
    var onClick: ((Bool) -> Void)?
    override var canBecomeKey: Bool { allowKey }
    /// Le premier clic dans la fenêtre la rend clé en plein milieu du geste : SwiftUI perdait alors ce premier glissé
    /// (il fallait recommencer). On la rend clé AVANT de lui donner le clic.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            if allowKey, !isKeyWindow { makeKey() }
            var view = contentView?.hitTest(event.locationInWindow)
            while let v = view, !(v is NSTextField || v is NSTextView) { view = v.superview }
            onClick?(allowKey && view != nil)
        }
        super.sendEvent(event)
    }
    // Sans ça, macOS peut repousser la fenêtre sous la barre des menus.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// Le premier clic doit agir, même si l'app n'est pas active.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Des fichiers glissés sur la pilule : le modèle le sait (pour l'afficher) et reçoit les fichiers.
    var model: IslandModel?
    /// Le fichier glissé arrive sur l'îlot (vrai) ou s'en va (faux) : la fenêtre ouvre ou referme, en douceur.
    var onDrag: ((Bool) -> Void)?
    private var dropped = false
    private let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard Settings.shared.files, sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: fileOptions) else { return [] }
        dropped = false
        onDrag?(true)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        model?.dropIndex = phoneIndex(sender)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { onDrag?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { if !dropped { onDrag?(false) }; dropped = false }

    /// Plusieurs téléphones : la carte les montre en colonnes égales ; celle sous le curseur reçoit le fichier.
    private func phoneIndex(_ sender: NSDraggingInfo) -> Int? {
        guard let count = model?.phones.count, count > 1 else { return nil }
        let x = convert(sender.draggingLocation, from: nil).x - (bounds.midX - Theme.expandedWidth / 2)
        return min(max(Int(x / (Theme.expandedWidth / CGFloat(count))), 0), count - 1)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let index = phoneIndex(sender)
        dropped = true
        withAnimation(Theme.open) { model?.dropActive = false }
        model?.dropIndex = nil
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        model?.onDrop?(urls, index)
        return true
    }
}

final class IslandController {
    let model = IslandModel.current
    /// Une fenêtre par écran affiché, repérée par le numéro de l'écran.
    private var windows: [NSNumber: IslandWindow] = [:]
    private var monitors: [Any] = []
    private var settingsWatch: AnyCancellable?
    private var settings: Settings { .shared }

    /// Mirror se ferme avec un lecteur de musique en route, et son volume (< 100 %) disparaîtrait avec lui : la musique sortirait à plein volume.
    var needsGentleQuit: Bool {
        guard !AppVolume.macHasVolume, AppVolume.shared.master < 0.95, let track = model.track, track.isPlaying,
              IslandModel.isMusicApp(track.bundleID) else { return false }
        return true
    }

    /// Un petit fondu, avec une jauge qui descend dans l'îlot, puis la pause ; ensuite seulement Mirror se ferme.
    /// Jamais de pause pour un autre son que la musique (YouTube…) : voir `stop`.
    func quitGently(then done: @escaping () -> Void) {
        let fade = 0.6
        model.notice = Notice(symbol: "pause.fill", title: "", level: 1, tint: .white)
        model.togglePlay(fadeOut: fade, byYou: false)
        let steps = 12
        for step in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + fade * Double(step) / Double(steps)) { [weak self] in
                self?.model.notice = Notice(symbol: "pause.fill", title: "", level: 1 - Double(step) / Double(steps), tint: .white)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + fade + 0.5, execute: done)      // la pause a le temps d'arriver
    }

    func stop() {
        // Le volume de Mirror disparaît avec lui : les sons qui restent (YouTube, un navigateur…) ne sont JAMAIS mis en pause ;
        // leur volume remonte en douceur au lieu de sauter d'un coup.
        if !AppVolume.macHasVolume && AppVolume.shared.master < 0.95 && AudioOutputs.anyPlaying(except: []) { AppVolume.shared.swellToFull(over: 0.7) }
        model.players.system.stop()
    }

    init() {
        _ = model.players          // commence à lire la musique
        model.startWatching()      // batterie, son, calendrier
        place()
        checkFront()
        watchMouse()
        watchScroll()
        watchCover()
        settingsWatch = settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.place(); self?.checkFront(); self?.model.hudKeys?.update() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.checkFront() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }

        // « --args --notice » : une alerte d'exemple (pour le design).
        if CommandLine.arguments.contains("--notice") {
            model.show(Notice(symbol: "bolt.fill", title: "En charge", detail: "82 %", tint: .green), for: 15, sound: false)
        }

        // « --args --demo-calendar » : faux évènements, pour le design.
        if CommandLine.arguments.contains("--demo-calendar") {
            model.demoCalendar = true
            model.events = [DayEvent(id: "1", title: "Studio", time: "9:00 – 10:00", color: .blue, past: true),
                            DayEvent(id: "2", title: "Anniversaire Nathalie", time: "Toute la journée", color: .purple),
                            DayEvent(id: "3", title: "Mix", time: "17:00 – 18:00", color: .blue),
                            DayEvent(id: "4", title: "Sport", time: "19:30 – 20:30", color: .green)]
        }

        // « --args --agenda » : ouvre sur la page de l'agenda (pour le design).
        if CommandLine.arguments.contains("--agenda") {
            windows.values.forEach { $0.setExpanded(true) }
            model.show(page: 1)
        }

        // Le raccourci de la recherche (réglage « Raccourcis ») : l'îlot de l'écran où est la souris s'ouvre, curseur dans la recherche.
        GlobalShortcut.shared.action = { [weak self] in self?.openSearch() }
        GlobalShortcut.shared.set(KeyCombo(settings.searchShortcut))

        // « --args --search » : comme le raccourci de la recherche (pour l'essayer sans toucher au clavier).
        if CommandLine.arguments.contains("--search") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.openSearch() } }

        // « open Island.app --args --expanded » : démarre déplié (pratique pour le design).
        if CommandLine.arguments.contains("--expanded") { windows.values.forEach { $0.setExpanded(true) } }
    }

    func openSearch() {
        let mouse = NSEvent.mouseLocation
        let window = windows.values.first { $0.islandScreenFrame.contains(mouse) } ?? windows.values.first
        window?.openSearch()
    }

    /// Les écrans choisis dans les préférences.
    private var chosenScreens: [NSScreen] {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        let main = NSScreen.screens.first       // l'écran principal (celui de la barre des menus)
        switch settings.display {
        case "main": return [main].compactMap { $0 }
        case "auto": return [notched ?? main].compactMap { $0 }
        default: return NSScreen.screens
        }
    }

    /// Ouvre, déplace ou ferme les fenêtres selon les écrans branchés.
    private func place() {
        var kept: [NSNumber: IslandWindow] = [:]
        for screen in chosenScreens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let window = windows[id] ?? IslandWindow(model: model)
            window.apply(to: screen)
            kept[id] = window
        }
        for (id, window) in windows where kept[id] == nil {
            window.setExpanded(false)
            window.panel.close()
        }
        windows = kept
    }

    /// Quand une fenêtre d'une autre app couvre tout un écran (vidéo en plein écran, jeu, présentation), l'îlot s'efface sur cet écran,
    /// quel qu'il soit. On regarde au changement d'espace ou d'app, puis toutes les 2 s (lire la liste des fenêtres coûte presque rien).
    private func watchCover() {
        let check = { [weak self] in self?.updateCover() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in check() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in check() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in check() }.tolerance = 0.8      // le système regroupe ce réveil avec d'autres
    }

    private func updateCover() {
        let covered = settings.hideInFullscreen ? Self.coveredScreens() : []
        for (id, window) in windows { window.suppress(covered.contains(id)) }
    }

    /// Les écrans entièrement couverts par une fenêtre ordinaire d'une autre app.
    static func coveredScreens() -> Set<NSNumber> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        var out = Set<NSNumber>()
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowOwnerPID as String] as? Int32) != me,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict) else { continue }
            for screen in NSScreen.screens {
                // CoreGraphics compte depuis le haut de l'écran principal.
                let f = screen.frame
                let cg = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
                // Strict : une fenêtre zoomée commence sous la barre des menus, jamais à 0. (Sur un écran à encoche, le plein écran de macOS
                // reste sous l'encoche : l'îlot n'y gêne pas l'image, on le laisse.)
                if rect.width >= cg.width - 1, rect.height >= cg.height - 1, abs(rect.minX - cg.minX) < 2, abs(rect.minY - cg.minY) < 2,
                   let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber { out.insert(id) }
            }
        }
        return out
    }

    private func checkFront() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let value = front != nil && front == model.track?.bundleID
        if value != model.sourceIsFront { withAnimation(Theme.close) { model.sourceIsFront = value } }
    }

    private func watchScroll() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.windows.values.first { $0.panel === event.window }?.scrolled(event)
            return event
        }
        if let monitor { monitors.append(monitor) }
        // Même geste avec la souris : clic et glisser de côté.
        let drag = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let window = self?.windows.values.first(where: { $0.panel === event.window }) else { return event }
            if event.type == .leftMouseUp { return window.mouseReleased() ? nil : event }
            window.dragged(event)
            return event
        }
        if let drag { monitors.append(drag) }
    }

    private func watchMouse() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let moved = { [weak self] in self?.windows.values.forEach { $0.mouseMoved() } }
        // « global » = souris sur les autres apps ; « local » = sur notre fenêtre.
        monitors += [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { _ in moved() },
            NSEvent.addLocalMonitorForEvents(matching: moves) { event in moved(); return event },
            NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                // Un glisser de fichier qui finit ailleurs ne doit jamais laisser la carte « Déposer » coincée.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.model.dropActive = false; self?.model.dropIndex = nil }
            },
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
                self?.windows.values.forEach { $0.setExpanded(false) }
            },
        ].compactMap { $0 }
    }
}
