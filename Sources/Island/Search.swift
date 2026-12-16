import Foundation

/// Cherche un titre à mettre dans la file : la bibliothèque Music (les likes
/// d'abord) et tout Apple Music, par la recherche publique d'Apple.
enum Search {
    struct Hit {
        let storeID: String                 // vide : titre de la bibliothèque, à retrouver chez Apple
        let title, artist: String
        var art = "", album = "", liked = false, library = false
        var key: String { storeID.isEmpty ? "lib:\(title)\u{1F}\(artist)" : storeID }
    }

    /// D'abord tes likes qui correspondent, puis le reste de ta bibliothèque, puis Apple Music.
    static func run(_ query: String, then: @escaping ([Hit]) -> Void) {
        var mine: [Hit] = [], found: [Hit] = [], recent: [Hit] = [], popular: [Hit] = []
        let group = DispatchGroup()
        group.enter(); library(query) { mine = $0; group.leave() }
        group.enter(); catalog(query) { found = $0; group.leave() }
        group.enter(); artist(query) { recent = $0; group.leave() }
        group.enter(); deezer(query) { popular = $0; group.leave() }
        group.notify(queue: .main) {
            let apple = recent + found
            // Deezer trouve et classe bien mieux ; quand Apple a le même titre, on garde sa fiche
            // (son numéro sert à l'ajouter), à la place donnée par Deezer.
            // Seulement si c'est vraiment le même : « Picasso » avec un invité en plus est un autre titre.
            let best = popular.map { hit in closest(apple, hit) ?? hit }
            then(merge(query, mine, best + apple, top: Array(popular.prefix(10))))
        }
    }

    /// Le numéro Apple Music d'un titre de la bibliothèque (`nil` : introuvable).
    static func storeID(of hit: Hit, then: @escaping (String?) -> Void) {
        catalog("\(hit.artist) \(Text_.plain(hit.title))") { found in
            let first = closest(found, hit)
            if let first, hit.album.isEmpty || Text_.plain(first.album) == Text_.plain(hit.album) { return then(first.storeID) }
            // Trop récent pour la recherche d'Apple, ou pas le bon album : les titres de l'artiste sont à jour.
            artist(hit.artist) { then((closest($0 + found, hit) ?? found.first { same($0, hit) })?.storeID) }
        }
    }

