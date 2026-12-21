import AppKit

// Le micro : la musique se met en pause quand il s'ouvre, puis repart (réglage « pause au micro »).
extension MediaPlayers {
    /// Les événements du son arrivent en rafale : une seule lecture des entrées, une seconde plus tard.
    func micSoon() {
        // Le premier événement part tout de suite (le micro qui s'ouvre doit couper la musique sans attendre) ; les suivants d'une rafale
        // sont regroupés : au plus une lecture des entrées toutes les 0,5 s.
        if Date().timeIntervalSince(micLast) > 0.5 { micLast = Date(); return micChanged() }
        guard !micPending else { return }
        micPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.micPending = false
            self?.micLast = Date()
            self?.micChanged()
        }
    }

    /// Dictée, message vocal, appel : la musique se met en pause, puis repart.
    func micChanged() {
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
            model.togglePlay(fadeOut: 0.25)              // un fondu court : la voix part tout de suite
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
}
