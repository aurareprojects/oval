import AppKit
import SwiftUI

/// « Island --snapshot <état> <fichier.png> » : dessine l'îlot avec de fausses données et l'enregistre en image,
/// sans fenêtre visible, sans lecteur, sans réseau. Sert à comparer le Mac à l'Android (planche de parité,
/// voir parity/). États : player, paused, queue, search, swipe, files.
enum Snapshot {
    static func run(_ args: [String]) -> Never {
        guard let i = args.firstIndex(of: "--snapshot"), args.count > i + 2 else { print("usage : --snapshot <état> <fichier.png>"); exit(2) }
        let state = args[i + 1], out = args[i + 2]
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let model = IslandModel()
        model.designMode = true
        let screen = IslandScreen()
        screen.pill = false
        screen.notch = CGSize(width: 185, height: 32)
        screen.expanded = true

        var track = NowPlaying(sourceName: "Musique", bundleID: "com.apple.Music", title: "My Only Vice",
                               artist: "Justice, The Weeknd", album: "", duration: 300, isPlaying: state != "paused",
                               position: 134, shuffle: false, repeatMode: .off, favorite: false)
        let cover = NSImage(size: NSSize(width: 480, height: 480), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 1, green: 0.48, blue: 0.35, alpha: 1), NSColor(red: 0.48, green: 0.16, blue: 0.54, alpha: 1)])?
                .draw(in: rect, angle: 45)
            return true
        }
        track.artwork = cover
        track.badge = ProcessInfo.processInfo.environment["ISLAND_BADGE"]   // test : montrer la ligne qualité
        track.tint = NSColor(red: 0.95, green: 0.45, blue: 0.5, alpha: 1)
        model.track = track

        if ["queue", "search", "swipe", "probe"].contains(state) {
            let songs = [("Genesis", "Justice"), ("Starboy", "The Weeknd"), ("D.A.N.C.E.", "Justice"), ("Blinding Lights", "The Weeknd"),
                         ("Stress", "Justice"), ("Take My Breath", "The Weeknd")]
            model.designQueue(songs.enumerated().map { NowQueue.Item(key: "k\($0.offset)", title: $0.element.0, artist: $0.element.1, art: nil, manual: $0.offset == 1) },
                              open: true)
        }
        if state == "search" { model.searchText = "justice" }
        if state == "files" { model.phones = [Phone(id: 1, name: "Galaxy S25")]; model.dropActive = true }
        if state == "multi" { model.phones = [Phone(id: 1, name: "Galaxy S25"), Phone(id: 2, name: "Pixel 9")]; model.dropActive = true; model.dropIndex = 1 }
        if state == "sending" || state == "received" {
            let done = state == "received"
            model.transfer = Transfer(name: "IMG_20261216_182244_très_long_nom_de_fichier.jpg", phone: "Galaxy S25",
                                      direction: done ? .incoming : .out, fraction: done ? 1 : 0.42, state: done ? .done : .active,
                                      url: URL(fileURLWithPath: "/System/Library/Desktop Pictures/Solid Colors/Black.png"))
        }
        if state == "swipe" { model.designSwipe(key: "k2") }

        let size = NSSize(width: 780, height: 520)
        if state == "blur" {
            // Montre le flou du bureau une seconde en haut de l'écran principal et le photographie (test visuel).
            let size = CGSize(width: 1100, height: 560)
            let window = BackdropBlur.window(size: size, level: NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3))
            let frame = NSScreen.screens[0].frame
            window.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
            window.alphaValue = 1
            window.orderFrontRegardless()
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-R", "\(Int(frame.midX - 550)),0,1100,560", out]
            try? shot.run(); shot.waitUntilExit()
            exit(0)
        }
        if state == "probe" { Probe.run(model: model, screen: screen, size: size) }
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .black
        let host = NSHostingView(rootView: IslandView(model: model, screen: screen).frame(width: size.width, height: size.height, alignment: .top))
        window.contentView = host
        window.orderBack(nil)
        // Le temps que SwiftUI pose la mise en page et finisse ses animations.
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
        do { try png.write(to: URL(fileURLWithPath: out)) } catch { print(error); exit(1) }
        exit(0)
    }
}


/// « --snapshot probe x » : rejoue des glissés de souris sur une ligne de la liste, dans une vraie fenêtre (hors écran,
/// comme l'îlot : panneau qui ne s'active pas), et dit ce que le modèle en a fait. Sert à reproduire les défauts de geste.
enum Probe {
    static func run(model: IslandModel, screen: IslandScreen, size: NSSize) -> Never {
        let panel = IslandPanel(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.allowKey = true
        panel.backgroundColor = .clear
        let host = FirstClickHostingView(rootView: IslandView(model: model, screen: screen).frame(width: size.width, height: size.height, alignment: .top))
        host.model = model
        panel.contentView = host
        panel.orderFrontRegardless()
        func spin(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        spin(1.2)
        var number = 0
        func post(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            number += 1
            guard let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: size.height - y), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                             context: nil, eventNumber: number, clickCount: 1, pressure: 1) else { return }
            panel.sendEvent(e)
        }
        func swipe(from x: CGFloat, to end: CGFloat, y: CGFloat, steps: Int, pause: Double) {
            post(.leftMouseDown, x, y); spin(0.02)
            for i in 1...steps { post(.leftMouseDragged, x + (end - x) * CGFloat(i) / CGFloat(steps), y); spin(pause) }
            let during = model.queueSwipe?.x
            post(.leftMouseUp, end, y); spin(0.05)
            print(String(format: "  pendant : %@ · après : revealed=%@ (swipe=%@)", during.map { String(format: "%.0f", $0) } ?? "rien",
                         model.queueRevealed ?? "non", model.queueSwipe == nil ? "fini" : "en cours"))
            spin(0.8)
        }
        let rowY: CGFloat = 264
        print("1) premier glissé lent (fenêtre pas encore clé) :"); swipe(from: 300, to: 380, y: rowY, steps: 16, pause: 0.02)
        print("   fenêtre clé ? \(panel.isKeyWindow)")
        model.queueRevealed = nil; spin(0.5)
        print("2) deuxième glissé lent :"); swipe(from: 300, to: 380, y: rowY, steps: 16, pause: 0.02)
        model.queueRevealed = nil; spin(0.5)
        print("3) glissé rapide, très loin :"); swipe(from: 300, to: 520, y: rowY, steps: 4, pause: 0.005)
        exit(0)
    }
}