    /// Exactement ce titre (pas « (Live) », pas une version avec un invité en plus), du même album de préférence.
    private static func closest(_ found: [Hit], _ hit: Hit) -> Hit? {
        func letters(_ text: String) -> String { fold(text).filter { $0.isLetter || $0.isNumber } }
        func title(_ h: Hit) -> String {
            letters(h.title.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with)\b.*?[\)\]]"#, with: "", options: [.regularExpression, .caseInsensitive]))
        }
        func people(_ h: Hit) -> Set<String> { Set(credits("\(h.artist),\(featured(h.title))").map(letters)) }
        let exact = found.filter { !$0.storeID.isEmpty && title($0) == title(hit) && people($0) == people(hit) }
        return exact.first { !hit.album.isEmpty && letters($0.album) == letters(hit.album) } ?? exact.first
    }

    /// « Mode ordinateur » : le numéro Apple Music du titre que le téléphone joue (nom, artiste,
    /// durée à quelques secondes près). `nil` : rien d'assez proche.
    static func match(title: String, artist: String, duration: Double, then: @escaping (String?) -> Void) {
        let bare = Text_.plain(title)
        ask("search", ["term": "\(artist) \(bare)", "entity": "song", "limit": "25"]) { results in
            var best: (id: String, score: Int)?
            for result in results {
                // Le nom seul ne suffit pas (« Focus » existe chez des dizaines d'artistes) : si le
                // téléphone donne l'artiste, il doit correspondre.
                let credited = fold(result["artistName"] as? String ?? "")
                if !fold(artist).isEmpty, !(credited.contains(fold(artist)) || fold(artist).contains(credited)
                    || credits(artist).contains(where: credited.contains)) { continue }
                guard let id = result["trackId"] as? Int, let name = result["trackName"] as? String else { continue }
                let who = fold(result["artistName"] as? String ?? ""), wanted = fold(artist)
                var score = 0
                if fold(name) == fold(title) { score += 5 } else if Text_.plain(name) == bare { score += 4 }
                else if fold(name).contains(fold(bare)) || fold(title).contains(Text_.plain(name)) { score += 2 }
                if !wanted.isEmpty, who.contains(wanted) || wanted.contains(who) || credits(artist).contains(where: who.contains) { score += 3 }
                if duration > 0, let millis = result["trackTimeMillis"] as? Double {
                    let gap = abs(millis / 1000 - duration)
                    score += gap <= 2 ? 3 : gap <= 6 ? 1 : 0
                }
                if score > (best?.score ?? 0) { best = ("\(id)", score) }
            }
            if (best?.score ?? 0) >= 5 { return then(best?.id) }
            // La recherche d'Apple a du retard sur les sorties récentes : on passe par les titres
            // de l'artiste (le premier cité), qui sont à jour.
            let first = credits(artist).first ?? artist
            self.artist("\(first) \(bare)") { songs in
                then(songs.first { Text_.plain($0.title) == bare }?.storeID)
            }
        }
    }

    private static func same(_ a: Hit, _ b: Hit) -> Bool {
        let one = Text_.plain(a.artist), other = Text_.plain(b.artist)
        return Text_.plain(a.title) == Text_.plain(b.title) && (one.contains(other) || other.contains(one))
    }

    /// `mine` : tous tes likes, plus ce que Music trouve dans ta bibliothèque.
    /// Les mots peuvent être dans n'importe quel ordre, entre titre, artiste et album.
    private static func merge(_ query: String, _ mine: [Hit], _ found: [Hit], top: [Hit]) -> [Hit] {
        let typed = words(query)
        func covers(_ hit: Hit) -> Bool {
            let there = words("\(hit.title) \(hit.artist) \(hit.album)")
            return typed.allSatisfy { word in there.contains { $0.hasPrefix(word) } }
        }
        let favorites = mine.filter(\.liked)
        let loved = Set(favorites.flatMap { credits($0.artist) })    // les artistes que tu aimes, invités compris
        // Ce que Music a trouvé chez toi reste, même autrement écrit ; tes likes doivent correspondre.
        let own = mine.filter { !$0.liked || covers($0) }

        var seen = Set<String>(), hits: [Hit] = []
        func unseen(_ hit: Hit) -> Bool {
            // « (feat. …) » ne compte pas ; « (Remix) » ou « (Live) » font un autre titre.
            let title = hit.title.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with)\b.*?[\)\]]"#, with: "",
                                                       options: [.regularExpression, .caseInsensitive])
            return seen.insert("\(fold(title))\u{1F}\(main(hit.artist))").inserted
        }
        for var hit in found where unseen(hit) {
            if let match = favorites.first(where: { same($0, hit) }) ?? own.first(where: { same($0, hit) }) {
                hit.library = true
                hit.liked = match.liked
            }
            hits.append(hit)
        }
        // Ce qu'Apple n'a pas remonté, mais qui est chez toi.
        hits += own.filter { mine in !hits.contains { same($0, mine) } && unseen(mine) }

        // Les résultats qui contiennent tous les mots ; aucun (faute de frappe) : tous.
        let matching = hits.filter(covers)
        if !matching.isEmpty { hits = matching }
        var often: [String: Int] = [:]                          // un artiste qui revient est sans doute le bon
        hits.forEach { often[main($0.artist), default: 0] += 1 }
        // Tu as tapé un nom d'artiste (l'un des tiens, ou celui qui domine chez Deezer) : ses
        // morceaux passent avant les titres qui portent ce nom.
        let known = loved.contains(fold(query)) || top.filter { credits($0.artist).contains(fold(query)) }.count >= 5
        let asked = known ? fold(query) : nil
        let ranked = hits.enumerated().map { index, hit in
            (hit: hit, index: index, group: hit.liked ? 0 : hit.library ? 1 : 2,
             score: score(hit, query) + (asked.map { credits("\(hit.artist),\(featured(hit.title))").contains($0) } == true ? 80 : 0)
                 + (credits(hit.artist).contains(where: loved.contains) ? 25 : 0) + min(often[main(hit.artist)] ?? 0, 5) * 3)
        }.sorted { ($0.group, -$0.score, $0.index) < ($1.group, -$1.score, $1.index) }.map(\.hit)
        return ranked.filter(\.liked) + ranked.filter { !$0.liked }.prefix(60)
    }

    /// À quel point le titre est ce que tu as tapé.
    private static func score(_ hit: Hit, _ query: String) -> Int {
        let typed = fold(query), title = Text_.plain(hit.title), artist = fold(hit.artist)
        var score = 30
        if title == typed { score = 100 }
        else if !title.isEmpty, typed.contains(title), words(typed).contains(where: artist.contains) { score = 90 }
        else if title.hasPrefix(typed) { score = 70 }
        else if artist.hasPrefix(typed) { score = 60 }
        else if words(typed).allSatisfy(title.contains) { score = 50 }
        // Les variantes passent après l'original, sauf si tu les demandes.
        let full = fold("\(hit.title) \(hit.artist)")
        let variants = ["mix", "live", "instrumental", "karaoke", "cover", "drumless", "sped up", "slowed", "edit",
                        "version", "tribute", "quartet", "nightcore", "made famous"]
        if variants.contains(where: { full.contains($0) && !typed.contains($0) }) { score -= 40 }
        return score
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }
    private static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    /// Le premier artiste cité : « Daft Punk, Pharrell Williams & Nile Rodgers » → « daft punk ».
    private static func main(_ artist: String) -> String {
        fold(artist).components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Tous les artistes cités : « Fally Ipupa & SDM » → « fally ipupa », « sdm ».
    private static func credits(_ artist: String) -> [String] {
        fold(artist).components(separatedBy: CharacterSet(charactersIn: ",&"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    /// L'invité écrit dans le titre : « Yeye (feat. SDM) » → « SDM ».
    private static func featured(_ title: String) -> String {
        guard let found = title.range(of: #"(?<=\b(feat|ft)\.? )[^\)\]]+"#, options: [.regularExpression, .caseInsensitive])
        else { return "" }
        return String(title[found])
    }

    private static func library(_ query: String, then: @escaping ([Hit]) -> Void) {
        AppleScript.run("""
        on run argv
          set wanted to item 1 of argv
          set s to character id 31
          set out to {}
          tell application id "com.apple.Music"
            -- Tous les likes, d'un coup : le tri se fait ensuite, mots dans n'importe quel ordre.
            try
              set {names, artists, albums} to {name, artist, album} of (every track of library playlist 1 whose favorited is true)
              repeat with i from 1 to (count of names)
                set end of out to (item i of names) & s & (item i of artists) & s & "1" & s & (item i of albums)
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
                set end of out to (name of t) & s & (artist of t) & s & l & s & (album of t)
              end try
            end repeat
          end tell
          set AppleScript's text item delimiters to character id 30
          return out as text
        end run
        """, [query]) { output in
            then((output ?? "").components(separatedBy: "\u{1E}").compactMap { line in
                let f = line.components(separatedBy: "\u{1F}")
                guard f.count == 4 else { return nil }
                return Hit(storeID: "", title: f[0], artist: f[1], album: f[3], liked: f[2] == "1", library: true)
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

    /// La recherche publique de Deezer (sans compte) : les mots du titre et de l'artiste dans
    /// n'importe quel ordre, les titres les plus écoutés d'abord. L'ajout reste chez Apple :
    /// sans numéro, le titre est retrouvé au moment où on le touche (voir `storeID(of:)`).
    private static func deezer(_ query: String, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: "https://api.deezer.com/search")!
        url.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "30")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let hits = (json?["data"] as? [[String: Any]] ?? []).compactMap { result -> Hit? in
                guard let title = result["title"] as? String,
                      let artist = (result["artist"] as? [String: Any])?["name"] as? String else { return nil }
                let album = result["album"] as? [String: Any]
                let art = album?["cover_medium"] as? String ?? ""
                return Hit(storeID: "", title: title, artist: artist, art: art.hasPrefix("https://") ? art : "",
                           album: album?["title"] as? String ?? "")
            }
            DispatchQueue.main.async { then(hits) }
        }.resume()
    }

    private static func catalog(_ query: String, then: @escaping ([Hit]) -> Void) {
        ask("search", ["term": query, "entity": "song", "limit": "50"]) { then($0.compactMap(hit)) }
    }

    private static func hit(_ result: [String: Any]) -> Hit? {
        guard let id = result["trackId"] as? Int, let title = result["trackName"] as? String else { return nil }
        let art = (result["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
        return Hit(storeID: "\(id)", title: title, artist: result["artistName"] as? String ?? "",
                   art: art.hasPrefix("https://") ? art : "", album: result["collectionName"] as? String ?? "")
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
