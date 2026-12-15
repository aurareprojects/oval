import AppKit

/// Les autres sources : ce qui est en pause et qu'on peut reprendre d'un clic.
struct OtherSource: Equatable { let bundle, name, title, artist: String }

extension MediaPlayers {
    /// Relit la liste des apps qu'on sait relancer (sans celle affichée).
    func refreshOthers() {
        NowQueue.sources { [weak self] found in
            guard let self else { return }
            outputs.read()
            let shown = model.track?.bundleID ?? ""
            let list: [OtherSource] = found.compactMap { source in
                // En « lecture » sans aucun son ici : elle joue sur un autre appareil.
                guard source.bundle != shown, !(source.rate > 0 && !self.outputs.sounds(source.bundle)),
                      self.canResume(source.bundle) else { return nil }
                return OtherSource(bundle: source.bundle, name: Self.name(source.bundle), title: source.title, artist: source.artist)
            }.sorted { $0.name < $1.name }
            if list != model.others { model.others = list }
        }
    }

    private func canResume(_ bundle: String) -> Bool {
        if let player = Player(rawValue: bundle) { return player.isRunning }
        if bundle == DeezerPilot.bundle { return deezer.connected || AXIsProcessTrusted() }
        return PagePause.browsers.contains(bundle) && AXIsProcessTrusted()
    }

    private static func name(_ bundle: String) -> String {
        if let player = Player(rawValue: bundle) { return player.name }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.localizedName ?? bundle
    }

    /// Relance cette source ; « une seule musique à la fois » coupe alors l'autre.
    func play(_ bundle: String) {
        oneAtATime.allow(bundle)
        // Celle qu'on quitte s'efface tout de suite ; la nouvelle monte ensuite.
        var wait = 0.0
        if let old = model.track, old.isPlaying, old.bundleID != bundle, Settings.shared.oneAtATime {
            // Un navigateur ne se met en pause qu'AVANT que la suivante ne prenne sa place
            // chez macOS : on attend alors la fin de son fondu, et que l'ordre soit arrivé.
            wait = isFront(old.bundleID) && old.player == nil ? 0.8 : 0.35
            oneAtATime.leave(old.bundleID, for: bundle)
        }
        let other = model.others.first { $0.bundle == bundle }
        var title = other?.title ?? "", artist = other?.artist ?? ""
        // Apple Music oublie son titre quand on le quitte : on reprend celui qu'on a retenu.
        if title.isEmpty, bundle == Player.music.rawValue, let last = UserDefaults.standard.stringArray(forKey: "lastMusic") {
            (title, artist) = (last[0], last[1])
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            AppVolume.shared.fadeIn(bundle)
            if let player = Player(rawValue: bundle) {
                if player == .music { Self.playMusic(title: title, artist: artist) }
                else { AppleScript.run("tell application id \"\(player.rawValue)\" to play") }
            } else if bundle == DeezerPilot.bundle {
                deezer.resume()
            } else {
                Self.playPage(bundle, title: title, artist: artist)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 1.2) { [weak self] in self?.refreshOthers() }
    }

    /// Apple Music « arrêté » (rien de chargé) ignore « play » : on relance alors le dernier
    /// titre depuis la bibliothèque. S'il n'y est pas, on montre Music pour choisir.
    private static func playMusic(title: String, artist: String) {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        AppleScript.run("""
            tell application id "com.apple.Music"
                if player state is not stopped then
                    play
                else
                    set found to (tracks of library playlist 1 whose name is \(quoted(title)) and artist is \(quoted(artist)))
                    if found is {} then
                        activate
                    else
                        play item 1 of found
                    end if
                end if
            end tell
            """)
    }

    /// Une vidéo de navigateur : macOS n'a pas d'ordre qui la vise quand une autre app a joué
    /// après elle. Si son onglet est caché, on l'affiche le temps d'appuyer sur « Lecture »,
    /// puis on remet l'onglet et l'app d'avant.
    private static func playPage(_ bundle: String, title: String, artist: String) {
        // D'abord sans rien bouger, seulement si la fenêtre montre déjà cette vidéo.
        PagePause.play(bundle, title: title, onlyTitled: true) { done in
            guard !done else { return }
            let front = NSWorkspace.shared.frontmostApplication
            OpenSource.show(bundle, title: title, artist: artist) { previous in
                guard let previous else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    AppVolume.shared.fadeIn(bundle)
                    PagePause.play(bundle, title: title, tries: 4) { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            OpenSource.back(bundle, to: previous)
                            front?.activate()
                        }
                    }
                }
            }
        }
    }
}
