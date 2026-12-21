import SwiftUI

/// Un titre qu'on vient d'ajouter : sa ligne d'attente, et combien de fois ce titre était déjà dans la file.
struct QueuePending { let item: NowQueue.Item; let last: Bool; let before: Int; let until: Date }

// Le « À suivre » et la recherche du Mac (la liste, les marques, le glisser, la recherche en ligne).
extension IslandModel {
    // MARK: - « À suivre » sous l'îlot (souris en bas de l'îlot ouvert)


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
            if self?.showsPhone == true { self?.phoneQueue?("search", ["q": query]); return }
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
        if searchPiloted { players.deezer.search(query, then: then) } else { Search.run(query, then: then) }
    }
    /// Les titres, avec les albums (et les playlists) devant.
    func findAll(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        Search.withAlbums(query, deezer: searchPiloted, songs: { findSongs(query, then: $0) }, then: then)
    }
    func launch(_ hit: Search.Hit, kind: String, deezer: Bool? = nil, then: @escaping (Bool) -> Void) {
        if deezer ?? searchPiloted { players.deezer.launch(hit.storeID, kind: kind, then: then) } else { MusicLaunch.run(hit, kind: kind, then: then) }
    }
    func launch(_ item: NowQueue.Item, kind: String, then: @escaping (Bool) -> Void) {
        if piloted { players.deezer.launch(item.key.components(separatedBy: ":").last ?? "", kind: kind, then: then) }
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

    private func beginLaunch() {
        if !showsPhone { makeAudible() }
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
        if showsPhone { phoneQueue?("queue_launch", ["key": hit.storeID, "kind": kind]); return }
        launch(hit, kind: kind, deezer: deezer, then: launched)
    }

    /// Pareil depuis une ligne de la file (repère « place:numéro »).
    func queueLaunch(_ item: NowQueue.Item, kind: String) {
        beginLaunch()
        if showsPhone { phoneQueue?("queue_launch", ["key": item.key, "kind": kind]); return }
        launch(item, kind: kind, then: launched)
    }

    private func launched(_ ok: Bool) {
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
        if showsPhone { phoneQueue?("queue_add", last ? ["key": hit.storeID, "last": true] : ["key": hit.storeID]); return }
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

    private func historyFound(_ item: NowQueue.Item, _ hits: [Search.Hit], _ pick: HistoryPick) {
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
                guard let self, self.queueOpen, self.piloted || self.showsPhone, self.queueDrag == nil else { return }
                self.loadQueue()
            }
        }
    }

    func loadQueue() {
        if showsPhone { phoneQueue?("queue_get", ["force": queue.isEmpty]); return }
        guard !queueLoading else { return }
        queueLoading = true
        let read: (@escaping (NowQueue.State) -> Void) -> Void = { [weak self] done in
            if self?.piloted == true { self?.players.deezer.queue(failed: { self?.queueLoading = false }, then: done) } else { NowQueue.run("list", then: done) }
        }
        read { [weak self] state in
            guard let self else { return }
            queueLoading = false
            queueCanPlay = state.canPlay
            queueCanMove = state.canMove
            // Le titre en cours : le premier, sauf juste après un changement.
            queueCurrentKey = state.items.isEmpty ? nil : state.items[NowQueue.playing(state.items, current: track?.title)].key
            let next = NowQueue.upcoming(state.items, current: track?.title)
            // Un titre joué ou retiré perd sa pastille (mais une liste vide, pas encore lue, ne doit rien effacer).
            if !next.isEmpty { queueMarked.formIntersection(next.map(\.key)) }
            if queueLaunching, !next.isEmpty, next.map(\.track) != queueBeforeLaunch { queueLaunching = false }
            guard queueDrag == nil, accepts(next) else { return }
            let shown = withPending(next)
            if shown.map(\.key) != self.queue.map(\.key) { withAnimation(Theme.open) { self.queue = shown } }
        }
    }

    /// Retire un titre de la file (balayé vers la gauche).
    func queueRemove(_ item: NowQueue.Item) {
        guard canShowQueue, !item.key.hasPrefix("pending:") else { return }
        withAnimation(Theme.open) { queue.removeAll { $0.key == item.key } }
        if showsPhone { phoneQueue?("queue_remove", ["key": item.key]); return }
        if piloted { return players.deezer.remove(item.key) { [weak self] in self?.loadQueue() } }
        NowQueue.run("remove", item: item.key) { [weak self] _ in self?.loadQueue() }
    }

    func queueClear() {
        guard canShowQueue else { return }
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
        if showsPhone { phoneQueue?("queue_play", ["key": item.key]); return }
        makeAudible()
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
        let others = queue.filter { $0.key != item.key }
        let block = others.prefix { isMarked($0) }.count
        // Déjà au bout du bloc : rien à faire.
        queueGlide(item, to: block)
    }

}
