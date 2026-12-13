import AppKit

/// Un lien partagé depuis Apple Music sur le téléphone (« Partager → Island »).
/// Le téléphone ne lit rien : Apple n'a donc aucune lecture à couper sur le Mac.
enum SharedLink {
    /// `songs` : ce qu'on a trouvé dans la bibliothèque, à jouer. `message` : à dire au téléphone.
    static func open(_ text: String, then: @escaping (_ songs: [Song], _ message: String) -> Void) {
        guard let link = URLComponents(string: text), link.scheme == "https", link.host == "music.apple.com"
        else { return then([], "Ce n'est pas un lien Apple Music.") }

        // …/fr/album/nom/123?i=456 (un titre), …/fr/album/nom/123, …/fr/song/nom/456, …/playlist/…
        let parts = link.path.split(separator: "/").map(String.init)
        let country = parts.first.flatMap { $0.count == 2 ? $0 : nil } ?? "fr"
        let song = link.queryItems?.first { $0.name == "i" }?.value
        let isAlbum = song == nil && parts.contains("album")
        guard let id = song ?? ((parts.contains("song") || isAlbum) ? parts.last : nil),
              !id.isEmpty, id.allSatisfy(\.isNumber)
        else {
            show(link)
            return then([], "Ouvert dans Music sur le Mac : clique sur lecture.")
        }

        catalog(id, country: country, album: isAlbum) { wanted in
            guard !wanted.isEmpty else { return then([], "Titre introuvable chez Apple.") }
            var found: [Int: Song] = [:]
            var left = wanted.count
            for (index, track) in wanted.enumerated() {
                Library.match(title: track.title, artist: track.artist, album: track.album) { match in
                    found[index] = match
                    left -= 1
                    guard left == 0 else { return }
                    let songs = found.sorted { $0.key < $1.key }.map(\.value)
                    if let first = songs.first {
                        then(songs, isAlbum ? "\(first.album) : \(songs.count) titre\(songs.count > 1 ? "s" : "") sur le Mac"
                                            : "\(first.title) : joué sur le Mac")
                    } else {
                        show(link)
                        then([], "Pas dans ta bibliothèque : ouvert sur le Mac, clique sur lecture.")
                    }
                }
            }
        }
    }

    private static func show(_ link: URLComponents) {
        var link = link
        link.scheme = "music"
        if let url = link.url { NSWorkspace.shared.open(url) }
    }

    /// Titre et artiste d'après le numéro du lien (catalogue public d'Apple).
    private static func catalog(_ id: String, country: String, album: Bool,
                                then: @escaping ([(title: String, artist: String, album: String)]) -> Void) {
        struct Result: Decodable {
            struct Item: Decodable { let wrapperType, trackName, artistName, collectionName: String? }
            let results: [Item]
        }
        var url = URLComponents(string: "https://itunes.apple.com/lookup")!
        url.queryItems = [.init(name: "id", value: id), .init(name: "country", value: country)]
        if album { url.queryItems?.append(.init(name: "entity", value: "song")) }
        URLSession.shared.dataTask(with: url.url!) { data, _, _ in
            let items = data.flatMap { try? JSONDecoder().decode(Result.self, from: $0) }?.results ?? []
            let tracks = items.filter { $0.wrapperType == "track" }.compactMap { item in
                item.trackName.map { (title: $0, artist: item.artistName ?? "", album: item.collectionName ?? "") }
            }
            DispatchQueue.main.async { then(tracks) }
        }.resume()
    }
}
