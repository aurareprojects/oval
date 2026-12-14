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
    private var started = false
    private let outputs: AudioOutputs

    private let pauseDeezer: () -> Bool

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
        if playing { AppVolume.shared.mute(app, false) }
        guard playing, here else {
            active.remove(app)
            if waiting?.app == app { cancel() }
            return
        }
        // Sans son (blanc entre deux titres) : on ne change pas d'avis.
        guard sounds, !active.contains(app) else { return }
        if let date = paused[app], Date().timeIntervalSince(date) < Self.quiet { return }
        active.insert(app)
        guard !launching else { return }
        cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.waiting = nil
            self?.silenceOthers(than: app)
        }
        waiting = (app, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    private func cancel() {
        waiting?.work.cancel()
        waiting = nil
    }

    private func silenceOthers(than app: String) {
        outputs.read()
        guard Settings.shared.oneAtATime, active.contains(app), outputs.sounds(app) else { return }
        NowQueue.sources { [weak self] found in
            guard let self else { return }
            for source in found where source.bundle != app && source.rate > 0 && outputs.sounds(source.bundle) {
                // Seulement ce qu'on sait viser : un ordre général irait à l'app qui vient de démarrer.
                if let player = Player(rawValue: source.bundle), player.isRunning {
                    AppleScript.run("tell application id \"\(player.rawValue)\" to pause")
                } else if source.bundle != DeezerPilot.bundle || !pauseDeezer() {
                    // Une page web ou une app qu'on ne commande pas : son coupé tout de
                    // suite, puis on tente la pause comme un clic.
                    silence(source.bundle)
                    continue
                }
                paused[source.bundle] = Date()
                active.remove(source.bundle)
                Self.log("\(app) démarre : \(source.bundle) en pause")
            }
        }
    }

    private func silence(_ bundle: String) {
        AppVolume.shared.mute(bundle, true)
        Self.log("\(bundle) : son coupé")
        PagePause.press(bundle)
        confirm(bundle, after: 1.2)
    }

    /// Dès que la pause est effective, on rend le son : la prochaine lecture s'entendra.
    private func confirm(_ bundle: String, after delay: TimeInterval, tries: Int = 3) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, AppVolume.shared.mutedApps.contains(bundle) else { return }
            NowQueue.sources { found in
                if found.contains(where: { $0.bundle == bundle && $0.rate > 0 }) && self.outputs.sounds(bundle) {
                    // Joue toujours, en silence : on réappuie (jamais une relance, voir PagePause).
                    if tries > 0 { PagePause.press(bundle) }
                    self.confirm(bundle, after: tries > 0 ? 1.2 : 3, tries: max(tries - 1, 0))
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
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: line)
            try? file.close()
        } else {
            try? line.write(to: url)
        }
    }
}
