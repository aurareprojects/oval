import Foundation

/// « À suivre » de Spotify : seulement les titres que tu as ajoutés à la file (la suite de
/// la playlist n'est écrite nulle part). Le titre, l'artiste et la pochette viennent de la
/// page publique du morceau.
final class SpotifyQueue {
    private struct Song { let title, artist, art: String }
    private let work = DispatchQueue(label: "island.spotify.queue")
    private let files = SpotifyLikes()                      // lu sur `work` seulement
    private var songs: [String: Song] = [:]

    /// La réponse arrive sur le fil principal. Le premier élément est le titre en cours.
    func read(then: @escaping (NowQueue.State) -> Void) {
        work.async { [self] in
            let added = files.added()
            added.map(\.uri).filter { songs[$0] == nil }.forEach { songs[$0] = Self.look(up: $0) }
            var state = NowQueue.State()
            state.items = [NowQueue.Item(key: "current", title: "", artist: "", art: nil, manual: false)]
                + added.map {
                    let song = songs[$0.uri]
                    return NowQueue.Item(key: "spotify:\($0.uid)", title: song?.title ?? "Titre ajouté",
                                         artist: song?.artist ?? "", art: nil, manual: true, artURL: song?.art ?? "")
                }
            DispatchQueue.main.async { then(state) }
        }
    }

    private static func look(up uri: String) -> Song? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[1] == "track", parts[2].allSatisfy({ $0.isLetter || $0.isNumber }),
              let url = URL(string: "https://open.spotify.com/track/\(parts[2])"),
              let data = try? Data(contentsOf: url) else { return nil }
        let html = String(decoding: data, as: UTF8.self)
        func meta(_ name: String) -> String {
            guard let found = html.range(of: "(?<=property=\"og:\(name)\" content=\")[^\"]*", options: .regularExpression)
            else { return "" }
            return CFXMLCreateStringByUnescapingEntities(nil, String(html[found]) as CFString, nil) as String
        }
        let title = meta("title"), art = meta("image")
        guard !title.isEmpty else { return nil }
        // « Artiste · Album · Song · 2026 »
        return Song(title: title, artist: meta("description").components(separatedBy: " · ").first ?? "",
                    art: art.hasPrefix("https://") ? art : "")
    }
}
