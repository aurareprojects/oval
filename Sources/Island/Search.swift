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

    static func run(_ query: String, then: @escaping ([Hit]) -> Void) {
        library(query) { mine in
            catalog(query) { found in then(merge(mine, found)) }
        }
    }

    /// Le numéro Apple Music d'un titre de la bibliothèque (`nil` : introuvable).
    static func storeID(of hit: Hit, then: @escaping (String?) -> Void) {
        catalog("\(hit.artist) \(Text_.plain(hit.title))") { found in
            then(found.first { same($0, hit) }?.storeID)
        }
    }

    private static func same(_ a: Hit, _ b: Hit) -> Bool {
        let one = Text_.plain(a.artist), other = Text_.plain(b.artist)
        return Text_.plain(a.title) == Text_.plain(b.title) && (one.contains(other) || other.contains(one))
    }

    private static func merge(_ mine: [Hit], _ found: [Hit]) -> [Hit] {
        var seen = Set<String>(), hits: [Hit] = []
        for var hit in found where seen.insert("\(hit.title)\u{1F}\(hit.artist)".lowercased()).inserted {
            if let own = mine.first(where: { same($0, hit) }) {
                hit.library = true
                hit.liked = own.liked
            }
            hits.append(hit)
        }
        // Ce que la recherche d'Apple n'a pas remonté, mais qui est chez toi.
        hits += mine.filter { own in !hits.contains { same($0, own) } }
        // Les likes, puis la bibliothèque, puis le reste, sans mélanger l'ordre d'Apple.
        let rank = { (hit: Hit) in hit.liked ? 0 : hit.library ? 1 : 2 }
        return Array((0...2).flatMap { level in hits.filter { rank($0) == level } }.prefix(30))
    }

    private static func library(_ query: String, then: @escaping ([Hit]) -> Void) {
        AppleScript.run("""
        on run argv
          set out to {}
          tell application id "com.apple.Music"
            set found to search library playlist 1 for (item 1 of argv)
            repeat with i from 1 to (count of found)
              if i > 40 then exit repeat
              try   -- certains titres refusent de répondre : on les saute
                set t to item i of found
                set s to character id 31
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

    private static func catalog(_ query: String, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [URLQueryItem(name: "term", value: query), URLQueryItem(name: "entity", value: "song"),
                          URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
                          URLQueryItem(name: "limit", value: "25")]
        let request = URLRequest(url: url.url!, timeoutInterval: 8)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let hits = (json?["results"] as? [[String: Any]] ?? []).compactMap { result -> Hit? in
                guard let id = result["trackId"] as? Int, let title = result["trackName"] as? String else { return nil }
                let art = (result["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
                return Hit(storeID: "\(id)", title: title, artist: result["artistName"] as? String ?? "",
                           art: art.hasPrefix("https://") ? art : "")
            }
            DispatchQueue.main.async { then(hits) }
        }.resume()
    }
}
