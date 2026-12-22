import SwiftUI

/// Un titre qu'on vient d'ajouter : sa ligne d'attente, et combien de fois ce titre était déjà dans la file.
struct QueuePending { let item: NowQueue.Item; let last: Bool; let before: Int; let until: Date }

// Le « À suivre » et la recherche du Mac (la liste, les marques, le glisser, la recherche en ligne).
extension IslandModel {
    // MARK: - « À suivre » sous l'îlot (souris en bas de l'îlot ouvert)


    /// Le défilement de la liste a bougé : seuls les bords le lisent ; l'îlot entier ne se redessine que si la fenêtre doit changer de taille.
    func scrolled(to value: CGFloat) {
        let before = queueExtra
        scrollState.value = value
        if queueExtra != before { objectWillChange.send() }
    }

    /// Hauteur de « Précédemment » découverte en remontant : la fenêtre grandit avec le doigt, au pixel (5 lignes au plus), et redescend avec lui.
    var queueExtra: CGFloat {
        let past = historyHere.count
        guard queueSettled, past > 0 else { return 0 }
        let away = Tokens.sectionHeight + UpNextPanel.row * CGFloat(past) - queueScroll - Tokens.sectionHeight
        return min(max(away, 0), UpNextPanel.row * CGFloat(min(past, 5)))
    }

    /// Hauteur ajoutée à l'îlot ouvert par la liste (0 fermée) : titre, barre de recherche, lignes.
    var queueHeight: CGFloat {
        guard queueOpen, page == 0 else { return 0 }
        let waiting = searching ? searchLoading : queueLaunching
        let albums = searching && searchHits.contains { Search.isAlbum($0.key) }
        // La fenêtre épouse la file : 3 titres, 3 lignes (« Précédemment » agrandit la fenêtre au moment où on remonte).
        let rows = waiting || albums ? 5 : searching ? max(3, min(searchHits.count, 5)) : max(1, min(queue.count, 5))
        // En remontant vers « Précédemment », la fenêtre s'agrandit pour montrer jusqu'à 5 de ces titres.
        let twoStrips = searching && !waiting && searchHits.contains { Search.isArtist($0.key) } && searchHits.contains { Search.isAlbum($0.key) && !Search.isArtist($0.key) }
        let body = (twoStrips ? AlbumCards.height : 0) + (!searching && !waiting ? max(CGFloat(rows) * UpNextPanel.row, queueExtra) : CGFloat(rows) * UpNextPanel.row)      // « Précédemment » : au pixel, pendant le défilement
        return Tokens.sectionHeight + UpNextPanel.field + Tokens.fieldGap + body + 10
    }

    // MARK: - Recherche (comme sur le téléphone : on tape, on ajoute en premier ou en dernier)



    func searchChanged() {
        searchWork?.cancel()
        searchFrom = searchService
        if Parts.on { return }          // démo du site : les résultats sont posés à la main, rien n'est demandé au réseau
        let query = searchText.trimmingCharacters(in: .whitespaces)
        searchLoading = !query.isEmpty
        queueRevealed = nil
        withAnimation(Theme.open) { searchHits = [] }
        guard !query.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            if self?.showsPhone == true, self?.spotified != true { self?.phoneQueue?("search", ["q": query]); return }
            self?.findAll(query) { hits in
                guard let self, self.searchText.trimmingCharacters(in: .whitespaces) == query else { return }
                withAnimation(Theme.open) { self.searchLoading = false; self.searchHits = hits }
            }
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: - Ajouts montrés tout de suite

    /// Le titre apparaît à sa place au moment du geste : la recherche, l'ajout et la relecture de la file prennent 1 à 3 s.
    func expectInQueue(_ title: String, _ artist: String, art: String = "", last: Bool) {
        let name = Text_.plain(title)
        guard !queuePending.contains(where: { Text_.plain($0.item.title) == name && $0.until > Date() }) else { return }
        let before = queue.filter { Text_.plain($0.title) == name }.count
        let pending = QueuePending(item: NowQueue.Item(key: "pending:" + UUID().uuidString, title: title, artist: artist, art: nil, manual: true, artURL: art),
                                   last: last, before: before, until: Date().addingTimeInterval(8))
        queuePending.append(pending)
        withAnimation(Theme.open) { queue.insert(pending.item, at: last ? queue.prefix(while: isMarked).count : 0) }
        // Jamais arrivé : la ligne s'en va.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.2) { [weak self] in
            guard let self, queue.contains(where: { $0.key == pending.item.key }) else { return }
            withAnimation(Theme.open) { self.queue.removeAll { $0.key == pending.item.key } }
        }
    }

