import AppKit
import CoreAudio

// D'où vient le morceau : macOS désigne la source active (SystemSource).
// Si c'est Apple Music ou Spotify, on les interroge en plus par AppleScript
// (favori, shuffle, qualité, pochette). macOS demande une fois l'autorisation
// « Automatisation » pour chacun.

enum Player: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String { self == .music ? "Music" : "Spotify" }
    /// Message envoyé par l'app à chaque changement (morceau, pause…).
    var notification: String {
        self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged"
    }
    // Important : parler à une app fermée l'ouvrirait. On vérifie avant.
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

final class MediaPlayers {
    let model: IslandModel
    // Un seul script à la fois, hors du fil de l'interface.
    private let queue = DispatchQueue(label: "island.players")
    let likes = SpotifyLikes()                      // lu sur `queue` seulement
    private var timer: Timer?
    var artworkKey = ""
    var artwork: (image: NSImage, tint: NSColor)?

    // Une app qui pilote un autre appareil (Spotify Connect…) ne sort aucun son ici :
    // Island garde alors ce qui joue vraiment sur le Mac.
    let outputs = AudioOutputs()
    private let watched = SoundWatch()
    private var live: String?          // app sans annonce qui fait du son
    private var sources = LocalSources()
    private var recheck: Timer?
    private var generation = 0
    private var shownApp = ""                          // dernière app d'ici affichée
    private var artworks: [String: NSImage] = [:]      // « app|titre » → pochette déjà vue

    let system = SystemSource()
    let deezer = DeezerPilot()
    private(set) lazy var oneAtATime: OneAtATime = {
        let one = OneAtATime(outputs: outputs) { [deezer] in deezer.pause() }
        one.resume = { [weak self] in self?.play($0) }
        one.pauseFront = { [weak self] bundle in
            guard let self, isFront(bundle) else { return false }
            system.send(1)                       // 1 : pause (jamais une relance)
            return true
        }
        return one
    }()
    // Coupe-circuit : si un lecteur passe de lecture à pause 6 fois en 5 s (quelque chose d'autre le commande en même temps :
    // la dictée de macOS, une autre appli de contrôle…), Mirror arrête ses propres automatismes 15 s au lieu d'en rajouter.
    private var flips: [Date] = []
    private var lastPlaying: [String: Bool] = [:]
    private var holdUntil = Date.distantPast
    private var holding: Bool { Date() < holdUntil }
    private func noteFlip(_ bundle: String, playing: Bool) {
        defer { lastPlaying[bundle] = playing }
        // Une autre app s'est mise à jouer pendant la dictée : c'est elle qu'on écoute maintenant, à la fin du micro on ne relance rien.
        if playing, lastPlaying[bundle] != true, let cut = micCut, bundle != cut {
            micBack?.cancel(); micCut = nil
            OneAtATime.log("micro : \(bundle) lancé depuis, \(cut) ne sera pas relancé")
        }
        guard let before = lastPlaying[bundle], before != playing else { return }
        let now = Date()
        flips = flips.filter { now.timeIntervalSince($0) < 5 } + [now]
        if flips.count >= 6, !holding {
            holdUntil = now.addingTimeInterval(15)
            micBack?.cancel(); micCut = nil
            OneAtATime.log("rebonds lecture/pause détectés (\(flips.count) en 5 s) : automatismes suspendus 15 s")
        }
    }
    private var micCut: String?                        // mise en pause parce que le micro s'est ouvert
    private var micBack: DispatchWorkItem?
    private var micTimer: Timer?
    /// Un téléphone relié se sert de son micro (message vocal, dictée, appel) : pareil que le micro du Mac.
    var phoneMic = false { didSet { if phoneMic != oldValue { micChanged() } } }

