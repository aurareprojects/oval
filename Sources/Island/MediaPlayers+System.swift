import AppKit

// La source active du système (MediaRemote) lue comme une piste.
extension MediaPlayers {
    // MARK: - Source du système

    /// Cette app est-elle celle que les commandes de macOS visent, et en train de jouer ?
    func isFront(_ bundle: String) -> Bool {
        sourceID(system.info) == bundle && system.info["playing"] as? Bool == true
    }

    func sourceID(_ info: [String: Any]) -> String? {
        // Safari joue via un processus annexe : l'app « parente » est la bonne.
        info["parentApplicationBundleIdentifier"] as? String ?? info["bundleIdentifier"] as? String
    }

    func systemTrack(_ info: [String: Any], _ source: String) -> NowPlaying? {
        guard let title = info["title"] as? String, !title.isEmpty else { return nil }
        func number(_ key: String) -> Double { (info[key] as? NSNumber)?.doubleValue ?? 0 }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source)
        let name = app.map { FileManager.default.displayName(atPath: $0.path) } ?? source

        var track = NowPlaying(sourceName: name.replacingOccurrences(of: ".app", with: ""), bundleID: source, title: title,
                               artist: info["artist"] as? String ?? "", album: info["album"] as? String ?? "")
        track.duration = number("durationMicros") / 1_000_000
        track.position = number("elapsedTimeMicros") / 1_000_000
        let stamp = number("timestampEpochMicros") / 1_000_000
        track.updatedAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : Date()
        track.isPlaying = info["playing"] as? Bool ?? false

        // La miniature peut arriver un peu après le titre.
        let data = info["artworkData"] as? String ?? ""
        let key = "\(source)|\(title)|\(data.count)"
        if key != systemArtwork.key {
            var image = Data(base64Encoded: data, options: .ignoreUnknownCharacters).flatMap(NSImage.init(data:))
            // Pas d'image : l'icône de l'app.
            if image == nil, let app { image = NSWorkspace.shared.icon(forFile: app.path) }
            systemArtwork = (key, image)
        }
        let large = YouTubeCover.image(title: title, channel: track.artist, duration: track.duration, small: systemArtwork.image) { [weak self] in self?.refresh() }
        let deezerArt = source == DeezerPilot.bundle && !deezer.connected
            ? DeezerCover.image(title: title, artist: track.artist) { [weak self] in self?.refresh() } : nil
        track.artwork = large ?? deezerArt ?? systemArtwork.image
        track.placeholder = large == nil && deezerArt == nil && data.isEmpty
        // Un navigateur : si la vidéo est reconnue sur YouTube (sans rien de plus à télécharger), c'est le logo de YouTube qu'on montre.
        if PagePause.browsers.contains(source), YouTubeCover.video(title: title, channel: track.artist) != nil { track.platform = "youtube" }
        track.tint = track.artwork?.tint
        // Apple Music lu par le système (Music n'a pas répondu à temps) : le badge « Lossless » suit quand même le réglage de l'app.
        if source == Player.music.rawValue, let prefs = UserDefaults(suiteName: "com.apple.Music"), prefs.bool(forKey: "losslessEnabled") {
            track.badge = model.outputRate > 48_000 ? "hires" : "lossless"
        }
        return track
    }
}

extension NSImage {
    /// Couleur moyenne de l'image, éclaircie pour rester lisible sur le noir.
    var tint: NSColor {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .white }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let average = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                              blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        average.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s, 0.55), brightness: max(b, 0.8), alpha: 1)
    }
}
