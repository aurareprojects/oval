import AppKit

/// Clic sur la pochette, le titre ou l'artiste : on ouvre l'album, le morceau,
/// l'artiste (ou l'onglet de la vidéo) dans l'app qui joue.
enum OpenSource {
    enum Part { case album, track, artist, origin }

    static func open(_ track: NowPlaying, _ part: Part) {
        // Titre ou pochette : si ça joue d'une playlist ou d'un album, c'est là qu'on va ;
        // sinon (station, mix…), le morceau dans son album.
        var part = part
        if part == .track || part == .album, let from = track.from {
            let deezer = track.bundleID == DeezerPilot.bundle
            if deezer ? from.path.contains("playlist") || from.path.contains("album")
                      : track.bundleID == Player.music.rawValue && (from.kind.contains("playlist") || from.kind.contains("album")) {
                part = .origin
            }
        }
        switch track.bundleID {
        case Player.music.rawValue: music(track, part)
        case Player.spotify.rawValue: spotify(track, part)
        case DeezerPilot.bundle:
            // La pochette et le titre ouvrent l'album (ou le single).
            DeezerPilot.current?.go(part == .origin ? track.from?.path ?? "" : part == .artist ? track.artistPath : track.albumPath)
            activate(DeezerPilot.bundle)
        case "company.thebrowser.dia", "company.thebrowser.Browser", "com.google.Chrome", "com.brave.Browser",
             "com.microsoft.edgemac", "com.apple.Safari": tab(track)
        default: activate(track.bundleID)
        }
    }

    private static func activate(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private static func music(_ track: NowPlaying, _ part: Part) {
        // La playlist d'où ça joue ; « ta bibliothèque » : le morceau, dedans.
        // « reveal » ne fait rien pour une playlist d'Apple : on passe par le menu de Music.
        if part == .origin {
            activate(Player.music.rawValue)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                let done = currentSong()
                OneAtATime.log("lecture depuis : menu « morceau en cours » \(done ? "pressé" : "introuvable")")
                if !done { music(track, .track) }
            }
            return
        }
        guard part == .track else { return catalog(track, part) }
        // Une station ou un mix : le morceau dans son album, au catalogue.
        if let kind = track.from?.kind, kind != "ta" && kind != "tes" { return catalog(track, part) }
        // Dans la bibliothèque : Music montre le morceau lui-même. Sinon, le catalogue.
        AppleScript.run("""
        tell application id "com.apple.Music"
          reveal current track
          activate
        end tell
        return "ok"
        """) { if $0 != "ok" { catalog(track, part) } }
    }