    func unexpectInQueue(_ title: String) {
        let name = Text_.plain(title)
        queuePending.removeAll { Text_.plain($0.item.title) == name }
        withAnimation(Theme.open) { queue.removeAll { $0.key.hasPrefix("pending:") && Text_.plain($0.title) == name } }
    }

    /// La file qu'on vient de lire, avec les ajouts qu'elle n'a pas encore.
    func withPending(_ next: [NowQueue.Item]) -> [NowQueue.Item] {
        queuePending.removeAll { pending in
            pending.until < Date() || next.filter { Text_.plain($0.title) == Text_.plain(pending.item.title) }.count > pending.before
        }
        var list = next
        for pending in queuePending { list.insert(pending.item, at: pending.last ? list.prefix(while: isMarked).count : 0) }
        return list
    }

    // Deezer ou Apple Music : c'est décidé ici, pour l'îlot comme pour la télécommande.

    /// Les titres seuls.
    func findSongs(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        if searchPiloted { players.deezer.search(query, then: then) }
        else if spotified { SpotifyAPI.shared.search(query) { hits in then(hits.filter { !Search.isAlbum($0.key) }) } }
        else { Search.run(query, then: then) }
    }
    /// Les titres, avec les albums (et les playlists) devant.
    func findAll(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        if spotified { return SpotifyAPI.shared.search(query, then: then) }
        Search.withAlbums(query, deezer: searchPiloted, songs: { findSongs(query, then: $0) }, then: then)
    }
    func launch(_ hit: Search.Hit, kind: String, deezer: Bool? = nil, then: @escaping (Bool) -> Void) {
        if spotified { return SpotifyAPI.shared.play(SpotifyAPI.uri(of: hit.storeID), album: kind == "album", then: then) }
        if deezer ?? searchPiloted { players.deezer.launch(hit.storeID, kind: kind, then: then) } else { MusicLaunch.run(hit, kind: kind, then: then) }
    }
    func launch(_ item: NowQueue.Item, kind: String, then: @escaping (Bool) -> Void) {
        if spotified { SpotifyAPI.shared.play(item.track, album: kind == "album", then: then) }
        else if piloted { players.deezer.launch(item.key.components(separatedBy: ":").last ?? "", kind: kind, then: then) }
        else { MusicLaunch.run(item, kind: kind, then: then) }
    }

    func phoneSearchArrived(_ query: String, _ items: [[String: Any]]) {
        if let ask = historyAsk, ask.query == query {
            let hits = items.compactMap { row -> Search.Hit? in
                guard let key = row["key"] as? String, let title = row["title"] as? String else { return nil }
                return Search.Hit(storeID: key, title: title, artist: row["artist"] as? String ?? "")
            }
            historyAsk = nil
            return historyFound(ask.item, hits, ask.pick)
        }
        guard showsPhone, searchText.trimmingCharacters(in: .whitespaces) == query else { return }
        let hits = items.compactMap { row -> Search.Hit? in
            guard let key = row["key"] as? String, let title = row["title"] as? String else { return nil }
            return Search.Hit(storeID: key, title: title, artist: row["artist"] as? String ?? "", art: row["art"] as? String ?? "")
        }
        withAnimation(Theme.open) { searchLoading = false; searchHits = hits }
    }

    func phoneQueueArrived(_ items: [[String: Any]], canPlay: Bool, canMove: Bool) {
        guard showsPhone else { return }
        queueCanPlay = canPlay
        queueCanMove = canMove
        queueCurrentKey = ""        // pour le téléphone, « après rien » veut dire en premier
        let next = items.compactMap { row -> NowQueue.Item? in
            guard let key = row["key"] as? String, let title = row["title"] as? String else { return nil }
            return NowQueue.Item(key: key, title: title, artist: row["artist"] as? String ?? "",
                                 art: (row["data"] as? String).flatMap { Data(base64Encoded: $0) }, manual: row["manual"] as? Bool ?? false)
        }
        if next.count != queue.count { OneAtATime.log("file du téléphone : \(next.count) titres") }
        if queueLaunching, !next.isEmpty, next.map(\.track) != queueBeforeLaunch { queueLaunching = false }
        if queueDrag == nil, accepts(next) { let shown = withPending(next); withAnimation(Theme.open) { queue = shown } }
    }

    /// Faux : c'est la file d'avant notre déplacement (mêmes titres, ancien ordre), on ne la montre pas.
    private func accepts(_ next: [NowQueue.Item]) -> Bool {
        guard let hold = queueHold, Date() < hold.until else { return true }
        let tracks = next.map(\.track)
        return tracks == hold.tracks || tracks.sorted() != hold.tracks.sorted()
    }

