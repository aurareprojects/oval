import Foundation

/// Cherche un titre à mettre dans la file : la bibliothèque Music (les likes
/// d'abord) et tout Apple Music, par la recherche publique d'Apple.
enum Search {
    struct Hit {
        let storeID: String                 // vide : titre de la bibliothèque, à retrouver chez Apple
        let title, artist: String
        var art = "", liked = false, library = false
        var key: String { storeID.isEmpty ? "lib:\(title)\u{1F}\(artist)" : storeID }
    }

    /// D'abord tes likes, puis le reste de ta bibliothèque, puis, si tu as tapé un
    /// artiste, ses sorties les plus récentes, et enfin la recherche d'Apple.
    static func run(_ query: String, then: @escaping ([Hit]) -> Void) {
        var mine: [Hit] = [], found: [Hit] = [], recent: [Hit] = []
        let group = DispatchGroup()
        group.enter(); library(query) { mine = $0; group.leave() }
        group.enter(); catalog(query) { found = $0; group.leave() }
        group.enter(); artist(query) { recent = $0; group.leave() }
        group.notify(queue: .main) { then(merge(mine, recent + found)) }
    }

    /// Le numéro Apple Music d'un titre de la bibliothèque (`nil` : introuvable).
    static func storeID(of hit: Hit, then: @escaping (String?) -> Void) {
        catalog("\(hit.artist) \(Text_.plain(hit.title))") { found in
            if let id = found.first(where: { same($0, hit) })?.storeID { return then(id) }
            // Trop récent pour la recherche d'Apple : on passe par les titres de l'artiste.
            artist(hit.artist) { then($0.first { same($0, hit) }?.storeID) }
        }
    }

    private static func same(_ a: Hit, _ b: Hit) -> Bool {
        let one = Text_.plain(a.artist), other = Text_.plain(b.artist)
        return Text_.plain(a.title) == Text_.plain(b.title) && (one.contains(other) || other.contains(one))
    }

    private static func merge(_ mine: [Hit], _ found: [Hit]) -> [Hit] {
        var seen = Set<String>(), hits: [Hit] = []
        func unseen(_ hit: Hit) -> Bool { seen.insert("\(Text_.plain(hit.title))\u{1F}\(Text_.plain(hit.artist))").inserted }
        for var hit in found where unseen(hit) {
            if let own = mine.first(where: { same($0, hit) }) {
                hit.library = true
                hit.liked = own.liked
            }
            hits.append(hit)
        }
        // Ce qu'Apple n'a pas remonté, mais qui est chez toi.
        hits += mine.filter { own in !hits.contains { same($0, own) } && unseen(own) }
        let liked = hits.filter(\.liked)                        // tous les likes
        let others = hits.filter { !$0.liked && $0.library } + hits.filter { !$0.liked && !$0.library }
        return liked + others.prefix(60)
    }

    private static func library(_ query: String, then: @escaping ([Hit]) -> Void) {
        AppleScript.run("""
        on run argv
          set wanted to item 1 of argv
          set s to character id 31
          set out to {}
          tell application id "com.apple.Music"
            -- Les likes, tous.
            try
              repeat with t in (every track of library playlist 1 whose favorited is true and (artist contains wanted or name contains wanted))
                set end of out to (name of t) & s & (artist of t) & s & "1"
              end repeat
            end try
            set found to search library playlist 1 for wanted
            repeat with i from 1 to (count of found)
              if i > 40 then exit repeat
              try   -- certains titres refusent de répondre : on les saute
                set t to item i of found
                set l to "0"
                try
                  if favorited of t then set l to "1"
                end try
                set end of out to (name of t) & s & (artist of t) & s & l
              end try
            end repeat
          end tell
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [query]) { output in
            then((output ?? "").components(separatedBy: "\u{1E}").compactMap { line in
                let f = line.components(separatedBy: "\u{1F}")
                guard f.count == 3 else { return nil }
                return Hit(storeID: "", title: f[0], artist: f[1], liked: f[2] == "1", library: true)
            })
        }
    }

    /// La recherche d'Apple a des semaines de retard sur les sorties ; la liste des
    /// titres d'un artiste, elle, est à jour. Si la saisie commence par un nom
    /// d'artiste, on la demande (le reste de la saisie filtre les titres).
    private static func artist(_ query: String, then: @escaping ([Hit]) -> Void) {
        let typed = Text_.plain(query)
        func find(_ term: String, _ missing: @escaping () -> Void) {
            ask("search", ["term": term, "entity": "musicArtist", "limit": "5"]) { results in
                let match = results.first {
                    let name = Text_.plain($0["artistName"] as? String ?? "")
                    return typed == name || typed.hasPrefix(name + " ")
                }
                guard let match, let id = match["artistId"] as? Int else { return missing() }
                let rest = typed.dropFirst(Text_.plain(match["artistName"] as? String ?? "").count).split(separator: " ")
                ask("lookup", ["id": "\(id)", "entity": "song", "limit": "200", "sort": "recent"]) { songs in
                    then(songs.compactMap(hit).filter { song in rest.allSatisfy { Text_.plain(song.title).contains($0) } })
                }
            }
        }
        let first = typed.split(separator: " ").first.map(String.init) ?? typed
        find(query) { if first == typed { then([]) } else { find(first) { then([]) } } }
    }

    private static func catalog(_ query: String, then: @escaping ([Hit]) -> Void) {
        ask("search", ["term": query, "entity": "song", "limit": "25"]) { then($0.compactMap(hit)) }
    }

    private static func hit(_ result: [String: Any]) -> Hit? {
        guard let id = result["trackId"] as? Int, let title = result["trackName"] as? String else { return nil }
        let art = (result["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
        return Hit(storeID: "\(id)", title: title, artist: result["artistName"] as? String ?? "",
                   art: art.hasPrefix("https://") ? art : "")
    }

    private static func ask(_ path: String, _ values: [String: String], then: @escaping ([[String: Any]]) -> Void) {
        var url = URLComponents(string: "https://itunes.apple.com/\(path)")!
        url.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            DispatchQueue.main.async { then(json?["results"] as? [[String: Any]] ?? []) }
        }.resume()
    }
}
