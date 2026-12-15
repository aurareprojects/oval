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

        if ["queue", "search", "swipe"].contains(state) {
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