    /// Un nouveau titre, mix ou album démarre : le son part de zéro et monte en 0,4 s, une fois le premier son là. Sans ça, le volume
    /// montait fort d'un coup (le branchement de Mirror n'avait pas encore suivi l'app qui change de flux).
    func softStart() {
        guard !showsPhone, let bundle = track?.bundleID else { return }
        AppVolume.shared.fadeIn(bundle, over: 0.4)
    }

    func beginLaunch() {
        if !showsPhone { makeAudible(); softStart() }
        queueBeforeLaunch = queue.map(\.track)
        queueHold = nil
        queuePending = []
        searchReset()
        NSApp.keyWindow?.makeFirstResponder(nil)
        withAnimation(Theme.open) { queueLaunching = true }
        // Quoi qu'il arrive, la liste revient.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.queueLaunching = false }
    }

    func searchReset() {
        searchWork?.cancel()
        searchText = ""
        searchLoading = false
        searchHits = []
        searchAdded = []
    }

    /// Lance tout de suite le mix ou l'album d'un résultat : ça remplace ce qui joue.
    func searchLaunch(_ hit: Search.Hit, kind: String) {
        guard searchFrom == searchService else { return searchChanged() }
        let deezer = searchPiloted          // avant d'effacer la recherche
        beginLaunch()
        if showsPhone, !spotified { phoneQueue?("queue_launch", ["key": hit.storeID, "kind": kind]); return }
        launch(hit, kind: kind, deezer: deezer, then: launched)
    }

    /// Pareil depuis une ligne de la file (repère « place:numéro »).
    func queueLaunch(_ item: NowQueue.Item, kind: String) {
        beginLaunch()
        if showsPhone, !spotified { phoneQueue?("queue_launch", ["key": item.key, "kind": kind]); return }
        launch(item, kind: kind, then: launched)
    }

