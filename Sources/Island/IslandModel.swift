import SwiftUI

/// Ce qui joue, tel que le lecteur le donne. `nil` = l'app ne propose pas ce réglage.
struct NowPlaying {
    enum Repeat: String { case off, all, one }

    /// Music ou Spotify ; `nil` pour les autres sources (commandes par le système).
    var player: Player?
    /// App que macOS ne met pas en avant : les commandes doivent la viser.
    var detached = false
    /// La pochette n'est pas encore là : `artwork` est l'icône de l'app.
    var placeholder = false
    var sourceName: String
    var bundleID = ""
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval = 0
    var isPlaying = false
    /// Position (s) au moment `updatedAt` : on calcule la suite, sans minuterie.
    var position: TimeInterval = 0
    var updatedAt = Date()
    var shuffle: Bool?
    var repeatMode: Repeat?
    var favorite: Bool?
    /// Spotify : le like pas encore lu. Le bouton reste en place, grisé.
    var favoritePending = false
    /// D'où vient la lecture, quand l'app le dit (« la playlist », « Chill du soir »).
    var from: Origin?
    /// Deezer : les pages de l'album et de l'artiste, pour les clics.
    var albumPath = "", artistPath = ""
    struct Origin: Equatable {
        let kind, name: String
        var path = ""                // Deezer : « playlist/123 »
    }
    var quality: String?
    var badge: String?          // « lossless » ou « hires »
    var artwork: NSImage?
    var tint: NSColor?

    /// Rien de visible n'a changé : inutile de redessiner.
    func looksLike(_ o: NowPlaying) -> Bool {
        title == o.title && artist == o.artist && sourceName == o.sourceName && isPlaying == o.isPlaying
            && duration == o.duration && shuffle == o.shuffle && repeatMode == o.repeatMode
            && favorite == o.favorite && favoritePending == o.favoritePending && from == o.from && albumPath == o.albumPath && artistPath == o.artistPath && quality == o.quality && badge == o.badge && artwork === o.artwork
            && abs(position(at: Date()) - o.position(at: Date())) < 1.5
    }

    /// Miniature de vidéo (16:9) plutôt que pochette carrée.
    var isWide: Bool { artwork.map { $0.size.width > $0.size.height * 1.3 } ?? false }

    func position(at date: Date) -> TimeInterval {
        let p = isPlaying ? position + date.timeIntervalSince(updatedAt) : position
        return min(max(p, 0), duration)
    }
}

/// L'îlot d'un écran : chaque écran a sa forme et s'ouvre de son côté.
final class IslandScreen: ObservableObject {
    @Published var expanded = false
    @Published var hovering = false
    /// Écran sans encoche : une pilule détachée du bord, comme sur iPhone.
    @Published var pill = false
    /// Taille de l'encoche, vraie ou dessinée.
    @Published var notch = CGSize(width: 185, height: 32)

    /// Espace entre le haut de l'écran et la pilule.
    var margin: CGFloat { pill ? Theme.pillMargin : 0 }

    /// Encoche corrigée par le réglage fin.
    var adjustedNotch: CGSize {
        pill ? Theme.pill : CGSize(width: notch.width + Settings.shared.notchWidth,
                                   height: notch.height + Settings.shared.notchHeight)
    }

    /// Ouvert : les coins évasés du haut, et la marge à gauche et à droite.
    var flare: CGFloat { pill ? 0 : Theme.expandedCorners.top }
    var sidePad: CGFloat { flare + (pill ? 20 : 16) }

    /// Au milieu d'une alerte : la caméra, ou presque rien sur une pilule.
    var noticeGap: CGFloat { pill ? 16 : adjustedNotch.width }

    /// Ce qu'il faut laisser vide en haut de la vue dépliée.
    var topInset: CGFloat { pill ? Theme.pillExpandedTop : adjustedNotch.height }

    /// Place de la ligne « Lecture depuis… », quand il y en a une.
    func fromHeight(_ model: IslandModel) -> CGFloat { model.track?.from == nil ? 0 : Theme.fromHeight }

