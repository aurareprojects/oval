import AppKit
import SwiftUI

/// « Island --demo <dossier des images> <dossier de sortie> [pill] » : l'îlot joue un scénario et se filme,
/// pour la vidéo de aurare.app/mirror. C'est la vraie vue de l'app : changer l'îlot change la démo
/// (voir demo/render.sh). Rien n'est lu ni commandé : ni musique, ni réseau, ni téléphone.
enum Demo {
    static let size = NSSize(width: 920, height: 500)
    static let fps = 30.0

    static func run(_ args: [String]) -> Never {
        guard let i = args.firstIndex(of: "--demo"), args.count > i + 2 else { print("usage : --demo <images> <sortie> [pill]"); exit(2) }
        let assets = URL(fileURLWithPath: args[i + 1]), out = URL(fileURLWithPath: args[i + 2])
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Theme.speed = Double(ProcessInfo.processInfo.environment["DEMO_SPEED"] ?? "") ?? 0.2
        Theme.clock = 0
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let model = IslandModel()
        model.designMode = true
        let screen = IslandScreen()
        screen.pill = args.contains("pill")
        screen.notch = CGSize(width: 185, height: 32)

        func image(_ name: String) -> NSImage? { NSImage(contentsOf: assets.appendingPathComponent(name)) }
        func data(_ name: String) -> Data? { try? Data(contentsOf: assets.appendingPathComponent(name)) }
        func track(_ title: String, _ artist: String, _ cover: String, _ duration: Double, at position: Double,
                   tint: (Double, Double, Double), badge: String? = nil) -> NowPlaying {
            var t = NowPlaying(sourceName: "Music", bundleID: "com.apple.Music", title: title, artist: artist, album: "",
                               duration: duration, isPlaying: true, position: position, shuffle: false, repeatMode: .off, favorite: false)
            t.updatedAt = Date(timeIntervalSinceReferenceDate: Theme.clock ?? 0)
            t.artwork = image(cover + ".jpg")
            t.tint = NSColor(red: tint.0, green: tint.1, blue: tint.2, alpha: 1)
            t.badge = badge
            return t
        }
        func item(_ n: Int, _ title: String, _ artist: String, _ cover: String) -> NowQueue.Item {
            NowQueue.Item(key: "k\(n)", title: title, artist: artist, art: data(cover + ".jpg"), manual: false)
        }
        func open(_ on: Bool) { withAnimation(on ? Theme.open : Theme.close) { screen.expanded = on } }
        func banner(_ app: String, _ icon: String, _ conv: String, _ text: String) -> Banner {
            Banner(app: app, conv: conv, lines: [.init(from: "", text: text)], icon: image(icon + ".png"))
        }
        func notice(_ n: Notice?) { withAnimation(n == nil ? Theme.close : Theme.open) { model.notice = n } }

        model.track = track("Get Lucky", "Daft Punk, Pharrell Williams", "getlucky", 369, at: 72, tint: (0.93, 0.70, 0.36))
        let phone = Phone(id: 1, name: "Galaxy S25")
        let cat = FileManager.default.temporaryDirectory.appendingPathComponent("el_gato.jpg")
        try? FileManager.default.removeItem(at: cat)
        try? FileManager.default.copyItem(at: assets.appendingPathComponent("cat.jpg"), to: cat)
        if let thumb = image("cat-icon.png") ?? image("cat.jpg") { NSWorkspace.shared.setIcon(thumb, forFile: cat.path) }

        // Le scénario : à telle seconde, telle chose. Les temps sont ceux du film.
        var events: [(Double, () -> Void)] = []
        func at(_ t: Double, _ f: @escaping () -> Void) { events.append((t, f)) }

        // 1. Le lecteur
        at(1.6) { model.phones = [phone]; open(true) }
        at(4.6) { model.track?.favorite = true }
        at(6.6) { model.track = track("Beautiful Things", "Benson Boone", "beautiful", 180, at: 0.5, tint: (0.55, 0.75, 0.95), badge: "lossless") }
        // 2. Changer d'appareil
        at(11.2) { withAnimation(Theme.open) { model.devicesOpen = true } }
        at(13.6) {
            var there = track("Beautiful Things", "Benson Boone", "beautiful", 180, at: 7.5, tint: (0.55, 0.75, 0.95))
            there.sourceName = "Galaxy S25"; there.bundleID = "phone:com.apple.android.music"
            withAnimation(Theme.open) { model.devicesOpen = false }
            model.track?.position = 7.5; model.track?.isPlaying = false
            model.phoneTrack = there
        }
        // 3. À suivre
        let songs = [item(0, "I.G", "SDM", "ig"), item(1, "Sports car", "Tate McRae", "sportscar"), item(2, "BIRDS OF A FEATHER", "Billie Eilish", "birds"),
                     item(3, "Blinding Lights", "The Weeknd", "blinding"), item(4, "D.A.N.C.E", "Justice", "dance"), item(5, "Instant Crush", "Daft Punk", "instant")]
        at(19.0) {
            model.phoneTrack = nil
            model.track = track("Flower In A Hurricane", "Justice, Tame Impala, SZA", "flower", 224, at: 41, tint: (0.95, 0.50, 0.62))
            model.queue = songs; model.queueCanMove = true; model.queueCanPlay = true; model.queueCurrentKey = "now"
            model.queueMarked = []
        }
        at(20.2) { withAnimation(Theme.open) { model.queueOpen = true } }
        at(22.4) { model.queueGlide(songs[3], to: 0) }
        at(25.6) { model.searchActive = true }
        let typed = "espresso"
        for n in 1...typed.count {
            at(25.8 + Double(n) * 0.13) { model.searchText = String(typed.prefix(n)); model.searchLoading = true }
        }
        let cover = assets.appendingPathComponent("espresso.jpg").absoluteString
        at(27.4) { withAnimation(Theme.open) { model.searchLoading = false; model.searchHits = [Search.Hit(storeID: "1", title: "Espresso", artist: "Sabrina Carpenter", art: cover)] } }
        at(29.0) { model.searchAdded.insert("1") }
        // 4. Envoyer un fichier
        at(30.6) { model.searchActive = false; withAnimation(Theme.close) { model.queueOpen = false; model.searchText = ""; model.searchHits = []; model.searchAdded = [] } }
        at(31.3) { open(false) }
        at(33.6) { withAnimation(Theme.open) { model.dropActive = true; screen.expanded = true } }
        at(35.2) { withAnimation(Theme.open) { model.dropActive = false; model.transfer = Transfer(name: "el_gato.jpg", phone: "Galaxy S25", direction: .out, url: cat) } }
        for n in 1...40 { at(35.3 + Double(n) * 0.06) { let x = Double(n) / 40; model.transfer?.fraction = x * x * (3 - 2 * x) } }
        at(37.9) { model.transfer?.state = .done }
        at(39.6) { withAnimation(Theme.close) { screen.expanded = false; model.transfer = nil } }
        // 5. Les notifications
        let mom = banner("WhatsApp", "whatsapp", "Mom", "did you eat today? ❤️")
        let uber = banner("Uber Eats", "ubereats", "Your order is almost there", "Karim is 2 min away with your sushi")
        let insta = banner("Instagram", "instagram", "daftpunk", "just shared a new video")
        at(41.0) { withAnimation(Theme.open) { model.banner = mom } }
        at(44.2) { withAnimation(Theme.close) { model.banner = nil } }
        at(45.0) { withAnimation(Theme.open) { model.banner = uber } }
        at(48.2) { withAnimation(Theme.close) { model.banner = nil } }
        at(49.0) { [insta, uber, mom].forEach { model.keep($0) }; withAnimation(Theme.open) { model.page = -1; screen.expanded = true } }
        // 6. L'agenda
        at(53.6) {
            model.demoCalendar = true
            model.events = [DayEvent(id: "1", title: "Studio session", time: "14:00 – 18:00", color: .orange),
                            DayEvent(id: "2", title: "Dinner with friends", time: "19:30 – 21:00", color: .green),
                            DayEvent(id: "3", title: "Justice live", time: "21:30 – 23:30", color: .purple)]
            withAnimation(Theme.open) { model.page = 1 }
        }
        at(59.2) { withAnimation(Theme.close) { screen.expanded = false; model.page = 0 } }
        // 7. Volume, AirPods, batterie
        at(60.4) { notice(Notice(symbol: "speaker.wave.2.fill", title: "", level: 0.3)) }
        for n in 1...5 { at(61.0 + Double(n) * 0.28) { notice(Notice(symbol: "speaker.wave.2.fill", title: "", level: 0.3 + Double(n) * 0.1)) } }
        at(63.6) { notice(nil) }
        at(64.3) { notice(Notice(symbol: "airpodspro", title: "AirPods Pro", detail: "82 %", tint: .green)) }
        at(67.0) { notice(nil) }
        at(67.7) { notice(Notice(symbol: "battery.100.bolt", title: "Charging", detail: "64 %", tint: .green)) }
        at(70.4) { notice(nil) }
        let end = Double(ProcessInfo.processInfo.environment["DEMO_END"] ?? "") ?? 72.0
        events.sort { $0.0 < $1.0 }

        // Le fond d'écran de la maquette, le même que sur la page : le haut, au milieu.
        let wall = image("wallpaper.jpg")
        let root = ZStack(alignment: .top) {
            if let wall {
                Image(nsImage: wall).resizable().frame(width: 1512, height: 982).frame(width: size.width, height: size.height, alignment: .top).clipped()
            }
            IslandView(model: model, screen: screen)
        }.frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: root)
        window.contentView = host
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(2))

        let start = Date()
        var next = 0, frame = 0
        let writer = DispatchQueue(label: "demo.images"), room = DispatchSemaphore(value: 12)
        while true {
            let t = Date().timeIntervalSince(start) * Theme.speed
            if t > end { break }
            Theme.clock = t
            while next < events.count, events[next].0 <= t { events[next].1(); next += 1 }
            model.objectWillChange.send()
            RunLoop.current.run(until: Date().addingTimeInterval(0.003))
            guard t * fps >= Double(frame) else { continue }
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            // Une image en retard sert aussi pour celles qu'elle a sautées : le film garde sa durée.
            let upTo = Int(t * fps)
            let range = frame...upTo
            frame = upTo + 1
            room.wait()
            writer.async {
                if let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.93]) {
                    for n in range { try? jpg.write(to: out.appendingPathComponent(String(format: "%05d.jpg", n))) }
                }
                room.signal()
            }
        }
        writer.sync {}
        print("\(frame) images")
        exit(0)
    }
}
