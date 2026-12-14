import Foundation

/// Une seule musique à la fois : quand une autre app (YouTube…) démarre, Apple
/// Music se met en pause. L'inverse n'est pas encore possible : macOS n'envoie ses
/// commandes qu'à l'application « en cours de lecture », qui est alors Music.
final class OneAtATime {
    private let system: SystemSource
    private var other: String?          // l'autre application qui joue
    private var musicPlaying = false
    private var waitingForStart: (source: String, item: DispatchWorkItem)?

    private let sounds: (String) -> Bool

    init(system: SystemSource, sounds: @escaping (String) -> Bool) {
        self.system = system
        self.sounds = sounds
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
        guard let source, source != Player.music.rawValue else { return }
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
            // Ce qui joue sur un autre appareil ne doit rien couper sur le Mac.
            guard sounds(source) else { return }
            other = source
            if musicPlaying {
                Self.log("\(source) démarre : Music en pause")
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
        let started = playing && !musicPlaying
        musicPlaying = playing
        if started { cancelStart() }
        // Music démarre par-dessus une autre app : macOS ne permet plus de lui parler
        // (essayé : mettre Music en pause ne redonne pas la main). On le note seulement.
        if started, let other { Self.log("Music démarre alors que \(other) joue encore") }
    }

    private func musicCommand(_ command: String) {
        guard Player.music.isRunning else { return }
        AppleScript.run("tell application id \"com.apple.Music\" to \(command)")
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
