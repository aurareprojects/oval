import AppKit

/// Le dernier morceau joué, gardé sur le disque : quand plus aucune app ne propose rien,
/// l'îlot le montre en pause, et « lecture » rouvre son app.
enum LastPlayed {
    private static let key = "lastPlayed"
    private static let artFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Island/last-played.tiff")
    private static var saved = ""
    private static var cached: NowPlaying?

    static func save(_ track: NowPlaying) {
        // Ni un simple « cette app fait du son », ni un titre dont la pochette arrive encore.
        guard !track.remembered, !track.placeholder, !track.title.isEmpty,
              !(track.detached && track.artist == "En lecture") else { return }
        var kept = track
        kept.remembered = true
        kept.isPlaying = false
        kept.detached = false
        kept.player = nil
        kept.shuffle = nil; kept.repeatMode = nil; kept.favorite = nil
        kept.favoritePending = false
        kept.from = nil; kept.quality = nil; kept.badge = nil
        kept.position = track.position(at: Date())
        cached = kept
        let id = "\(track.bundleID)|\(track.title)|\(track.artwork.map { ObjectIdentifier($0).hashValue } ?? 0)"
        guard id != saved else { return }
        saved = id
        UserDefaults.standard.set(["app": track.sourceName, "bundle": track.bundleID, "title": track.title,
                                   "artist": track.artist, "album": track.album, "duration": track.duration], forKey: key)
        let art = track.artwork
        DispatchQueue.global(qos: .utility).async {
            if let data = art?.tiffRepresentation { try? data.write(to: artFile, options: .atomic) }
            else { try? FileManager.default.removeItem(at: artFile) }
        }
    }

    static func load() -> NowPlaying? {
        if let cached { return cached }
        guard let d = UserDefaults.standard.dictionary(forKey: key),
              let bundle = d["bundle"] as? String, let title = d["title"] as? String else { return nil }
        var track = NowPlaying(sourceName: d["app"] as? String ?? "", bundleID: bundle, title: title,
                               artist: d["artist"] as? String ?? "", album: d["album"] as? String ?? "")
        track.duration = d["duration"] as? Double ?? 0
        track.artwork = NSImage(contentsOf: artFile)
        track.remembered = true
        cached = track
        return track
    }
}

extension MediaPlayers {
    /// « Lecture » sur le morceau gardé : on rouvre son app, puis on lui demande de jouer.
    func relaunch(_ track: NowPlaying) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: track.bundleID) else { return }
        let bundle = track.bundleID
        let known = Player(rawValue: bundle) != nil || bundle == DeezerPilot.bundle
        let config = NSWorkspace.OpenConfiguration()
        config.activates = !known               // les autres : c'est à toi d'appuyer sur lecture
        NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard known else { return }
        relaunchTry += 1
        tryPlay(bundle, id: relaunchTry, left: 6, after: 1.5)
    }

    /// Une app qui s'ouvre met un moment à obéir : on insiste, jusqu'à ce que quelque chose joue.
    private func tryPlay(_ bundle: String, id: Int, left: Int, after: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
            guard let self, id == relaunchTry, left > 0, model.track?.isPlaying != true else { return }
            play(bundle)
            refresh()
            tryPlay(bundle, id: id, left: left - 1, after: 2.5)
        }
    }
}