    /// Taille de l'îlot dans son état actuel (coins compris).
    func size(_ model: IslandModel) -> CGSize {
        if expanded {
            // Même taille sur toutes les pages : les points ne bougent pas.
            return CGSize(width: Theme.expandedWidth,
                          height: topInset + fromHeight(model) + Theme.expandedExtraHeight + (model.track?.from == nil ? 0 : 2)
                              + (model.hasPages ? Theme.dotsHeight : 0) + model.queueHeight)
        }
        // Sans musique, pas d'« ailes » : la pochette et les barres se rangent.
        let wing = model.showsWings ? Theme.wing : 0
        let flare = pill ? 0 : Theme.collapsedCorners.top
        var size = CGSize(width: adjustedNotch.width + 2 * (wing + flare), height: adjustedNotch.height)
        if model.notice != nil {
            size.width = noticeGap + 2 * (Theme.noticeWing + flare)
        } else if model.peeking && model.showsWings {
            size.width += 40
            size.height += 26
        }
        if hovering {
            size.width += Theme.hoverGrow.width
            size.height += Theme.hoverGrow.height
        }
        return size
    }
}

/// Ce qui est commun à tous les écrans : la musique.
final class IslandModel: ObservableObject {
    @Published var track: NowPlaying? { didSet { trackChanged(from: oldValue) } }
    /// En pause depuis plus longtemps que le délai réglé.
    @Published private(set) var idle = false
    /// Aperçu du titre au changement de morceau.
    @Published private(set) var peeking = false
    /// L'app qui joue est au premier plan.
    @Published var sourceIsFront = false
    private var idleWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?

