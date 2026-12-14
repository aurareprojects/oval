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
        AppVolume.shared.mute(bundle, true)          // on repart de zéro, puis fondu
        if let player = Player(rawValue: bundle) {
            AppleScript.run("tell application id \"\(player.rawValue)\" to play")
        } else if bundle == DeezerPilot.bundle {
            deezer.resume()
        } else {
            PagePause.play(bundle, title: model.others.first { $0.bundle == bundle }?.title ?? "")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            AppVolume.shared.fade(bundle, to: 1, over: 0.35)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.refreshOthers() }
    }
}
