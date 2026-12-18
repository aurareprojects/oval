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

        if state.hasPrefix("settings-") {   // la fenêtre des réglages, sur une de ses pages
            Settings.shared.page = String(state.dropFirst(9))
            if ProcessInfo.processInfo.environment["ISLAND_PLAYING"] != nil {
                var demo = NowPlaying(sourceName: "Deezer", bundleID: "", title: "My Only Vice", artist: "Justice, The Weeknd", album: "",
                                      duration: 300, isPlaying: true, position: 1, shuffle: false, repeatMode: .off, favorite: false)
                demo.tint = NSColor(red: 0.35, green: 0.75, blue: 0.95, alpha: 1)
                let wide = ProcessInfo.processInfo.environment["ISLAND_PLAYING"] == "wide"
                demo.artwork = NSImage(size: NSSize(width: wide ? 320 : 240, height: wide ? 180 : 240), flipped: false) { rect in
                    NSGradient(colors: [.systemTeal, .systemIndigo])?.draw(in: rect, angle: 30)
                    return true
                }
                IslandModel.current.track = demo
            }
            let size = NSSize(width: 860, height: 760)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: SettingsView(settings: .shared).frame(width: size.width, height: size.height))
            window.contentView = host
            window.orderBack(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            exit(0)
        }

        let model = IslandModel()
        model.designMode = true
        let screen = IslandScreen()
        screen.pill = false
        screen.notch = CGSize(width: 185, height: 32)
        screen.expanded = true

        var track = NowPlaying(sourceName: "Musique", bundleID: "com.apple.Music", title: "My Only Vice",
                               artist: "Justice, The Weeknd", album: "", duration: 300, isPlaying: state != "paused",
                               position: 134, shuffle: false, repeatMode: .off, favorite: false)
        let coverWidth: CGFloat = ProcessInfo.processInfo.environment["ISLAND_WIDE"] != nil ? 854 : 480   // test : une miniature de vidéo
        let cover = NSImage(size: NSSize(width: coverWidth, height: 480), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 1, green: 0.48, blue: 0.35, alpha: 1), NSColor(red: 0.48, green: 0.16, blue: 0.54, alpha: 1)])?
                .draw(in: rect, angle: 45)
            return true
        }
        if ProcessInfo.processInfo.environment["ISLAND_DEEZER"] != nil { track.bundleID = DeezerPilot.bundle; track.sourceName = "Deezer"; track.favorite = true }   // test : voir le cœur de Deezer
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
        model.history = []
        if ProcessInfo.processInfo.environment["ISLAND_HISTORY"] != nil {   // test : des titres « Précédemment »
            model.history = [("Phantom", "Justice"), ("Save Your Tears", "The Weeknd")].map { NowQueue.Item(key: "history:\($0.0)", title: $0.0, artist: $0.1, art: nil, manual: false) }
        }
        if ProcessInfo.processInfo.environment["ISLAND_LAUNCHING"] != nil { model.queueLaunching = true }   // test : un mix se prépare
        if state == "search" { model.searchText = "justice" }
        if state == "search", ProcessInfo.processInfo.environment["ISLAND_ALBUMS"] != nil {     // test : les albums en cartes
            model.searchWork?.cancel()
            model.searchLoading = false
            model.searchHits = ["Cross", "Woman", "Hyperdrama", "Audio, Video, Disco"].enumerated().map { Search.Hit(storeID: "album:\($0.offset)", title: $0.element, artist: "Album · Justice") }
                + ["Genesis", "D.A.N.C.E.", "Stress"].enumerated().map { Search.Hit(storeID: "\($0.offset)", title: $0.element, artist: "Justice") }
        }
        if state == "daw" {     // volume touché alors qu'Ableton est devant
            screen.expanded = false
            model.notice = Notice(symbol: "speaker.slash.fill", title: "Ableton", detail: "Pas concerné", tint: .orange)
        }
        if state == "dawopen" {     // le même, lecteur ouvert
            model.notice = Notice(symbol: "speaker.slash.fill", title: "Ableton", detail: "Pas concerné", tint: .orange)
        }
        if state == "notif" {   // une conversation avec deux personnes, empilée
            screen.expanded = false
            model.banner = Banner(app: "Beeper", conv: "Les potes", lines: [.init(from: "Léa", text: "on se voit ce soir ?"),
                .init(from: "Léa", text: "vers 20h"), .init(from: "Max", text: "moi je suis chaud")], icon: nil)
        }
        if state == "notifs" || state == "notifsonly" {   // la page des notifications, à gauche ou à la place du lecteur
            var one = Banner(app: "Beeper", conv: "Les potes", lines: [.init(from: "Léa", text: "on se voit ce soir ?"), .init(from: "Max", text: "moi je suis chaud")], icon: nil)
            one.key = "a"; one.canReply = true
            model.keep(Banner(app: "N26", conv: "Paiement accepté", lines: [.init(from: "", text: "12,40 € chez Carrefour City")], icon: nil))
            model.keep(Banner(app: "Instagram", conv: "max.prod", lines: [.init(from: "", text: "t'as écouté le mix ?")], icon: nil))
            if ProcessInfo.processInfo.environment["ISLAND_MANY"] != nil {      // test : une liste qui défile
                for i in 1...6 { model.keep(Banner(app: "Messages", conv: "Contact \(i)", lines: [.init(from: "", text: "un message")], icon: nil)) }
            }
            model.keep(one)
            model.page = state == "notifs" ? -1 : -2
        }
        if state == "devices" || state == "controls" {      // le bouton d'appareils, menu ouvert ou non
            model.phones = [Phone(id: 1, name: "Galaxy S25 de Andy")]
            model.devicesOpen = state == "devices"
        }
        if state == "ears" || state == "earsopen" {      // des écouteurs branchés, carte ouverte ou non
            model.earbuds = Earbuds(name: "AirPods Pro de Andy", left: 82, right: 80, box: 41, level: nil)
            model.earbudsOpen = state == "earsopen"
        }
        if state == "phone" {      // le Mac en pause, le téléphone joue : c'est son lecteur qu'on voit
            model.track?.isPlaying = false
            var there = NowPlaying(sourceName: "Galaxy S25 de Andy", bundleID: "phone:deezer.android.app", title: "Brianstorm",
                                   artist: "Arctic Monkeys", album: "", duration: 171, isPlaying: true, position: 64)
            there.artwork = NSImage(size: NSSize(width: 240, height: 240), flipped: false) { rect in
                NSGradient(colors: [.systemYellow, .systemBrown])?.draw(in: rect, angle: 30)
                return true
            }
            model.phones = [Phone(id: 1, name: "Galaxy S25 de Andy")]
            model.phoneTrack = there
        }
        if state == "files" { model.phones = [Phone(id: 1, name: "Galaxy S25")]; model.dropActive = true }
        if state == "multi" { model.phones = [Phone(id: 1, name: "Galaxy S25"), Phone(id: 2, name: "Pixel 9")]; model.dropActive = true; model.dropIndex = 1 }
        if state == "sending" || state == "received" {
            let done = state == "received"
            model.transfer = Transfer(name: "IMG_20261216_182244_très_long_nom_de_fichier.jpg", phone: "Galaxy S25",
                                      direction: done ? .incoming : .out, fraction: done ? 1 : 0.42, state: done ? .done : .active,
                                      url: URL(fileURLWithPath: "/System/Library/Desktop Pictures/Solid Colors/Black.png"))
        }
        if state == "calendar" || state == "anim" {
            model.demoCalendar = true
            model.events = [DayEvent(id: "1", title: "Réunion studio", time: "10:00 – 11:00", color: .orange),
                            DayEvent(id: "2", title: "Déjeuner", time: "12:30", color: .green),
                            DayEvent(id: "3", title: "Mix du single", time: "15:00 – 17:00", color: .purple)]
            model.page = 1
        }
        if state == "swipe" { model.designSwipe(key: "k2") }
        if state == "bigcover" { model.bigCover = true }      // la pochette agrandie

        let size = NSSize(width: ["calendar", "notifs", "anim"].contains(state) ? 960 : 780, height: 520)
        if state == "probe" { Probe.run(model: model, screen: screen, size: size) }
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .black
        let host = NSHostingView(rootView: IslandView(model: model, screen: screen).frame(width: size.width, height: size.height, alignment: .top))
        window.contentView = host
        window.orderBack(nil)
        // Le temps que SwiftUI pose la mise en page et finisse ses animations.
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        if state == "anim" || state == "bigcoveranim" {
            var n = 0
            func film(_ seconds: Double, _ label: String) {
                let start = Date()
                while Date().timeIntervalSince(start) < seconds {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.04))
                    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + String(format: "/%02d-%@.png", n, label)))
                    n += 1
                }
            }
            if state == "bigcoveranim" {      // la pochette grandit, puis se rend : images à 25 par seconde
                film(0.1, "rest")
                withAnimation(Theme.open) { model.bigCover = true }; film(0.8, "grow")
                withAnimation(Theme.open) { model.bigCover = false }; film(0.8, "shrink")
                exit(0)
            }
            film(0.1, "cal")
            model.show(page: 0); film(0.17, "player")
            model.show(page: -1); film(0.9, "notifs")
            withAnimation(Theme.close) { screen.expanded = false }; model.page = 0; film(0.7, "close")
            exit(0)
        }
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
        var clicks: [Bool] = []
        panel.onClick = { clicks.append($0) }
        for (name, x, y) in [("titre de la liste", CGFloat(300), CGFloat(190)), ("champ de recherche", 390, 222), ("une ligne", 390, 264), ("le lecteur", 500, 70)] {
            post(.leftMouseDown, x, y); spin(0.05); post(.leftMouseUp, x, y); spin(0.2)
            print("clic sur \(name) (\(Int(x)),\(Int(y))) -> on écrit : \(clicks.last.map(String.init) ?? "rien")")
        }
        panel.onClick = nil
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
