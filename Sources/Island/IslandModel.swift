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
    /// La pochette du nouveau titre n'est pas arrivée : `artwork` est encore celle de ce titre-là, et la bascule attend.
    var coverOf: String?
    /// Ce qui déclenche la bascule de la pochette.
    var coverKey: String { bundleID + "|" + (coverOf ?? title) }
    /// Plus rien ne joue : c'est le dernier morceau, gardé (voir LastPlayed).
    var remembered = false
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
    var sourceRate: Double?     // fréquence du fichier en cours (Hz), si l'app la donne
    var badge: String?          // « lossless » ou « hires »
    var artwork: NSImage?
    var tint: NSColor?

    /// Rien de visible n'a changé : inutile de redessiner.
    func looksLike(_ o: NowPlaying) -> Bool {
        remembered == o.remembered && coverOf == o.coverOf && title == o.title && artist == o.artist && sourceName == o.sourceName && isPlaying == o.isPlaying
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

    /// Décalage horizontal de l'îlot ouvert quand l'agenda s'ajoute à droite : le bord gauche ne bouge pas, tout pousse vers la droite.
    func shift(_ model: IslandModel) -> CGFloat {
        guard expanded else { return 0 }
        return model.calendarOpen ? Theme.calendarWidth / 2 : model.notifsSide ? -Theme.notifWidth / 2 : 0
    }

    /// Taille de l'îlot dans son état actuel (coins compris).
    func size(_ model: IslandModel) -> CGSize {
        if expanded {
            // Même taille sur toutes les pages : les points ne bougent pas.
            // Les notifications ne changent pas la hauteur : l'îlot ne s'ouvre que sur le côté, la liste défile.
            let height = topInset + fromHeight(model) + Theme.expandedExtraHeight + (model.track?.from == nil ? 0 : 2)
                + model.queueHeight
            return CGSize(width: Theme.expandedWidth + (model.calendarOpen ? Theme.calendarWidth : model.notifsSide ? Theme.notifWidth : 0),
                          height: height)
        }
        // Sans musique, pas d'« ailes » : la pochette et les barres se rangent.
        let wing = model.showsWings ? Theme.wing : 0
        let flare = pill ? 0 : Theme.collapsedCorners.top
        var size = CGSize(width: adjustedNotch.width + 2 * (wing + flare), height: adjustedNotch.height)
        if let banner = model.banner {
            return CGSize(width: Theme.expandedWidth, height: adjustedNotch.height + banner.height)
        }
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
    /// Le modèle de l'app (pour la fenêtre des réglages, qui montre le morceau en cours).
    static let current = IslandModel()

    @Published var track: NowPlaying? { didSet { trackChanged(from: oldValue) } }
    /// En pause depuis plus longtemps que le délai réglé.
    @Published var idle = false
    /// Aperçu du titre au changement de morceau.
    @Published var peeking = false
    /// L'app qui joue est au premier plan.
    @Published var sourceIsFront = false
    var idleWork: DispatchWorkItem?
    var peekWork: DispatchWorkItem?

    func trackChanged(from old: NowPlaying?) {
        let settings = Settings.shared
        if !Parts.on, phoneTrack == nil { noteHeard(track) }
        // Un autre titre : la liste ouverte se relit quand l'app a préparé la suite.
        if let old, let track, old.title != track.title, queueOpen {
            for delay in [0.8, 2.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.loadQueue() } }
        }
        // Le shuffle change l'ordre de « À suivre » : on relit la liste (Music met un instant à la refaire).
        if let was = old?.shuffle, let now = track?.shuffle, was != now, old?.title == track?.title {
            for delay in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.loadQueue() } }
        }
        if track?.isPlaying == true, old?.isPlaying != true, phoneTrack != nil { phoneTrack = nil }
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
        guard settings.nowPlaying, let track = shownTrack else { return false }
        if showsPhone { return track.isPlaying }
        if settings.hideWhenSourceActive && sourceIsFront { return false }
        return track.isPlaying || settings.idleActivity == "playing" || !idle
    }

    @Published var notice: Notice?
    /// Une notification du Mac, montrée sous l'encoche (voir BannerWatch).
    @Published var banner: Banner?
    var bannerWork: DispatchWorkItem?
    /// Les derniers messages par conversation, pour les empiler.
    var bannerHistory: [String: (lines: [Banner.Line], at: Date)] = [:]
    /// Une notification du Mac vient d'arriver (la télécommande la passe aux téléphones).
    var onBanner: ((Banner) -> Void)?
    var banners: BannerWatch?
    /// Les notifications reçues, une ligne par conversation (voir Notifs.swift).
    @Published var notifs: [NotifEntry] = []
    var onNotifRemove: (([String]) -> Void)?
    var onNotifReply: ((String, String) -> Void)?
    /// Une réponse est en train d'être écrite : l'îlot ne se referme pas.
    var replying = false
    /// La conversation sur laquelle la page des notifications s'ouvre.
    var notifFocus: String?
    /// Évènements du jour, relus à chaque ouverture de l'îlot.
    @Published var events: [DayEvent] = []
    var demoCalendar = false
    /// L'îlot ouvert a des pages côte à côte : 0 la musique, 1 l'agenda.
    @Published var page = 0
    /// L'agenda est ouvert à droite du lecteur (la souris collée au bord droit) : l'îlot s'élargit vers la droite.
    var calendarOpen: Bool { hasPages && page == 1 }
    var hasPages: Bool { demoCalendar || (Settings.shared.calendar && Agenda.allowed) }
    /// Décalage en direct pendant qu'on fait glisser les pages (0 au repos). Au bord, ça résiste.
    @Published var dragX: CGFloat = 0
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
        let value = min(max(value, Settings.shared.notifications ? -2 : 0), hasPages ? 1 : 0)
        if value != page { withAnimation(Theme.open) { queueOpen = false; page = value } }
    }
    var noticeWork: DispatchWorkItem?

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
    /// Ce que joue un téléphone branché (envoyé par lui) ; `nil` s'il ne joue rien.
    struct PhoneNow: Equatable { var phone: String; var title: String; var artist: String; var position: Double }
    @Published var phoneNow: PhoneNow?
    /// Le morceau du téléphone, pochette comprise. Il reste là en pause, jusqu'à ce que le Mac rejoue.
    @Published var phoneTrack: NowPlaying? {
        didSet {
            if oldValue?.isPlaying != nil, phoneTrack == nil, track?.isPlaying != true { phoneLostAt = Date() }
            if !Parts.on, let phoneTrack { noteHeard(phoneTrack) }
            // On change d'appareil : la liste n'est plus la même. Même appareil, autre titre : elle se relit.
            if (oldValue == nil) != (phoneTrack == nil) {
                queue = []
                queueCurrentKey = nil
                searchReset()
                OneAtATime.log(phoneTrack.map { "lecteur du téléphone : « \($0.title) »" } ?? "lecteur du Mac")
                if phoneTrack != nil { DispatchQueue.main.async { self.loadQueue() } }     // la liste est prête avant qu'on l'ouvre
                if queueOpen { DispatchQueue.main.async { self.loadQueue() } }
            } else if queueOpen, oldValue?.title != phoneTrack?.title {
                for delay in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.loadQueue() } }
            }
        }
    }
    /// Posé par le serveur : une demande à la liste « À suivre » du téléphone.
    var phoneQueue: ((String, [String: Any]) -> Void)?
    /// Ce que l'îlot montre : toujours l'appareil qui joue.
    var shownTrack: NowPlaying? { track?.isPlaying != true ? phoneTrack ?? track : track }
    var showsPhone: Bool { track?.isPlaying != true && phoneTrack != nil }
    /// Posé par le serveur : un bouton du lecteur, pour le téléphone.
    var phoneCommand: ((String, Double) -> Void)?
    var phoneLostAt: Date?

    /// Les boutons du lecteur visent l'appareil montré.
    func playerToggle() {
        guard showsPhone else {
            // Le lecteur du téléphone vient de disparaître sous la souris (un message vocal mis en pause) :
            // ce clic lui était destiné, il ne doit pas lancer la musique du Mac.
            if track?.isPlaying != true, let lost = phoneLostAt, Date().timeIntervalSince(lost) < 4 { return }
            return togglePlay()
        }
        if let t = phoneTrack { phoneTrack?.position = t.position(at: Date()); phoneTrack?.updatedAt = Date(); phoneTrack?.isPlaying.toggle() }
        phoneCommand?("toggle", 0)
    }
    func playerNext() { if showsPhone { phoneCommand?("next", 0) } else { next() } }
    func playerPrevious() { if showsPhone { phoneCommand?("previous", 0) } else { previous() } }
    func playerScrub(to time: TimeInterval) {
        guard showsPhone else { return scrub(to: time) }
        phoneTrack?.position = min(max(time, 0), phoneTrack?.duration ?? 0)
        phoneTrack?.updatedAt = Date()
    }
    func playerEndScrub() {
        guard showsPhone, let t = phoneTrack else { return endScrub() }
        phoneCommand?("seek", t.position)
    }

    /// Posés par le serveur : faire venir ici ce que joue le téléphone, ou envoyer au téléphone ce que joue le Mac.
    var takeFromPhone: ((String) -> Void)?       // le nom du téléphone
    var sendToPhone: ((Phone) -> Void)?
    /// Le menu « sur quel appareil » du lecteur est ouvert.
    @Published var devicesOpen = false

    /// Où sort le son du Mac (« Quantum 2626 », « AirPods »…), relu toutes les 5 s : on change de sortie sans prévenir.
    @Published var outputName = ""
    /// Le format réel de la sortie (« 24 bits · 44,1 kHz ») : montré quand Music ne dit pas la qualité du titre.
    @Published var outputFormat = ""
    /// Fréquence de la sortie (Hz), relue avec le nom : pas de lecture Core Audio à chaque relevé du lecteur.
    var outputRate: Double = 0
    private var outputTimer: Timer?
    func watchOutput() {
        guard outputTimer == nil else { return }
        func read() {
            let report = AudioReport.read()
            let name = report.device
            if name != "—", name != outputName { outputName = name }
            let format = report.sampleRate > 0 ? [report.bits > 0 ? "\(report.bits) bits" : nil, AudioReport.khz(report.sampleRate)].compactMap { $0 }.joined(separator: " · ") : ""
            outputRate = report.sampleRate
            if format != outputFormat { outputFormat = format }
        }
        read()
        outputTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in read() }
    }

    var battery: BatteryWatch?
    var audio: AudioWatch?
    var hudKeys: HudKeys?
    var agenda: Agenda?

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
        watchOutput()
        agenda = Agenda(model: self)
        hudKeys = HudKeys(model: self)
        banners = BannerWatch(model: self)
    }

    var openIslands = 0
    /// L'écran dont l'îlot est ouvert (ou l'a été en dernier). La file, la page et le clavier sont communs : lui seul y touche.
    weak var openScreen: IslandScreen?
    func owns(_ screen: IslandScreen) -> Bool { openScreen == nil || openScreen === screen }
    /// Ouvre l'îlot d'un écran. Un seul à la fois : celui d'un autre écran se referme d'abord.
    func expand(_ screen: IslandScreen) {
        guard !screen.expanded else { return }
        if let other = openScreen, other !== screen, other.expanded {
            islandOpened(false)
            withAnimation(Theme.close) { other.expanded = false }
        }
        openScreen = screen
        islandOpened(true)
        withAnimation(Theme.open) { screen.expanded = true }
    }
    func islandOpened(_ open: Bool) {
        // Une recherche en cours nous attend : on la retrouve en revenant, pendant dix minutes.
        if !open { queueOpen = false; searchLeft = Date() }
        else if searching {
            if let left = searchLeft, Date().timeIntervalSince(left) > 600 { searchReset() }
            else {
                if searchFrom != searchService { searchChanged() }      // on a changé d'app entre-temps : on redemande
                DispatchQueue.main.async { [weak self] in self?.setQueue(open: true) }
            }
        }
        // On va sur une notification qui vient d'arriver : c'est elle qui s'ouvre, pas le lecteur.
        if open, let shown = banner {
            notifFocus = shown.group                // sa ligne s'ouvre, avec de quoi répondre
            bannerWork?.cancel()
            banner = nil
            page = -2
        }
        if open && !demoCalendar { events = agenda?.today() ?? [] }
        openIslands = max(0, openIslands + (open ? 1 : -1))
        if openIslands == 0 { show(page: 0) }           // on rouvre toujours sur la musique
        players.watch(openIslands > 0)
        if open { players.refreshOthers() }
    }
    @Published var queue: [NowQueue.Item] = []
    @Published var queueOpen = false
    @Published var history: [NowQueue.Item] = Parts.on ? [] : IslandModel.savedHistory()
    /// Titres ajoutés à la file, montrés dès le geste en attendant que l'app de musique les ait.
    var queuePending: [QueuePending] = []
    var heardNow: (title: String, artist: String, source: String, since: Date)?
    var historyAsk: (query: String, item: NowQueue.Item, pick: HistoryPick)?
    var queueCanPlay = false, queueCanMove = false
    var queueLoading = false
    /// L'ordre qu'on vient de donner, tenu quelques secondes : l'app renvoie parfois encore l'ancien.
    var queueHold: (tracks: [String], until: Date)?
    /// Un mix ou un album est en train de se lancer (quelques secondes) : la liste montre des lignes en attente.
    @Published var queueLaunching = false
    var queueBeforeLaunch: [String] = []
    /// Deezer ne prévient pas quand sa file change : tant que la liste est ouverte, on la relit toutes les 1,5 s.
    var queuePoll: Timer?
    /// Le titre qu'on vient de placer : il passe au-dessus des autres pendant qu'il glisse.
    @Published var queueJustMoved: String?
    var queueGlideTimer: Timer?
    /// Largeur des boutons que découvre la ligne balayée (deux dans la file, quatre sur un résultat Deezer).
    var queueSwipeLimit: CGFloat = IslandModel.swipeWidth
    var searchLeft: Date?
    /// Qui a répondu à la recherche affichée. Les numéros d'Apple Music ne veulent rien dire chez Deezer, et inversement.
    var searchFrom = ""
    var searchService: String { showsPhone ? phoneTrack?.bundleID ?? "phone" : searchPiloted ? "deezer" : "music" }
    @Published var searchText = "" { didSet { if searchText != oldValue { searchChanged(); searchTyped() } } }
    /// La recherche est la même sur le Mac et sur le téléphone : on prévient quand elle change ici.
    var onSearchText: ((String) -> Void)?
    private var searchTell: DispatchWorkItem?
    private var searchFromPhone = false
    private func searchTyped() {
        searchTell?.cancel()
        guard !searchFromPhone, !Parts.on else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            onSearchText?(searchText.trimmingCharacters(in: .whitespaces))
        }
        searchTell = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    func searchArrived(_ text: String) {
        searchLeft = Date()
        guard text != searchText.trimmingCharacters(in: .whitespaces) else { return }
        searchFromPhone = true
        searchText = text
        searchFromPhone = false
    }
    /// Le dernier volume annoncé par le téléphone qui joue.
    var phoneVolume: (value: Double, at: Date)?
    /// Les touches de volume du Mac règlent le téléphone quand c'est lui qu'on écoute (ou qu'on vient de l'y mettre à zéro).
    var volumeOnPhone: Bool {
        guard showsPhone, let t = phoneTrack else { return false }
        if t.isPlaying { return true }
        guard let last = phoneVolume else { return false }
        return last.value < 0.015 && Date().timeIntervalSince(last.at) < 60
    }
    @Published var searchHits: [Search.Hit] = []
    @Published var searchAdded: Set<String> = []
    /// On attend les résultats : la liste montre des lignes fantômes.
    @Published var searchLoading = false
    /// La barre de recherche a le clavier : l'îlot reste ouvert tant qu'on tape.
    @Published var searchActive = false
    var searchWork: DispatchWorkItem?
    var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }
    /// La file existe seulement pour Music (seule app dont on lit la suite).
    /// Deezer a sa propre file, lue et rangée par son pilote : même liste, même recherche, mêmes gestes que Music.
    var piloted: Bool { track?.bundleID == DeezerPilot.bundle && players.deezer.connected }
    /// Une recherche Deezer en cours reste chez Deezer, même si une vidéo prend le lecteur entre-temps.
    var searchPiloted: Bool {
        piloted || !showsPhone && searching && searchFrom == "deezer" && players.deezer.connected && track?.bundleID != "com.apple.Music"
    }
    var canShowQueue: Bool { designMode || (showsPhone ? ["phone:deezer.android.app", "phone:com.apple.android.music"].contains(phoneTrack?.bundleID) : searchPiloted) || !showsPhone && (track?.bundleID == "com.apple.Music" && players.elected == "com.apple.Music") }
    /// « --snapshot » : l'îlot est dessiné avec de fausses données, sans lecteur ni réseau (voir Snapshot.swift).
    var designMode = false
    @Published var queueMarked: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "queueMarked") ?? []) {
        didSet { UserDefaults.standard.set(Array(queueMarked), forKey: "queueMarked") }
    }
    @Published var queueDrag: (key: String, from: Int, dy: CGFloat)?
    @Published var queueSwipe: (key: String, x: CGFloat)?
    @Published var queueRevealed: String?
    /// Où la liste « À suivre » a défilé (pour les dégradés des bords).
    @Published var queueScroll: CGFloat = 0
    /// Un tour de plus = « revenir en haut » demandé.
    @Published var queueScrollTop = 0
    /// La clé du titre en cours (premier de la liste de Music) : on la garde à chaque lecture de la file.
    var queueCurrentKey: String?
    /// Vrai pendant qu'on fait glisser la barre de progression.
    var scrubbing = false

    /// Ce que l'îlot montre (voir Modes.swift) et les téléphones branchés (mis à jour par RemoteServer).
    @Published var mode: IslandMode = .player
    @Published var phones: [Phone] = []
    /// Fichiers : un glisser est au-dessus de la pilule ; ce que la pilule en dit ; qui les envoie (RemoteServer).
    @Published var dropActive = false
    @Published var fileNote: String?
    @Published var transfer: Transfer?
    /// La carte « fichiers » est à l'écran : le reste de la pilule se tait (pas de page, de liste ni de défilement dessous).
    var filesShown: Bool { dropActive || transfer != nil || fileNote != nil }
    var onCancel: (() -> Void)?
    @Published var dropIndex: Int?            // quel téléphone est sous le fichier glissé (s'il y en a plusieurs)
    var onDrop: (([URL], Int?) -> Void)?
    lazy var players = MediaPlayers(model: self)
    // MARK: - Commandes

    /// Change l'affichage tout de suite, puis envoie la commande : par script à
    /// Music / Spotify, sinon par le système (`code` : voir SystemSource).
    func command(_ script: String, code: Int? = nil, _ change: (inout NowPlaying) -> Void = { _ in }) {
        guard var t = track, !t.remembered else { return }
        if t.detached && t.bundleID != DeezerPilot.bundle { return }
        t.position = t.position(at: Date())
        t.updatedAt = Date()
        change(&t)
        track = t
        if let player = t.player { players.send(script, to: player) }
        else if let code { send(code, for: t) }
    }

    func send(_ code: Int, for track: NowPlaying, at position: Double = 0) {
        // macOS remet tout ordre à la source mise en avant : on ne vise qu'elle.
        if track.detached {
            if track.bundleID == DeezerPilot.bundle && code == 2 && track.isPlaying == false { players.deezer.pause() }
        } else if code == 24 {
            players.system.seek(to: position)
        } else {
            players.system.send(code)
        }
    }

    /// Favori demandé, le temps que l'app le confirme.
    var expectedFavorite: (app: String, title: String, on: Bool, until: Date)?

    /// Lecture ou pause demandée : un avis contraire encore en route est ignoré un instant.
    var expected: (app: String, playing: Bool, until: Date)?

    var afterFade: DispatchWorkItem?

    /// Lecture ou pause, en fondu (le Mac, le clavier à 0 % et le téléphone passent ici).
    /// `byYou` : faux quand ça repart tout seul (fin de dictée), le volume n'est alors pas touché.
    func togglePlay(fadeOut: Double = 0.3, byYou: Bool = true) {
        guard let t = track else { return }
        if byYou, !t.isPlaying { makeAudible() }
        if t.remembered { return players.relaunch(t) }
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
    /// Tu lances la lecture avec le son à zéro (ou coupé) : ça jouerait sans que tu entendes rien. Il remonte à 10 %.
    func makeAudible() {
        guard !Parts.on, !designMode, let audio else { return }
        if let level = audio.level {
            if audio.isMuted { audio.set(muted: false) }
            if level < 0.015 { audio.set(level: 0.1) }
        } else if AppVolume.shared.master < 0.015 {
            AppVolume.shared.master = 0.1
        }
    }

    /// Suivant ou précédent : si c'était en pause, la lecture démarre (plus besoin d'un second clic).
    func next() {
        if let t = track, t.remembered { return players.relaunch(t) }
        let wasPaused = track?.isPlaying == false
        command("next track", code: 4)
        if wasPaused { resumeSoon() }
    }

    func previous() {
        if let t = track, t.remembered { return players.relaunch(t) }
        let wasPaused = track?.isPlaying == false
        command(track?.player == .music ? "back track" : "previous track", code: 5)
        if wasPaused { resumeSoon() }
    }

    func resumeSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            if self?.track?.isPlaying == false { self?.togglePlay() }
        }
    }

    // Shuffle, répétition et favori : seulement Music et Spotify.

    func toggleShuffle() {
        guard let t = track, let on = t.shuffle else { return }
        let word = t.player == .music ? "shuffle enabled" : "shuffling"
        command("set \(word) to \(!on)") { $0.shuffle = !on }
        if t.bundleID == DeezerPilot.bundle { players.deezer.press(.shuffle) }
    }

    func cycleRepeat() {
        guard let t = track, let mode = t.repeatMode else { return }
        if t.bundleID == DeezerPilot.bundle {
            players.deezer.press(.repeatMode)
            return
        }
        if t.player == .spotify {
            let on = mode == .off
            command("set repeating to \(on)") { $0.repeatMode = on ? .all : .off }
        } else {
            let next: NowPlaying.Repeat = mode == .off ? .all : mode == .all ? .one : .off
            command("set song repeat to \(next.rawValue)") { $0.repeatMode = next }
        }
    }

    func toggleFavorite() {
        guard let t = track, let on = t.favorite else { return }
        // Music et Deezer redonnent l'ancienne valeur pendant 2-3 s : on ne la croit pas.
        expectedFavorite = (t.bundleID, t.title, !on, Date().addingTimeInterval(5))
        if t.player == .spotify {
            track?.favorite = !on
            SpotifyLikes.set(!on)
            return
        }
        command("set favorited of current track to \(!on)") { $0.favorite = !on }
        if t.bundleID == DeezerPilot.bundle { players.deezer.press(.favorite) }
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
        guard let t = track, !t.remembered else { return }
        if let player = t.player { players.send("set player position to \(Int(t.position))", to: player) }
        else { send(24, for: t, at: t.position) }
    }
}
