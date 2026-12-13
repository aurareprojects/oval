import AppKit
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
    private let model = IslandModel()
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var closeWork: DispatchWorkItem?

    // La fenêtre est plus grande que l'îlot (place pour le rebond et l'ombre).
    // Elle ne bouge jamais : seul le dessin à l'intérieur s'anime.
    private let panelSize = CGSize(width: 460, height: 260)

    func stop() { model.players.system.stop() }

    init() {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = FirstClickHostingView(rootView: IslandView(model: model))

        _ = model.players          // commence à lire la musique
        place()
        panel.orderFrontRegardless()
        watchMouse()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }

        // « open Island.app --args --expanded » : démarre déplié (pratique pour le design).
        if CommandLine.arguments.contains("--expanded") { model.expanded = true }
    }

    /// Centre la fenêtre en haut de l'écran à encoche (sinon l'écran principal).
    private func place() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        var centerX = screen.frame.midX
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            centerX = (left.maxX + right.minX) / 2
        } else {
            // Pas d'encoche : on en dessine une de la hauteur de la barre des menus.
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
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
        if inside {
            if !model.expanded { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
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
