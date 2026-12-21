import AppKit
import Foundation

/// Une seule lecture à la fois : quand une app se met à sortir du son sur le Mac,
/// les autres qui jouent ici sont mises en pause (YouTube quand Spotify revient du
/// téléphone, Music quand une vidéo démarre…). Un appareil distant n'est jamais touché.
final class OneAtATime {
    static let delay: TimeInterval = 0.2        // à peine : on veut un passage net
    static let quiet: TimeInterval = 4          // le temps qu'une pause demandée arrive

    private var active = Set<String>()          // apps qui jouent ici
    private var paused: [String: Date] = [:]    // mises en pause par nous, et quand
    private var waiting: (app: String, work: DispatchWorkItem)?
    /// Ce qui jouait juste avant l'app qui vient de démarrer, et qu'on s'apprête à mettre en pause.
    private var displaced = Set<String>()
    private var displacedUntil = Date.distantPast
    /// Ableton, DaVinci… en train de sortir du son. macOS ne les annonce pas comme lecteurs : on les suit ici.
    private var studios = Set<String>()
    private var started = false
    private let outputs: AudioOutputs

    private let pauseDeezer: () -> Bool
    /// Pause ordinaire de macOS, seulement si c'est cette app qu'elle vise ; faux sinon.
    var pauseFront: (String) -> Bool = { _ in false }
    /// Reprise automatique : la musique coupée, et ce qui l'a coupée.
    private var interrupted: (music: String, by: String)? { didSet { listenToCutter() } }
    /// Ce qui a coupé la musique ne dit pas toujours qu'il a fini (un message vocal dans un
    /// navigateur) : on écoute son niveau, et un long silence vaut « fini ».
    private var ear: Any?                        // Tap
    private var earTimer: Timer?
    private var listening = ""
    private static let silent: TimeInterval = 6
    /// On l'entendait, et plus rien du tout depuis ce temps alors qu'elle joue : le son a été coupé.
    private static let mutedAfter: TimeInterval = 3
    /// Une vidéo qui continue sans son, à côté de la musique revenue (comme sur Insta). On l'écoute :
    /// tant qu'elle est muette personne ne la met en pause, et si le son revient la musique se retire.
    private var mutedApp = ""
    private var mutedEar: Any?                   // Tap
    private var mutedTimer: Timer?
    /// Micro ouvert (dictée, appel…) : rien ne doit repartir.
    var micOpen = false { didSet { if !micOpen, interrupted.map({ !outputs.sounds($0.by) }) == true { scheduleComeback() } } }
    private var comeback: DispatchWorkItem?
    var resume: (String) -> Void = { _ in }
    static let music = [Player.music.rawValue, Player.spotify.rawValue, DeezerPilot.bundle]

