import AppKit
import SwiftUI

// Les commandes du lecteur : lecture, pause, suivant, mélange, répétition, favori, barre.
extension IslandModel {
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
            audio.fadeIn(bundle, over: 0.32)
            command("play", code: 0) { $0.isPlaying = true }
            return
        }
        var shown = t
        shown.position = t.position(at: Date())
        shown.updatedAt = Date()
        shown.isPlaying = false
        track = shown                       // le bouton change tout de suite
        audio.holding.insert(bundle)
        let fadeStart = Date()
        audio.fade(bundle, to: 0, over: fadeOut) { [weak self] in
            guard let self else { return }
            OneAtATime.log("fondu fini, pause envoyée à \(bundle) (\(Int(-fadeStart.timeIntervalSinceNow * 1000)) ms après la demande)")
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
