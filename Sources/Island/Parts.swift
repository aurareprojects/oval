import AppKit
import SwiftUI

/// « Island --parts <images> <sortie> » : l'app dessine elle-même les états de l'îlot, en PNG, pour la démo de aurare.app/mirror
/// (voir web-demo.sh). La page n'a plus qu'à les animer : icônes, marges, textes viennent d'ici, des vraies vues.
/// Ce qui bouge en continu (pochette, barres, progression) est laissé vide : la page le dessine à la place notée dans parts.json.
/// Rien n'est lu ni commandé : ni musique, ni réseau, ni téléphone.
enum Parts {
    static var on = false
    static var spots: [String: CGRect] = [:]

    static func run(_ args: [String]) -> Never {
        guard let i = args.firstIndex(of: "--parts"), args.count > i + 2 else { print("usage : --parts <images> <sortie>"); exit(2) }
        let assets = URL(fileURLWithPath: args[i + 1]), out = URL(fileURLWithPath: args[i + 2])
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        on = true
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let model = IslandModel()
        model.designMode = true
        let screen = IslandScreen()
        screen.notch = CGSize(width: 185, height: 32)

        func image(_ name: String) -> NSImage? { NSImage(contentsOf: assets.appendingPathComponent(name)) }
        func data(_ name: String) -> Data? { try? Data(contentsOf: assets.appendingPathComponent(name)) }
        let songs: [String: (String, String)] = [
            "getlucky": ("Get Lucky", "Daft Punk, Pharrell Williams"), "beautiful": ("Beautiful Things", "Benson Boone"),
            "flower": ("Flower In A Hurricane", "Justice, Tame Impala, SZA"), "bantu": ("Bantu", "SDM"), "grandpalace": ("Grand Palace", "SDM"),
            "ig": ("I.G", "SDM"), "sportscar": ("Sports car", "Tate McRae"), "birds": ("BIRDS OF A FEATHER", "Billie Eilish"),
            "blinding": ("Blinding Lights", "The Weeknd"), "dance": ("D.A.N.C.E", "Justice"),
        ]
        func track(_ id: String, deezer: Bool = false, fav: Bool = false, playing: Bool = true, at position: Double = 42) -> NowPlaying {
            var t = NowPlaying(sourceName: deezer ? "Deezer" : "Music", bundleID: deezer ? DeezerPilot.bundle : "com.apple.Music",
                               title: songs[id]!.0, artist: songs[id]!.1, album: "", duration: 220, isPlaying: playing,
                               position: position, shuffle: false, repeatMode: .off, favorite: fav)
            t.updatedAt = Date()
            t.artwork = image(id + ".jpg")
            return t
        }
        func items(_ ids: [String]) -> [NowQueue.Item] {
            ids.map { NowQueue.Item(key: $0, title: songs[$0]!.0, artist: songs[$0]!.1, art: data($0 + ".jpg"), manual: false) }
        }

        let size = NSSize(width: 960, height: 620)
        let host = NSHostingView(rootView: IslandView(model: model, screen: screen).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = host
        window.orderBack(nil)

        var index: [String: Any] = [:]
        // ISLAND_PARTS_ONLY=notif : ne dessine que les états dont le nom le contient (pour regarder vite un changement).
        let only = ProcessInfo.processInfo.environment["ISLAND_PARTS_ONLY"]
        func shot(_ name: String, _ set: () -> Void) {
            set()
            if let only, !name.contains(only) { return }
            spots = [:]
            model.objectWillChange.send()
            screen.objectWillChange.send()
            RunLoop.current.run(until: Date().addingTimeInterval(1.3))
            let s = screen.size(model)
            let rect = CGRect(x: (size.width - s.width) / 2 + screen.shift(model), y: screen.margin, width: s.width, height: s.height).integral
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            let k = CGFloat(rep.pixelsWide) / size.width
            guard let cut = rep.cgImage?.cropping(to: CGRect(x: rect.minX * k, y: rect.minY * k, width: rect.width * k, height: rect.height * k)),
                  let png = NSBitmapImageRep(cgImage: cut).representation(using: .png, properties: [:]) else { print("raté : \(name)"); return }
            try? png.write(to: out.appendingPathComponent(name + ".png"))
            var at: [String: [Int]] = [:]
            for (key, r) in spots { at[key] = [r.minX - rect.minX, r.minY - rect.minY, r.width, r.height].map { Int($0.rounded()) } }
            index[name] = ["x": Int(rect.minX - size.width / 2), "y": Int(rect.minY), "w": Int(rect.width), "h": Int(rect.height), "spots": at]
        }

        PartsStates.all(model: model, screen: screen, shot: shot, track: track, items: items, image: image, assets: assets)
        let json = try! JSONSerialization.data(withJSONObject: index, options: [.prettyPrinted, .sortedKeys])
        try! json.write(to: out.appendingPathComponent("parts.json"))
        print("\(index.count) états")
        exit(0)
    }
}

extension View {
    /// Note où se trouve cette vue, pour la démo du site. Ne fait rien dans l'app.
    @ViewBuilder func partSpot(_ name: String, hidden: Bool = false) -> some View {
        if Parts.on {
            opacity(hidden ? 0 : 1).background(GeometryReader { g -> Color in
                let r = g.frame(in: .global)
                DispatchQueue.main.async { Parts.spots[name] = r }
                return Color.clear
            })
        } else { self }
    }
}
