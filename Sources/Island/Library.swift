import Foundation

/// Un morceau de la bibliothèque Music.
struct Song {
    let id: Int          // « database ID » de Music
    let title, artist, album: String
    var playlist: String?    // identifiant de la playlist d'où il vient (titres hors bibliothèque)
    var index = 1            // et sa place dedans (à partir de 1)
    var json: [String: Any] { ["id": id, "title": title, "artist": artist, "album": album] }
}

/// Lecture (seule) de la bibliothèque Apple Music.
enum Library {
    private static let field = "\u{1F}", record = "\u{1E}"

    private(set) static var firstTracks: [Int: Song] = [:]
    static var firstOfPlaylist: [String: Song] = [:]
    // Tout est gardé en mémoire : on répond tout de suite, puis on relit derrière.
    private static var playlistCache: (date: Date, items: [[String: Any]]) = (.distantPast, [])
    private static var songCache: [String: (date: Date, songs: [Song])] = [:]

    /// Peut-on répondre sans Music ?
    static var isLoaded: Bool { !cache.tracks.isEmpty && !playlistCache.items.isEmpty }

    static func preload() {
        guard Player.music.isRunning else { return }
        all { _ in }
        playlists { _ in }
    }

    static func playlists(then: @escaping ([[String: Any]]) -> Void) {
        let cached = !playlistCache.items.isEmpty
        if cached {
            then(playlistCache.items)
            guard Date().timeIntervalSince(playlistCache.date) > 60, Player.music.isRunning else { return }
            playlistCache.date = Date()
        }
        AppleScript.run("""
        tell application id "com.apple.Music"
          set theLists to (every user playlist whose special kind is none)
          try
            set theLists to theLists & (every subscription playlist)
          end try
          set theIds to {}
          set theTitles to {}
          set theFirst to {}
          set theNames to {}
          set theArtists to {}
          set theAlbums to {}
          repeat with p in theLists
            set end of theIds to persistent ID of p
            set end of theTitles to name of p
            set k to 0
            set n to ""
            set r to ""
            set m to ""
            try
              set t to track 1 of p
              set k to database ID of t
              set n to name of t
              set r to artist of t
              set m to album of t
            end try
            set end of theFirst to k
            set end of theNames to n
            set end of theArtists to r
            set end of theAlbums to m
          end repeat
        end tell
        set AppleScript's text item delimiters to character id 31
        set a to theIds as text
        set b to theTitles as text
        set c to theFirst as text
        set d to theNames as text
        set e to theArtists as text
        set f to theAlbums as text
        set z to character id 30
        return a & z & b & z & c & z & d & z & e & z & f
        """) { output in
            let c = (output ?? "").components(separatedBy: record).map { $0.components(separatedBy: field) }
            guard c.count == 6, c.allSatisfy({ $0.count == c[0].count }), !c[0][0].isEmpty else {
                if !cached { then([]) }
                return
            }
            let items: [[String: Any]] = (0..<c[0].count).map { i in
                let art = Int(c[2][i]) ?? 0
                if art > 0 {
                    let song = Song(id: art, title: c[3][i], artist: c[4][i], album: c[5][i], playlist: c[0][i])
                    firstTracks[art] = song
                    firstOfPlaylist[c[0][i]] = song
                }
                return ["id": c[0][i], "name": c[1][i], "art": art]
            }
            playlistCache = (Date(), items)
            if !cached { then(items) }
        }
    }

