import AppKit
import Combine
import CryptoKit
import Network

// Recherche et file d'attente de la télécommande (voir RemoteServer.swift pour l'ensemble et PROTOCOL.md pour le protocole).

extension RemoteServer {
    // MARK: - File d'attente

    // MARK: - Recherche

    /// Seul Music sait recevoir un titre.

    var canAdd: Bool {
        piloted || model.spotified || (model.track?.bundleID == "com.apple.Music" && model.players.elected == "com.apple.Music")
    }

    func search(_ query: String, for connection: NWConnection) {
        let service = model.searchService
        let answer = { [weak self] (found: [Search.Hit]) in
            guard let self else { return }
            if hits.count > 300 || hitsFrom != service { hits = [:] }
            hitsFrom = service
            found.forEach { self.hits[$0.key] = $0 }
            lastSearch = (query, found, connection)
            sendSearch()
        }
        model.findAll(query, then: answer)
    }

    /// Envoie (ou renvoie, quand une pochette vient d'arriver) les résultats de la dernière recherche.
    /// Les pochettes passent par le Mac : le téléphone ne sait lire que `/art/<id>`.
    func sendSearch() {
        guard let last = lastSearch else { return }
        if hitArt.count > 200 { hitArt = [:] }
        let items: [[String: Any]] = last.hits.map { hit in
            var art = ""
            if let data = ArtFetch.data(for: NowQueue.Item(key: hit.key, title: hit.title, artist: hit.artist, art: nil, manual: false, artURL: hit.art)) {
                art = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
                hitArt[art] = data
            }
            return ["key": hit.key, "title": hit.title, "artist": hit.artist, "art": art, "liked": hit.liked]
        }
        send(["type": "search", "q": last.query, "items": items], to: last.connection)
    }

    /// Deezer a sa propre file, lue et rangée par son pilote.
    var piloted: Bool { model.piloted }

    func add(_ hit: Search.Hit, last: Bool, for connection: NWConnection) {
        let answer = { [weak self] (ok: Bool) in
            self?.send(["type": "added", "title": hit.title, "last": last, "ok": ok], to: connection)
        }
        if model.spotified {
            return SpotifyAPI.shared.add(hit.storeID) { [weak self] ok in
                answer(ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.readQueue() }
            }
        }
        let insert = { [weak self] (id: String) in
            let before = Set(self?.upNext.items.map(\.key) ?? [])
            NowQueue.run("add", item: id, after: last ? "1" : "0") { state in
                // Ce qui vient d'arriver dans la file porte la pastille, sur le Mac comme sur le téléphone.
                state.items.filter { !before.contains($0.key) }.forEach { self?.model.mark($0.key) }
                self?.show(state)
                answer(state.items.contains { !before.contains($0.key) })
            }
        }
        if piloted {
            return model.players.deezer.add(hit.storeID, last: last) { [weak self] ok in
                answer(ok)
                self?.readQueue()
            }
        }
        if !hit.storeID.isEmpty { return insert(hit.storeID) }
        Search.storeID(of: hit) { id in
            if let id { insert(id) } else { answer(false) }
        }
    }


    func readQueue() {
        guard !clients.isEmpty else { return }
        if model.spotified { return SpotifyAPI.shared.queue { [weak self] in if var state = $0 { state.items = self?.model.markSpotifyAdded(state.items) ?? state.items; self?.show(state) } } }
        if piloted { return model.players.deezer.queue { [weak self] in self?.show($0) } }
        NowQueue.run("list") { [weak self] in self?.show($0) }
    }

    /// Un titre ajouté ou déplacé sur le Mac ne prévient personne : tant qu'un
    /// téléphone regarde, on relit sans les pochettes et on ne renvoie que si ça a bougé.
    func checkQueue() {
        guard !clients.isEmpty, !checkingQueue else { return }
        if piloted {
            return model.players.deezer.queue { [weak self] state in
                if state.items.map(\.key) != self?.upNext.items.map(\.key) { self?.show(state) }
            }
        }
        if model.spotified { return }      // Spotify : on ne relit qu'à la demande (quota)
        checkingQueue = true
        NowQueue.run("list", pictures: false) { [weak self] state in
            guard let self else { return }
            checkingQueue = false
            if state.items.map(\.key) != upNext.items.map(\.key) { readQueue() }
        }
    }

    func show(_ state: NowQueue.State) {
        upNext = state
        clients.values.forEach { send(queueMessage(), to: $0) }
    }

    /// Le premier élément est le titre en cours : la suite est ce qui vient après.
    func queueMessage() -> [String: Any] {
        queueArt = [:]
        let mine = model.piloted || model.spotified || (model.track.map { $0.bundleID == model.players.elected } ?? false)
        let items: [[String: Any]] = (mine ? NowQueue.upcoming(upNext.items, current: model.track?.title) : []).map { item in
            var art = ""
            if let data = ArtFetch.data(for: item) {
                art = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
                queueArt[art] = data
            }
            return ["key": item.key, "title": item.title, "artist": item.artist, "art": art,
                    "manual": item.manual || movedKeys.contains(item.key) || model.queueMarked.contains(item.key)]
        }
        var previous: Any = NSNull()
        if let last = history.last, last.bundle == model.track?.bundleID {
            var art = ""
            if let data = last.art?.jpeg(width: 480) {
                art = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
                queueArt[art] = data
            }
            previous = ["title": last.title, "artist": last.artist, "art": art]
        }
        return ["type": "queue", "previous": previous, "current": upNext.items.isEmpty ? "" : upNext.items[NowQueue.playing(upNext.items, current: model.track?.title)].key, "items": items,
                "app": model.track?.sourceName ?? "", "canAdd": canAdd, "canLaunch": canAdd, "canRemove": canAdd && !model.spotified, "canFirst": !model.spotified, "canMove": upNext.canMove, "canPlay": upNext.canPlay]
    }

    func remember() {
        guard let t = model.track, !t.placeholder, !t.remembered else { return }
        let new = Played(bundle: t.bundleID, title: t.title, artist: t.artist, art: t.artwork)
        if let old = nowPlayed, old.bundle != new.bundle {
            history = []
        } else if let old = nowPlayed, old.title != new.title {
            // Revenu en arrière : on dépile. Sinon on empile celui qu'on quitte.
            if history.last?.title == new.title { history.removeLast() } else { history.append(old) }
            if history.count > 30 { history.removeFirst() }
        }
        nowPlayed = new
    }

    func trackChanged() {
        remember()
        // Shuffle activé ou coupé : l'ordre de la suite change, les téléphones reçoivent la nouvelle liste.
        let shuffle = model.track?.shuffle
        if let was = lastShuffle, let now = shuffle, was != now {
            for delay in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.readQueue() } }
        }
        lastShuffle = shuffle
        guard !clients.isEmpty else { return }
        broadcast()
        let title = (model.track?.sourceName ?? "") + (model.track?.title ?? "")
        if title != lastTitle {
            lastTitle = title
            // L'app met un instant à préparer la suite (une station, plus longtemps) : on relit trois fois.
            for delay in [0.8, 2.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.readQueue() } }
        }
    }
}
