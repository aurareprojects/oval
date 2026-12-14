import AppKit

/// Clic sur la pochette, le titre ou l'artiste : on ouvre l'album, le morceau,
/// l'artiste (ou l'onglet de la vidéo) dans l'app qui joue.
enum OpenSource {
    enum Part { case album, track, artist }

    static func open(_ track: NowPlaying, _ part: Part) {
        switch track.bundleID {
        case Player.music.rawValue: music(track, part)
        case Player.spotify.rawValue: spotify(track, part)
        case "company.thebrowser.dia", "com.google.Chrome", "com.apple.Safari": tab(track)
        default: activate(track.bundleID)
        }
    }

    private static func activate(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private static func music(_ track: NowPlaying, _ part: Part) {
        guard part == .track else { return catalog(track, part) }
        // Dans la bibliothèque : Music montre le morceau lui-même. Sinon, le catalogue.
        AppleScript.run("""
        tell application id "com.apple.Music"
          reveal current track
          activate
        end tell
        return "ok"
        """) { if $0 != "ok" { catalog(track, part) } }
    }

    private static func catalog(_ track: NowPlaying, _ part: Part) {
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: "\(track.artist) \(track.title)"), .init(name: "entity", value: "song"),
                          .init(name: "limit", value: "10"),
                          .init(name: "country", value: Locale.current.region?.identifier ?? "FR")]
        URLSession.shared.dataTask(with: url.url!) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let results = json?["results"] as? [[String: Any]] ?? []
            // Le même album d'abord, sinon le premier résultat.
            let hit = results.first { ($0["collectionName"] as? String)?.caseInsensitiveCompare(track.album) == .orderedSame }
                ?? results.first
            let key = part == .album ? "collectionViewUrl" : part == .artist ? "artistViewUrl" : "trackViewUrl"
            DispatchQueue.main.async {
                if let link = hit?[key] as? String,
                   let target = URL(string: link.replacingOccurrences(of: "https://", with: "music://")) {
                    NSWorkspace.shared.open(target)
                } else {
                    activate(Player.music.rawValue)
                }
            }
        }.resume()
    }

    private static func spotify(_ track: NowPlaying, _ part: Part) {
        if part == .artist {
            let name = track.artist.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            if let url = URL(string: "spotify:search:\(name)") { NSWorkspace.shared.open(url) }
            return
        }
        // Ouvrir le lien d'un morceau le LANCE : on ouvre son album, qui ne fait que s'afficher.
        AppleScript.run("tell application id \"com.spotify.client\" to return spotify url of current track") {
            let parts = ($0 ?? "").split(separator: ":")
            guard parts.count == 3, parts[1] == "track" else { return activate(Player.spotify.rawValue) }
            showAlbum(of: String(parts[2]))
        }
    }

    /// La page publique du morceau nomme son album. Introuvable : on montre juste Spotify.
    private static func showAlbum(of id: String) {
        guard let page = URL(string: "https://open.spotify.com/track/\(id)") else { return }
        URLSession.shared.dataTask(with: page) { data, _, _ in
            let html = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let album = html.range(of: #"music:album" content="https://open\.spotify\.com/album/[A-Za-z0-9]+"#,
                                   options: .regularExpression)
                .flatMap { html[$0].split(separator: "/").last }
            DispatchQueue.main.async {
                if let album, let url = URL(string: "spotify:album:\(album)") { NSWorkspace.shared.open(url) }
                activate(Player.spotify.rawValue)
            }
        }.resume()
    }

    /// Navigateur : on revient sur l'onglet dont le titre contient celui de la vidéo.
    private static func tab(_ track: NowPlaying) {
        let id = track.bundleID
        let body: String
        switch id {
        case "company.thebrowser.dia":
            body = """
            repeat with w in windows
              repeat with t in tabs of w
                if title of t contains wanted then
                  focus t
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
            """
        case "com.apple.Safari":
            body = """
            repeat with w in windows
              repeat with t in tabs of w
                if name of t contains wanted then
                  set current tab of w to t
                  set index of w to 1
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
            """
        default:
            body = """
            repeat with w in windows
              set i to 0
              repeat with t in tabs of w
                set i to i + 1
                if title of t contains wanted then
                  set active tab index of w to i
                  set index of w to 1
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
            """
        }
        AppleScript.run("""
        on run argv
          set wanted to item 1 of argv
          tell application id "\(id)"
        \(body)
          end tell
          return "none"
        end run
        """, [track.title]) { if $0 != "ok" { activate(id) } }
    }
}
