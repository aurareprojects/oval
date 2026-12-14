import AppKit

/// Les autres sources : ce qui est en pause et qu'on peut reprendre d'un clic.
struct OtherSource: Equatable { let bundle, name, title: String }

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
                return OtherSource(bundle: source.bundle, name: Self.name(source.bundle), title: source.title)
            }.sorted { $0.name < $1.name }
            if list != model.others { model.others = list }
        }
    }

    private func canResume(_ bundle: String) -> Bool {
        if let player = Player(rawValue: bundle) { return player.isRunning }
        if bundle == DeezerPilot.bundle { return deezer.connected }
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
        let title = model.others.first { $0.bundle == bundle }?.title ?? ""
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            AppVolume.shared.fadeIn(bundle)
            if let player = Player(rawValue: bundle) {
                AppleScript.run("tell application id \"\(player.rawValue)\" to play")
            } else if bundle == DeezerPilot.bundle {
                deezer.resume()
            } else {
                PagePause.play(bundle, title: title)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 1.2) { [weak self] in self?.refreshOthers() }
    }
}
