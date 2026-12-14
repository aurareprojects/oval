import AppKit
import CoreAudio

// D'où vient le morceau : macOS désigne la source active (SystemSource).
// Si c'est Apple Music ou Spotify, on les interroge en plus par AppleScript
// (favori, shuffle, qualité, pochette). macOS demande une fois l'autorisation
// « Automatisation » pour chacun.

enum Player: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String { self == .music ? "Music" : "Spotify" }
    /// Message envoyé par l'app à chaque changement (morceau, pause…).
    var notification: String {
        self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged"
    }
    // Important : parler à une app fermée l'ouvrirait. On vérifie avant.
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

final class MediaPlayers {
    private let model: IslandModel
    // Un seul script à la fois, hors du fil de l'interface.
    private let queue = DispatchQueue(label: "island.players")
    private var timer: Timer?
    private var artworkKey = ""
    private var artwork: (image: NSImage, tint: NSColor)?

    // Spotify Connect : l'app du Mac affiche ce que joue le téléphone, sans rien
    // sortir elle-même. Dans ce cas Island l'ignore.
    private var elsewhere = false
    private var silentSince: Date?
    private var audioCheck: Timer?

    let system = SystemSource()
    private lazy var oneAtATime = OneAtATime(system: system)
    private var systemArtwork: (key: String, image: NSImage?) = ("", nil)