    static func songs(inPlaylist id: String, then: @escaping ([Song]) -> Void) {
        guard !id.isEmpty, id.allSatisfy(\.isHexDigit) else { return then([]) }
        let cached = songCache[id]
        if let cached {
            then(cached.songs)
            guard Date().timeIntervalSince(cached.date) > 60, Player.music.isRunning else { return }
            songCache[id] = (Date(), cached.songs)
        }
        AppleScript.run("""
        on run argv
          tell application id "com.apple.Music"
            set p to (first playlist whose persistent ID is (item 1 of argv))
            set a to database ID of every track of p
            set b to name of every track of p
            set c to artist of every track of p
            set d to album of every track of p
          end tell
          set AppleScript's text item delimiters to character id 31
          set out to {a as text, b as text, c as text, d as text}
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [id]) { output in
            let columns = (output ?? "").components(separatedBy: record).map { $0.components(separatedBy: field) }
            guard columns.count == 4, columns.allSatisfy({ $0.count == columns[0].count }) else {
                if cached == nil { then([]) }
                return
            }
            let songs = (0..<min(columns[0].count, 5000)).compactMap { i in
                Int(columns[0][i]).map { Song(id: $0, title: columns[1][i], artist: columns[2][i], album: columns[3][i], playlist: id, index: i + 1) }
            }
            songCache[id] = (Date(), songs)
            if cached == nil { then(songs) }
        }
    }

    static func search(_ query: String, then: @escaping ([Song]) -> Void) {
        guard !query.isEmpty else { return then([]) }
        AppleScript.run("""
        on run argv
          set out to {}
          tell application id "com.apple.Music"
            set found to search library playlist 1 for (item 1 of argv)
            repeat with i from 1 to (count of found)
              if i > 60 then exit repeat
              try   -- certains titres refusent de répondre : on les saute
                set t to item i of found
                set s to character id 31
                set k to database ID of t
                set a to name of t
                set b to artist of t
                set c to album of t
                set end of out to (k as text) & s & a & s & b & s & c
              end try
            end repeat
          end tell
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [String(query.prefix(100))]) { output in
            then((output ?? "").components(separatedBy: record).compactMap { line in
                let f = line.components(separatedBy: field)
                guard f.count == 4, let id = Int(f[0]) else { return nil }
                return Song(id: id, title: f[1], artist: f[2], album: f[3])
            })
        }
    }

    /// Ce qui suit dans la playlist que Music joue (quand la file n'est pas celle d'Island).
    /// Vide en lecture aléatoire : l'ordre réel n'est pas lisible.
    static func upNextOnMac(then: @escaping ([Song]) -> Void) {
        AppleScript.run("""
        tell application id "com.apple.Music"
          if shuffle enabled then return ""
          set p to current playlist
          set i to index of current track
          set n to count of tracks of p
          if i is greater than or equal to n then return ""
          set j to i + 25
          if j > n then set j to n
          set out to {}
          repeat with n from (i + 1) to j
            set t to track n of p
            set s to character id 31
            set k to database ID of t
            set a to name of t
            set b to artist of t
            set c to album of t
            set end of out to (k as text) & s & a & s & b & s & c
          end repeat
        end tell
        set AppleScript's text item delimiters to character id 30
        return out as text
        """) { output in
            then((output ?? "").components(separatedBy: record).compactMap { line in
                let f = line.components(separatedBy: field)
                guard f.count == 4, let id = Int(f[0]) else { return nil }
                return Song(id: id, title: f[1], artist: f[2], album: f[3])
            })
        }
    }

    // MARK: - Albums et artistes

    enum Kind: String { case album, artist }

    private struct Track { let song: Song; let disc, number: Int }
    private static var cache: (date: Date, tracks: [Track]) = (.distantPast, [])

    private static var waiting: [([Track]) -> Void] = []

    /// Toute la bibliothèque en une fois ; relue derrière après 5 minutes.
    private static func all(then: @escaping ([Track]) -> Void) {
        if !cache.tracks.isEmpty {
            then(cache.tracks)
            if Date().timeIntervalSince(cache.date) > 300, waiting.isEmpty, Player.music.isRunning { load { _ in } }
            return
        }
        load(then: then)
    }

