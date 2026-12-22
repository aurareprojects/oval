import AppKit

/// Pochettes de la liste données par une adresse (Deezer) : téléchargées une fois, gardées, puis on prévient
/// l'îlot et les téléphones pour qu'ils se redessinent.
enum ArtFetch {
    private static var cache: [String: Data] = [:]
    private static var pending: Set<String> = []
    private static var attempts: [String: Int] = [:]      // essais ratés par adresse (trois au plus)
    /// Adresse de pochette trouvée pour « titre|artiste » ("" : cherchée, rien trouvé).
    private static var found: [String: String] = [:]

    /// La pochette d'une ligne de la liste, quoi qu'il arrive : celle que l'app donne, sinon son adresse,
    /// sinon (radio, mix, Flow : souvent ni l'une ni l'autre) on la cherche par titre et artiste chez Deezer puis Apple.
    static func data(for item: NowQueue.Item) -> Data? {
        if let art = item.art { return art }
        if !item.artURL.isEmpty, let art = data(item.artURL) { return art }
        if !item.artURL.isEmpty, attempts[item.artURL, default: 0] < 3 { return nil }      // en route
        let key = item.title + "|" + item.artist
        if let address = found[key] { return address.isEmpty ? nil : data(address) }
        guard !item.title.isEmpty, !pending.contains(key) else { return nil }
        pending.insert(key)
        search(item.title, item.artist) { address in
            pending.remove(key)
            if found.count > 500 { found = [:] }
            found[key] = address ?? ""
            if address != nil { onLoad() }
        }
        return nil
    }

    private static func search(_ title: String, _ artist: String, _ done: @escaping (String?) -> Void) {
        let q = "\(title) \(artist)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        func ask(_ address: String, _ read: @escaping ([String: Any]) -> [(String, String, String)], _ next: @escaping () -> Void) {
            guard let url = URL(string: address) else { return next() }
            URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                let hit = read(json).first { same($0.0, title) && same($0.1, artist) && !$0.2.isEmpty }
                DispatchQueue.main.async { if let hit { done(hit.2) } else { next() } }
            }.resume()
        }
        ask("https://api.deezer.com/search?limit=15&q=" + q, { json in
            (json["data"] as? [[String: Any]] ?? []).map {
                ($0["title"] as? String ?? "", ($0["artist"] as? [String: Any])?["name"] as? String ?? "", ($0["album"] as? [String: Any])?["cover_medium"] as? String ?? "")
            }
        }) {
            ask("https://itunes.apple.com/search?entity=song&limit=15&term=" + q, { json in
                (json["results"] as? [[String: Any]] ?? []).map {
                    ($0["trackName"] as? String ?? "", $0["artistName"] as? String ?? "", ($0["artworkUrl100"] as? String ?? "").replacingOccurrences(of: "100x100", with: "250x250"))
                }
            }) { done(nil) }
        }
    }

    /// Même titre ou même artiste, sans les accents, la casse ni les « (feat. …) » ; l'un peut être plus long que l'autre.
    private static func same(_ a: String, _ b: String) -> Bool {
        func plain(_ s: String) -> String {
            let bare = s.replacingOccurrences(of: #"[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
            return String(bare.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
        }
        let x = plain(a), y = plain(b)
        return !x.isEmpty && !y.isEmpty && (x.contains(y) || y.contains(x))
    }

    /// Posé au démarrage : redessiner l'îlot et renvoyer la liste aux téléphones.
    static var onLoad: () -> Void = {}

    /// Les octets de l'image si on les a déjà ; sinon lance le téléchargement et rend `nil`.
    static func data(_ address: String) -> Data? {
        // La démo du site donne ses pochettes en fichiers.
        if Parts.on, let url = URL(string: address), url.isFileURL { return try? Data(contentsOf: url) }
        guard let host = URL(string: address)?.host, host.hasSuffix("dzcdn.net") || host.hasSuffix("mzstatic.com") || host.hasSuffix("scdn.co") else { return nil }
        if let data = cache[address] { return data }
        guard !pending.contains(address), attempts[address, default: 0] < 3, let url = URL(string: address) else { return nil }
        pending.insert(address)
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
            DispatchQueue.main.async {
                pending.remove(address)
                guard let data, NSImage(data: data) != nil else {
                    // Raté (réseau, trop de demandes d'un coup) : on réessaie dans deux secondes, trois fois au plus.
                    attempts[address, default: 0] += 1
                    if attempts[address]! < 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { onLoad() } }
                    return
                }
                if cache.count > 300 { cache = [:] }
                cache[address] = data
                onLoad()
            }
        }.resume()
        return nil
    }
}