    /// Les événements du son arrivent en rafale : une seule lecture des entrées, une seconde plus tard.
    private var micPending = false
    private func micSoon() {
        guard !micPending else { return }
        micPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.micPending = false
            self?.micChanged()
        }
    }

    /// Dictée, message vocal, appel : la musique se met en pause, puis repart.
    private func micChanged() {
        // Rien à surveiller : réglage éteint, pas de téléphone, micro déjà vu fermé. (Lire chaque processus audio coûtait des % de processeur.)
        if !Settings.shared.pauseOnMic, !phoneMic, !oneAtATime.micOpen { return }
        // Ableton ou DaVinci ouvrent l'entrée de la carte son en permanence : ce n'est ni un appel ni une dictée.
        var users = AudioOutputs.recordingApps().filter { !SoundWatch.studio($0) }
        if phoneMic { users.insert("le téléphone") }
        let open = !users.isEmpty && Settings.shared.pauseOnMic
        guard !holding || !open else { return }          // pendant des rebonds, on ne coupe pas pour le micro
        guard open != oneAtATime.micOpen else { return }
        micBack?.cancel()
        OneAtATime.log(open ? "micro ouvert par \(users.sorted().joined(separator: ", "))" : "micro fermé")
        oneAtATime.micOpen = open
        if open {
            let shown = model.track.map { "\($0.bundleID) \($0.isPlaying ? "en lecture" : "en pause")" } ?? "rien"
            OneAtATime.log("à l'ouverture du micro : affiché \(shown), son : \(AudioOutputs.playingApps().sorted().joined(separator: ", "))")
        }
        if open {
            // Jamais l'app qui se sert du micro : c'est peut-être l'appel lui-même.
            guard micCut == nil, let track = model.track, track.isPlaying, !users.contains(track.bundleID) else { return }
            // Si un autre lecteur fait du bruit que celui affiché (YouTube pendant qu'Apple Music reste « affiché »),
            // ce n'est pas lui qu'on a coupé : on ne le relancera pas à la fin du micro.
            let sounding = AudioOutputs.playingApps()
            if !sounding.isEmpty, !sounding.contains(track.bundleID) {
                OneAtATime.log("micro : \(track.bundleID) affiché mais c'est \(sounding.sorted().joined(separator: ", ")) qui joue : rien à reprendre")
                return
            }
            micCut = track.bundleID
            model.togglePlay(fadeOut: 0.6)               // plus doux : personne n'a appuyé
        } else {
            // Un instant de répit : la dictée coupe parfois le micro entre deux phrases.
            let work = DispatchWorkItem { [weak self] in
                guard let self, let cut = micCut else { return }
                micCut = nil
                guard model.track?.isPlaying != true else { return }      // tu as lancé autre chose
                if model.track?.bundleID == cut { model.togglePlay(byYou: false) } else { play(cut) }
            }
            micBack = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }
    }
    private var lastShown = ""
    private var retried = ""                                // une relecture par titre
    private var systemArtwork: (key: String, image: NSImage?) = ("", nil)

    init(model: IslandModel) {
        self.model = model
        // Démo du site, images de design : un second Mirror tourne à côté du vrai. Il n'écoute et ne commande rien.
        if Parts.on || CommandLine.arguments.contains("--snapshot") { return }
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.notification), object: nil, queue: .main
            ) { [weak self] _ in self?.refresh() }
        }
        outputs.onChange = { [weak self] in
            self?.refresh()
            self?.oneAtATime.outputsChanged()
        }
        // macOS prévient parfois avec plusieurs secondes de retard qu'un micro s'ouvre : on regarde aussi (toutes les 5 s : les écouteurs du système préviennent déjà).
        micTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.micChanged() }
        outputs.onAny = { [weak self] in
            self?.watched.update()
            self?.micSoon()
        }
        watched.onChange = { [weak self] bundle, playing in
            guard let self else { return }
            oneAtATime.observe(bundle, playing: playing, sounds: playing, here: true)
            // Un navigateur garde son affichage habituel (la vidéo annoncée, ou rien).
            guard !PagePause.browsers.contains(bundle) else {
                if !playing { oneAtATime.soundStopped(bundle) }
                return
            }
            // L'îlot la montre tant qu'elle fait du son.
            if playing { live = bundle; apply(nil) } else if live == bundle { live = nil; refresh() }
        }
        // Après une veille, les branchements son gardent une horloge déréglée : le son saute
        // quatre fois par seconde. On les ferme TOUS (ils partagent la même horloge), puis on refait.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.rewire() }
        }
        // Même chose quand la sortie change (carte son branchée ou débranchée, casque) : les
        // branchements gardent l'horloge de l'ancienne sortie et le son saccade. On attend que la
        // sortie soit stable (un branchement fait plusieurs annonces), puis on refait tout.
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var address = AudioOutputs.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                self?.outputMoved?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    let now = AppVolume.defaultOutput()
                    // Rien à refaire si la sortie qui sert est la même qu'avant.
                    guard now != self?.lastOutput else { return }
                    self?.lastOutput = now
                    OneAtATime.log("sortie changée : branchements son refaits")
                    self?.rewire()
                }
                self?.outputMoved = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
            }
        }
        lastOutput = AppVolume.defaultOutput()
        // Un premier événement calme : Island vient de démarrer, rien n'est à couper.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.watched.update()
        }
        // Music ou Deezer passe devant : l'îlot le suit, si rien ne joue.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let bundle = app?.bundleIdentifier { self?.appOpened(bundle) }
        }
        deezer.onChange = { [weak self] in self?.refresh() }
        deezer.start()
        system.onChange = { [weak self] in
            self?.refresh()
        }
        system.start()
        refresh()
    }

    private var outputMoved: DispatchWorkItem?
    private var lastOutput = AudioDeviceID(0)

    private func rewire() {
        OneAtATime.log("réveil : branchements son refaits")
        watched.unplug()
        oneAtATime.unplug()
        AppVolume.shared.unplug()
        // Le temps que la sortie qui sert d'horloge s'arrête vraiment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            AppVolume.shared.replug()
            self?.watched.replug()
            self?.oneAtATime.replug()
        }
    }

    /// Le favori, l'aléatoire et la position changés dans l'app ne sont pas annoncés :
    /// tant qu'un îlot est ouvert, on relit toutes les 2 s. Fermé : jamais.
    func watch(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.5
    }

    /// À appeler sur le fil principal.
    func refresh() {
        let info = system.info
        let piloted = sourceID(info) == DeezerPilot.bundle
        if piloted { deezer.refresh() }
        let extras = piloted ? deezer.state : nil
        let cover = piloted ? deezer.cover : nil
        let previous = model.track?.player
        queue.async { [self] in
            var track: NowPlaying?
            // Music ou Spotify, celui qui joue d'abord (ou, en pause, celui qu'on voyait).
            let musicApps = { () -> NowPlaying? in
                let found = Player.allCases.filter(\.isRunning).compactMap(read)
                return found.first(where: \.isPlaying) ?? found.first { $0.player == previous } ?? found.first
            }
            if let source = sourceID(info) {
                if let player = Player(rawValue: source), player.isRunning {
                    track = read(player) ?? systemTrack(info, source)
                } else {
                    track = systemTrack(info, source)
                }
                // Un site qu'on ne sait pas nommer dans un navigateur (Instagram…) : on ne le montre pas, la musique d'avant reste (Andy, 18/12).
                if let t = track, IslandModel.isBrowser(t.bundleID), t.platform == nil { track = musicApps() }
                // Socle : seulement les apps de musique ; vidéos et sites sont expérimentaux (Réglages › Expérimental).
                if let t = track, !Settings.shared.otherSources, !IslandModel.isMusicApp(t.bundleID) { track = musicApps() }
            } else {
                // Le système ne dit rien.
                track = musicApps()
            }
            var complete = track
            if let extras {
                complete?.shuffle = extras.shuffle
                complete?.repeatMode = [1: .all, 2: .one][extras.repeatMode] ?? .off
                complete?.favorite = extras.favorite
                // Deezer : « HiFi », ou le débit du mode choisi (320 / 128 kbit/s).
                if extras.hifi || extras.quality == "hifi" { complete?.badge = "hifi" }
                else if !extras.quality.isEmpty { complete?.badge = "kbps:" + extras.quality + " kbit/s" }
                complete?.from = extras.from
                if let title = complete?.title, title.hasPrefix(extras.title) {
                    complete?.albumPath = extras.album
                    complete?.artistPath = extras.artist
                }
                if let title = complete?.title, !extras.title.isEmpty {
                    if title.hasPrefix(extras.title), let cover, cover.picture == extras.picture {
                        complete?.artwork = cover.image
                        complete?.tint = cover.image.tint
                        complete?.placeholder = false
                    } else {
                        complete?.placeholder = true    // la grande pochette arrive
                    }
                }
            }
            DispatchQueue.main.async { self.arbitrate(complete) }
        }
    }

    /// La source que macOS met en avant, qu'elle joue ici ou non.
    var elected: String { sourceID(system.info) ?? "" }

    /// Music ou Deezer qu'on vient d'ouvrir alors que rien ne joue : l'îlot reste dessus jusqu'à ce que quelque chose joue.
    private var opened = ""

    func appOpened(_ bundle: String) {
        guard bundle == "com.apple.Music" || bundle == DeezerPilot.bundle,
              model.track?.isPlaying != true, model.track?.bundleID != bundle else { return }
        NowQueue.sources { [weak self] found in
            guard let self, model.track?.isPlaying != true,
                  let source = found.first(where: { $0.bundle == bundle }) else { return }
            opened = bundle
            generation += 1
            let asked = generation
            if let player = Player(rawValue: bundle), player.isRunning {
                queue.async {
                    let track = self.read(player)
                    DispatchQueue.main.async { if asked == self.generation { self.apply(track) } }
                }
            } else {
                apply(detached(source))
            }
        }
    }

    private func arbitrate(_ track: NowPlaying?) {
        if !opened.isEmpty {
            if track?.isPlaying == true || track?.bundleID == opened { opened = "" } else { return }
        }
        recheck?.invalidate()
        generation += 1
        guard let track else { return apply(nil) }
        outputs.read()
        let sounds = outputs.sounds(track.bundleID)
        let verdict = sources.judge(track.bundleID, isPlaying: track.isPlaying, sounds: sounds)
        note("annoncé \(track.bundleID) lecture:\(track.isPlaying) son:\(sounds) -> \(verdict)")
        noteFlip(track.bundleID, playing: track.isPlaying)
        if !holding { oneAtATime.observe(track.bundleID, playing: track.isPlaying, sounds: sounds, here: verdict == .here) }
        // Autre source, ou lecture ↔ pause : la liste des autres a pu changer.
        let shown = "\(track.bundleID) \(track.isPlaying)"
        if shown != lastShown {
            lastShown = shown
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refreshOthers() }
        }
        switch verdict {
        case .here:
            apply(track)
            if track.isPlaying && !sounds { again(after: LocalSources.patience + 0.1) }
        case .pending:
            again(after: 0.3)
        case .elsewhere:
            showOther(than: track.bundleID)
            again(after: 2)
        }
    }

    /// Journal des changements de source (sans les titres) : ~/Library/Logs/Island.log
    private var noted: [String: String] = [:]
    private func note(_ text: String) {
        let kind = String(text.prefix(7))
        guard noted[kind] != text else { return }
        noted[kind] = text
        OneAtATime.log(text)
    }

    private func again(after delay: TimeInterval) {
        recheck = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.refresh() }
        recheck?.tolerance = delay / 10
    }

    private var held: DispatchWorkItem?
    private var coverWait: (title: String, since: Date)?
    var relaunchTry = 0
    /// Apple Music : cet album est-il joué en entier ? (voir MediaPlayers+Album)
    var albumPlays: [String: Bool] = [:]

    /// Entre deux titres, l'app se tait un instant et macOS met en avant autre chose
    /// (une vidéo en pause, rien, un titre sans sa pochette). On laisse passer.
    private func apply(_ real: NowPlaying?) {
        guard !model.scrubbing else { return }
        let track = live.map(Self.liveTrack) ?? real
        held?.cancel()
        held = nil
        if let old = model.track, unsettled(track, after: old) {
            let work = DispatchWorkItem { [weak self] in self?.show(track) }
            held = work
            // Une pochette qui tarde ne retient presque rien ; un trou entre deux titres, plus.
            let patience = track?.bundleID == old.bundleID ? 0.5 : 2
            DispatchQueue.main.asyncAfter(deadline: .now() + patience, execute: work)
        } else {
            show(track)
        }
    }

    /// Ce qu'on montre d'une app dont on ne connaît que le son : son nom et son icône.
    private static func liveTrack(_ bundle: String) -> NowPlaying {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        let name = url.map { FileManager.default.displayName(atPath: $0.path) }
            ?? (bundle.contains("quicklook") ? "Finder" : bundle)
        var track = NowPlaying(sourceName: name.replacingOccurrences(of: ".app", with: ""), bundleID: bundle,
                               title: name.replacingOccurrences(of: ".app", with: ""), artist: "En lecture", album: "")
        track.detached = true
        track.isPlaying = true
        track.artwork = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        return track
    }

    private func unsettled(_ track: NowPlaying?, after old: NowPlaying) -> Bool {
        guard let track else { return true }
        if track.bundleID != old.bundleID { return !track.isPlaying }
        return track.placeholder && !old.placeholder && track.title != old.title
    }

    private func show(_ value: NowPlaying?) {
        var track = value
        if let wanted = model.expected, wanted.app == track?.bundleID, Date() < wanted.until,
           track?.isPlaying != wanted.playing {
            track?.isPlaying = wanted.playing
        }
        if let wanted = model.expectedFavorite, wanted.app == track?.bundleID, wanted.title == track?.title,
           Date() < wanted.until, track?.favorite != nil {
            track?.favorite = wanted.on
        }
        // Music ou Spotify n'a pas répondu à temps : les infos de macOS ne disent presque
        // rien. On garde l'app, et ce qu'on savait de ce titre (sinon les boutons sautent).
        if let t = track, !t.detached, t.player == nil, let player = Player(rawValue: t.bundleID) {
            track?.player = player
            if let old = model.track, old.bundleID == t.bundleID, old.title == t.title {
                track?.shuffle = old.shuffle
                track?.repeatMode = old.repeatMode
                track?.favorite = old.favorite
                track?.quality = old.quality
                track?.badge = old.badge
                track?.from = old.from
            }
        }
        // Spotify : le like se lit un instant après le titre. Même titre : on garde la
        // réponse d'avant ; nouveau titre : le bouton reste, grisé, et on relit bientôt.
        if let t = track, t.bundleID == Player.spotify.rawValue, t.favorite == nil, AXIsProcessTrusted() {
            if let old = model.track, old.bundleID == t.bundleID, old.title == t.title, old.favorite != nil {
                track?.favorite = old.favorite
            } else {
                track?.favoritePending = true
                if retried != t.title {
                    retried = t.title
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
                }
            }
        }
        // Nouveau titre dont la pochette n'est pas encore là : on garde celle d'avant plutôt que l'icône de l'app.
        // Passé 3 s, c'est qu'il n'y en a pas.
        if let t = track, t.placeholder, let old = model.track, old.bundleID == t.bundleID, old.artwork != nil,
           !old.placeholder || old.coverOf != nil {
            if coverWait?.title != t.title {
                coverWait = (t.title, Date())
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { [weak self] in self?.refresh() }
            }
            if let wait = coverWait, Date().timeIntervalSince(wait.since) < 3 {
                track?.artwork = old.artwork
                track?.tint = old.tint
                if old.title != t.title || old.coverOf != nil { track?.coverOf = old.coverOf ?? old.title }
            }
        } else if track?.placeholder != true {
            coverWait = nil
        }
        // Retenu pour le relancer après qu'Apple Music a été quitté (voir Sources.playMusic).
        if let track, track.bundleID == Player.music.rawValue, !track.placeholder, !track.title.isEmpty {
            UserDefaults.standard.set([track.title, track.artist], forKey: "lastMusic")
        }
        if let t = track, t.from == nil, t.player == .music, isAlbum(t) {
            track?.from = .init(kind: "l’album", name: t.album)
        }
        // Plus rien nulle part : on garde le dernier morceau, en pause.
        if let t = track { LastPlayed.save(t) } else { track = LastPlayed.load() }
        if let track, !track.remembered {
            shownApp = track.bundleID
            if let image = track.artwork {
                if artworks.count > 20 { artworks = [:] }
                artworks["\(track.bundleID)|\(track.title)"] = image
            }
        }
        if let old = model.track, let track, old.bundleID == track.bundleID, old.looksLike(track) { return }
        if model.track == nil && track == nil { return }
        if model.track?.bundleID != track?.bundleID { note("affiché \(track?.bundleID ?? "rien")") }
        model.track = track
    }

    /// Ce qui joue vraiment sur le Mac pendant qu'une autre source joue ailleurs.
    private func showOther(than remote: String) {
        let asked = generation
        NowQueue.sources { [weak self] found in
            guard let self, asked == generation else { return }
            let others = found.filter { $0.bundle != remote }
            guard let source = others.first(where: { self.outputs.sounds($0.bundle) })
                    ?? others.first(where: { $0.bundle == self.shownApp }) else { return apply(nil) }
            if let player = Player(rawValue: source.bundle), player.isRunning {
                queue.async {
                    let track = self.read(player)
                    DispatchQueue.main.async { if asked == self.generation { self.apply(track) } }
                }
            } else {
                apply(detached(source))
            }
        }
    }

    private func detached(_ source: NowQueue.Source) -> NowPlaying {
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundle)
        let name = app.map { FileManager.default.displayName(atPath: $0.path) } ?? source.bundle
        var track = NowPlaying(sourceName: name.replacingOccurrences(of: ".app", with: ""), bundleID: source.bundle,
                               title: source.title, artist: source.artist, album: source.album)
        track.detached = true
        track.duration = source.duration
        track.position = source.elapsed
        track.updatedAt = source.stamp > 0 ? Date(timeIntervalSince1970: source.stamp) : Date()
        // Le débit reste parfois à 1 après une pause : le son tranche.
        track.isPlaying = source.rate > 0 && outputs.sounds(source.bundle)
        track.artwork = artworks["\(source.bundle)|\(source.title)"] ?? app.map { NSWorkspace.shared.icon(forFile: $0.path) }
        track.tint = track.artwork?.tint
        return track
    }

    /// Exécute un script (« playpause »…) pour Music et Spotify, puis relit l'état.
    func send(_ script: String, to player: Player) {
        queue.async { [self] in
            if player.isRunning {
                // Dans le processus (≈ 20 ms) plutôt qu'un osascript lancé à chaque geste (≈ 200 ms : le glissé « suivant » traînait).
                let source = "tell application id \"\(player.rawValue)\" to \(script)"
                var failure: NSDictionary?
                if NSAppleScript(source: source)?.executeAndReturnError(&failure) == nil || failure != nil { _ = run(source) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refresh() }
        }
    }

    // MARK: - Source du système

    /// Cette app est-elle celle que les commandes de macOS visent, et en train de jouer ?
    func isFront(_ bundle: String) -> Bool {
        sourceID(system.info) == bundle && system.info["playing"] as? Bool == true
    }

    private func sourceID(_ info: [String: Any]) -> String? {
        // Safari joue via un processus annexe : l'app « parente » est la bonne.
        info["parentApplicationBundleIdentifier"] as? String ?? info["bundleIdentifier"] as? String
    }

    private func systemTrack(_ info: [String: Any], _ source: String) -> NowPlaying? {
        guard let title = info["title"] as? String, !title.isEmpty else { return nil }
        func number(_ key: String) -> Double { (info[key] as? NSNumber)?.doubleValue ?? 0 }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source)
        let name = app.map { FileManager.default.displayName(atPath: $0.path) } ?? source

        var track = NowPlaying(sourceName: name.replacingOccurrences(of: ".app", with: ""), bundleID: source, title: title,
                               artist: info["artist"] as? String ?? "", album: info["album"] as? String ?? "")
        track.duration = number("durationMicros") / 1_000_000
        track.position = number("elapsedTimeMicros") / 1_000_000
        let stamp = number("timestampEpochMicros") / 1_000_000
        track.updatedAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : Date()
        track.isPlaying = info["playing"] as? Bool ?? false

        // La miniature peut arriver un peu après le titre.
        let data = info["artworkData"] as? String ?? ""
        let key = "\(source)|\(title)|\(data.count)"
        if key != systemArtwork.key {
            var image = Data(base64Encoded: data, options: .ignoreUnknownCharacters).flatMap(NSImage.init(data:))
            // Pas d'image : l'icône de l'app.
            if image == nil, let app { image = NSWorkspace.shared.icon(forFile: app.path) }
            systemArtwork = (key, image)
        }
        let large = YouTubeCover.image(title: title, channel: track.artist, duration: track.duration, small: systemArtwork.image) { [weak self] in self?.refresh() }
        let deezerArt = source == DeezerPilot.bundle && !deezer.connected
            ? DeezerCover.image(title: title, artist: track.artist) { [weak self] in self?.refresh() } : nil
        track.artwork = large ?? deezerArt ?? systemArtwork.image
        track.placeholder = large == nil && deezerArt == nil && data.isEmpty
        // Un navigateur : si la vidéo est reconnue sur YouTube (sans rien de plus à télécharger), c'est le logo de YouTube qu'on montre.
        if PagePause.browsers.contains(source), YouTubeCover.video(title: title, channel: track.artist) != nil { track.platform = "youtube" }
        track.tint = track.artwork?.tint
        // Apple Music lu par le système (Music n'a pas répondu à temps) : le badge « Lossless » suit quand même le réglage de l'app.
        if source == Player.music.rawValue, let prefs = UserDefaults(suiteName: "com.apple.Music"), prefs.bool(forKey: "losslessEnabled") {
            track.badge = model.outputRate > 48_000 ? "hires" : "lossless"
        }
        return track
    }

}

extension NSImage {
    /// Couleur moyenne de l'image, éclaircie pour rester lisible sur le noir.
    var tint: NSColor {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .white }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let average = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                              blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        average.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s, 0.55), brightness: max(b, 0.8), alpha: 1)
    }
}
