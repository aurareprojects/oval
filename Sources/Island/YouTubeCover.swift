import AppKit

/// Un navigateur ne donne à macOS qu'une miniature minuscule (150 × 83 px pour YouTube).
/// On retrouve la vidéo par la recherche de YouTube (même titre ET même chaîne, sinon rien)
/// et on prend sa grande image. L'onglet ne suffit pas : avec le petit lecteur, il s'appelle « YouTube ».
enum YouTubeCover {
    private static var found: [String: NSImage] = [:]       // « chaîne|titre » -> grande image
    private static var asked = Set<String>()
    private static var videos: [String: String] = [:]       // « chaîne|titre » -> identifiant

    /// La vidéo reconnue pour ce titre (rien : pas YouTube, ou pas encore trouvée).
    static func video(title: String, channel: String) -> String? { videos["\(channel)|\(title)"] }

    /// La grande image si on l'a ; sinon on la demande, et `arrived` prévient.
    static func image(title: String, channel: String, small: NSImage?, arrived: @escaping () -> Void) -> NSImage? {
        let key = "\(channel)|\(title)"
        if let image = found[key] { return image }
        // Seulement une petite image en 16/9 : la forme des miniatures de YouTube.
        guard !channel.isEmpty, let small = small?.representations.first, small.pixelsWide < 400,
              Double(small.pixelsWide) > 1.5 * Double(small.pixelsHigh), !asked.contains(key) else { return nil }
        if asked.count > 50 { asked = []; found = [:]; videos = [:] }
        asked.insert(key)
        search(title, channel) { id in
            videos[key] = id
            load(id, ["maxresdefault", "hq720"]) {
                found[key] = $0
                arrived()
            }
        }
        return nil
    }

    /// Sans compte ni cookies : la même recherche que le site.
    private static func search(_ title: String, _ channel: String, then: @escaping (String) -> Void) {
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let client = ["clientName": "WEB", "clientVersion": "2.20250101.00.00",
                      "hl": Locale.current.language.languageCode?.identifier ?? "fr",
                      "gl": Locale.current.region?.identifier ?? "FR"]
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["context": ["client": client],
                                                                        "query": "\(title) \(channel)"])
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) else { return }
            if let id = find(json, title, channel) { DispatchQueue.main.async { then(id) } }
        }.resume()
    }

    /// Cherche dans la réponse la vidéo qui porte exactement ce titre, de cette chaîne.
    private static func find(_ node: Any, _ title: String, _ channel: String) -> String? {
        if let list = node as? [Any] { return list.lazy.compactMap { find($0, title, channel) }.first }
        guard let object = node as? [String: Any] else { return nil }
        if let video = object["videoRenderer"] as? [String: Any], let id = video["videoId"] as? String {
            func text(_ key: String) -> String {
                let runs = (video[key] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                return runs.compactMap { $0["text"] as? String }.joined()
            }
            return same(text("title"), title) && same(text("ownerText"), channel) ? id : nil
        }
        return object.values.lazy.compactMap { find($0, title, channel) }.first
    }

    /// Les espaces insécables et les majuscules ne comptent pas.
    private static func same(_ a: String, _ b: String) -> Bool {
        func plain(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
        return plain(a) == plain(b)
    }

    /// La plus grande d'abord ; une vidéo ancienne ne l'a pas toujours.
    private static func load(_ id: String, _ names: [String], then: @escaping (NSImage) -> Void) {
        guard let name = names.first, let url = URL(string: "https://i.ytimg.com/vi/\(id)/\(name).jpg") else { return }
        URLSession.shared.dataTask(with: url) { data, response, _ in
            let image = (response as? HTTPURLResponse)?.statusCode == 200 ? data.flatMap(NSImage.init(data:)) : nil
            DispatchQueue.main.async {
                guard let image else { return load(id, Array(names.dropFirst()), then: then) }
                then(image)
            }
        }.resume()
    }
}
