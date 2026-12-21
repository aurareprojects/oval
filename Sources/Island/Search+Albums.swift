import Foundation

/// Les albums dans les résultats de recherche : on les lance directement. Leur repère est « album:<numéro> »
/// (le numéro chez Apple, ou chez Deezer quand c'est Deezer qui joue).
extension Search {
    static func isAlbum(_ key: String) -> Bool { key.hasPrefix("album:") }
    /// Un artiste trouvé (« album:a<numéro> ») : même rangée que les albums, en rond ; un toucher lance sa station.
    static func isArtist(_ key: String) -> Bool { key.hasPrefix("album:a") }

    /// Les titres (`songs`) et les albums, demandés en même temps. Les albums viennent en tête de la réponse.
    static func withAlbums(_ query: String, deezer: Bool, songs: (@escaping ([Hit]) -> Void) -> Void,
                           then: @escaping ([Hit]) -> Void) {
        var titles: [Hit] = [], records: [Hit] = [], lists: [Hit] = [], people: [Hit] = []
        let group = DispatchGroup()
        if deezer { group.enter(); playlists(query) { lists = $0; group.leave() } }
        group.enter(); songs { found in DispatchQueue.main.async { titles = found; group.leave() } }
        group.enter(); albums(query, deezer: deezer) { records = $0; group.leave() }
        group.enter(); artists(query, deezer: deezer) { people = $0; group.leave() }
        group.notify(queue: .main) { then(records + people + lists + titles) }
    }

    private static func albums(_ query: String, deezer: Bool, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: deezer ? "https://api.deezer.com/search/album" : "https://itunes.apple.com/search")!
        url.queryItems = deezer ? [.init(name: "q", value: query), .init(name: "limit", value: "20")]
            : [.init(name: "term", value: query), .init(name: "entity", value: "album"), .init(name: "limit", value: "25"),
               .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 2.5)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let found = (json?[deezer ? "data" : "results"] as? [[String: Any]] ?? []).compactMap { row -> Hit? in
                if isSingle(row, deezer: deezer) { return nil }       // un single n'est pas un album : on cherche les vrais
                guard let id = row[deezer ? "id" : "collectionId"] as? Int,
                      let title = row[deezer ? "title" : "collectionName"] as? String else { return nil }
                let artist = deezer ? (row["artist"] as? [String: Any])?["name"] as? String : row["artistName"] as? String
                let art = deezer ? row["cover_medium"] as? String ?? ""
                    : (row["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
                return Hit(storeID: "album:\(id)", title: title, artist: "Album · " + (artist ?? ""), art: art)
            }
            DispatchQueue.main.async { then(Array(found.prefix(8))) }
        }.resume()
    }

    /// Apple range les singles parmi les « albums » (« Titre - Single », un seul morceau) ; Deezer les marque `single`.
    static func isSingle(_ row: [String: Any], deezer: Bool) -> Bool {
        if deezer { return row["record_type"] as? String == "single" || (row["nb_tracks"] as? Int) == 1 }
        let name = row["collectionName"] as? String ?? ""
        return name.hasSuffix(" - Single") || (row["trackCount"] as? Int) == 1
    }

    /// Les artistes qui portent ce nom (2 chez Deezer, 1 chez Apple), avec leur photo : Deezer la donne, Apple non (on prend la pochette de leur premier album).
    private static func artists(_ query: String, deezer: Bool, then: @escaping ([Hit]) -> Void) {
        let wanted = Text_.plain(query)
        func fits(_ name: String) -> Bool { let n = Text_.plain(name); return !wanted.isEmpty && (n.contains(wanted) || wanted.contains(n)) }
        var url = URLComponents(string: deezer ? "https://api.deezer.com/search/artist" : "https://itunes.apple.com/search")!
        url.queryItems = deezer ? [.init(name: "q", value: query), .init(name: "limit", value: "5")]
            : [.init(name: "term", value: query), .init(name: "entity", value: "musicArtist"), .init(name: "limit", value: "5"),
               .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 2.5)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let rows = (json?[deezer ? "data" : "results"] as? [[String: Any]] ?? []).filter {
                fits($0[deezer ? "name" : "artistName"] as? String ?? "")
            }.prefix(deezer ? 2 : 1)       // Apple range des homonymes obscurs derrière le premier : un seul
            var found: [Hit] = []
            let group = DispatchGroup(), lock = NSLock()
            for row in rows {
                guard let id = row[deezer ? "id" : "artistId"] as? Int, let name = row[deezer ? "name" : "artistName"] as? String else { continue }
                let make = { (art: String) in
                    lock.lock(); found.append(Hit(storeID: "album:a\(id)", title: name, artist: "Artiste", art: art)); lock.unlock()
                }
                if deezer { make(row["picture_medium"] as? String ?? ""); continue }
                group.enter()
                var look = URLComponents(string: "https://itunes.apple.com/lookup")!
                look.queryItems = [.init(name: "id", value: "\(id)"), .init(name: "entity", value: "album"), .init(name: "limit", value: "2"),
                                   .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
                URLSession.shared.dataTask(with: URLRequest(url: look.url!, timeoutInterval: 2.5)) { data, _, _ in
                    let more = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                    let art = (more?["results"] as? [[String: Any]] ?? []).compactMap { $0["artworkUrl100"] as? String }.first ?? ""
                    make(art.replacingOccurrences(of: "100x100", with: "240x240")); group.leave()
                }.resume()
            }
            group.notify(queue: .main) { then(rows.compactMap { r in found.first { $0.storeID == "album:a\(r[deezer ? "id" : "artistId"] as? Int ?? 0)" } }) }
        }.resume()
    }

    /// Les playlists publiques de Deezer, à la suite des albums, en cartes comme eux (« album:p<numéro> »).
    /// Apple Music n'a pas de recherche de playlists ouverte.
    private static func playlists(_ query: String, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: "https://api.deezer.com/search/playlist")!
        url.queryItems = [.init(name: "q", value: query), .init(name: "limit", value: "5")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 2.5)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let found = (json?["data"] as? [[String: Any]] ?? []).compactMap { row -> Hit? in
                guard let id = row["id"] as? Int, let title = row["title"] as? String else { return nil }
                return Hit(storeID: "album:p\(id)", title: title, artist: "Playlist", art: row["picture_medium"] as? String ?? "")
            }
            DispatchQueue.main.async { then(found) }
        }.resume()
    }

    /// Le titre le plus écouté d'un artiste Deezer : c'est par lui que sa station se lance (Deezer compose la suite).
    static func topDeezerTrack(ofArtist key: String, then: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://api.deezer.com/artist/\(key.dropFirst(7))/top?limit=1") else { return then(nil) }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let id = ((json?["data"] as? [[String: Any]])?.first?["id"] as? Int).map { "\($0)" }
            DispatchQueue.main.async { then(id) }
        }.resume()
    }

    /// Le premier titre d'un album Deezer : c'est par lui que son lecteur lance l'album.
    /// `single` : l'album n'a qu'un titre. Rien ne suivrait : on lance alors le mix du titre, comme un clic sur « mix ».
    static func firstDeezerTrack(ofAlbum key: String, then: @escaping (_ track: String?, _ single: Bool) -> Void) {
        guard let url = URL(string: "https://api.deezer.com/album/\(key.dropFirst(6))/tracks?limit=2") else { return then(nil, false) }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let list = json?["data"] as? [[String: Any]] ?? []
            let id = list.first?["id"] as? Int
            DispatchQueue.main.async { then(id.map { "\($0)" }, list.count == 1) }
        }.resume()
    }
}
