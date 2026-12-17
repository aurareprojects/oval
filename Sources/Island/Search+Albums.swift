import Foundation

/// Les albums dans les résultats de recherche : on les lance directement. Leur repère est « album:<numéro> »
/// (le numéro chez Apple, ou chez Deezer quand c'est Deezer qui joue).
extension Search {
    static func isAlbum(_ key: String) -> Bool { key.hasPrefix("album:") }

    /// Les titres (`songs`) et les albums, demandés en même temps. Les albums viennent en tête de la réponse.
    static func withAlbums(_ query: String, deezer: Bool, songs: (@escaping ([Hit]) -> Void) -> Void,
                           then: @escaping ([Hit]) -> Void) {
        var titles: [Hit] = [], records: [Hit] = [], lists: [Hit] = []
        let group = DispatchGroup()
        if deezer { group.enter(); playlists(query) { lists = $0; group.leave() } }
        group.enter(); songs { found in DispatchQueue.main.async { titles = found; group.leave() } }
        group.enter(); albums(query, deezer: deezer) { records = $0; group.leave() }
        group.notify(queue: .main) { then(records + lists + titles) }
    }

    private static func albums(_ query: String, deezer: Bool, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: deezer ? "https://api.deezer.com/search/album" : "https://itunes.apple.com/search")!
        url.queryItems = deezer ? [.init(name: "q", value: query), .init(name: "limit", value: "8")]
            : [.init(name: "term", value: query), .init(name: "entity", value: "album"), .init(name: "limit", value: "8"),
               .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 2.5)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let found = (json?[deezer ? "data" : "results"] as? [[String: Any]] ?? []).compactMap { row -> Hit? in
                guard let id = row[deezer ? "id" : "collectionId"] as? Int,
                      let title = row[deezer ? "title" : "collectionName"] as? String else { return nil }
                let artist = deezer ? (row["artist"] as? [String: Any])?["name"] as? String : row["artistName"] as? String
                let art = deezer ? row["cover_medium"] as? String ?? ""
                    : (row["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
                return Hit(storeID: "album:\(id)", title: title, artist: "Album · " + (artist ?? ""), art: art)
            }
            DispatchQueue.main.async { then(found) }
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