    init(outputs: AudioOutputs, pauseDeezer: @escaping () -> Bool) {
        self.outputs = outputs
        self.pauseDeezer = pauseDeezer
        Self.log("accès Accessibilité : \(AXIsProcessTrusted() ? "oui" : "non")")
        PagePause.prepare()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                          object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { PagePause.prepare() }
        }
    }

    /// À chaque nouvelle de la source mise en avant. `here` : elle joue bien sur ce Mac.
    func observe(_ app: String, playing: Bool, sounds: Bool, here: Bool) {
        // Au lancement d'Island, ce qui joue déjà ne coupe rien.
        let launching = !started
        started = true
        // Une app coupée qui redevient celle qu'on écoute retrouve son son.
        if playing, Date().timeIntervalSince(paused[app] ?? .distantPast) > Self.quiet { AppVolume.shared.mute(app, false) }
        follow(app, playing: playing && here, sounds: sounds)
        if SoundWatch.studio(app) { if playing { studios.insert(app) } else { studios.remove(app) } }
        guard playing, here else {
            active.remove(app)
            if waiting?.app == app { cancel() }
            return
        }
        // Sans son (blanc entre deux titres) : on ne change pas d'avis.
        guard sounds, !active.contains(app) else { return }
        // Elle jouait déjà et se réannonce pendant qu'une autre prend sa place : ce n'est pas un départ.
        if Date() < displacedUntil, displaced.contains(app) { return }
        if let date = paused[app], Date().timeIntervalSince(date) < Self.quiet { return }
        // Elle seule : une app restée « en train de jouer » sans qu'on l'ait vue s'arrêter
        // (YouTube mis en pause puis Music relancée) ne couperait plus rien en repartant.
        displaced = active
        displacedUntil = Date().addingTimeInterval(2.5)
        active = [app]
        guard !launching else { return }
        cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.waiting = nil
            self?.silenceOthers(than: app)
        }
        waiting = (app, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    /// Demandé par toi : on ne considère plus cette app comme « mise en pause par nous ».
    func allow(_ app: String) {
        paused[app] = nil
        active.remove(app)
    }

    private func follow(_ app: String, playing: Bool, sounds: Bool) {
        guard let cut = interrupted else { return }
        if app == cut.by {
            if playing && sounds { comeback?.cancel() } else if !playing { scheduleComeback() }
        } else if playing && sounds, Date().timeIntervalSince(paused[app] ?? .distantPast) > Self.quiet {
            comeback?.cancel()
            // Musique relancée par toi alors que la vidéo est muette : la vidéo peut continuer.
            if #available(macOS 14.2, *), Self.music.contains(app), let tap = ear as? Tap, tap.heard, tap.silence > 1 {
                watchMuted(cut.by, music: app)
            }
            // Une autre vidéo prend le relais ; une musique lancée par toi annule la reprise.
            interrupted = Self.music.contains(app) ? nil : (cut.music, app)
        }
    }

    private func stopMuted() {
        mutedApp = ""
        mutedTimer?.invalidate()
        mutedEar = nil
    }

    private func watchMuted(_ app: String, music: String) {
        stopMuted()
        guard #available(macOS 14.2, *), !SoundWatch.watches(app),
              let tap = Tap(processes: AudioOutputs.processes(of: app), output: AppVolume.defaultOutput(),
                            gain: 1, mute: false) else { return }
        Self.log("\(app) joue sans le son")
        mutedApp = app
        mutedEar = tap
        var since: Date?
        mutedTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            outputs.read()
            guard outputs.sounds(app) else { return stopMuted() }        // vidéo arrêtée ou fermée
            guard tap.heard, tap.silence < 0.25 else {
                if !tap.heard || tap.silence > 1 { since = nil }
                return
            }
            let start = since ?? Date()
            since = start
            guard Date().timeIntervalSince(start) > 0.8 else { return }
            // Le son est revenu : la musique lui rend la place (et reviendra après).
            stopMuted()
            NowQueue.sources { [weak self] found in
                guard let self, found.contains(where: { $0.bundle == music && $0.rate > 0 }) else { return }
                leave(music, for: app)
            }
        }
    }

    /// Ferme l'écoute de ce qui a coupé la musique, jusqu'à `replug`.
    func unplug() {
        stopMuted()
        listening = ""
        earTimer?.invalidate()
        ear = nil
    }

    func replug() { listenToCutter() }

    private func listenToCutter() {
        let by = interrupted?.by ?? ""
        guard by != listening else { return }
        listening = by
        earTimer?.invalidate()
        ear = nil
        // RAW, un aperçu… sont déjà écoutés par SoundWatch.
        guard #available(macOS 14.2, *), !by.isEmpty, !SoundWatch.watches(by),
              let tap = Tap(processes: AudioOutputs.processes(of: by), output: AppVolume.defaultOutput(),
                            gain: 1, mute: false) else { return }
        ear = tap
        let start = Date()
        earTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let cut = interrupted, cut.by == by, !micOpen else { return }
            // Jamais entendu (message très court, déjà fini) : on compte depuis le début de l'écoute.
            guard tap.heard ? tap.silence > Self.mutedAfter : Date().timeIntervalSince(start) > Self.silent,
                  Settings.shared.autoResume else { return }
            interrupted = nil
            active.remove(cut.by)
            Self.log("\(cut.by) est silencieux : reprise de \(cut.music)")
            watchMuted(cut.by, music: cut.music)     // si elle joue encore, muette, on ne la coupe pas
            resume(cut.music)
        }
    }

    /// Les sorties son ont changé : ce qui avait coupé la musique s'est peut-être tu.
    func outputsChanged() {
        if let cut = interrupted, !outputs.sounds(cut.by) { scheduleComeback() }
    }

    /// Le son d'un navigateur s'est arrêté : on reprend sans les 4 s d'attente. Une vidéo
    /// annoncée comme toujours en lecture reste prioritaire (vérifié au moment de reprendre).
    func soundStopped(_ bundle: String) {
        if interrupted?.by == bundle { scheduleComeback(after: 0.2) }
    }

    private func scheduleComeback(after: TimeInterval? = nil) {
        guard Settings.shared.autoResume, !micOpen else { return }
        comeback?.cancel()
        // Après RAW ou un aperçu, on reprend aussitôt, sans rien interroger.
        let quick = SoundWatch.watches(interrupted?.by ?? "")
        let work = DispatchWorkItem { [weak self] in
            if quick {
                guard let self, let cut = self.interrupted else { return }
                self.interrupted = nil
                self.active.remove(cut.by)
                Self.log("\(cut.by) s'est tu : reprise de \(cut.music)")
                return self.resume(cut.music)
            }
            NowQueue.sources { found in
                guard let self, let cut = self.interrupted, self.comeback?.isCancelled == false else { return }
                self.outputs.read()
                if found.contains(where: { $0.bundle != cut.music && $0.rate > 0 && self.outputs.sounds($0.bundle) }) { return }
                self.interrupted = nil
                self.active.remove(cut.by)
                Self.log("\(cut.by) s'est tu : reprise de \(cut.music)")
                self.resume(cut.music)
            }
        }
        comeback = work
        // Dans RAW on relance et arrête sans cesse : un court répit suffit.
        // Dans Ableton on arrête et on relance sans cesse : la musique attend un vrai silence.
        let wait = SoundWatch.studio(interrupted?.by ?? "") ? 8 : after ?? (quick ? 0.05 : 4.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func cancel() {
        waiting?.work.cancel()
        waiting = nil
    }

    private func silenceOthers(than app: String) {
        outputs.read()
        guard Settings.shared.oneAtATime, active.contains(app), outputs.sounds(app) else { return }
        // Hors des plateformes gérées (Apple Music, Deezer, Spotify et les autres lecteurs de musique), on ne regarde rien et on ne coupe rien
        // (YouTube, un navigateur, Ableton…) : sauf si « Vidéos et sites » (Expérimental) est allumé.
        let beyond = Settings.shared.otherSources
        guard beyond || IslandModel.isMusicApp(app) else { return }
        NowQueue.sources { [weak self] found in
            guard let self else { return }
            Self.log("\(app) démarre ; en face : \(found.map { "\($0.bundle) \($0.rate)" }.joined(separator: ", ")) \(studios.sorted().joined(separator: ", "))")
            if beyond { stopStudios(for: app) }
            for source in found where (beyond || IslandModel.isMusicApp(source.bundle)) && source.bundle != app && source.bundle != mutedApp && source.rate > 0 && outputs.sounds(source.bundle) {
                // Déjà en train de s'effacer (tu viens de changer de source).
                if Date().timeIntervalSince(paused[source.bundle] ?? .distantPast) < 1 { continue }
                leave(source.bundle, for: app)
            }
        }
    }

    private func stopStudios(for app: String) {
        let patience = SoundRules.patienceBeforeStudioStop(onlyHeard: SoundWatch.watches(app) && !SoundWatch.studio(app))
        guard patience > 0 else {
            for studio in studios where studio != app { stopStudio(studio, for: app) }
            return
        }
        guard !studios.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, active.contains(app) else { return }     // c'était un jingle : on ne touche à rien
            for studio in studios where studio != app { stopStudio(studio, for: app) }
        }
    }

    /// Ableton ou DaVinci : pas de commande « pause », mais Espace arrête leur lecture, même en arrière-plan.
    /// Une seule fois par lecture entendue : Espace est une bascule, un second la relancerait.
    private func stopStudio(_ bundle: String, for app: String) {
        guard studios.remove(bundle) != nil,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return }
        paused[bundle] = Date()
        active.remove(bundle)
        Self.log("\(app) démarre : \(bundle) arrêté (Espace)")
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 49, keyDown: down)
            event?.flags = []
            event?.postToPid(running.processIdentifier)
        }
    }

    /// `other` s'efface en fondu puis se met en pause, parce que `app` prend la suite.
    func leave(_ other: String, for app: String) {
        paused[other] = Date()
        active.remove(other)
        // Une musique coupée par une vidéo reviendra quand la vidéo s'arrête ;
        // après RAW (ou un aperçu), tout revient, vidéos comprises.
        if Self.music.contains(other) || SoundWatch.watches(app) {
            comeback?.cancel()
            interrupted = Self.music.contains(app) ? nil : (other, app)
        }
        Self.log("\(app) démarre : \(other) en pause")
        // Elle était peut-être encore en train de remonter (source changée deux fois de suite) :
        // sans ça, son son resterait coupé après la pause.
        AppVolume.shared.holding.remove(other)
        AppVolume.shared.fade(other, to: 0, over: 0.45) { [weak self] in self?.pause(other) }
    }

    private func pause(_ bundle: String) {
        paused[bundle] = Date()
        if let player = Player(rawValue: bundle), player.isRunning {
            AppleScript.run("tell application id \"\(player.rawValue)\" to pause")
        } else if bundle != DeezerPilot.bundle || !pauseDeezer() {
            // Le bouton de la page n'est là que si l'onglet de la vidéo est affiché.
            if !pauseFront(bundle) { PagePause.press(bundle) }
        }
        confirm(bundle, after: 0.6)
    }

    /// Dès que la pause est effective, on rend le son : la prochaine lecture s'entendra.
    private func confirm(_ bundle: String, after delay: TimeInterval, tries: Int = 3) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, AppVolume.shared.mutedApps.contains(bundle) else { return }
            NowQueue.sources { found in
                if found.contains(where: { $0.bundle == bundle && $0.rate > 0 }) && self.outputs.sounds(bundle) {
                    // Joue toujours, en silence : on réappuie (jamais une relance, voir PagePause).
                    if tries > 0 && !self.pauseFront(bundle) { PagePause.press(bundle) }
                    self.confirm(bundle, after: tries > 0 ? 1.0 : 3, tries: max(tries - 1, 0))
                } else {
                    AppVolume.shared.mute(bundle, false)
                    self.active.remove(bundle)
                }
            }
        }
    }

    /// Petit journal pour comprendre : ~/Library/Logs/Island.log
    static func log(_ text: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Island.log")
        let line = Data("\(ISO8601DateFormatter().string(from: Date()))  \(text)\n".utf8)
        if let file = try? FileHandle(forWritingTo: url) {
            // Au-delà de 1 Mo, on repart de zéro : le journal ne grossit pas sans fin.
            if let end = try? file.seekToEnd(), end > 1_000_000 { try? file.truncate(atOffset: 0) }
            try? file.write(contentsOf: line)
            try? file.close()
        } else {
            try? line.write(to: url)
        }
    }
}
