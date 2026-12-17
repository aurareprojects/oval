import Foundation

/// Les albums dans les résultats de recherche : on les lance directement. Leur repère est « album:<numéro> »
/// (le numéro chez Apple, ou chez Deezer quand c'est Deezer qui joue).
extension Search {
    static func isAlbum(_ key: String) -> Bool { key.hasPrefix("album:") }

    /// `songs`, avec deux albums glissés après les trois premiers titres.
    static func withAlbums(_ songs: [Hit], _ query: String, deezer: Bool, then: @escaping ([Hit]) -> Void) {
        var url = URLComponents(string: deezer ? "https://api.deezer.com/search/album" : "https://itunes.apple.com/search")!
        url.queryItems = deezer ? [.init(name: "q", value: query), .init(name: "limit", value: "2")]
            : [.init(name: "term", value: query), .init(name: "entity", value: "album"), .init(name: "limit", value: "2"),
               .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 4)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let albums = (json?[deezer ? "data" : "results"] as? [[String: Any]] ?? []).prefix(2).compactMap { row -> Hit? in
                guard let id = row[deezer ? "id" : "collectionId"] as? Int,
                      let title = row[deezer ? "title" : "collectionName"] as? String else { return nil }
                let artist = deezer ? (row["artist"] as? [String: Any])?["name"] as? String : row["artistName"] as? String
                let art = deezer ? row["cover_medium"] as? String ?? ""
                    : (row["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "240x240")
                return Hit(storeID: "album:\(id)", title: title, artist: "Album · " + (artist ?? ""), art: art)
            }
            DispatchQueue.main.async {
                var all = songs
                all.insert(contentsOf: albums, at: min(3, all.count))
                then(all)
            }
        }.resume()
    }

    /// Le premier titre d'un album Deezer : c'est par lui que son lecteur lance l'album.
    static func firstDeezerTrack(ofAlbum key: String, then: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://api.deezer.com/album/\(key.dropFirst(6))/tracks?limit=1") else { return then(nil) }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let id = (json?["data"] as? [[String: Any]])?.first?["id"] as? Int
            DispatchQueue.main.async { then(id.map { "\($0)" }) }
        }.resume()
    }
}