    init(model: IslandModel) {
        self.model = model
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.notification), object: nil, queue: .main
            ) { [weak self] _ in self?.refresh() }
        }
        _ = oneAtATime
        system.onChange = { [weak self] in
            self?.oneAtATime.systemChanged()
            self?.refresh()
        }
        system.start()
        refresh()
    }

    /// Le favori, l'aléatoire et la position changés dans l'app ne sont pas annoncés :
    /// tant qu'un îlot est ouvert, on relit toutes les 2 s. Fermé : jamais.
    func watch(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.5
    }

    /// À appeler sur le fil principal.
    func refresh() {
        let info = system.info
        let previous = model.track?.player
        queue.async { [self] in
            let track: NowPlaying?
            if let source = sourceID(info) {
                if let player = Player(rawValue: source), player.isRunning {
                    track = read(player) ?? systemTrack(info, source)
                } else {
                    track = systemTrack(info, source)
                }
            } else {
                // Le système ne dit rien : Music ou Spotify, celui qui joue d'abord.
                let found = Player.allCases.filter(\.isRunning).compactMap(read)
                track = found.first(where: \.isPlaying) ?? found.first { $0.player == previous } ?? found.first
            }
            DispatchQueue.main.async {
                let track = self.hereOnly(track)
                guard !self.model.scrubbing else { return }
                if let old = self.model.track, let track, old.looksLike(track) { return }
                if self.model.track == nil && track == nil { return }
                self.model.track = track
            }
        }
    }

    /// `nil` quand Spotify joue sur un autre appareil. En pause, on garde le dernier avis.
    private func hereOnly(_ track: NowPlaying?) -> NowPlaying? {
        audioCheck?.invalidate()
        audioCheck = nil
        guard let track, track.bundleID == Player.spotify.rawValue else {
            elsewhere = false
            silentSince = nil
            return track
        }
        if track.isPlaying {
            if Self.outputsSound(track.bundleID) {
                elsewhere = false
                silentSince = nil
            } else {
                // Le son met un instant à partir : on ne tranche qu'après 1,5 s de silence.
                let since = silentSince ?? Date()
                silentSince = since
                if Date().timeIntervalSince(since) >= 1.5 { elsewhere = true }
            }
            watchOutput(track.bundleID, every: elsewhere ? 4 : 2)
        } else {
            silentSince = nil
            if elsewhere { watchOutput(track.bundleID, every: 4) }
        }
        return elsewhere ? nil : track
    }

    /// Le passage Mac ↔ téléphone n'est pas toujours annoncé : on écoute la sortie
    /// (lecture très légère) et on ne relit Spotify que si la réponse a changé.
    private func watchOutput(_ bundle: String, every delay: TimeInterval) {
        audioCheck = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            let sounds = Self.outputsSound(bundle)
            if sounds == elsewhere || (!sounds && silentSince != nil && !elsewhere) { refresh() }
            else { watchOutput(bundle, every: delay) }
        }
        audioCheck?.tolerance = 0.5
    }

    /// Un des processus de cette app envoie-t-il du son à une sortie du Mac ?
    private static func outputsSound(_ bundle: String) -> Bool {
        guard #available(macOS 14.2, *) else { return true }
        func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                       mElement: kAudioObjectPropertyElementMain)
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return true }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return true }
        return processes.contains { process in
            var id = address(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?
            var length = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(process, &id, 0, nil, &length, &name) == noErr,
                  (name?.takeRetainedValue() as String?)?.hasPrefix(bundle) == true else { return false }
            var output = address(kAudioProcessPropertyIsRunningOutput), running = UInt32(0)
            length = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(process, &output, 0, nil, &length, &running) == noErr && running != 0
        }
    }

    /// Exécute un script (« playpause »…) pour Music et Spotify, puis relit l'état.
    func send(_ script: String, to player: Player) {
        queue.async { [self] in
            if player.isRunning { _ = run("tell application id \"\(player.rawValue)\" to \(script)") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refresh() }
        }
    }

    // MARK: - Source du système

    private func sourceID(_ info: [String: Any]) -> String? {
        // Safari joue via un processus annexe : l'app « parente » est la bonne.
        info["parentApplicationBundleIdentifier"] as? String ?? info["bundleIdentifier"] as? String
    }

    private func systemTrack(_ info: [String: Any], _ source: String) -> NowPlaying? {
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
        track.artwork = systemArtwork.image
        track.tint = systemArtwork.image?.tint
        return track
    }

    // MARK: - Lecture

    private func read(_ player: Player) -> NowPlaying? {
        // Les champs reviennent séparés par le caractère n° 31, dans cet ordre :
        // état, titre, artiste, album, durée, position, shuffle, repeat,
        // favori, débit, échantillonnage, pochette (identifiant ou adresse).
        let fields: String
        if player == .music {
            fields = """
            set t to current track
            set fav to ""
            set br to ""
            set sr to ""
            try
              set fav to favorited of t as text
            end try
            try
              set br to bit rate of t as text
            end try
            try
              set sr to sample rate of t as text
            end try
            set kd to ""
            try
              set kd to kind of t
            end try
            set out to {player state as text, name of t, artist of t, album of t, duration of t, ¬
              player position, shuffle enabled, song repeat as text, fav, br, sr, database ID of t, kd}
            """
        } else {
            fields = """
            set t to current track
            set out to {player state as text, name of t, artist of t, album of t, (duration of t) / 1000, ¬
              player position, shuffling, repeating, "", "", "", artwork url of t, ""}
            """
        }
        let script = """
        tell application id "\(player.rawValue)"
        \(fields)
        end tell
        set AppleScript's text item delimiters to character id 31
        return out as text
        """
        let start = Date()
        guard let output = run(script) else { return nil }
        let f = output.components(separatedBy: "\u{1F}")
        guard f.count == 13, f[0] != "stopped" else { return nil }
        // En français, AppleScript écrit les décimales avec une virgule.
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }

        var track = NowPlaying(player: player, sourceName: player.name, bundleID: player.rawValue, title: f[1], artist: f[2], album: f[3])
        track.duration = number(f[4])
        track.position = number(f[5])
        track.updatedAt = start
        track.isPlaying = f[0] == "playing"
        track.shuffle = f[6] == "true"
        track.repeatMode = ["all": .all, "true": .all, "one": .one][f[7]] ?? .off
        track.favorite = f[8].isEmpty ? nil : f[8] == "true"
        // Qualité : seulement ce que l'app donne (souvent rien en streaming).
        var quality: [String] = []
        if number(f[9]) > 0 { quality.append("\(Int(number(f[9]))) kbit/s") }
        if number(f[10]) > 0 {
            quality.append(String(format: "%g kHz", number(f[10]) / 1000).replacingOccurrences(of: ".", with: ","))
        }
        track.quality = quality.isEmpty ? nil : quality.joined(separator: " · ")

        // Logo : seulement si Music le dit. Il ne dit rien de la sortie réelle en streaming.
        let kind = f[12].lowercased()
        if kind.contains("atmos") {
            track.badge = "atmos"
        } else if kind.contains("lossless") || kind.contains("sans perte") {
            track.badge = number(f[10]) > 48_000 ? "hires" : "lossless"
        }

        let key = "\(player.rawValue)|\(f[11])|\(f[3])"
        if key != artworkKey {
            artworkKey = key
            var image = loadArtwork(player, url: f[11])
            // Streaming : Music ne donne rien, on demande au catalogue d'Apple.
            if image == nil, player == .music { image = Self.catalogArtwork(f[1], f[2], f[3]) }
            artwork = image.map { ($0, $0.tint) }
        }
        track.artwork = artwork?.image
        track.tint = artwork?.tint
        return track
    }

    private func loadArtwork(_ player: Player, url: String) -> NSImage? {
        if player == .spotify {
            guard let url = URL(string: url), url.scheme == "https",
                  let data = try? Data(contentsOf: url) else { return nil }
            return NSImage(data: data)
        }
        // Music ne donne pas d'adresse : on lui fait écrire l'image dans un fichier.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("island-artwork")
        try? FileManager.default.removeItem(at: file)
        _ = run("""
        tell application id "com.apple.Music" to set d to raw data of artwork 1 of current track
        set f to open for access POSIX file "\(file.path)" with write permission
        write d to f
        close access f
        """)
        return (try? Data(contentsOf: file)).flatMap(NSImage.init(data:))
    }

    /// Pochette trouvée dans le catalogue public d'Apple (iTunes Search).
    /// Envoie à Apple le titre et l'artiste, rien d'autre.
    static func catalogArtwork(_ title: String, _ artist: String, _ album: String) -> NSImage? {
        catalogCover(title, artist, album).image
    }

    /// `refused` : Apple trouve qu'on demande trop vite, à réessayer plus tard.
    static func catalogCover(_ title: String, _ artist: String, _ album: String) -> (image: NSImage?, refused: Bool) {
        struct Result: Decodable {
            struct Song: Decodable { let trackName, artistName, collectionName, artworkUrl100: String? }
            let results: [Song]
        }
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: "\(Text_.plain(artist)) \(Text_.plain(title))"),
                          .init(name: "entity", value: "song"), .init(name: "limit", value: "15"),
                          .init(name: "country", value: Locale.current.region?.identifier ?? "FR")]
        guard let address = url.url, let data = try? Data(contentsOf: address),
              let songs = try? JSONDecoder().decode(Result.self, from: data).results else { return (nil, true) }
        // Même titre et même artiste (mieux vaut pas de pochette qu'une fausse) ; même album de préférence.
        let wanted = Text_.plain(title), by = Text_.plain(artist)
        let matches = songs.filter {
            let other = Text_.plain($0.artistName ?? "")
            return Text_.plain($0.trackName ?? "") == wanted
                && (by.isEmpty || other.contains(by) || by.contains(other))
        }
        let song = matches.first { Text_.plain($0.collectionName ?? "") == Text_.plain(album) } ?? matches.first
        guard let small = song?.artworkUrl100,
              let big = URL(string: small.replacingOccurrences(of: "100x100", with: "600x600")),
              let image = try? Data(contentsOf: big) else { return (nil, false) }
        return (NSImage(data: image), false)
    }

    private func run(_ script: String) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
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
