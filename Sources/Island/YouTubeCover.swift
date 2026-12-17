import AppKit

/// Un navigateur ne donne à macOS qu'une miniature minuscule (150 × 83 px pour YouTube).
/// On retrouve la vidéo par la recherche de YouTube (même chaîne, et même titre ou même durée, sinon rien)
/// et on prend sa grande image. L'onglet ne suffit pas : avec le petit lecteur, il s'appelle « YouTube ».
enum YouTubeCover {
    private static var found: [String: NSImage] = [:]       // « chaîne|titre » -> grande image
    private static var asked: [String: Date] = [:]          // quand on a demandé (un échec se retente)
    private static var videos: [String: String] = [:]       // « chaîne|titre » -> identifiant

    // Demandé hors du fil de l'interface, rempli sur celui-ci : un seul à la fois.
    private static let lock = NSLock()

    /// La vidéo reconnue pour ce titre (rien : pas YouTube, ou pas encore trouvée).
    static func video(title: String, channel: String) -> String? { lock.withLock { videos["\(channel)|\(title)"] } }

    /// La grande image si on l'a ; sinon on la demande, et `arrived` prévient.
    static func image(title: String, channel: String, duration: Double, small: NSImage?, arrived: @escaping () -> Void) -> NSImage? {
        let key = "\(channel)|\(title)"
        lock.lock()
        defer { lock.unlock() }
        if let image = found[key] { return image }
        // Seulement une petite image en 16/9 : la forme des miniatures de YouTube.
        guard !channel.isEmpty, let small = small?.representations.first, small.pixelsWide < 400,
              Double(small.pixelsWide) > 1.5 * Double(small.pixelsHigh),
              Date().timeIntervalSince(asked[key] ?? .distantPast) > 60 else { return nil }
        if asked.count > 50 { asked = [:]; found = [:]; videos = [:] }
        asked[key] = Date()
        // YouTube traduit les titres selon la langue demandée : on essaie la tienne, puis le
        // français et l'anglais, car le navigateur n'est pas forcément dans celle du Mac.
        let preferred = Locale.preferredLanguages.map { String($0.prefix(2)) }
        search(title, channel, duration, languages: (preferred + ["fr", "en"]).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }) { id in
            lock.withLock { videos[key] = id }
            load(id, ["maxresdefault", "hq720"]) { image in
                lock.withLock { found[key] = image }
                arrived()
            }
        }
        return nil
    }

    /// L'identifiant de cette vidéo, cherché au besoin. `nil` : rien trouvé en 8 secondes.
    static func find(title: String, channel: String, then: @escaping (String?) -> Void) {
        if let known = video(title: title, channel: channel) { return then(known) }
        var answered = false        // lu et écrit sur le fil de l'interface seulement
        func answer(_ id: String?) { guard !answered else { return }; answered = true; then(id) }
        let preferred = Locale.preferredLanguages.map { String($0.prefix(2)) }
        search(title, channel, 0, languages: (preferred + ["fr", "en"]).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }) { answer($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { answer(nil) }
    }

    /// Sans compte ni cookies : la même recherche que le site, langue après langue.
    private static func search(_ title: String, _ channel: String, _ duration: Double, languages: [String],
                               then: @escaping (String) -> Void) {
        guard let language = languages.first else { return }
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let client = ["clientName": "WEB", "clientVersion": "2.20250101.00.00",
                      "hl": language, "gl": Locale.current.region?.identifier ?? "FR"]
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["context": ["client": client],
                                                                        "query": "\(title) \(channel)"])
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) else { return }
            var videos: [(id: String, title: String, channel: String, seconds: Int)] = []
            collect(json, into: &videos)
            let ours = videos.filter { same($0.channel, channel) }
            // Le même titre ; sinon (titre traduit) la même durée, à une seconde près.
            let match = ours.first { same($0.title, title) }
                ?? ours.first { duration > 0 && abs(Double($0.seconds) - duration) <= 1 }
            DispatchQueue.main.async {
                if let match { then(match.id) }
                else { search(title, channel, duration, languages: Array(languages.dropFirst()), then: then) }
            }
        }.resume()
    }

    /// Toutes les vidéos de la réponse.
    private static func collect(_ node: Any, into videos: inout [(id: String, title: String, channel: String, seconds: Int)]) {
        if let list = node as? [Any] { return list.forEach { collect($0, into: &videos) } }
        guard let object = node as? [String: Any] else { return }
        if let video = object["videoRenderer"] as? [String: Any], let id = video["videoId"] as? String {
            func text(_ key: String) -> String {
                let runs = (video[key] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                return runs.compactMap { $0["text"] as? String }.joined()
            }
            // « 13:00 » ou « 1:02:03 » → secondes.
            let length = (video["lengthText"] as? [String: Any])?["simpleText"] as? String ?? ""
            let seconds = length.split(whereSeparator: { $0 == ":" || $0 == "." }).reduce(0) { $0 * 60 + (Int($1) ?? 0) }
            videos.append((id, text("title"), text("ownerText"), seconds))
        } else {
            object.values.forEach { collect($0, into: &videos) }
        }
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
