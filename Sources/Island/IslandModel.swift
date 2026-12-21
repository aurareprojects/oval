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
    var platform: String?       // le site qui joue dans un navigateur (« youtube ») : son logo remplace celui du navigateur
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
    var output: String?         // d'où sort le son, quand c'est le téléphone qui joue (son haut-parleur ou ses écouteurs)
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

    /// La pochette agrandie : carrée, ou en 16:9 pour une miniature de vidéo ; la même largeur utile que le lecteur.
    func bigCover(_ model: IslandModel) -> CGSize {
        let width = Theme.expandedWidth - 2 * sidePad
        let wide = model.shownTrack?.isWide ?? false
        return wide ? CGSize(width: width, height: (width * 9 / 16).rounded()) : CGSize(width: Theme.bigCoverSide, height: Theme.bigCoverSide)
    }

    /// L'îlot ouvert garde sa place et sa largeur : les pages (notifications, lecteur, agenda) glissent dedans.
    func shift(_ model: IslandModel) -> CGFloat { 0 }

    /// Taille de l'îlot dans son état actuel (coins compris).
    func size(_ model: IslandModel) -> CGSize {
        if expanded {
            // Même taille sur toutes les pages : les points ne bougent pas.
            // Les notifications ne changent pas la hauteur : l'îlot ne s'ouvre que sur le côté, la liste défile.
            let height = topInset + fromHeight(model) + Theme.expandedExtraHeight + (model.track?.from == nil ? 0 : 2)
                + (model.queueHeight > 0 ? Theme.pagedExtraHeight - 10 : model.paging ? Theme.pagedExtraHeight : 0)     // les pilules ne sont plus là quand la liste est ouverte
                + model.queueHeight - (model.queueHeight > 0 ? Theme.queueTrim : 0)
                + (model.coverBig ? bigCover(model).height + Theme.bigCoverGap : 0)      // la pochette agrandie pousse tout vers le bas
            // La page des notifications montre 3 ou 4 lignes (Android : pareil), pas une et demie : l'îlot s'agrandit pour elle.
            let rows = CGFloat(min(model.notifs.count, 4))
            let tall = model.notifsOpen && rows > 0 ? topInset + 30 + 28 + rows * 72 : 0
            return CGSize(width: Theme.expandedWidth, height: max(height, tall))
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
    /// L'îlot ouvert est un bandeau de pages côte à côte, comme sur Android : -1 les notifications, 0 la musique, 1 l'agenda
    /// (-2 : les notifications à la place du lecteur, quand on va sur une qui vient d'arriver).
    @Published var page = 0
    /// L'agenda est ouvert à droite du lecteur (la souris collée au bord droit) : l'îlot s'élargit vers la droite.
    var calendarOpen: Bool { hasPages && page == 1 }
    var hasPages: Bool { demoCalendar || (Settings.shared.calendar && Agenda.allowed) }
    /// Décalage en direct pendant qu'on fait glisser les pages (0 au repos). Au bord, ça résiste.
    @Published var dragX: CGFloat = 0
    /// Les pages qu'il y a : les notifications à gauche (si elles sont activées), l'agenda à droite (s'il l'est).
    var pageRange: ClosedRange<Int> { (Settings.shared.notifications ? -1 : 0)...(hasPages ? 1 : 0) }
    /// Il y a au moins deux pages à feuilleter.
    var paging: Bool { page >= -1 && pageRange.count > 1 }
    func drag(_ x: CGFloat) {
        guard paging else { return }
        let r = pageRange
        let over = (page == r.lowerBound && x > 0) || (page == r.upperBound && x < 0)
        let w = Theme.expandedWidth
        // Au bout, on peut encore tirer : ça résiste (le quart du geste) et l'îlot s'étire.
        dragX = over ? x * 0.25 : max(-w, min(w, x))
    }
    /// On lâche : la page voisine si on est allé assez loin, sinon retour. L'îlot s'aimante, et rebondit s'il était tiré au bout.
    func endDrag() {
        let x = dragX
        let r = pageRange
        let target = x < -Theme.expandedWidth * 0.15 ? page + 1 : x > Theme.expandedWidth * 0.15 ? page - 1 : page
        let over = (page == r.lowerBound && x > 0) || (page == r.upperBound && x < 0)
        withAnimation(over ? Theme.bounce : Theme.open) {
            dragX = 0
            let newPage = paging ? min(max(target, r.lowerBound), r.upperBound) : page
            if newPage != page { queueOpen = false }
            page = newPage
        }
    }

    func show(page value: Int) {
        let value = min(max(value, Settings.shared.notifications ? -1 : 0), hasPages ? 1 : 0)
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
    /// Le nom de ce Mac (« MacBook Pro d'Andy »), montré à côté de la qualité.
    static let deviceName: String? = Host.current().localizedName
    /// Les apps de musique suivies de base (les autres sources sont expérimentales).
    static func isMusicApp(_ bundle: String) -> Bool {
        Player(rawValue: bundle) != nil || bundle.hasPrefix("phone:")
            || ["com.deezer.deezer-desktop", "com.tidal.desktop", "com.amazon.music", "com.soundcloud.soundcloud"].contains(bundle)
    }
    /// Un navigateur : son logo ne dit rien de ce qui joue (Instagram dans Dia…), on ne l'affiche pas.
    static func isBrowser(_ bundle: String) -> Bool {
        PagePause.browsers.contains(bundle) || ["org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.operasoftware.Opera"].contains(bundle)
    }
    /// Toucher la pochette l'agrandit au milieu du lecteur (titre et artiste dessous) ; la toucher encore la rend.
    @Published var bigCover = false
    /// Agrandie seulement sur le lecteur, et pas quand la liste « À suivre » prend la place (la fenêtre n'y tient pas).
    var coverBig: Bool { bigCover && shownTrack?.artwork != nil && shownTrack?.placeholder != true && page == 0 && queueHeight == 0 && !notifsOnly }      // un logo d'app n'est pas une pochette : pas de zoom
    @Published var earbuds: Earbuds?          // les écouteurs branchés à ce Mac (voir Earbuds.swift)
    @Published var earbudsOpen = false
    private var handoffWaiting = false

    /// On a demandé de passer la lecture d'un appareil à l'autre : la même lumière que pour un mix qui se prépare, jusqu'à ce que ça arrive.
    func handoffStarted() {
        handoffWaiting = true
        withAnimation(Theme.open) { queueLaunching = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.handoffDone() }
    }

    func handoffDone() {
        guard handoffWaiting else { return }
        handoffWaiting = false
        withAnimation(Theme.close) { queueLaunching = false }
    }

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
    var historyCache: (count: Int, last: String?, source: String, items: [NowQueue.Item])?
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
    /// La liste s'agrandit quand on remonte vers « Précédemment » (jamais à l'ouverture : seulement après être passé par « À suivre »).
    /// Vrai une fois la liste posée sur « À suivre » (jamais d'agrandissement à l'ouverture).
    var queueSettled = false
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

    /// Favori demandé, le temps que l'app le confirme.
    var expectedFavorite: (app: String, title: String, on: Bool, until: Date)?

    /// Lecture ou pause demandée : un avis contraire encore en route est ignoré un instant.
    var expected: (app: String, playing: Bool, until: Date)?

    var afterFade: DispatchWorkItem?
}
