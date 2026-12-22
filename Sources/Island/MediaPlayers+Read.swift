import AppKit

// Ce qu'on lit dans Music et Spotify par AppleScript : titre, position, favori, qualité, pochette.
extension MediaPlayers {
    // MARK: - Lecture

    func read(_ player: Player) -> NowPlaying? {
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
            set pn to ""
            set pc to ""
            try
              set pn to name of current playlist
              set pc to (class of current playlist) as text
            end try
            set out to {player state as text, name of t, artist of t, album of t, duration of t, ¬
              player position, shuffle enabled, song repeat as text, fav, br, sr, database ID of t, kd, pn, pc, class of t as text}
            """
        } else {
            fields = """
            set t to current track
            set out to {player state as text, name of t, artist of t, album of t, (duration of t) / 1000, ¬
              player position, shuffling, repeating, spotify url of t, "", "", artwork url of t, "", "", ""}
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
        guard f.count == (player == .music ? 16 : 15), f[0] != "stopped" else { return nil }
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
        // Spotify ne dit pas si le titre est liké : on le lit dans sa base. Sans
        // l'Accessibilité, on ne pourrait pas presser son raccourci : pas de cœur.
        if player == .spotify {
            track.favorite = AXIsProcessTrusted() ? likes.isLiked(f[8]) : nil
            track.from = likes.origin(of: track)
        }
        // La playlist en cours ; la bibliothèque entière n'en est pas une.
        if !f[13].isEmpty {
            track.from = f[14].contains("library") ? .init(kind: "ta", name: "bibliothèque") : .init(kind: "la playlist", name: f[13])
        }
        // Qualité : seulement ce que l'app donne (souvent rien en streaming).
        var quality: [String] = []
        if number(f[9]) > 0 { quality.append("\(Int(number(f[9]))) kbit/s") }
        if number(f[10]) > 0 {
            quality.append(String(format: "%g kHz", number(f[10]) / 1000).replacingOccurrences(of: ".", with: ","))
        }
        track.quality = quality.isEmpty ? nil : quality.joined(separator: " · ")
        track.sourceRate = number(f[10]) > 0 ? number(f[10]) : nil

        // Logo : seulement si Music le dit. Il ne dit rien de la sortie réelle en streaming.
        let kind = f[12].lowercased()
        if kind.contains("atmos") {
            track.badge = "atmos"
        } else if kind.contains("lossless") || kind.contains("sans perte") {
            track.badge = number(f[10]) > 48_000 ? "hires" : "lossless"
        }
        // Music ne dit presque jamais la qualité d'un titre en streaming : on suit son réglage (Sans perte activé)
        // et ce que la sortie sait faire (au-dessus de 48 kHz : haute résolution).
        if track.badge == nil, player == .music, let prefs = UserDefaults(suiteName: "com.apple.Music"),
           prefs.bool(forKey: "losslessEnabled") {
            track.badge = model.outputRate > 48_000 ? "hires" : "lossless"
        }

        // Spotify ne dit pas la qualité : on suit son réglage « Qualité de lecture » (valeur 5 : sans perte), relu à chaque titre.
        if track.badge == nil, player == .spotify, SpotifyQuality.lossless {
            track.badge = model.outputRate > 48_000 ? "hires" : "lossless"
        }

        let key = "\(player.rawValue)|\(f[11])|\(f[3])"
        if key != artworkKey {
            artworkKey = key
            // Titre en streaming : Music ne donne rien, ou la pochette du titre d'avant. Le catalogue d'abord.
            let streamed = player == .music && f.last == "URL track"
            var image = streamed ? Self.streamedArtwork(f[1], f[2], f[3]) : nil
            if image == nil { image = loadArtwork(player, url: f[11]) }
            if image == nil, player == .music { image = Self.catalogArtwork(f[1], f[2], f[3]) }
            artwork = image.map { ($0, $0.tint) }
        }
        track.artwork = artwork?.image
        track.tint = artwork?.tint
        return track
    }

    func loadArtwork(_ player: Player, url: String) -> NSImage? {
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

    /// La pochette de cet album précis : chez Apple, sinon chez Deezer (la recherche d'Apple a du retard sur les sorties).
    static func streamedArtwork(_ title: String, _ artist: String, _ album: String) -> NSImage? {
        func letters(_ text: String) -> String {
            text.replacingOccurrences(of: " - Single", with: "").replacingOccurrences(of: " - EP", with: "")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        }
        func rows(_ address: String, _ values: [String: String], _ list: String) -> [[String: Any]] {
            var url = URLComponents(string: address)!
            url.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
            guard let data = url.url.flatMap({ try? Data(contentsOf: $0) }),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
            return json[list] as? [[String: Any]] ?? []
        }
        let term = "\(artist) \(Text_.plain(title))"
        let apple = rows("https://itunes.apple.com/search", ["term": term, "entity": "song", "limit": "25",
                         "country": Locale.current.region?.identifier ?? "FR"], "results")
            .first { letters($0["collectionName"] as? String ?? "") == letters(album) }?["artworkUrl100"] as? String
        let found = apple?.replacingOccurrences(of: "100x100", with: "600x600")
            ?? rows("https://api.deezer.com/search", ["q": term, "limit": "25"], "data")
            .compactMap { $0["album"] as? [String: Any] }
            .first { letters($0["title"] as? String ?? "") == letters(album) }?["cover_xl"] as? String
        guard let found, let url = URL(string: found), url.scheme == "https",
              let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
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

    func run(_ script: String) -> String? {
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
