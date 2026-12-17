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
        guard sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: fileOptions) else { return [] }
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

/// La fenêtre de l'îlot sur un écran.
final class IslandWindow {
    let state = IslandScreen()
    let panel: IslandPanel
    private let model: IslandModel
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    private var queueWork: DispatchWorkItem?
    private var swipe = CGSize.zero
    private var swiped = false
    private var dragSwiped = false
    private var dragLive = false
    private var startedOnArtwork = false
    private var startedOnQueue = false
    private var scrolling = false
    private var lastWheelStep = Date.distantPast
    private var settings: Settings { .shared }

    // La fenêtre est plus grande que l'îlot (place pour le rebond et l'ombre).
    // Elle ne bouge jamais : seul le dessin à l'intérieur s'anime.
    private let panelSize = CGSize(width: 960, height: 540)

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let content = FirstClickHostingView(rootView: IslandView(model: model, screen: state))
        content.model = model
        content.onDrag = { [weak self] inside in self?.fileDrag(inside) }
        content.registerForDraggedTypes([.fileURL])
        panel.contentView = content
        // Le clavier sert à la recherche de « À suivre » et aux réponses aux notifications.
        keyWatch = model.$queueOpen.combineLatest(model.$page).sink { [weak self] open, page in
            guard let self else { return }
            panel.allowKey = (open || page < 0) && model.owns(state)
            if !panel.allowKey, model.owns(state), model.searchActive { model.searchActive = false }
        }
        // « On écrit » : seulement après un clic dans un champ de texte. Un clic ailleurs dans l'îlot laisse les bords réagir.
        panel.onClick = { [weak self] inText in
            guard let self, model.searchActive != inText else { return }
            model.searchActive = inText
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, model.owns(state) else { return }
            model.searchActive = false
            // Le clavier est rendu : si la souris n'est plus sur l'îlot, il se referme comme d'habitude.
            if !model.searching && state.expanded && !islandRect.contains(NSEvent.mouseLocation) {
                closeWork?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            }
        }
    }
    private var keyWatch: AnyCancellable?

    private var dropWork: DispatchWorkItem?
    /// Un fichier passe sur l'îlot : il s'ouvre sur « Déposer » ; le fichier s'en va : il se referme avec la carte encore
    /// dessus (sinon le lecteur apparaissait une demi-seconde entre les deux), qui n'est rangée qu'une fois refermé.
    private func fileDrag(_ inside: Bool) {
        dropWork?.cancel()
        if inside {
            closeWork?.cancel()
            openWork?.cancel()
            model.expand(state)
            withAnimation(Theme.open) { model.dropActive = true }
            return
        }
        guard model.dropActive else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            closeWork?.cancel()
            openWork?.cancel()
            setExpanded(false)
            let tidy = DispatchWorkItem { [weak self] in self?.model.dropActive = false; self?.model.dropIndex = nil }
            dropWork = tidy
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: tidy)
        }
        dropWork = work
        // Un court instant : frôler le bord ne fait pas clignoter.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Réglages et place en haut de `screen`.
    func apply(to screen: NSScreen) {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        behavior.insert(settings.hideInMissionControl ? .transient : .stationary)
        if !settings.hideInFullscreen { behavior.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = behavior
        panel.sharingType = settings.hideFromCapture ? .none : .readOnly

        var centerX = screen.frame.midX
        // Une vraie encoche : on l'épouse toujours. « Sans encoche » ne concerne que les autres écrans.
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.pill = false
            state.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            centerX = (left.maxX + right.minX) / 2
        } else {
            // Pas d'encoche : la pilule, ou (au choix) une encoche dessinée.
            state.pill = settings.externalStyle == "pill"
            let menuBar = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
            state.notch = CGSize(width: 185, height: max(menuBar, 24))
        }
        panel.setFrame(NSRect(x: centerX - panelSize.width / 2, y: screen.frame.maxY - panelSize.height,
                              width: panelSize.width, height: panelSize.height), display: true)
        panel.orderFrontRegardless()
        panel.orderFrontRegardless()                                  // l'îlot au-dessus de son flou
    }

    /// Zone occupée par l'îlot, en coordonnées écran.
    private var islandRect: NSRect {
        let size = state.size(model)
        // +2 en haut : la souris collée au bord supérieur compte aussi.
        return NSRect(x: panel.frame.midX - size.width / 2 + state.shift(model), y: panel.frame.maxY - state.margin - size.height,
                      width: size.width, height: size.height + state.margin + 2)
    }

    // La fenêtre laisse passer les clics partout, sauf quand la souris est sur l'îlot.
    func mouseMoved() {
        let onIsland = islandRect.contains(NSEvent.mouseLocation)
        // Un geste commencé sur une ligne (balayage, poignée) ou sur la barre de progression peut sortir de l'îlot :
        // tant que le bouton est enfoncé, rien ne se referme.
        if state.expanded, NSEvent.pressedMouseButtons & 1 != 0,
           startedOnQueue || model.queueSwipe != nil || model.queueDrag != nil || model.scrubbing {
            panel.ignoresMouseEvents = false
            closeWork?.cancel()
            return
        }
        panel.ignoresMouseEvents = !onIsland
        // Ouvert, on peut dépasser un peu à droite (agenda) ou en bas (« À suivre ») : ça compte encore comme dedans,
        // sinon les deux bords sont durs à viser. Les clics, eux, ne sont pris que sur l'îlot.
        let rect = islandRect
        let inside = onIsland || (state.expanded && NSRect(x: rect.minX - Self.overshoot, y: rect.minY - Self.overshoot,
            width: rect.width + 2 * Self.overshoot, height: rect.height + Self.overshoot).contains(NSEvent.mouseLocation))
        updateQueue(inside: inside)
        updateEdge(inside: inside)
        guard inside != state.hovering else { return }

        withAnimation(Theme.hover) { state.hovering = inside }
        closeWork?.cancel()
        openWork?.cancel()
        if inside {
            if !state.expanded && settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            if settings.expandOnHover {
                let work = DispatchWorkItem { [weak self] in self?.setExpanded(true) }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        } else if state.expanded && !model.searchActive && !model.searching && !model.replying {
            // Se referme un instant après que la souris est partie (pas pendant qu'on cherche un titre).
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }

    /// De combien la souris peut dépasser de l'îlot ouvert, à droite et en bas, sans en sortir.
    private static let overshoot: CGFloat = 24

    // L'agenda (bord droit) et « À suivre » (bord bas). On passe de l'un à l'autre directement, et le délai court
    // dès que la souris entre dans la zone : bouger dedans ne le relance pas.
    private var edgeWork: DispatchWorkItem?
    private var edgeTarget: Int?
    private var queueTarget: Bool?
    /// Hauteur de la bande qui ouvre « À suivre » : le vide sous les boutons de lecture, sans mordre sur eux.
    private static let queueZone: CGFloat = 14

    /// Hauteur du lecteur (sans la liste) et distance de la souris à son haut.
    private var playerZone: (base: CGFloat, fromTop: CGFloat) {
        (state.size(model).height - model.queueHeight, panel.frame.maxY - state.margin - NSEvent.mouseLocation.y)
    }

    /// Après une bascule, on regarde de nouveau où est la souris : elle n'a pas besoin de bouger.
    private func settle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.mouseMoved() }
    }

    /// Le bord droit de l'îlot ouvert amène l'agenda ; revenir sur le lecteur le referme.
    private func updateEdge(inside: Bool) {
        func cancel() { edgeWork?.cancel(); edgeWork = nil; edgeTarget = nil }
        guard state.expanded, inside, !model.filesShown, !model.searchActive, !model.searching, !model.replying else { return cancel() }
        let rect = islandRect
        let x = NSEvent.mouseLocation.x
        let zone = playerZone
        let target: Int?
        switch model.page {
        case 0:
            let above = zone.fromTop < zone.base - Self.queueZone
            if model.hasPages, above, x > rect.maxX - state.sidePad - 4 { target = 1 }
            else if settings.notifications, above, x < rect.minX + state.sidePad - 4 { target = -1 }
            else { target = nil }
        case 1: target = x < rect.minX + Theme.expandedWidth - 40 ? 0 : nil
        case -1: target = x > rect.maxX - Theme.expandedWidth + 40 ? 0 : nil
        default: target = nil      // à la place du lecteur : elles restent jusqu'à ce qu'on parte
        }
        guard let target else { return cancel() }
        guard target != edgeTarget else { return }
        cancel()
        edgeTarget = target
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            edgeWork = nil; edgeTarget = nil
            model.show(page: target)      // referme « À suivre » au passage
            settle()
        }
        edgeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// « À suivre » : la souris en bas du lecteur ouvre la liste (même depuis l'agenda), la remonter (ou sortir) la ferme.
    private func updateQueue(inside: Bool) {
        func cancel() { queueWork?.cancel(); queueWork = nil; queueTarget = nil }
        // Deux écrans : la souris « hors de mon îlot » ne doit pas refermer la file ouverte sur l'autre.
        guard model.owns(state) else { return cancel() }
        if model.filesShown || model.notifsOpen { return cancel() }
        if model.searchActive || model.searching { return cancel() }   // on tape : la liste reste ouverte
        guard state.expanded, inside, model.canShowQueue else {
            cancel()
            if model.queueOpen && !(state.expanded && inside) { model.setQueue(open: false) }
            return
        }
        let zone = playerZone
        let overPlayer = NSEvent.mouseLocation.x < islandRect.minX + Theme.expandedWidth
        let wants = model.queueOpen ? zone.fromTop > zone.base - 70
            : zone.fromTop > zone.base - Self.queueZone && (model.page == 0 || overPlayer)
        guard wants != model.queueOpen else { return cancel() }
        guard wants != queueTarget else { return }
        cancel()
        queueTarget = wants
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            queueWork = nil; queueTarget = nil
            if wants, model.page != 0 { model.show(page: 0) }
            model.setQueue(open: wants)
            settle()
        }
        queueWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (wants ? 0.12 : 0.1), execute: work)
    }

    /// La liste « À suivre », en coordonnées de la fenêtre (l'origine est en bas).
    private func overQueue(_ point: NSPoint) -> Bool {
        guard model.queueHeight > 0 else { return false }
        let size = state.size(model)
        let left = panel.frame.width / 2 - size.width / 2
        let top = panel.frame.height - state.margin - size.height + model.queueHeight
        return NSRect(x: left, y: panel.frame.height - state.margin - size.height, width: size.width, height: top - (panel.frame.height - state.margin - size.height)).contains(point)
    }

    /// La pochette, en coordonnées de la fenêtre (l'origine est en bas).
    private func overArtwork(_ point: NSPoint) -> Bool {
        guard model.page == 0, model.track != nil else { return false }
        let left = panel.frame.width / 2 - Theme.expandedWidth / 2 + state.sidePad
        let top = panel.frame.height - state.margin - state.topInset - state.fromHeight(model) - 8
        return NSRect(x: left, y: top - 60, width: 96, height: 60).insetBy(dx: -8, dy: -8).contains(point)
    }

    func setExpanded(_ value: Bool) {
        guard state.expanded != value else { return }
        if value { return model.expand(state) }
        model.islandOpened(false)
        withAnimation(Theme.close) { state.expanded = false }
    }

    /// Clic et glisser à la souris : même geste de côté qu'au trackpad (les pages suivent le doigt,
    /// ou le titre change sur la pochette).
    func dragged(_ event: NSEvent) {
        guard !model.filesShown else { return }
        switch event.type {
        case .leftMouseDown:
            swipe = .zero; swiped = false; dragSwiped = false; dragLive = false
            startedOnArtwork = overArtwork(event.locationInWindow)
            startedOnQueue = overQueue(event.locationInWindow)
        case .leftMouseDragged:
            // Pendant un glissé sur la barre de progression, rien d'autre.
            // Sur la liste « À suivre » (balayer une ligne, la tirer) : c'est elle qui répond.
            guard !swiped, !model.scrubbing, !startedOnQueue else { return }
            swipe.width += event.deltaX
            swipe.height += event.deltaY
            let pages = false      // plus de pages à glisser : l'agenda s'ouvre au bord droit
            if pages && !startedOnArtwork {
                guard dragLive || (abs(swipe.width) > 6 && abs(swipe.width) > abs(swipe.height)) else { return }
                dragLive = true
                model.drag(swipe.width)
                return
            }
            guard abs(swipe.width) > 60, abs(swipe.width) > abs(swipe.height), state.expanded, settings.swipeToSkip else { return }
            swiped = true; dragSwiped = true
            if swipe.width < 0 { model.playerNext() } else { model.playerPrevious() }
        default: break
        }
    }

    /// Relâchement de la souris. Vrai : le glissé a servi, le clic doit être ignoré.
    func mouseReleased() -> Bool {
        startedOnQueue = false
        settle()                  // lâché en dehors : l'îlot se referme comme d'habitude
        if dragLive {
            dragLive = false
            let moved = abs(swipe.width) > 6
            model.endDrag()
            return moved
        }
        defer { dragSwiped = false }
        return dragSwiped
    }

    /// Gestes à deux doigts sur l'îlot.
    func scrolled(_ event: NSEvent) {
        guard !model.filesShown else { return }       // la carte « fichiers » est là : rien ne bouge dessous
        // Molette de souris : Maj + molette = le geste de côté (page suivante / précédente, ou titre sur la pochette).
        if !event.hasPreciseScrollingDeltas {
            guard event.modifierFlags.contains(.shift), state.expanded else { return }
            // macOS range le défilement Maj + molette tantôt en X, tantôt en Y selon la souris.
            let step = event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.scrollingDeltaY
            guard step != 0, Date().timeIntervalSince(lastWheelStep) > 0.3 else { return }   // un cran = un changement
            lastWheelStep = Date()
            let forward = step < 0
            if settings.swipeToSkip {
                if forward { model.playerNext() } else { model.playerPrevious() }
            }
            return
        }
        // Sur la liste « À suivre » : les doigts qui montent ou descendent la font défiler, rien d'autre (sinon l'îlot se refermait).
        if state.expanded, model.queueOpen, overQueue(event.locationInWindow) { swipe = .zero; return }
        // Même chose sur les notifications : les doigts font défiler la liste (pour atteindre « Répondre »), ils ne ferment pas.
        if state.expanded, model.notifsOnly
            || (model.notifsSide && event.locationInWindow.x < panel.frame.width / 2 - Theme.expandedWidth / 2) {
            swipe = .zero
            return
        }
        guard event.momentumPhase == [] else { return }
        if event.phase == .began { swipe = .zero; swiped = false }
        // Ramené au mouvement des doigts, quel que soit le réglage de défilement du Mac.
        var sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        if settings.naturalMovement { sign = -sign }
        swipe.width += event.scrollingDeltaX * sign
        swipe.height += event.scrollingDeltaY * sign
        // Sur l'agenda, les doigts qui montent ou descendent font défiler sa liste, rien d'autre.
        let pages = false
        // Agenda ouvert : sur lui, les doigts qui montent ou descendent font défiler sa liste, rien d'autre.
        if state.expanded, model.calendarOpen, abs(swipe.height) >= abs(swipe.width),
           event.locationInWindow.x > panel.frame.width / 2 - Theme.expandedWidth / 2 + Theme.expandedWidth { return }
        // Les pages suivent les doigts en direct ; au lâcher, elles s'aimantent.
        if pages, !overArtwork(event.locationInWindow),
           scrolling || (abs(swipe.width) > 6 && abs(swipe.width) > abs(swipe.height)) {
            scrolling = true
            model.drag(swipe.width)
            if event.phase == .ended || event.phase == .cancelled {
                scrolling = false
                model.endDrag()
            }
            return
        }
        if event.phase == .ended || event.phase == .cancelled { scrolling = false }
        guard !swiped else { return }
        if abs(swipe.height) > 40, abs(swipe.height) > abs(swipe.width), settings.swipeToOpen {
            swiped = true
            setExpanded(swipe.height > 0)
        } else if abs(swipe.width) > 60, abs(swipe.width) > abs(swipe.height) {
            // Avec des pages : de page ; sur la pochette, de morceau (changer de lecteur ne se fait plus en glissant).
            if pages && !overArtwork(event.locationInWindow) {
                swiped = true
                model.show(page: model.page + (swipe.width < 0 ? 1 : -1))
            } else if settings.swipeToSkip {
                swiped = true
                if swipe.width < 0 { model.playerNext() } else { model.playerPrevious() }
            }
        }
    }
}

final class IslandController {
    let model = IslandModel.current
    /// Une fenêtre par écran affiché, repérée par le numéro de l'écran.
    private var windows: [NSNumber: IslandWindow] = [:]
    private var monitors: [Any] = []
    private var settingsWatch: AnyCancellable?
    private var settings: Settings { .shared }

    func stop() {
        // Le volume d'Oval disparaît avec lui : ce qui joue sortirait à plein volume.
        if !AppVolume.macHasVolume && AppVolume.shared.master < 0.95 && model.players.system.info["playing"] as? Bool == true {
            model.players.system.send(1)                 // pause
            Thread.sleep(forTimeInterval: 0.5)           // le temps qu'elle arrive
        }
        model.players.system.stop()
    }

    init() {
        _ = model.players          // commence à lire la musique
        model.startWatching()      // batterie, son, calendrier
        place()
        checkFront()
        watchMouse()
        watchScroll()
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

        // « open Island.app --args --expanded » : démarre déplié (pratique pour le design).
        if CommandLine.arguments.contains("--expanded") { windows.values.forEach { $0.setExpanded(true) } }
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
