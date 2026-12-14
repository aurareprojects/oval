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
    private let browser = BrowserBridge()

    init(outputs: AudioOutputs, pauseDeezer: @escaping () -> Bool) {
        self.outputs = outputs
        self.pauseDeezer = pauseDeezer
    }

    /// À chaque nouvelle de la source mise en avant. `here` : elle joue bien sur ce Mac.
    func observe(_ app: String, playing: Bool, sounds: Bool, here: Bool) {
        // Au lancement d'Island, ce qui joue déjà ne coupe rien.
        let launching = !started
        started = true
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
                } else if source.bundle == BrowserBridge.bundle && browser.pause() {
                } else if source.bundle != DeezerPilot.bundle || !pauseDeezer() {
                    Self.log("\(app) démarre : \(source.bundle) ne peut pas être mis en pause")
                    continue
                }
                paused[source.bundle] = Date()
                active.remove(source.bundle)
                Self.log("\(app) démarre : \(source.bundle) en pause")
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
