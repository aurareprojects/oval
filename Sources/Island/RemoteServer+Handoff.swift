import AppKit
import Network

// Passer la musique d'un appareil à l'autre, et commander le téléphone depuis le Mac.
extension RemoteServer {
    /// « Reprendre sur le Mac » : le téléphone passe un titre ; Music le cherche, le joue juste après le titre en cours,
    /// saute dessus et se cale sur la même seconde. Un titre de la bibliothèque se lance directement.
    /// Vrai si une bascule dans ce sens vient déjà de partir (double clic) : la seconde est ignorée.
    func handoffBusy(_ way: String) -> Bool {
        if let last = handoffAt[way], Date().timeIntervalSince(last) < 3 { return true }
        handoffAt[way] = Date()
        return false
    }

    /// Une bascule n'a pas abouti : on le dit, plutôt que de ne rien faire en silence.
    func handoffFailed(_ title: String, _ why: String) {
        OneAtATime.log("bascule ratée : « \(title) », \(why)")
        model.show(Notice(symbol: "exclamationmark.triangle", title: title.isEmpty ? "Mirror" : title, detail: why, tint: .red), for: 4, sound: false)
    }

    func handoffToMac(title: String, artist: String, position: Double, app: String = "") {
        guard !handoffBusy("mac") else { return }
        OneAtATime.log("reprise sur le Mac : « \(title) »")
        if app == "youtube" {       // la même vidéo, dans le navigateur, à la même seconde
            return YouTubeCover.find(title: title, channel: artist) { [weak self] id in
                guard let id, let url = URL(string: "https://www.youtube.com/watch?v=\(id)&t=\(Int(position))s") else {
                    self?.handoffFailed(title, tr("Introuvable sur YouTube")); return
                }
                NSWorkspace.shared.open(url)
            }
        }
        // Ça jouait dans Deezer sur le téléphone : on reprend dans Deezer sur le Mac, en l'ouvrant au besoin.
        // Apple Music seulement si Deezer n'est pas installé (ou sa liaison coupée dans les réglages).
        if app == "deezer", Settings.shared.deezerLink,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DeezerPilot.bundle) {
            if NSRunningApplication.runningApplications(withBundleIdentifier: DeezerPilot.bundle).isEmpty {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
            return deezerWhenReady(left: 25) { [weak self] in
                guard let self else { return }
                let landing = self.land(DeezerPilot.bundle, title: title, position: position)
                self.model.players.deezer.handoff(title: title, artist: artist, duration: 0) { ok, why in
                    DispatchQueue.main.async {
                        guard !ok else { return }
                        OneAtATime.log("reprise dans Deezer ratée : \(why)")
                        landing.cancel()
                        self.handoffFailed(title, tr("Introuvable dans Deezer"))
                    }
                }
            }
        }
        Search.match(title: title, artist: artist, duration: 0) { [weak self] id in
            guard let self else { return }
            DispatchQueue.main.async {
                let music = Player.music.rawValue
                // Introuvable : on ne lance rien, surtout pas un autre morceau.
                guard let id else { return self.handoffFailed(title, tr("Introuvable dans Apple Music")) }
                if self.model.track?.bundleID == music,
                   !NSRunningApplication.runningApplications(withBundleIdentifier: music).isEmpty {
                    self.musicPlay(id, title: title, position: position)
                } else {
                    self.musicWake(id, title: title, position: position)
                }
            }
        }
    }

