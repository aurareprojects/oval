import Foundation

/// Une seule musique à la fois : la dernière lancée gagne.
///
/// macOS n'envoie ses commandes qu'à l'application « en cours de lecture ». Quand
/// Apple Music démarre par-dessus YouTube (ou une autre app), on met donc Music en
/// pause le temps que le système redonne la main à l'autre, on la met en pause,
/// puis on relance Music.
final class OneAtATime {
    private let system: SystemSource
    private var other: String?          // l'autre application qui joue
    private var musicPlaying = false
    private var working = false
    private var waitingForStart: (source: String, item: DispatchWorkItem)?

    init(system: SystemSource) {
        self.system = system
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(Player.music.notification), object: nil, queue: .main
        ) { [weak self] in self?.music($0.userInfo?["Player State"] as? String == "Playing") }
        // Music jouait peut-être déjà avant le lancement d'Island.
        if Player.music.isRunning {
            AppleScript.run("tell application id \"com.apple.Music\" to get player state as text") { [weak self] in
                if $0 == "playing" { self?.musicPlaying = true }
            }
        }
    }

    private var source: String? {
        system.info["parentApplicationBundleIdentifier"] as? String ?? system.info["bundleIdentifier"] as? String
    }
    private var sourcePlaying: Bool { system.info["playing"] as? Bool ?? false }

    /// À chaque changement signalé par le système.
    func systemChanged() {
        guard !working, let source, source != Player.music.rawValue else { return }
        if !sourcePlaying {
            if other == source { other = nil }
            cancelStart()
            return
        }
        // Un navigateur envoie plusieurs nouvelles d'affilée : on ne repart pas de zéro.
        guard other != source, waitingForStart?.source != source else { return }
        // Un bruit de notification ne doit pas couper la musique : on attend 1,5 s.
        cancelStart()
        let start = DispatchWorkItem { [weak self] in
            guard let self else { return }
            waitingForStart = nil
            guard self.source == source, sourcePlaying, Settings.shared.oneAtATime else { return }
            other = source
            if musicPlaying {
                log("\(source) démarre : Music en pause")
                musicCommand("pause")
            }
        }
        waitingForStart = (source, start)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: start)
    }

    private func cancelStart() {
        waitingForStart?.item.cancel()
        waitingForStart = nil
    }

    private func music(_ playing: Bool) {
        guard !working else { return }
        let started = playing && !musicPlaying
        musicPlaying = playing
        if started { cancelStart() }
        guard started, let other, Settings.shared.oneAtATime else { return }
        working = true
        log("Music démarre alors que \(other) joue")
        musicCommand("pause")
        waitForOther(other, tries: 15)
    }

    /// Attend que le système redonne la main à `bundle` (1,5 s au plus).
    private func waitForOther(_ bundle: String, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
            if source == bundle, sourcePlaying {
                system.send(1)          // pause (jamais « lecture/pause », qui pourrait relancer)
                log("\(bundle) mis en pause")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.resumeMusic() }
            } else if tries > 0 {
                waitForOther(bundle, tries: tries - 1)
            } else {
                log("\(bundle) non repris (source du système : \(source ?? "aucune"), joue : \(sourcePlaying))")
                resumeMusic()
            }
        }
    }

    private func resumeMusic() {
        other = nil
        musicCommand("play")
        // Les annonces de Music liées à notre pause et reprise sont ignorées.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.working = false }
    }

    private func musicCommand(_ command: String) {
        guard Player.music.isRunning else { return }
        AppleScript.run("tell application id \"com.apple.Music\" to \(command)")
    }

    /// Petit journal pour comprendre : ~/Library/Logs/Island.log
    private func log(_ text: String) {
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
