import SwiftUI
import AppKit
import Combine
import CryptoKit
import Network

// État envoyé et commandes de la télécommande (voir RemoteServer.swift pour l'ensemble et PROTOCOL.md pour le protocole).

extension RemoteServer {
    // MARK: - État et commandes

    func broadcast() {
        guard !clients.isEmpty else { return }
        let message = state()
        // Rien de changé (la position avance toute seule côté téléphone) : on n'envoie pas, sauf si elle a sauté (un saut dans le titre).
        var media = message["media"] as? [String: Any]
        let position = media?["position"] as? Double ?? 0
        media?["position"] = nil
        var stripped = message
        stripped["media"] = media ?? NSNull()
        let signature = (try? JSONSerialization.data(withJSONObject: stripped, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? UUID().uuidString
        let now = Date()
        if let last = lastSent, last.signature == signature {
            let expected = last.position + ((media?["rate"] as? Double ?? Double(media?["rate"] as? Int ?? 0)) > 0 ? now.timeIntervalSince(last.at) : 0)
            if abs(position - expected) < 1.5 { return }
        }
        lastSent = (signature, position, now)
        clients.values.forEach { send(message, to: $0) }
    }

    /// Une notification du Mac, pour l'îlot des téléphones.
    func sendNotification(_ banner: Banner) {
        guard !clients.isEmpty else { return }
        var icon = ""
        if let image = banner.icon, let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 72, pixelsHigh: 72, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            image.draw(in: NSRect(x: 0, y: 0, width: 72, height: 72))
            NSGraphicsContext.restoreGraphicsState()
            icon = bitmap.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""
        }
        let message: [String: Any] = ["type": "mac_notif", "app": banner.app, "conv": banner.conv, "icon": icon,
                                      "lines": banner.lines.map { ["from": $0.from, "text": String($0.text.prefix(500))] }]
        clients.values.forEach { send(message, to: $0) }
    }

    /// Une notification du téléphone, pour l'îlot du Mac.
    func showNotification(_ message: [String: Any]) {
        guard Settings.shared.notifications else { return }
        func text(_ value: Any?, _ limit: Int = 500) -> String { String((value as? String ?? "").prefix(limit)) }
        let lines = (message["lines"] as? [[String: Any]] ?? []).suffix(Banner.maxLines)
            .map { Banner.Line(from: text($0["from"], 80), text: text($0["text"])) }
        let conv = text(message["conv"], 120)
        guard !conv.isEmpty || !lines.isEmpty else { return }
        let icon = Data(base64Encoded: message["icon"] as? String ?? "").flatMap(NSImage.init(data:))
        var banner = Banner(app: text(message["app"], 80), conv: conv, lines: lines, icon: icon)
        banner.badge = Data(base64Encoded: message["badge"] as? String ?? "").flatMap(NSImage.init(data:))
        banner.key = (message["key"] as? String).map { String($0.prefix(300)) }
        banner.canReply = message["reply"] as? Bool ?? false
        model.show(banner: banner)
    }

    /// L'agenda du jour (ceux de l'app Calendrier), pour la page « Agenda » du téléphone.
    func agendaMessage() -> [String: Any] {
        func hex(_ color: Color) -> String {
            let c = NSColor(color).usingColorSpace(.sRGB) ?? .white
            return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        }
        let events = model.events.prefix(30).map { ["title": $0.title, "time": $0.time, "color": hex($0.color), "past": $0.past] as [String: Any] }
        return ["type": "agenda", "events": Array(events)]
    }

    func state() -> [String: Any] {
        var message: [String: Any] = ["type": "state", "media": NSNull(), "volume": volume ?? NSNull(),
                                      "volumeOf": "Mac"]
        var can: [String] = volume == nil ? [] : ["volume"]
        if let t = model.track {
            var media: [String: Any] = [
                "title": t.title, "artist": t.artist, "album": t.album,
                "duration": t.duration > 0 ? t.duration : NSNull(),
                "position": t.position(at: Date()), "rate": t.isPlaying ? 1 : 0,
                "app": ["name": t.sourceName, "bundle": t.bundleID], "wide": t.isWide,
            ]
            media["quality"] = t.quality
            media["badge"] = t.badge
            media["platform"] = t.platform
            media["cover"] = t.coverOf      // pochette encore celle du titre d'avant : le téléphone attend pour basculer
            // La couleur du morceau telle que le Mac la calcule : le téléphone la reprend (même teinte des deux côtés).
            if let c = t.tint?.usingColorSpace(.sRGB) {
                media["tint"] = String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
            }
            if let from = t.from { media["from"] = ["kind": from.kind, "name": from.name, "path": from.path] }
            // Les pages Deezer du titre : le téléphone ouvre les mêmes, dans son Deezer.
            if !t.albumPath.isEmpty || !t.artistPath.isEmpty { media["pages"] = ["album": t.albumPath, "artist": t.artistPath] }
            media["output"] = IslandModel.deviceName ?? model.outputName      // le nom de ce Mac, montré sur le téléphone
            media["shuffle"] = t.shuffle
            media["repeat"] = t.repeatMode?.rawValue
            media["favorite"] = t.favorite
            if t.favoritePending { media["favoritePending"] = true }
            media["artworkId"] = artworkID(t.artwork)
            message["media"] = media
            if !t.detached || t.bundleID == DeezerPilot.bundle { can += ["toggle", "next", "previous", "seek"] }
            if t.shuffle != nil { can.append("shuffle") }
            if t.repeatMode != nil { can.append("repeat") }
            if t.favorite != nil { can.append("favorite") }
        }
        message["can"] = can
        // L'apparence réglée sur le Mac : l'îlot du téléphone la reprend.
        let look = Settings.shared
        message["look"] = ["bars": look.barStyle, "favorite": look.showFavorite, "shuffle": look.showShuffle,
                           "repeat": look.showRepeat, "copy": look.showCopy, "wave": !look.noCompactWaveform]
        message["sources"] = model.others.map { ["bundle": $0.bundle, "name": $0.name] }
        return message
    }


    /// Prépare la pochette (1280 px au plus) et lui donne un identifiant.
    func artworkID(_ image: NSImage?) -> String? {
        if image === lastArtwork.image { return lastArtwork.id }
        var id: String?
        if let jpeg = image?.jpeg(width: 1280, quality: 0.88) {
            id = SHA256.hash(data: jpeg).prefix(6).map { String(format: "%02x", $0) }.joined()
            artworks = [id!: jpeg]
        }
        lastArtwork = (image, id)
        return id
    }

    func perform(_ action: String, _ value: Double?) -> Bool {
        if action == "volume", let value {
            volume = min(max(value, 0), 1)
            volumeSet = Date()
            let level = Int((volume! * 100).rounded())
            // Directement par Core Audio : un AppleScript par cran était lent, et deux crans rapides pouvaient finir dans le désordre.
            if AppVolume.macHasVolume {
                if let audio = model.audio { audio.set(level: Float32(volume!)) }
                else { runScript("set volume output volume \(level)") }
            } else {
                AppVolume.shared.master = volume!
                // macOS ne prévient pas pour notre volume : on montre la jauge nous-mêmes.
                if Settings.shared.sound { model.audio?.showVolume(volume!) }
            }
            if let app = model.track?.bundleID { model.hudKeys?.volumeReached(level, app) }
            broadcast()      // tous les affichages suivent tout de suite
            return true
        }
        guard let t = model.track else { return false }
        switch action {
        case "toggle": model.togglePlay()
        case "play": if !t.isPlaying { model.togglePlay() }
        case "pause": if t.isPlaying { model.togglePlay() }
        case "next": model.next()
        case "previous": model.previous()
        case "back":
            if let player = t.player { model.players.send("previous track", to: player) } else { model.previous() }
        case "shuffle": model.toggleShuffle()
        case "repeat": model.cycleRepeat()
        case "favorite": model.toggleFavorite()
        case "seek":
            guard let value else { return false }
            model.scrub(to: value)
            model.endScrub()
        default: return false
        }
        return true
    }

    /// La carte son à molette : notre volume général. Sinon celui du Mac.
    func readVolume() {
        guard AppVolume.macHasVolume else {
            volume = AppVolume.shared.master
            return broadcast()
        }
        if let level = model.audio?.level {
            guard Date().timeIntervalSince(volumeSet) > 0.5 else { return }
            volume = (Double(level) * 100).rounded() / 100
            return broadcast()
        }
        let asked = Date()
        runScript("output volume of (get volume settings)") { [weak self] output in
            // Une valeur lue avant le dernier réglage est périmée.
            guard let self, volumeSet < asked else { return }
            volume = Double(output).map { $0 / 100 }
            broadcast()
        }
    }

    func runScript(_ script: String, _ result: @escaping (String) -> Void = { _ in }) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.terminationHandler = { _ in
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            DispatchQueue.main.async { result(output.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        try? process.run()
    }
}

// Les quelques réglages du Mac qu'on peut changer depuis les réglages du téléphone, et eux seuls.
extension RemoteServer {
    private static let phonePrefs: [String: ReferenceWritableKeyPath<Settings, Bool>] = [
        "oneAtATime": \.oneAtATime, "otherSources": \.otherSources, "calendar": \.calendar, "replaceHud": \.replaceHud, "autoResume": \.autoResume, "pauseOnMic": \.pauseOnMic,
        "notifications": \.notifications, "closeBanners": \.closeBanners,
        "calendarSound": \.calendarSound, "hourlyChime": \.hourlyChime, "calendarColor": \.calendarColor,
        "battery": \.battery, "lowPowerNotice": \.lowPowerNotice, "lowWarning": \.lowWarning, "connectivity": \.connectivity, "connectivitySound": \.connectivitySound,
        "sound": \.sound, "brightness": \.brightness,
        "nowPlaying": \.nowPlaying, "noCompactWaveform": \.noCompactWaveform, "hideWhenSourceActive": \.hideWhenSourceActive, "hideTitleExtras": \.hideTitleExtras,
        "quickPeek": \.quickPeek, "deezerLink": \.deezerLink,
    ]

    func prefsMessage() -> [String: Any] {
        ["type": "prefs", "values": Self.phonePrefs.mapValues { Settings.shared[keyPath: $0] }]
    }

    func setPref(_ key: String, _ value: Bool?) {
        guard let path = Self.phonePrefs[key], let value else { return }
        Settings.shared[keyPath: path] = value
        if key == "hourlyChime" { model.agenda?.schedule() }
    }
}