    /// Music est fermé, ou macOS met une autre app en avant (les commandes de file iraient à elle) : on l'ouvre
    /// au besoin et on le fait jouer une seconde en sourdine, le temps qu'il redevienne « l'app qui joue ».
    func musicWake(_ id: String, title: String, position: Double) {
        let music = Player.music.rawValue
        func running() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: music).isEmpty }
        func wake(after: Double) {
            let audio = AppVolume.shared
            audio.mute(music, true)
            audio.holding.insert(music)
            AppleScript.run(#"tell application id "com.apple.Music" to play"#)
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                AppleScript.run(#"tell application id "com.apple.Music" to return name of current track"#) { name in
                    guard let self else { return }
                    // C'était déjà ce morceau dans Music : il n'y a qu'à le caler.
                    if let name, Text_.plain(name) == Text_.plain(title) { _ = self.land(music, title: title, position: position) }
                    else { self.musicPlay(id, title: title, position: position) }
                }
            }
        }
        if running() { return wake(after: 2) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: music) else {
            return handoffFailed(title, tr("Apple Music n'a pas pris le titre"))
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { wake(after: 3) }
    }

    /// Met le titre juste après celui en cours dans Music, y saute, et cale.
    func musicPlay(_ id: String, title: String, position: Double) {
        let music = Player.music.rawValue
        func start(skip: Bool) {
            _ = land(music, title: title, position: position)
            guard skip else { return }
            AppleScript.run("""
            tell application id "com.apple.Music"
              next track
              play
            end tell
            return "ok"
            """)
        }
        let wanted = Text_.plain(title)
        func has(_ state: NowQueue.State) -> Bool {
            state.items.contains {
                let name = Text_.plain($0.title)
                return name == wanted || name.hasPrefix(wanted) || wanted.hasPrefix(name)
            }
        }
        NowQueue.run("add", item: id, after: "0") { state in
            DispatchQueue.main.async {
                if has(state) { return start(skip: true) }
                // Music n'avait pas de file où l'ajouter : on lui en donne une, avec ce titre seul.
                NowQueue.run("album", item: id, after: "0") { state in
                    DispatchQueue.main.async {
                        if has(state) { return start(skip: false) }
                        // Il n'a pas pris le titre : « suivant » lancerait n'importe quoi.
                        AppleScript.run(#"tell application id "com.apple.Music" to pause"#) { _ in
                            AppVolume.shared.holding.remove(music)
                            AppVolume.shared.mute(music, false)
                        }
                        self.handoffFailed(title, tr("Apple Music n'a pas pris le titre"))
                    }
                }
            }
        }
    }

    /// Le morceau se charge en sourdine, se cale sur la bonne seconde, et le son n'arrive qu'après : sans ça
    /// on entend son début, puis le saut. Quoi qu'il arrive, le son revient (au plus tard après 12 s).
    func land(_ bundle: String, title: String, position: Double) -> DispatchWorkItem {
        let audio = AppVolume.shared
        audio.holding.remove(bundle)
        audio.mute(bundle, true)
        audio.holding.insert(bundle)
        let landing = DispatchWorkItem {}
        let wanted = Text_.plain(title), started = Date()
        var sought: Date?
        func step() {
            let now = Date()
            if sought == nil, let t = model.track, t.bundleID == bundle, t.isPlaying, t.duration > 0 {
                let name = Text_.plain(t.title)
                if name == wanted || name.hasPrefix(wanted) || wanted.hasPrefix(name) {
                    if position > 1.5 || t.position(at: now) > 3 { model.scrub(to: position); model.endScrub() }
                    sought = now
                    OneAtATime.log(String(format: "reprise sur le Mac : en place après %.1f s, calé à %.0f s", now.timeIntervalSince(started), position))
                }
            }
            let settled = sought.map { now.timeIntervalSince($0) > 0.6 } ?? false
            if landing.isCancelled || settled || now.timeIntervalSince(started) > 12 {
                audio.holding.remove(bundle)
                return audio.fadeIn(bundle, over: 0.25)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { step() }
        }
        step()
        return landing
    }

    /// Deezer met une dizaine de secondes à s'ouvrir et à se relier : on attend, une seconde à la fois.
    func deezerWhenReady(left: Int, then: @escaping () -> Void) {
        let deezer = model.players.deezer
        if deezer.connected { return then() }
        guard left > 0 else { return OneAtATime.log("reprise dans Deezer ratée : pas relié") }
        deezer.refresh()        // retente la liaison
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.deezerWhenReady(left: left - 1, then: then) }
    }

    /// « Continuer sur le téléphone ». Le Mac se tait d'abord : Apple Music et Deezer n'autorisent qu'un
    /// appareil par compte, et lancer là-bas pendant que ça joue ici donne « compte utilisé ailleurs ».
    /// Puis il dit au téléphone quoi jouer et à quelle seconde. Si ça rate (`handoff_result`), il reprend.
    func handoffToPhone(_ phone: Phone) {
        for (key, client) in clients where key.hashValue == phone.id { handoffToPhone(client) }
    }

    func handoffToPhone(_ client: NWConnection) {
        guard let track = model.track, !track.title.isEmpty, !handoffBusy("phone") else { return }
        // Spotify : Spotify Connect passe la lecture au téléphone tout seul (pas de recherche, pas de silence à gérer).
        if track.bundleID == Player.spotify.rawValue, SpotifyAPI.shared.connected {
            OneAtATime.log("Spotify Connect vers le téléphone : « \(track.title) »")
            SpotifyAPI.shared.transfer(toPhone: true, play: track.isPlaying) { [weak self] ok in
                if !ok { self?.handoffFailed(track.title, tr("Spotify ne voit pas le téléphone : ouvre Spotify dessus")) }
            }
            return
        }
        let deezer = track.bundleID == DeezerPilot.bundle
        // Une vidéo YouTube dans un navigateur : le téléphone l'ouvre dans YouTube, à la même seconde.
        let video = deezer || track.bundleID == Player.music.rawValue ? nil : YouTubeCover.video(title: track.title, channel: track.artist)
        let position = track.position(at: Date())
        handoffResume = track.isPlaying
        if track.isPlaying { model.togglePlay() }
        OneAtATime.log("reprise sur le téléphone : « \(track.title) »")
        let group = DispatchGroup()
        var id = video ?? ""
        if !deezer, video == nil {        // le numéro du morceau chez Apple : le téléphone n'a plus à le deviner
            group.enter()
            Search.match(title: track.title, artist: track.artist, duration: track.duration) { found in
                DispatchQueue.main.async { id = found ?? ""; group.leave() }
            }
        }
        group.enter()       // le temps que le service voie que le Mac ne joue plus
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { group.leave() }
        group.notify(queue: .main) { [weak self] in
            self?.send(["type": "handoff_to_phone", "title": track.title, "artist": track.artist, "id": id,
                        "position": position, "playing": false, "app": video != nil ? "youtube" : deezer ? "deezer" : "apple"], to: client)
        }
    }

    /// Un bouton du lecteur du Mac, alors qu'il montre ce que joue un téléphone.
    func commandPhone(_ action: String, _ value: Double) {
        guard let id = phoneShown, let client = clients[id] else { return }
        send(["type": "phone_command", "action": action, "value": value], to: client)
    }

    /// La liste « À suivre » du Mac, quand elle montre celle du téléphone.
    func queuePhone(_ op: String, _ fields: [String: Any]) {
        guard let id = phoneShown, let client = clients[id] else { return }
        send(["type": "phone_queue", "op": op].merging(fields) { first, _ in first }, to: client)
    }

    /// Fait venir sur le Mac ce que joue ce téléphone : c'est lui qui répond par `handoff_to_mac`.
    func pullFromPhone(named name: String) {
        for (key, client) in clients where names[key] == name { send(["type": "handoff_pull"], to: client) }
    }
}