    private static func load(then: @escaping ([Track]) -> Void) {
        waiting.append(then)
        guard waiting.count == 1 else { return }
        AppleScript.run("""
        tell application id "com.apple.Music"
          set p to library playlist 1
          set a to database ID of every track of p
          set b to name of every track of p
          set c to artist of every track of p
          set d to album of every track of p
          set e to disc number of every track of p
          set f to track number of every track of p
        end tell
        set AppleScript's text item delimiters to character id 31
        set out to {a as text, b as text, c as text, d as text, e as text, f as text}
        set AppleScript's text item delimiters to character id 30
        return out as text
        """) { output in
            let c = (output ?? "").components(separatedBy: record).map { $0.components(separatedBy: field) }
            let done = waiting
            waiting = []
            guard c.count == 6, c.allSatisfy({ $0.count == c[0].count }) else { return done.forEach { $0(cache.tracks) } }
            let tracks = (0..<c[0].count).compactMap { i in
                Int(c[0][i]).map { Track(song: Song(id: $0, title: c[1][i], artist: c[2][i], album: c[3][i]),
                                         disc: Int(c[4][i]) ?? 0, number: Int(c[5][i]) ?? 0) }
            }
            cache = (Date(), tracks)
            done.forEach { $0(tracks) }
        }
    }

    private static func key(_ song: Song, _ kind: Kind) -> String { kind == .album ? song.album : song.artist }

    static func groups(_ kind: Kind, then: @escaping ([[String: Any]]) -> Void) {
        all { tracks in
            let groups = Dictionary(grouping: tracks.filter { !key($0.song, kind).isEmpty }) { key($0.song, kind) }
            then(groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
                let songs = groups[name]!
                let artists = Set(songs.map(\.song.artist))
                let detail = kind == .album ? (artists.count == 1 ? artists.first! : "Artistes variés")
                                            : "\(songs.count) titre\(songs.count > 1 ? "s" : "")"
                return ["key": name, "name": name, "detail": detail, "art": songs[0].song.id]
            })
        }
    }

    static func songs(_ kind: Kind, _ name: String, then: @escaping ([Song]) -> Void) {
        all { tracks in
            then(tracks.filter { key($0.song, kind) == name }
                .sorted { ($0.song.album, $0.disc, $0.number) < ($1.song.album, $1.disc, $1.number) }
                .prefix(500).map(\.song))
        }
    }

    /// Les albums ajoutés en dernier. Music numérote les titres dans l'ordre d'arrivée.
    static func recentAlbums(then: @escaping ([[String: Any]]) -> Void) {
        all { tracks in
            let albums = Dictionary(grouping: tracks.filter { !$0.song.album.isEmpty }) { $0.song.album }
            let newest = albums.map { (name: $0.key, songs: $0.value, last: $0.value.map(\.song.id).max() ?? 0) }
                .sorted { $0.last > $1.last }.prefix(20)
            then(newest.map { album in
                let artists = Set(album.songs.map(\.song.artist))
                return ["key": album.name, "name": album.name, "art": album.songs[0].song.id,
                        "detail": artists.count == 1 ? artists.first! : "Artistes variés"]
            })
        }
    }

    /// Comparaison souple : sans accents, sans « (feat. …) », « [Remix] » ni « - suite ».
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+-\s.*$"#, with: "", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Le titre de la bibliothèque qui correspond à ce que joue le téléphone.
    static func match(title: String, artist: String, album: String, then: @escaping (Song?) -> Void) {
        all { tracks in
            let title = plain(title), artist = plain(artist), album = plain(album)
            let same = tracks.map(\.song).filter {
                let other = plain($0.artist)
                return plain($0.title) == title && (other.contains(artist) || artist.contains(other))
            }
            then(same.first { plain($0.album) == album } ?? same.first)
        }
    }

    /// Un titre par son identifiant (pour sa pochette).
    static func song(_ id: Int, then: (Song) -> Void) {
        then(cache.tracks.first { $0.song.id == id }?.song ?? firstTracks[id] ?? Song(id: id, title: "", artist: "", album: ""))
    }
}
