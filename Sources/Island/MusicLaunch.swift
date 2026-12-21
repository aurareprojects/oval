import Foundation

/// « Lancer l'album » et « Lancer le mix » avec Apple Music (Deezer a les siens, dans DeezerPilot).
/// Les titres viennent de la recherche publique d'Apple, puis le pont (queue/QueueBridge.m) les met dans Music.
/// Le mix : la station d'Apple ne se lance pas de l'extérieur, alors c'est le titre puis d'autres titres de l'artiste.
enum MusicLaunch {
    static func run(_ hit: Search.Hit, kind: String, then: @escaping (Bool) -> Void) {
        if Search.isArtist(hit.storeID) {
            // Un artiste : sa station, faute de pouvoir lancer celle d'Apple. Ses titres les plus connus, dans le désordre.
            return songs(["id": String(hit.storeID.dropFirst(7)), "entity": "song", "limit": "60"]) { all in
                let ids = all.compactMap { $0["trackId"] as? Int }.map(String.init).shuffled().prefix(30)
                guard let first = ids.first else { return then(false) }
                play(Array(ids), from: first, then: then)
            }
        }
        if Search.isAlbum(hit.storeID) {
            // Un album trouvé par la recherche : ses titres dans l'ordre, depuis le premier.
            return songs(["id": String(hit.storeID.dropFirst(6)), "entity": "song", "limit": "200"]) { all in
                func number(_ s: [String: Any], _ key: String) -> Int { s[key] as? Int ?? 0 }
                let ids = all.sorted { (number($0, "discNumber"), number($0, "trackNumber")) < (number($1, "discNumber"), number($1, "trackNumber")) }
                    .map { "\(number($0, "trackId"))" }
                guard let first = ids.first else { return then(false) }
                play(ids, from: first, then: then)
            }
        }
        guard hit.storeID.isEmpty else { return run(hit.storeID, kind: kind, then: then) }
        Search.storeID(of: hit) { id in
            if let id { run(id, kind: kind, then: then) } else { then(false) }
        }
    }

    /// Une ligne de la file n'a pas de numéro Apple : on la retrouve par son nom.
    static func run(_ item: NowQueue.Item, kind: String, then: @escaping (Bool) -> Void) {
        run(Search.Hit(storeID: "", title: item.title, artist: item.artist, album: item.album), kind: kind, then: then)
    }

    private static func run(_ id: String, kind: String, then: @escaping (Bool) -> Void) {
        songs(["id": id]) { found in
            guard let song = found.first else { return then(false) }
            let album = kind == "album"
            guard let parent = song[album ? "collectionId" : "artistId"] as? Int else { return then(false) }
            songs(["id": "\(parent)", "entity": "song", "limit": album ? "200" : "60"]) { all in
                func number(_ s: [String: Any], _ key: String) -> Int { s[key] as? Int ?? 0 }
                guard album else {
                    return play([id] + all.map { "\(number($0, "trackId"))" }.filter { $0 != id }.shuffled().prefix(24), from: id, then: then)
                }
                var ids = all.sorted { (number($0, "discNumber"), number($0, "trackNumber")) < (number($1, "discNumber"), number($1, "trackNumber")) }
                    .map { "\(number($0, "trackId"))" }
                if !ids.contains(id) { ids.insert(id, at: 0) }
                guard ids.last == id, let artist = song["artistId"] as? Int else { return play(ids, from: id, then: then) }
                // Un single, ou le dernier titre de l'album : rien ne suivrait. On met d'autres titres de l'artiste derrière.
                songs(["id": "\(artist)", "entity": "song", "limit": "60"]) { more in
                    let name = Text_.plain(song["trackName"] as? String ?? "")
                    let extra = more.filter { Text_.plain($0["trackName"] as? String ?? "") != name }
                        .map { "\(number($0, "trackId"))" }.filter { !ids.contains($0) }.shuffled().prefix(20)
                    play(ids + extra, from: id, then: then)
                }
            }
        }
    }

    private static func play(_ ids: [String], from id: String, then: @escaping (Bool) -> Void) {
        NowQueue.run("album", item: ids.joined(separator: ","), after: "\(ids.firstIndex(of: id) ?? 0)") { state in
            then(!state.items.isEmpty)
        }
    }

    /// Les titres (et eux seuls) que rend la recherche « lookup » d'Apple.
    private static func songs(_ values: [String: String], then: @escaping ([[String: Any]]) -> Void) {
        var url = URLComponents(string: "https://itunes.apple.com/lookup")!
        url.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let found = (json?["results"] as? [[String: Any]] ?? []).filter { $0["wrapperType"] as? String == "track" }
            DispatchQueue.main.async { then(found) }
        }.resume()
    }
}
