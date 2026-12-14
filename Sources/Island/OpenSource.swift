import AppKit

/// Clic sur la pochette, le titre ou l'artiste : on ouvre l'album, le morceau,
/// l'artiste (ou l'onglet de la vidéo) dans l'app qui joue.
enum OpenSource {
    enum Part { case album, track, artist, origin }

    static func open(_ track: NowPlaying, _ part: Part) {
        switch track.bundleID {
        case Player.music.rawValue: music(track, part)
        case Player.spotify.rawValue: spotify(track, part)
        case DeezerPilot.bundle where part == .origin: deezer(track.from?.path ?? "")
        case "company.thebrowser.dia", "company.thebrowser.Browser", "com.google.Chrome", "com.brave.Browser",
             "com.microsoft.edgemac", "com.apple.Safari": tab(track)
        default: activate(track.bundleID)
        }
    }

    /// La page de la playlist ou de l'album, dans l'app Deezer (sans lancer la lecture).
    private static func deezer(_ path: String) {
        guard path.range(of: "^(playlist|album|artist)/[0-9]+$", options: .regularExpression) != nil,
              let url = URL(string: "deezer://www.deezer.com/\(path)") else { return activate(DeezerPilot.bundle) }
        NSWorkspace.shared.open(url)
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
