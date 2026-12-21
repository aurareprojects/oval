import AppKit
import SwiftUI
import Combine

// Une fenêtre d'îlot, une par écran : souris, survol, glisser, défilement.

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
    /// Un geste (balayer une ligne à fond, glisser, barre de temps) vient de finir avec la souris hors de l'îlot : il ne se referme
    /// pas pour autant. Il attend que la souris y repasse, puis se comporte comme d'habitude (Andy, 18/12 : « on avait déjà dit que non »).
    private var releasedOutside = false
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
        if suppressed { return }
        panel.orderFrontRegardless()
        panel.orderFrontRegardless()                                  // l'îlot au-dessus de son flou
    }

    /// Une vidéo (ou une app) couvre tout cet écran : l'îlot s'efface, il ne gêne pas l'image (voir IslandController.watchCover).
    private(set) var suppressed = false
    func suppress(_ on: Bool) {
        guard on != suppressed else { return }
        suppressed = on
        if on { setExpanded(false); panel.orderOut(nil) } else { panel.orderFrontRegardless() }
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
            releasedOutside = true
            return
        }
        panel.ignoresMouseEvents = !onIsland
        // Ouvert, on peut dépasser un peu à droite (agenda) ou en bas (« À suivre ») : ça compte encore comme dedans,
        // sinon les deux bords sont durs à viser. Les clics, eux, ne sont pris que sur l'îlot.
        let rect = islandRect
        let inside = onIsland || (state.expanded && NSRect(x: rect.minX - Self.overshoot, y: rect.minY - Self.overshoot,
            width: rect.width + 2 * Self.overshoot, height: rect.height + Self.overshoot).contains(NSEvent.mouseLocation))
        if onIsland { releasedOutside = false }
        if releasedOutside, state.expanded { return updateQueue(inside: true) }      // relâché dehors : rien ne se referme
        updateQueue(inside: inside)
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

    // « À suivre » (bord bas) : le délai court dès que la souris entre dans la zone, bouger dedans ne le relance pas.
    // (Les notifications et l'agenda ne s'ouvrent plus au bord : on feuillette, comme sur Android.)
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

    /// L'écran de cette fenêtre (pour savoir laquelle ouvrir quand la souris est quelque part).
    var islandScreenFrame: NSRect { panel.screen?.frame ?? panel.frame }

    /// Le raccourci de la recherche : l'îlot s'ouvre sur « À suivre », le curseur est déjà dans la barre de recherche.
    func openSearch() {
        closeWork?.cancel()
        if !state.expanded { model.expand(state) }
        model.show(page: 0)
        model.setQueue(open: true)
        guard model.queueOpen else { return }      // rien de Music ni de Deezer à chercher : l'îlot reste simplement ouvert
        // Le temps que la liste apparaisse et que la fenêtre accepte le clavier.
        for delay in [0.12, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, model.queueOpen else { return }
                panel.allowKey = true
                panel.makeKey()
                if let field = Self.textField(in: panel.contentView), panel.firstResponder !== field.currentEditor() {
                    panel.makeFirstResponder(field)
                    model.searchActive = true
                }
            }
        }
    }

    private static func textField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        for sub in view.subviews { if let found = textField(in: sub) { return found } }
        return nil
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
            let pages = state.expanded && model.paging
            if pages {      // les pages (notifications ◂ lecteur ▸ agenda) répondent partout, pochette comprise : on ne change plus de titre en glissant
                guard dragLive || (abs(swipe.width) > 6 && abs(swipe.width) > abs(swipe.height)) else { return }
                dragLive = true
                model.drag(swipe.width)
                return
            }
            guard abs(swipe.width) > 40, abs(swipe.width) > abs(swipe.height), state.expanded, settings.swipeToSkip else { return }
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
        // Notifications à la place du lecteur : les doigts font défiler la liste (pour atteindre « Répondre »), ils ne ferment pas.
        if state.expanded, model.notifsOnly { swipe = .zero; return }
        guard event.momentumPhase == [] else { return }
        if event.phase == .began { swipe = .zero; swiped = false }
        // Ramené au mouvement des doigts, quel que soit le réglage de défilement du Mac.
        var sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        if settings.naturalMovement { sign = -sign }
        swipe.width += event.scrollingDeltaX * sign
        swipe.height += event.scrollingDeltaY * sign
        // Sur l'agenda, les doigts qui montent ou descendent font défiler sa liste, rien d'autre.
        let pages = state.expanded && model.paging
        // Sur les notifications ou l'agenda, les doigts qui montent ou descendent font défiler leur liste, rien d'autre.
        if state.expanded, model.page != 0, !scrolling, abs(swipe.height) >= abs(swipe.width) { return }
        // Les pages suivent les doigts en direct ; au lâcher, elles s'aimantent.
        if pages,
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
        } else if abs(swipe.width) > 40, abs(swipe.width) > abs(swipe.height) {
            // Avec des pages : de page, partout (changer de titre en glissant sur la pochette n'existe plus : les boutons le font).
            if pages {
                swiped = true
                model.show(page: model.page + (swipe.width < 0 ? 1 : -1))
            } else if settings.swipeToSkip {
                swiped = true
                if swipe.width < 0 { model.playerNext() } else { model.playerPrevious() }
            }
        }
    }
}