    /// « Aller au morceau en cours » (⌘L), cherché par son raccourci : le nom dépend de la
    /// langue. Music montre alors le titre là d'où il joue. Demande l'Accessibilité.
    private static func currentSong() -> Bool {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Player.music.rawValue).first else { return false }
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var found: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
        }
        func press(_ element: AXUIElement, depth: Int) -> Bool {
            if value(element, "AXMenuItemCmdChar") as? String == "L",
               (value(element, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue == 0 {
                return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
            }
            guard depth < 4 else { return false }
            return (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).contains { press($0, depth: depth + 1) }
        }
        guard let bar = value(AXUIElementCreateApplication(app.processIdentifier), kAXMenuBarAttribute) else { return false }
        return press(bar as! AXUIElement, depth: 0)
    }

    /// Les noms d'artistes d'une ligne « SDM, Niska & Ninho », le principal d'abord.
    private static func names(_ artist: String) -> [String] {
        let marked = artist.replacingOccurrences(of: #"\s*(,|&| feat\.? | ft\.? | x )\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        return [artist] + marked.split(separator: "\n").map(String.init)
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// La page d'un artiste, cherchée par son nom exact. Passer par le morceau menait chez
    /// l'autre artiste dès qu'il y avait un featuring. Plusieurs artistes du même nom (il y a
    /// six « SDM ») : celui qui a l'album en cours d'écoute, sinon le premier.
    private static func artistPage(_ track: NowPlaying, names left: [String]) {
        guard let name = left.first else { return catalog(track, .track) }
        let country = Locale.current.region?.identifier ?? "FR"
        Task {
            func results(_ path: String, _ query: [String: String]) async -> [[String: Any]] {
                var url = URLComponents(string: "https://itunes.apple.com/" + path)!
                url.queryItems = query.map { .init(name: $0.key, value: $0.value) } + [.init(name: "country", value: country)]
                guard let (data, _) = try? await URLSession.shared.data(from: url.url!),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
                return json["results"] as? [[String: Any]] ?? []
            }
            let homonyms = await results("search", ["term": name, "entity": "musicArtist", "limit": "10"])
                .filter { same($0["artistName"] as? String ?? "", name) }
            var best = homonyms.first
            if homonyms.count > 1, !track.album.isEmpty {
                for artist in homonyms.prefix(6) {
                    guard let id = artist["artistId"] as? Int else { continue }
                    let albums = await results("lookup", ["id": String(id), "entity": "album", "limit": "100"])
                    if albums.contains(where: { same($0["collectionName"] as? String ?? "", track.album) }) { best = artist; break }
                }
            }
            let link = best?["artistLinkUrl"] as? String
            await MainActor.run {
                if let link, let target = URL(string: link.replacingOccurrences(of: "https://", with: "music://")) {
                    NSWorkspace.shared.open(target)
                } else {
                    artistPage(track, names: Array(left.dropFirst()))
                }
            }
        }
    }

    private static func catalog(_ track: NowPlaying, _ part: Part) {
        if part == .artist { return artistPage(track, names: names(track.artist)) }
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: "\(track.artist) \(track.title)"), .init(name: "entity", value: "song"),
                          .init(name: "limit", value: "10"),
                          .init(name: "country", value: Locale.current.region?.identifier ?? "FR")]
        URLSession.shared.dataTask(with: url.url!) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let results = json?["results"] as? [[String: Any]] ?? []
            // Le même titre dans le même album d'abord, puis le même album, puis le même titre.
            let album = { (r: [String: Any]) in same(r["collectionName"] as? String ?? "", track.album) }
            let title = { (r: [String: Any]) in same(r["trackName"] as? String ?? "", track.title) }
            let hit = results.first { album($0) && title($0) } ?? results.first(where: album)
                ?? results.first(where: title) ?? results.first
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
        if part == .origin {                        // la playlist s'affiche, sans rien lancer
            if let url = track.from.flatMap({ URL(string: $0.path) }) { NSWorkspace.shared.open(url) }
            return activate(Player.spotify.rawValue)
        }
        // Ouvrir le lien d'un morceau le LANCE : on ouvre son album ou son artiste, qui ne font que s'afficher.
        AppleScript.run("tell application id \"com.spotify.client\" to return spotify url of current track") {
            let parts = ($0 ?? "").split(separator: ":")
            guard parts.count == 3, parts[1] == "track" else { return activate(Player.spotify.rawValue) }
            show(part == .artist ? ("musician", "artist") : ("album", "album"), of: String(parts[2]))
        }
    }

    /// La page publique du morceau nomme son album et ses artistes. Introuvable : on montre juste Spotify.
    private static func show(_ what: (meta: String, kind: String), of id: String) {
        guard let page = URL(string: "https://open.spotify.com/track/\(id)") else { return }
        URLSession.shared.dataTask(with: page) { data, _, _ in
            let html = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let found = html.range(of: "music:\(what.meta)\" content=\"https://open\\.spotify\\.com/\(what.kind)/[A-Za-z0-9]+",
                                   options: .regularExpression)
                .flatMap { html[$0].split(separator: "/").last }
            DispatchQueue.main.async {
                if let found, let url = URL(string: "spotify:\(what.kind):\(found)") { NSWorkspace.shared.open(url) }
                activate(Player.spotify.rawValue)
            }
        }.resume()
    }

    private static func tab(_ track: NowPlaying) {
        show(track.bundleID, title: track.title, artist: track.artist) { if $0 == nil { activate(track.bundleID) } }
    }

    /// Navigateur : on revient sur l'onglet de ce qui joue. Trois essais, du plus sûr au moins sûr :
    /// l'onglet qui porte le titre ; celui dont l'adresse est cette vidéo ; et, pour le petit
    /// lecteur de YouTube (l'onglet s'appelle alors « YouTube »), un onglet YouTube qui n'est
    /// pas sur une autre vidéo. Rend l'onglet qui était affiché avant (rien : pas trouvé).
    static func show(_ id: String, title: String, artist: String, then: @escaping (String?) -> Void) {
        let name = id == "com.apple.Safari" ? "name" : "title"
        let before: String, show: String
        switch id {
        case "company.thebrowser.dia":
            before = "set previous to id of active tab of w"
            show = "focus t"
        case "com.apple.Safari":
            before = "set previous to index of current tab of w"
            show = "set current tab of w to t\n            set index of w to 1"
        default:
            before = "set previous to active tab index of w"
            show = "set active tab index of w to i\n            set index of w to 1"
        }
        let video = YouTubeCover.video(title: title, channel: artist) ?? ""
        AppleScript.run("""
        on run argv
          set wanted to item 1 of argv
          set video to item 2 of argv
          tell application id "\(id)"
            repeat with chance from 1 to 3
              repeat with w in windows
                set i to 0
                repeat with t in tabs of w
                  set i to i + 1
                  set good to false
                  if chance is 1 then
                    set good to (\(name) of t contains wanted)
                  else if video is not "" then
                    set address to URL of t
                    if chance is 2 then
                      set good to (address contains video)
                    else
                      set good to (address contains "youtube.com") and (address does not contain "/watch")
                    end if
                  end if
                  if good then
                    \(before)
                    \(show)
                    activate
                    return "ok " & previous
                  end if
                end repeat
              end repeat
            end repeat
          end tell
          return "none"
        end run
        """, [title, video]) { answer in
            then(answer.flatMap { $0.hasPrefix("ok ") ? String($0.dropFirst(3)) : nil })
        }
    }

    /// Remet l'onglet qui était affiché avant `show`.
    static func back(_ id: String, to previous: String) {
        let body: String
        switch id {
        case "company.thebrowser.dia":
            body = """
            repeat with w in windows
              repeat with t in tabs of w
                if id of t is wanted then
                  focus t
                  return
                end if
              end repeat
            end repeat
            """
        case "com.apple.Safari":
            body = "set current tab of window 1 to tab (wanted as integer) of window 1"
        default:
            body = "set active tab index of window 1 to (wanted as integer)"
        }
        AppleScript.run("""
        on run argv
          set wanted to item 1 of argv
          tell application id "\(id)"
        \(body)
          end tell
        end run
        """, [previous])
    }
}
