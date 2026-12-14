import Foundation

// La source active du système (YouTube dans un navigateur, Music, VLC…), lue par
// mediaremote-adapter (BSD-3, dans vendor/). Il tourne dans le `perl` de macOS,
// qui a encore le droit d'utiliser MediaRemote, et écrit une ligne JSON à chaque
// changement. S'il ne marche plus après une mise à jour de macOS, Music et
// Spotify continuent de fonctionner par AppleScript.

final class SystemSource {
    /// Dernier état connu (vide : rien ne joue). Lu et écrit sur le fil principal.
    private(set) var info: [String: Any] = [:]
    var onChange: () -> Void = {}

    private var process: Process?
    private var buffer = Data()
    private var stopped = false
    private var failures = 0

    private var arguments: [String]? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let script = resources.appendingPathComponent("mediaremote-adapter.pl")
        let framework = resources.appendingPathComponent("MediaRemoteAdapter.framework")
        guard FileManager.default.fileExists(atPath: script.path) else { return nil }
        return [script.path, framework.path]
    }

    func start() {
        guard let arguments, !stopped else { return }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = arguments + ["stream", "--micros", "--debounce=100"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // Vide : le lecteur s'est arrêté. Sans retirer l'écoute, elle tournerait en boucle.
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { self?.restart() }
                return
            }
            self?.receive(data)
        }
        buffer = Data()
        try? process.run()
        self.process = process
    }

    func stop() {
        stopped = true
        process?.terminate()
    }

    /// Relancé quelques fois au plus : s'il ne marche pas, Music et Spotify restent lus par AppleScript.
    private func restart() {
        guard !stopped, failures < 5 else { return }
        failures += 1
        OneAtATime.log("lecteur du système arrêté : relance \(failures)")
        info = [:]
        onChange()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.start() }
    }

    /// Les lignes arrivent par morceaux : on attend le retour à la ligne.
    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<end)
            buffer.removeSubrange(buffer.startIndex...end)
            guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let payload = message["payload"] as? [String: Any] else { continue }
            let isDiff = message["diff"] as? Bool ?? false
            DispatchQueue.main.async { [self] in
                // « diff » : seuls les champs changés ; null = champ disparu.
                if !isDiff { info = [:] }
                for (key, value) in payload { info[key] = value is NSNull ? nil : value }
                onChange()
            }
        }
    }

    // MARK: - Commandes (2 lecture/pause, 4 suivant, 5 précédent)

    func send(_ command: Int) { run(["send", "\(command)"]) }
    func seek(to seconds: TimeInterval) { run(["seek", "\(Int(seconds * 1_000_000))"]) }

    private func run(_ command: [String]) {
        guard let arguments else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = arguments + command
        try? process.run()
    }
}
