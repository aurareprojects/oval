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
    private let likes = SpotifyLikes()                      // lu sur `queue` seulement
    private var timer: Timer?
    private var artworkKey = ""
    private var artwork: (image: NSImage, tint: NSColor)?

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

    /// Dictée, message vocal, appel : la musique se met en pause, puis repart.
    private func micChanged() {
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
        // macOS prévient parfois avec plusieurs secondes de retard qu'un micro s'ouvre : on regarde aussi.
        micTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.micChanged() }
        outputs.onAny = { [weak self] in
            self?.watched.update()
            self?.micChanged()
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
            let track: NowPlaying?
            if let source = sourceID(info) {
                if let player = Player(rawValue: source), player.isRunning {
                    track = read(player) ?? systemTrack(info, source)
                } else {
                    track = systemTrack(info, source)
                }
            } else {
                // Le système ne dit rien : Music ou Spotify, celui qui joue d'abord.
                let found = Player.allCases.filter(\.isRunning).compactMap(read)
                track = found.first(where: \.isPlaying) ?? found.first { $0.player == previous } ?? found.first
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
            if player.isRunning { _ = run("tell application id \"\(player.rawValue)\" to \(script)") }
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
        track.tint = track.artwork?.tint
        return track
    }

    // MARK: - Lecture

    private func read(_ player: Player) -> NowPlaying? {
        // Les champs reviennent séparés par le caractère n° 31, dans cet ordre :
        // état, titre, artiste, album, durée, position, shuffle, repeat,
        // favori, débit, échantillonnage, pochette (identifiant ou adresse).
        let fields: String
        if player == .music {
            fields = """
            set t to current track
            set fav to ""
            set br to ""
            set sr to ""
            try
              set fav to favorited of t as text
            end try
            try
              set br to bit rate of t as text
            end try
            try
              set sr to sample rate of t as text
            end try
            set kd to ""
            try
              set kd to kind of t
            end try
            set pn to ""
            set pc to ""
            try
              set pn to name of current playlist
              set pc to (class of current playlist) as text
            end try
            set out to {player state as text, name of t, artist of t, album of t, duration of t, ¬
              player position, shuffle enabled, song repeat as text, fav, br, sr, database ID of t, kd, pn, pc, class of t as text}
            """
        } else {
            fields = """
            set t to current track
            set out to {player state as text, name of t, artist of t, album of t, (duration of t) / 1000, ¬
              player position, shuffling, repeating, spotify url of t, "", "", artwork url of t, "", "", ""}
            """
        }
        let script = """
        tell application id "\(player.rawValue)"
        \(fields)
        end tell
        set AppleScript's text item delimiters to character id 31
        return out as text
        """
        let start = Date()
        guard let output = run(script) else { return nil }
        let f = output.components(separatedBy: "\u{1F}")
        guard f.count == (player == .music ? 16 : 15), f[0] != "stopped" else { return nil }
        // En français, AppleScript écrit les décimales avec une virgule.
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }

        var track = NowPlaying(player: player, sourceName: player.name, bundleID: player.rawValue, title: f[1], artist: f[2], album: f[3])
        track.duration = number(f[4])
        track.position = number(f[5])
        track.updatedAt = start
        track.isPlaying = f[0] == "playing"
        track.shuffle = f[6] == "true"
        track.repeatMode = ["all": .all, "true": .all, "one": .one][f[7]] ?? .off
        track.favorite = f[8].isEmpty ? nil : f[8] == "true"
        // Spotify ne dit pas si le titre est liké : on le lit dans sa base. Sans
        // l'Accessibilité, on ne pourrait pas presser son raccourci : pas de cœur.
        if player == .spotify {
            track.favorite = AXIsProcessTrusted() ? likes.isLiked(f[8]) : nil
            track.from = likes.origin(of: track)
        }
        // La playlist en cours ; la bibliothèque entière n'en est pas une.
        if !f[13].isEmpty {
            track.from = f[14].contains("library") ? .init(kind: "ta", name: "bibliothèque") : .init(kind: "la playlist", name: f[13])
        }
        // Qualité : seulement ce que l'app donne (souvent rien en streaming).
        var quality: [String] = []
        if number(f[9]) > 0 { quality.append("\(Int(number(f[9]))) kbit/s") }
        if number(f[10]) > 0 {
            quality.append(String(format: "%g kHz", number(f[10]) / 1000).replacingOccurrences(of: ".", with: ","))
        }
        track.quality = quality.isEmpty ? nil : quality.joined(separator: " · ")
        track.sourceRate = number(f[10]) > 0 ? number(f[10]) : nil

        // Logo : seulement si Music le dit. Il ne dit rien de la sortie réelle en streaming.
        let kind = f[12].lowercased()
        if kind.contains("atmos") {
            track.badge = "atmos"
        } else if kind.contains("lossless") || kind.contains("sans perte") {
            track.badge = number(f[10]) > 48_000 ? "hires" : "lossless"
        }
        // Music ne dit presque jamais la qualité d'un titre en streaming : on suit son réglage (Sans perte activé)
        // et ce que la sortie sait faire (au-dessus de 48 kHz : haute résolution).
        if track.badge == nil, player == .music, let prefs = UserDefaults(suiteName: "com.apple.Music"),
           prefs.bool(forKey: "losslessEnabled") {
            track.badge = model.outputRate > 48_000 ? "hires" : "lossless"
        }

        let key = "\(player.rawValue)|\(f[11])|\(f[3])"
        if key != artworkKey {
            artworkKey = key
            // Titre en streaming : Music ne donne rien, ou la pochette du titre d'avant. Le catalogue d'abord.
            let streamed = player == .music && f.last == "URL track"
            var image = streamed ? Self.streamedArtwork(f[1], f[2], f[3]) : nil
            if image == nil { image = loadArtwork(player, url: f[11]) }
            if image == nil, player == .music { image = Self.catalogArtwork(f[1], f[2], f[3]) }
            artwork = image.map { ($0, $0.tint) }
        }
        track.artwork = artwork?.image
        track.tint = artwork?.tint
        return track
    }

    private func loadArtwork(_ player: Player, url: String) -> NSImage? {
        if player == .spotify {
            guard let url = URL(string: url), url.scheme == "https",
                  let data = try? Data(contentsOf: url) else { return nil }
            return NSImage(data: data)
        }
        // Music ne donne pas d'adresse : on lui fait écrire l'image dans un fichier.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("island-artwork")
        try? FileManager.default.removeItem(at: file)
        _ = run("""
        tell application id "com.apple.Music" to set d to raw data of artwork 1 of current track
        set f to open for access POSIX file "\(file.path)" with write permission
        write d to f
        close access f
        """)
        return (try? Data(contentsOf: file)).flatMap(NSImage.init(data:))
    }

    /// La pochette de cet album précis : chez Apple, sinon chez Deezer (la recherche d'Apple a du retard sur les sorties).
    static func streamedArtwork(_ title: String, _ artist: String, _ album: String) -> NSImage? {
        func letters(_ text: String) -> String {
            text.replacingOccurrences(of: " - Single", with: "").replacingOccurrences(of: " - EP", with: "")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        }
        func rows(_ address: String, _ values: [String: String], _ list: String) -> [[String: Any]] {
            var url = URLComponents(string: address)!
            url.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
            guard let data = url.url.flatMap({ try? Data(contentsOf: $0) }),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
            return json[list] as? [[String: Any]] ?? []
        }
        let term = "\(artist) \(Text_.plain(title))"
        let apple = rows("https://itunes.apple.com/search", ["term": term, "entity": "song", "limit": "25",
                         "country": Locale.current.region?.identifier ?? "FR"], "results")
            .first { letters($0["collectionName"] as? String ?? "") == letters(album) }?["artworkUrl100"] as? String
        let found = apple?.replacingOccurrences(of: "100x100", with: "600x600")
            ?? rows("https://api.deezer.com/search", ["q": term, "limit": "25"], "data")
            .compactMap { $0["album"] as? [String: Any] }
            .first { letters($0["title"] as? String ?? "") == letters(album) }?["cover_xl"] as? String
        guard let found, let url = URL(string: found), url.scheme == "https",
              let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
    }

    /// Pochette trouvée dans le catalogue public d'Apple (iTunes Search).
    /// Envoie à Apple le titre et l'artiste, rien d'autre.
    static func catalogArtwork(_ title: String, _ artist: String, _ album: String) -> NSImage? {
        catalogCover(title, artist, album).image
    }

    /// `refused` : Apple trouve qu'on demande trop vite, à réessayer plus tard.
    static func catalogCover(_ title: String, _ artist: String, _ album: String) -> (image: NSImage?, refused: Bool) {
        struct Result: Decodable {
            struct Song: Decodable { let trackName, artistName, collectionName, artworkUrl100: String? }
            let results: [Song]
        }
        var url = URLComponents(string: "https://itunes.apple.com/search")!
        url.queryItems = [.init(name: "term", value: "\(Text_.plain(artist)) \(Text_.plain(title))"),
                          .init(name: "entity", value: "song"), .init(name: "limit", value: "15"),
                          .init(name: "country", value: Locale.current.region?.identifier ?? "FR")]
        guard let address = url.url, let data = try? Data(contentsOf: address),
              let songs = try? JSONDecoder().decode(Result.self, from: data).results else { return (nil, true) }
        // Même titre et même artiste (mieux vaut pas de pochette qu'une fausse) ; même album de préférence.
        let wanted = Text_.plain(title), by = Text_.plain(artist)
        let matches = songs.filter {
            let other = Text_.plain($0.artistName ?? "")
            return Text_.plain($0.trackName ?? "") == wanted
                && (by.isEmpty || other.contains(by) || by.contains(other))
        }
        let song = matches.first { Text_.plain($0.collectionName ?? "") == Text_.plain(album) } ?? matches.first
        guard let small = song?.artworkUrl100,
              let big = URL(string: small.replacingOccurrences(of: "100x100", with: "600x600")),
              let image = try? Data(contentsOf: big) else { return (nil, false) }
        return (NSImage(data: image), false)
    }

    private func run(_ script: String) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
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
