import SwiftUI

// « Précédemment » : les titres déjà écoutés de la source qui joue, et leur réécoute.
extension IslandModel {
    // MARK: - « Précédemment » : les titres déjà écoutés, au-dessus de « À suivre »

    /// D'où vient un titre : « deezer », « music », « youtube »… Le même mot sur le Mac et sur le téléphone.
    static func sourceKey(_ bundle: String) -> String {
        let id = bundle.lowercased()
        for name in ["deezer", "spotify", "tidal", "youtube"] where id.contains(name) { return name }
        if id == "com.apple.music" || id.hasSuffix("com.apple.android.music") { return "music" }
        return id
    }

    /// L'historique de la source qui joue : ce qu'on a écouté ailleurs ne s'y mélange pas.
    var historyHere: [NowQueue.Item] {
        if Parts.on { return history }
        guard let bundle = (showsPhone ? phoneTrack : track)?.bundleID else { return [] }
        let source = Self.sourceKey(bundle)
        // Appelé à chaque image et à chaque mouvement de souris (hauteur de l'îlot) : le tri est gardé tant que l'historique et la source ne changent pas.
        if let cache = historyCache, cache.count == history.count, cache.last == history.last?.key, cache.source == source { return cache.items }
        let items = history.filter { historySources[$0.key] == source }
        historyCache = (history.count, history.last?.key, source, items)
        return items
    }

    /// Note le titre qu'on quitte. Un titre zappé en moins de 15 s ne compte pas.
    func noteHeard(_ now: NowPlaying?) {
        let date = Date()
        guard now?.title != heardNow?.title else { return }
        if let last = heardNow, date.timeIntervalSince(last.since) >= 15 {
            let key = "history:\(last.source)\u{1F}\(last.title)\u{1F}\(last.artist)"
            history.removeAll { $0.key == key }
            history.append(NowQueue.Item(key: key, title: last.title, artist: last.artist, art: nil, manual: false))
            // Trente par source.
            let same = history.filter { historySources[$0.key] == last.source || $0.key == key }
            if same.count > 30, let oldest = same.first { history.removeAll { $0.key == oldest.key } }
            UserDefaults.standard.set(history.compactMap { item in historySources[item.key].map { [item.title, item.artist, $0] } }, forKey: "history")
        }
        heardNow = now.map { ($0.title, $0.artist, Self.sourceKey($0.bundleID), date) }
    }

    /// La source de chaque ligne de l'historique est dans sa clé.
    var historySources: [String: String] {
        Dictionary(history.compactMap { item in
            let parts = item.key.dropFirst(8).components(separatedBy: "\u{1F}")
            return parts.count == 3 ? (item.key, parts[0]) : nil
        }, uniquingKeysWith: { a, _ in a })
    }

    static func savedHistory() -> [NowQueue.Item] {
        (UserDefaults.standard.array(forKey: "history") as? [[String]] ?? []).compactMap {
            $0.count == 3 ? NowQueue.Item(key: "history:\($0[2])\u{1F}\($0[0])\u{1F}\($0[1])", title: $0[0], artist: $0[1], art: nil, manual: false) : nil
        }
    }

    /// Ce qu'on fait d'un titre déjà écouté : le réécouter (depuis son album), ou le remettre dans la file.
    /// `play` : un toucher, l'album ; `mix` et `album` : les deux boutons de la ligne balayée, comme sur un résultat de recherche.
    enum HistoryPick { case play, first, last, mix, album
        var launches: Bool { self == .play || self == .mix || self == .album }
        var kind: String { self == .mix ? "mix" : "album" }
    }

    /// On retrouve le titre par la recherche, puis on le lance ou on l'ajoute.
    func historyPick(_ item: NowQueue.Item, _ pick: HistoryPick) {
        guard searchAdded.insert(item.key).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (pick.launches ? 2 : 6)) { [weak self] in self?.searchAdded.remove(item.key) }
        if !pick.launches { expectInQueue(item.title, item.artist, last: pick == .last) }
        let query = "\(item.title) \(item.artist)"
        if showsPhone {
            historyAsk = (query, item, pick)
            phoneQueue?("search", ["q": query])
            return
        }
        findSongs(query) { [weak self] hits in
            DispatchQueue.main.async { self?.historyFound(item, hits, pick) }
        }
    }

    func historyFound(_ item: NowQueue.Item, _ hits: [Search.Hit], _ pick: HistoryPick) {
        let songs = hits.filter { !Search.isAlbum($0.key) }
        // Le même titre, sinon le premier du même artiste ; jamais une chanson de quelqu'un d'autre.
        let artist = Text_.plain(item.artist)
        let sameArtist = { (hit: Search.Hit) -> Bool in
            let who = Text_.plain(hit.artist)
            return artist.isEmpty || (!who.isEmpty && (who.contains(artist) || artist.contains(who)))
        }
        guard let hit = songs.first(where: { Text_.plain($0.title) == Text_.plain(item.title) && sameArtist($0) })
                ?? songs.first(where: { Text_.plain($0.title) == Text_.plain(item.title) }) else {
            searchAdded.remove(item.key)
            return unexpectInQueue(item.title)
        }
        guard pick.launches else {
            searchAdded.remove(hit.key)
            return searchAdd(hit, last: pick == .last)
        }
        // Réécouter remplace ce qui jouait : glissé dans la file en cours, il restait suivi de l'album d'avant.
        beginLaunch()
        if showsPhone { phoneQueue?("queue_launch", ["key": hit.storeID, "kind": pick.kind]); return }
        launch(hit, kind: pick.kind, then: launched)
    }
}
