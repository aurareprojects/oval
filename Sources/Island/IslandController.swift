import AppKit
import Combine
import SwiftUI

/// Fenêtre sans bordure, posée par-dessus la barre des menus.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    // Sans ça, macOS peut repousser la fenêtre sous la barre des menus.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// Le premier clic doit agir, même si l'app n'est pas active.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class IslandController {
    let model = IslandModel()
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    private var settingsWatch: AnyCancellable?
    private var settings: Settings { .shared }
    private var swipe = CGSize.zero
    private var swiped = false

    // La fenêtre est plus grande que l'îlot (place pour le rebond et l'ombre).
    // Elle ne bouge jamais : seul le dessin à l'intérieur s'anime.
    private let panelSize = CGSize(width: 460, height: 260)

    func stop() { model.players.system.stop() }

    init() {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = FirstClickHostingView(rootView: IslandView(model: model))

        _ = model.players          // commence à lire la musique
        applySettings()
        panel.orderFrontRegardless()
        watchMouse()
        watchScroll()
        settingsWatch = settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.applySettings() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.checkFront() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }

        // « open Island.app --args --expanded » : démarre déplié (pratique pour le design).
        if CommandLine.arguments.contains("--expanded") { model.expanded = true }
    }

    private func applySettings() {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        behavior.insert(settings.hideInMissionControl ? .transient : .stationary)
        if !settings.hideInFullscreen { behavior.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = behavior
        panel.sharingType = settings.hideFromCapture ? .none : .readOnly
        place()
        checkFront()
    }

    private func checkFront() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let value = front != nil && front == model.track?.bundleID
        if value != model.sourceIsFront { withAnimation(Theme.close) { model.sourceIsFront = value } }
    }

    /// Gestes à deux doigts sur l'îlot.
    private func watchScroll() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.scrolled(event)
            return event
        }
        if let monitor { monitors.append(monitor) }
    }

    private func scrolled(_ event: NSEvent) {
        guard event.window === panel, event.hasPreciseScrollingDeltas, event.momentumPhase == [] else { return }
        if event.phase == .began { swipe = .zero; swiped = false }
        // Ramené au mouvement des doigts, quel que soit le réglage de défilement du Mac.
        var sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        if settings.naturalMovement { sign = -sign }
        swipe.width += event.scrollingDeltaX * sign
        swipe.height += event.scrollingDeltaY * sign
        guard !swiped else { return }
        if abs(swipe.height) > 40, abs(swipe.height) > abs(swipe.width), settings.swipeToOpen {
            swiped = true
            setExpanded(swipe.height > 0)
        } else if abs(swipe.width) > 60, abs(swipe.width) > abs(swipe.height), settings.swipeToSkip {
            swiped = true
            if swipe.width < 0 { model.next() } else { model.previous() }
        }
    }

    /// Centre la fenêtre en haut de l'écran choisi.
    private func place() {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        let main = NSScreen.screens.first       // l'écran principal (celui de la barre des menus)
        guard let screen = settings.display == "main" ? main : (notched ?? main) else { return }
        var centerX = screen.frame.midX
        if !settings.simulatedNotch, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            centerX = (left.maxX + right.minX) / 2
        } else {
            // Pas d'encoche : on en dessine une de la hauteur de la barre des menus.
            let menuBar = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
            model.notch = CGSize(width: 185, height: max(menuBar, 24))
        }
        panel.setFrame(NSRect(x: centerX - panelSize.width / 2, y: screen.frame.maxY - panelSize.height,
                              width: panelSize.width, height: panelSize.height), display: true)
    }

    /// Zone occupée par l'îlot, en coordonnées écran.
    private var islandRect: NSRect {
        let size = model.size
        // +2 en haut : la souris collée au bord supérieur compte aussi.
        return NSRect(x: panel.frame.midX - size.width / 2, y: panel.frame.maxY - size.height,
                      width: size.width, height: size.height + 2)
    }

    // La fenêtre laisse passer les clics partout, sauf quand la souris est sur l'îlot.
    private func watchMouse() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // « global » = souris sur les autres apps ; « local » = sur notre fenêtre.
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.mouseMoved() },
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in self?.mouseMoved(); return e },
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.setExpanded(false) },
        ].compactMap { $0 }
    }

    private func mouseMoved() {
        let inside = islandRect.contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside
        guard inside != model.hovering else { return }

        withAnimation(Theme.hover) { model.hovering = inside }
        closeWork?.cancel()
        openWork?.cancel()
        if inside {
            if !model.expanded && settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            if settings.expandOnHover {
                let work = DispatchWorkItem { [weak self] in self?.setExpanded(true) }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        } else if model.expanded {
            // Se referme un instant après que la souris est partie.
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }

    private func setExpanded(_ value: Bool) {
        guard model.expanded != value else { return }
        withAnimation(value ? Theme.open : Theme.close) { model.expanded = value }
    }
}
