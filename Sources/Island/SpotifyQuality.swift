import Foundation

/// Le réglage de qualité de lecture de Spotify (fichier « prefs » de l'app) : sans perte quand il vaut 5.
/// Spotify n'écrit ce fichier qu'à certains moments : si le badge est en retard sur le réglage, c'est de là.
enum SpotifyQuality {
    private static var cached: (date: Date, value: Bool)?

    static var lossless: Bool {
        if let cached, Date().timeIntervalSince(cached.date) < 30 { return cached.value }
        var value = false
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Spotify/Users")
        for user in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] {
            guard let text = try? String(contentsOf: root.appendingPathComponent(user + "/prefs"), encoding: .utf8) else { continue }
            if text.contains("\naudio.play_bitrate_enumeration=5") || text.hasPrefix("audio.play_bitrate_enumeration=5") { value = true }
        }
        cached = (Date(), value)
        return value
    }
}