    private func trackChanged(from old: NowPlaying?) {
        let settings = Settings.shared
        if old?.isPlaying != track?.isPlaying {
            idleWork?.cancel()
            idle = false
            if track?.isPlaying == false {
                let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.idle = true } }
                idleWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + settings.idleDuration, execute: work)
            }
        }
        if let old, let track, old.title != track.title, settings.quickPeek, settings.nowPlaying {
            peekWork?.cancel()
            DispatchQueue.main.async { withAnimation(Theme.open) { self.peeking = true } }
            let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.peeking = false } }
            peekWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + settings.peekDuration, execute: work)
        }
    }

    /// La pochette et les barres dépassent-elles de l'encoche ?
    var showsWings: Bool {
        let settings = Settings.shared
        guard settings.nowPlaying, let track else { return false }
        if settings.hideWhenSourceActive && sourceIsFront { return false }
        return track.isPlaying || settings.idleActivity == "playing" || !idle
    }

    @Published private(set) var notice: Notice?
    /// Évènements du jour, relus à chaque ouverture de l'îlot.
    @Published var events: [DayEvent] = []
    var demoCalendar = false
    /// L'îlot ouvert a des pages côte à côte : 0 la musique, 1 l'agenda.
    @Published private(set) var page = 0
    var hasPages: Bool { demoCalendar || (Settings.shared.calendar && Agenda.allowed) }
    /// Décalage en direct pendant qu'on fait glisser les pages (0 au repos). Au bord, ça résiste.
    @Published private(set) var dragX: CGFloat = 0
    func drag(_ x: CGFloat) {
        guard hasPages else { return }
        let edge = (page == 0 && x > 0) || (page == 1 && x < 0)
        dragX = edge ? x * 0.25 : x
    }
    /// On lâche : la page voisine si on est allé assez loin, sinon retour. L'îlot s'aimante.
    func endDrag() {
        let x = dragX
        let target = x < -Theme.expandedWidth * 0.15 ? page + 1 : x > Theme.expandedWidth * 0.15 ? page - 1 : page
        withAnimation(Theme.open) {
            dragX = 0
            let newPage = hasPages ? min(max(target, 0), 1) : 0
            if newPage != page { queueOpen = false }
            page = newPage
        }
    }

    func show(page value: Int) {
        let value = hasPages ? min(max(value, 0), 1) : 0
        if value != page { withAnimation(Theme.open) { queueOpen = false; page = value } }
    }
    private var noticeWork: DispatchWorkItem?

    func show(_ value: Notice, for seconds: Double, sound: Bool) {
        noticeWork?.cancel()
        if sound && notice?.title != value.title { NSSound(named: "Tink")?.play() }
        withAnimation(Theme.open) { notice = value }
        let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.notice = nil } }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Les autres sources en pause, à reprendre d'un clic (voir Sources.swift).
    @Published var others: [OtherSource] = []

    private var battery: BatteryWatch?
    private(set) var audio: AudioWatch?
    private(set) var hudKeys: HudKeys?
    private(set) var agenda: Agenda?

    func showBrightness(_ shown: Double) {
        let s = Settings.shared
        let tint: Color = s.brightnessStyle == "accent" ? Look.accent : .white
        show(Notice(symbol: shown < 0.5 ? "sun.min.fill" : "sun.max.fill", title: s.brightnessHideLabel ? "" : "Écran",
                    detail: s.brightnessPercent ? "\(Int((shown * 100).rounded())) %" : "", level: shown,
                    tint: tint, glow: s.brightnessStyle == "glow", speed: s.brightnessSpeed),
             for: s.brightnessDuration, sound: false)
    }

    func startWatching() {
        battery = BatteryWatch(model: self)
        audio = AudioWatch(model: self)
        agenda = Agenda(model: self)
        hudKeys = HudKeys(model: self)
    }

    private var openIslands = 0
    func islandOpened(_ open: Bool) {
        if !open { queueOpen = false; searchReset() }
        if open && !demoCalendar { events = agenda?.today() ?? [] }
        openIslands = max(0, openIslands + (open ? 1 : -1))
        if openIslands == 0 { show(page: 0) }           // on rouvre toujours sur la musique
        players.watch(openIslands > 0)
        if open { players.refreshOthers() }
    }
    // MARK: - « À suivre » sous l'îlot (souris en bas de l'îlot ouvert)

    @Published private(set) var queue: [NowQueue.Item] = []
    @Published private(set) var queueOpen = false
    private(set) var queueCanPlay = false, queueCanMove = false
    private var queueLoading = false

    /// Hauteur ajoutée à l'îlot ouvert par la liste (0 fermée) : titre, barre de recherche, lignes.
    var queueHeight: CGFloat {
        guard queueOpen, page == 0 else { return 0 }
        let rows = searching ? max(3, min(searchHits.count, 5)) : max(1, min(queue.count, 5))
        return Tokens.sectionHeight + UpNextPanel.field + Tokens.fieldGap + CGFloat(rows) * UpNextPanel.row + 10
    }

    // MARK: - Recherche (comme sur le téléphone : on tape, on ajoute en premier ou en dernier)

    @Published var searchText = "" { didSet { if searchText != oldValue { searchChanged() } } }
    @Published private(set) var searchHits: [Search.Hit] = []
    @Published private(set) var searchAdded: Set<String> = []
    /// La barre de recherche a le clavier : l'îlot reste ouvert tant qu'on tape.
    @Published var searchActive = false
    private var searchWork: DispatchWorkItem?

    var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    private func searchChanged() {
        searchWork?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { withAnimation(Theme.open) { searchHits = [] }; return }
        let work = DispatchWorkItem { [weak self] in
            Search.run(query) { hits in
                DispatchQueue.main.async {
                    guard let self, self.searchText.trimmingCharacters(in: .whitespaces) == query else { return }
                    withAnimation(Theme.open) { self.searchHits = hits }
                }
            }
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func searchReset() {
        searchWork?.cancel()
        searchText = ""
        searchHits = []
        searchAdded = []
    }

    /// Ajoute un résultat à la file : juste après le titre en cours, ou (`last`) après ceux ajoutés à la main.
    func searchAdd(_ hit: Search.Hit, last: Bool) {
        let insert = { [weak self] (id: String) in
            let before = Set(self?.queue.map(\.key) ?? []) .union(self?.queueCurrentKey.map { [$0] } ?? [])
            NowQueue.run("add", item: id, after: last ? "1" : "0") { state in
                DispatchQueue.main.async {
                    guard let self else { return }
                    state.items.filter { !before.contains($0.key) }.forEach { self.mark($0.key) }
                    self.searchAdded.insert(hit.key)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.loadQueue() }
                }
            }
        }
        if !hit.storeID.isEmpty { return insert(hit.storeID) }
        Search.storeID(of: hit) { id in if let id { insert(id) } }
    }

    /// La file existe seulement pour Music (seule app dont on lit la suite).
    var canShowQueue: Bool { designMode || (track?.bundleID == "com.apple.Music" && players.elected == "com.apple.Music") }

    /// « --snapshot » : l'îlot est dessiné avec de fausses données, sans lecteur ni réseau (voir Snapshot.swift).
    var designMode = false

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
    }

    func loadQueue() {
        guard !queueLoading else { return }
        queueLoading = true
        NowQueue.run("list") { [weak self] state in
            guard let self else { return }
            queueLoading = false
            queueCanPlay = state.canPlay
            queueCanMove = state.canMove
            // Le premier est le titre en cours.
            queueCurrentKey = state.items.first?.key
            let next = Array(state.items.dropFirst())
            // Un titre joué ou retiré perd sa pastille (mais une liste vide, pas encore lue, ne doit rien effacer).
            if !next.isEmpty { queueMarked.formIntersection(next.map(\.key)) }
            if next.map(\.key) != self.queue.map(\.key) { withAnimation(Theme.open) { self.queue = next } }
        }
    }

    func queuePlay(_ item: NowQueue.Item) {
        NowQueue.run("play", item: item.key) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.loadQueue() }
        }
    }

    // Titres que nous avons déplacés ici : une pastille les signale (comme sur le téléphone).
    // Gardées d'un lancement à l'autre : la pastille ne disparaît pas quand on relance l'app.
    @Published private(set) var queueMarked: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "queueMarked") ?? []) {
        didSet { UserDefaults.standard.set(Array(queueMarked), forKey: "queueMarked") }
    }
    /// Un titre ajouté ou déplacé depuis le téléphone : même pastille que s'il l'avait été ici.
    func mark(_ key: String) { queueMarked.insert(key) }
    func isMarked(_ item: NowQueue.Item) -> Bool { item.manual || queueMarked.contains(item.key) }

    /// Place `item` à l'indice `to` de la liste affichée (0 : juste après le titre en cours).
    func queueMove(_ item: NowQueue.Item, to: Int) {
        guard let from = queue.firstIndex(where: { $0.key == item.key }), let current = queueCurrentKey else { return }
        var list = queue
        list.remove(at: from)
        let to = min(max(to, 0), list.count)
        // Déjà à cette place : on l'épingle quand même (pastille + ordre envoyé à Music), pour qu'elle y reste.
        let after = to == 0 ? current : list[to - 1].key
        list.insert(item, at: to)
        if to != from { withAnimation(Theme.open) { queue = list } }
        queueMarked.insert(item.key)
        NowQueue.run("move", item: item.key, after: after) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.loadQueue() }
        }
    }

    /// « En premier » : juste après le titre en cours.
    func queueMoveFirst(_ item: NowQueue.Item) { queueMove(item, to: 0) }

    /// « En dernier » : après les titres déjà remontés à la main (avant le reste de la file).
    func queueMoveLast(_ item: NowQueue.Item) {
        let others = queue.filter { $0.key != item.key }
        let block = others.prefix { isMarked($0) }.count
        // Déjà au bout du bloc : rien à faire.
        queueMove(item, to: block)
    }

    // Geste en cours sur la liste : glisser une ligne (poignée) ou la balayer vers la droite.
    @Published private(set) var queueDrag: (key: String, from: Int, dy: CGFloat)?
    @Published private(set) var queueSwipe: (key: String, x: CGFloat)?
    @Published private(set) var queueRevealed: String?
    /// Où la liste « À suivre » a défilé (pour les dégradés des bords).
    @Published var queueScroll: CGFloat = 0
    /// Un tour de plus = « revenir en haut » demandé.
    @Published var queueScrollTop = 0
    static let swipeWidth: CGFloat = Tokens.swipe

    func queueDragChanged(_ item: NowQueue.Item, dy: CGFloat) {
        guard let from = queue.firstIndex(where: { $0.key == item.key }) else { return }
        queueDrag = (item.key, from, dy)
    }

    /// Où la ligne tirée tomberait.
    var queueTarget: Int? {
        guard let drag = queueDrag else { return nil }
        let rows = min(queue.count, UpNextPanel.maxRows)
        return min(max(drag.from + Int((drag.dy / UpNextPanel.row).rounded()), 0), max(rows - 1, 0))
    }

    func queueDragEnded() {
        guard let drag = queueDrag, let to = queueTarget, let item = queue.first(where: { $0.key == drag.key }) else { return }
        queueDrag = nil
        if to != drag.from { queueMove(item, to: to) }
    }

    func queueSwipeChanged(_ item: NowQueue.Item, x: CGFloat) {
        queueSwipe = (item.key, min(max(x, 0), Self.swipeWidth + 16))
    }

    func queueSwipeEnded() {
        guard let swipe = queueSwipe else { return }
        withAnimation(Theme.open) {
            queueRevealed = swipe.x > Self.swipeWidth * 0.4 ? swipe.key : nil
            queueSwipe = nil
        }
    }

    func queueCloseReveal() { withAnimation(Theme.close) { queueRevealed = nil } }

    /// La clé du titre en cours (premier de la liste de Music) : on la garde à chaque lecture de la file.
    private(set) var queueCurrentKey: String?

    /// Vrai pendant qu'on fait glisser la barre de progression.
    var scrubbing = false
    lazy var players = MediaPlayers(model: self)
    // MARK: - Commandes

    /// Change l'affichage tout de suite, puis envoie la commande : par script à
    /// Music / Spotify, sinon par le système (`code` : voir SystemSource).
    private func command(_ script: String, code: Int? = nil, _ change: (inout NowPlaying) -> Void = { _ in }) {
        guard var t = track else { return }
        if t.detached { return }
        t.position = t.position(at: Date())
        t.updatedAt = Date()
        change(&t)
        track = t
        if let player = t.player { players.send(script, to: player) }
        else if let code { send(code, for: t) }
    }

    private func send(_ code: Int, for track: NowPlaying, at position: Double = 0) {
        // macOS remet tout ordre à la source mise en avant : on ne vise qu'elle.
        if track.detached {
            return
        } else if code == 24 {
            players.system.seek(to: position)
        } else {
            players.system.send(code)
        }
    }

    /// Favori demandé, le temps que l'app le confirme.
    private(set) var expectedFavorite: (app: String, title: String, on: Bool, until: Date)?

    /// Lecture ou pause demandée : un avis contraire encore en route est ignoré un instant.
    private(set) var expected: (app: String, playing: Bool, until: Date)?

    private var afterFade: DispatchWorkItem?

    /// Lecture ou pause, en fondu (le Mac, le clavier à 0 % et le téléphone passent ici).
    func togglePlay(fadeOut: Double = 0.3) {
        guard let t = track else { return }
        // Source dont on ne connaît que le son : rien à fondre.
        guard !t.detached else {
            return command("playpause", code: 2) {
                $0.isPlaying.toggle()
                expected = ($0.bundleID, $0.isPlaying, Date().addingTimeInterval(1.5))
            }
        }
        let bundle = t.bundleID, audio = AppVolume.shared, play = !t.isPlaying
        afterFade?.cancel()
        audio.holding.remove(bundle)
        expected = (bundle, play, Date().addingTimeInterval(1.5))
        if play {
            audio.fadeIn(bundle, over: 0.45)
            command("play", code: 0) { $0.isPlaying = true }
            return
        }
        var shown = t
        shown.position = t.position(at: Date())
        shown.updatedAt = Date()
        shown.isPlaying = false
        track = shown                       // le bouton change tout de suite
        audio.holding.insert(bundle)
        audio.fade(bundle, to: 0, over: fadeOut) { [weak self] in
            guard let self else { return }
            if let player = t.player { players.send("pause", to: player) } else { send(1, for: t) }
            // La pause est partie : on rend le son, pour la prochaine lecture.
            let work = DispatchWorkItem {
                audio.holding.remove(bundle)
                audio.mute(bundle, false)
            }
            afterFade = work
            // Pas avant que l'app se soit vraiment tue : certaines mettent du temps à obéir.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                audio.when({ !audio.hears(bundle) }) { if !work.isCancelled { work.perform() } }
            }
        }
    }
    /// Suivant ou précédent : si c'était en pause, la lecture démarre (plus besoin d'un second clic).
    func next() {
        let wasPaused = track?.isPlaying == false
        command("next track", code: 4)
        if wasPaused { resumeSoon() }
    }

    func previous() {
        let wasPaused = track?.isPlaying == false
        command(track?.player == .music ? "back track" : "previous track", code: 5)
        if wasPaused { resumeSoon() }
    }

    private func resumeSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            if self?.track?.isPlaying == false { self?.togglePlay() }
        }
    }

    // Shuffle, répétition et favori : seulement Music et Spotify.

    func toggleShuffle() {
        guard let t = track, let on = t.shuffle else { return }
        command("set shuffle enabled to \(!on)") { $0.shuffle = !on }
    }

    func cycleRepeat() {
        guard let t = track, let mode = t.repeatMode else { return }
        let next: NowPlaying.Repeat = mode == .off ? .all : mode == .all ? .one : .off
        command("set song repeat to \(next.rawValue)") { $0.repeatMode = next }
    }

    func toggleFavorite() {
        guard let t = track, let on = t.favorite else { return }
        // Music et Deezer redonnent l'ancienne valeur pendant 2-3 s : on ne la croit pas.
        expectedFavorite = (t.bundleID, t.title, !on, Date().addingTimeInterval(5))
        command("set favorited of current track to \(!on)") { $0.favorite = !on }
    }

    /// Pendant le glissement : affichage seul.
    func scrub(to time: TimeInterval) {
        scrubbing = true
        track?.position = min(max(time, 0), track?.duration ?? 0)
        track?.updatedAt = Date()
    }

    /// Au relâchement : on envoie la position.
    func endScrub() {
        scrubbing = false
        guard let t = track else { return }
        if let player = t.player { players.send("set player position to \(Int(t.position))", to: player) }
        else { send(24, for: t, at: t.position) }
    }
}
