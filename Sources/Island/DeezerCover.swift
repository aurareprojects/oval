import AppKit

/// macOS ne reçoit de Deezer qu'une petite pochette : la grande est demandée à sa
/// recherche publique (titre et artiste, sans compte). Même titre et même artiste, sinon rien.
enum DeezerCover {
    private static var found: [String: NSImage] = [:]
    private static var asked: [String: Date] = [:]
    private static let lock = NSLock()

    static func image(title: String, artist: String, arrived: @escaping () -> Void) -> NSImage? {
        let key = "\(artist)|\(title)"
        lock.lock()
        defer { lock.unlock() }
        if let image = found[key] { return image }
        guard !title.isEmpty, Date().timeIntervalSince(asked[key] ?? .distantPast) > 60 else { return nil }
        if asked.count > 50 { asked = [:]; found = [:] }
        asked[key] = Date()

        var url = URLComponents(string: "https://api.deezer.com/search")!
        url.queryItems = [URLQueryItem(name: "q", value: "\(Text_.plain(artist)) \(Text_.plain(title))"),
                          URLQueryItem(name: "limit", value: "15")]
        URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 8)) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let match = (json?["data"] as? [[String: Any]] ?? []).first {
                let name = Text_.plain(($0["artist"] as? [String: Any])?["name"] as? String ?? "")
                return Text_.plain($0["title"] as? String ?? "") == Text_.plain(title)
                    && !name.isEmpty && (Text_.plain(artist).contains(name) || name.contains(Text_.plain(artist)))
            }
            guard let address = (match?["album"] as? [String: Any])?["cover_xl"] as? String, address.hasPrefix("https://"),
                  let picture = URL(string: address) else { return }
            URLSession.shared.dataTask(with: picture) { data, _, _ in
                guard let image = data.flatMap(NSImage.init(data:)) else { return }
                lock.withLock { found[key] = image }
                DispatchQueue.main.async { arrived() }
            }.resume()
        }.resume()
        return nil
    }
}