    func launched(_ ok: Bool) {
        guard ok else { return queueLaunching = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.queueLaunching = false }
        for delay in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.loadQueue() } }
    }

    /// Ajoute un résultat à la file : juste après le titre en cours, ou (`last`) après ceux ajoutés à la main.
    func searchAdd(_ hit: Search.Hit, last: Bool) {
        if searchHits.contains(where: { $0.key == hit.key }), searchFrom != searchService { return searchChanged() }
        // Coché dès le clic, sans attendre la réponse : un second clic ne doit pas l'ajouter deux fois.
        guard searchAdded.insert(hit.key).inserted else { return }
        expectInQueue(hit.title, hit.artist, art: hit.art, last: last)
        if showsPhone, !spotified { phoneQueue?("queue_add", last ? ["key": hit.storeID, "last": true] : ["key": hit.storeID]); return }
        if spotified {
            spotifyAdded.append((hit.storeID, Date()))
            return SpotifyAPI.shared.add(hit.storeID) { [weak self] ok in
                guard let self else { return }
                if !ok { self.searchAdded.remove(hit.key); self.unexpectInQueue(hit.title) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.loadQueue() }
            }
        }
        let insert = { [weak self] (id: String) in
            let before = Set(self?.queue.map(\.key) ?? []) .union(self?.queueCurrentKey.map { [$0] } ?? [])
            NowQueue.run("add", item: id, after: last ? "1" : "0") { state in
                DispatchQueue.main.async {
                    guard let self else { return }
                    state.items.filter { !before.contains($0.key) }.forEach { self.mark($0.key) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.loadQueue() }
                }
            }
        }
        if searchPiloted {
            return players.deezer.add(hit.storeID, last: last) { [weak self] ok in
                guard let self else { return }
                if !ok { self.searchAdded.remove(hit.key); self.unexpectInQueue(hit.title) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.loadQueue() }
            }
        }
        if !hit.storeID.isEmpty { return insert(hit.storeID) }
        Search.storeID(of: hit) { [weak self] id in
            if let id { return insert(id) }
            DispatchQueue.main.async { _ = self?.searchAdded.remove(hit.key) }
        }
    }



    /// Pour les photos de design seulement : montre les deux boutons d'une ligne balayée.
    func designSwipe(key: String) { queueRevealed = key }

    /// Pour les photos de design seulement : pose une file, ouverte ou non.
    func designQueue(_ items: [NowQueue.Item], open: Bool, canMove: Bool = true) {
        queue = items
        queueCanMove = canMove
        queueCanPlay = true
        queueOpen = open
    }

    func setQueue(open value: Bool) {
        guard value != queueOpen, !value || canShowQueue else { return }
        if value { loadQueue() }
        withAnimation(value ? Theme.open : Theme.close) { queueOpen = value }
        queuePoll?.invalidate()
        queuePoll = nil
        if value {
            queuePoll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                guard let self, self.queueOpen, self.queueDrag == nil else { return }
                if self.spotified {
                    // Spotify : relue toutes les 8 s tant que la liste est ouverte (la file change ailleurs ; jamais fermée : quota).
                    guard -self.spotifyLoaded.timeIntervalSinceNow > 8 else { return }
                    self.spotifyLoaded = Date()
                } else if !(self.piloted || self.showsPhone) { return }
                self.loadQueue()
            }
        }
    }

    /// Les titres ajoutés à la main portent la pastille (le premier exemplaire seulement : la file de Spotify met les ajouts en tête).
    func markSpotifyAdded(_ items: [NowQueue.Item]) -> [NowQueue.Item] {
        var left = spotifyAdded.map(\.uri)
        var out = items
        for index in out.indices {
            if let at = left.firstIndex(of: out[index].track) { left.remove(at: at); out[index].manual = true }
        }
        // Absent depuis un moment : il a été joué.
        let present = Set(items.map(\.track))
        if !items.isEmpty { spotifyAdded.removeAll { !present.contains($0.uri) && -$0.at.timeIntervalSinceNow > 12 } }
        return out
    }

    func loadQueue() {
        if showsPhone, !spotified { phoneQueue?("queue_get", ["force": queue.isEmpty]); return }
        guard !queueLoading else { return }
        if spotified, showsPhone, !queueOpen { return }       // Spotify : rien tant que la liste est fermée
        queueLoading = true
        let read: (@escaping (NowQueue.State) -> Void) -> Void = { [weak self] done in
            if self?.spotified == true { SpotifyAPI.shared.queue { state in
                if let state { done(state) } else { self?.queueLoading = false }
            } } else if self?.piloted == true { self?.players.deezer.queue(failed: { self?.queueLoading = false }, then: done) } else { NowQueue.run("list", then: done) }
        }
        read { [weak self] state in
            guard let self else { return }
            queueLoading = false
            queueCanPlay = state.canPlay
            queueCanMove = state.canMove
            // Le titre en cours : le premier, sauf juste après un changement.
            queueCurrentKey = state.items.isEmpty ? nil : state.items[NowQueue.playing(state.items, current: track?.title)].key
            var next = NowQueue.upcoming(state.items, current: track?.title)
            if spotified { next = markSpotifyAdded(next) }
            // Un titre joué ou retiré perd sa pastille (mais une liste vide, pas encore lue, ne doit rien effacer).
            if !next.isEmpty, !spotified { queueMarked.formIntersection(next.map(\.key)) }
            if queueLaunching, !next.isEmpty, next.map(\.track) != queueBeforeLaunch { queueLaunching = false }
            guard queueDrag == nil, accepts(next) else { return }
            let shown = withPending(next)
            if shown.map({ $0.key + ($0.manual ? "*" : "") }) != self.queue.map({ $0.key + ($0.manual ? "*" : "") }) { withAnimation(Theme.open) { self.queue = shown } }
        }
    }

    /// Retire un titre de la file (balayé vers la gauche).
    func queueRemove(_ item: NowQueue.Item) {
        guard canShowQueue, !spotified, !item.key.hasPrefix("pending:") else { return }
        withAnimation(Theme.open) { queue.removeAll { $0.key == item.key } }
        if showsPhone, !spotified { phoneQueue?("queue_remove", ["key": item.key]); return }
        if piloted { return players.deezer.remove(item.key) { [weak self] in self?.loadQueue() } }
        NowQueue.run("remove", item: item.key) { [weak self] _ in self?.loadQueue() }
    }

    func queueClear() {
        guard canShowQueue, !spotified else { return }
        // D'abord les titres ajoutés ou remontés (le reste continue de jouer après) ; s'il n'y en a plus, toute la suite.
        let marked = queue.filter(isMarked).map(\.key)
        let ours = marked.isEmpty ? queue.map(\.key) : marked
        guard !ours.isEmpty else { return }
        queuePending = []
        withAnimation(Theme.open) { queue.removeAll { ours.contains($0.key) }; queueRevealed = nil }
        if showsPhone { phoneQueue?("queue_clear", [:]); return }
        if piloted { return players.deezer.clear(all: marked.isEmpty) { [weak self] in self?.loadQueue() } }
        NowQueue.run("clear", item: ours.joined(separator: ",")) { [weak self] _ in self?.loadQueue() }
    }

    func queuePlay(_ item: NowQueue.Item) {
        guard !item.key.hasPrefix("pending:") else { return }
        if showsPhone, !spotified { phoneQueue?("queue_play", ["key": item.key]); return }
        makeAudible()
        softStart()
        if spotified {
            let index = (queue.firstIndex { $0.key == item.key } ?? 0) + 1
            SpotifyAPI.shared.skip(index) { [weak self] in self?.loadQueue() }
            return
        }
        if piloted {
            players.deezer.play(item.key)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.loadQueue() }
            return
        }
        NowQueue.run("play", item: item.key) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.loadQueue() }
        }
    }

    // Titres que nous avons déplacés ici : une pastille les signale (comme sur le téléphone).
    // Gardées d'un lancement à l'autre : la pastille ne disparaît pas quand on relance l'app.
    /// Un titre ajouté ou déplacé depuis le téléphone : même pastille que s'il l'avait été ici.
    func mark(_ key: String) { queueMarked.insert(key) }
    func isMarked(_ item: NowQueue.Item) -> Bool { item.manual || queueMarked.contains(item.key) }

    /// Place `item` à l'indice `to` de la liste affichée (0 : juste après le titre en cours).
    func queueMove(_ item: NowQueue.Item, to: Int, animated: Bool = true) {
        guard let from = queue.firstIndex(where: { $0.key == item.key }), let current = queueCurrentKey else { return }
        var list = queue
        guard !item.key.hasPrefix("pending:") else { return }
        list.remove(at: from)
        let to = min(max(to, 0), list.count)
        // Déjà à cette place : on l'épingle quand même (pastille + ordre envoyé à Music), pour qu'elle y reste.
        let after = to == 0 ? current : list[to - 1].key
        list.insert(item, at: to)
        queueHold = (list.map(\.track), Date().addingTimeInterval(3.5))
        if to != from {
            if animated { withAnimation(Theme.open) { queueJustMoved = item.key; queue = list } }
            else { queue = list }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.queueJustMoved = nil }
        queueMarked.insert(item.key)
        if showsPhone { phoneQueue?("queue_move", ["key": item.key, "after": after]); return }
        if piloted {
            players.deezer.move(item.key, after: after) { [weak self] in self?.loadQueue() }
            return
        }
        NowQueue.run("move", item: item.key, after: after) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.loadQueue() }
        }
    }

    /// La ligne va à sa place comme si un doigt la tirait : elle glisse, les autres s'écartent à son passage.
    func queueGlide(_ item: NowQueue.Item, to target: Int) {
        guard queueGlideTimer == nil, queueDrag == nil,
              let from = queue.firstIndex(where: { $0.key == item.key }) else { return }
        let to = min(max(target, 0), queue.count - 1)
        guard to != from else { return queueMove(item, to: to) }
        queueDrag = (item.key, from, 0)
        let start = Date().addingTimeInterval(0.2)      // le temps que la ligne balayée revienne
        let duration = min(0.75, 0.38 + 0.05 * Double(abs(to - from)))
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let t = min(max(Date().timeIntervalSince(start) / duration, 0), 1)
            let eased = t * t * t * (t * (6 * t - 15) + 10)
            guard self.queueDrag?.key == item.key else {      // liste fermée entre-temps
                timer.invalidate()
                self.queueGlideTimer = nil
                return
            }
            self.queueDrag = (item.key, from, CGFloat(Double(to - from) * eased) * UpNextPanel.row)
            guard t >= 1 else { return }
            timer.invalidate()
            self.queueGlideTimer = nil
            var cut = Transaction()
            cut.disablesAnimations = true
            withTransaction(cut) {
                self.queueDrag = nil
                self.queueMove(item, to: to, animated: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        queueGlideTimer = timer
    }

    /// « En premier » : juste après le titre en cours.
    func queueMoveFirst(_ item: NowQueue.Item) { queueGlide(item, to: 0) }

    /// « En dernier » : après les titres déjà remontés à la main (avant le reste de la file).
    func queueMoveLast(_ item: NowQueue.Item) {
        // Spotify ne range pas sa file : « En dernier » remet le titre à la fin.
        if spotified { spotifyAdded.append((item.track, Date())); return SpotifyAPI.shared.add(item.track) { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.loadQueue() } } }
        let others = queue.filter { $0.key != item.key }
        let block = others.prefix { isMarked($0) }.count
        // Déjà au bout du bloc : rien à faire.
        queueGlide(item, to: block)
    }

}
