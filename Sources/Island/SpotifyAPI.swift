import AppKit
import CryptoKit
import Network
import Security

/// Le compte Spotify de l'artiste, par l'API officielle (connexion PKCE : aucun secret dans l'app).
/// Éteint tant que le compte n'est pas connecté ; aucune requête sans demande de l'îlot (liste ouverte, recherche, lancement).
final class SpotifyAPI: ObservableObject {
    static let shared = SpotifyAPI()
    static let clientID = "c4c5781a299648cd8667628d1e957784"
    static let redirect = "http://127.0.0.1:8888/callback"
    private static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing"

    @Published private(set) var connected: Bool
    @Published private(set) var connecting = false
    @Published private(set) var failure = ""
    /// Où Spotify joue vraiment : « Computer » ou « Smartphone » (vide : on ne sait pas). Android montre une session « en lecture »
    /// même quand le son sort du Mac (Spotify Connect) : seul Spotify sait quel appareil joue.
    @Published private(set) var activeType = ""
    func refreshActive() {
        call("GET", "/me/player") { [weak self] json in
            self?.activeType = ((json as? [String: Any])?["device"] as? [String: Any])?["type"] as? String ?? ""
        }
    }

    /// Prévient l'autre appareil quand le compte change (jeton de renouvellement ; vide : déconnecté). Posé par RemoteServer.
    var onChange: ((String) -> Void)?
    var shared: String { refresh }
    /// Le compte relié sur l'autre appareil : on le prend (sans le lui renvoyer).
    func adopt(_ token: String) {
        guard token != refresh else { return }
        if token.isEmpty { return disconnect(echo: false) }
        refresh = token; access = ""; expires = .distantPast; cache = [:]
        Self.keychain(set: token)
        connected = true
    }

    private var access = "", expires = Date.distantPast
    private var refresh: String
    private var verifier = "", state = ""
    private var listener: NWListener?
    /// Quota dépassé (429) : plus aucune requête avant cette date.
    private var blockedUntil = Date.distantPast
    private var cache: [String: (date: Date, data: Any)] = [:]

    private init() {
        refresh = Self.keychain() ?? ""
        connected = !refresh.isEmpty
    }

    // MARK: Connexion

    func connect() {
        guard !connecting else { return }
        connecting = true; failure = ""
        verifier = Self.random(64); state = Self.random(16)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        do {
            let port = NWEndpoint.Port(rawValue: 8888)!
            let params = NWParameters.tcp
            params.requiredInterfaceType = .loopback
            let listener = try NWListener(using: params, on: port)
            listener.newConnectionHandler = { [weak self] connection in self?.answer(connection) }
            listener.start(queue: .main)
            self.listener = listener
        } catch { return fail("Le port 8888 est pris : \(error.localizedDescription)") }
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [("client_id", Self.clientID), ("response_type", "code"), ("redirect_uri", Self.redirect),
                          ("code_challenge_method", "S256"), ("code_challenge", challenge), ("state", state), ("scope", Self.scopes)]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        NSWorkspace.shared.open(url.url!)
        // On n'attend pas indéfiniment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in if self?.connecting == true { self?.fail("Connexion abandonnée.") } }
    }

    func disconnect(echo: Bool = true) {
        refresh = ""; access = ""; expires = .distantPast; cache = [:]
        Self.forget()
        connected = false
        if echo { onChange?("") }
    }

    private func fail(_ message: String) {
        listener?.cancel(); listener = nil
        connecting = false; failure = message
    }

    private func answer(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let path = request.components(separatedBy: " ").dropFirst().first ?? ""
            let items = URLComponents(string: "http://127.0.0.1" + path)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            let good = path.hasPrefix("/callback") && value("code") != nil && value("state") == self?.state
            let mark = good ? "✓" : "✕"
            let title = good ? "Mirror est connecté à Spotify" : "Connexion refusée"
            let text = good ? "Tu peux fermer cet onglet et retourner dans Mirror." : "Reviens dans Mirror et réessaie."
            let page = """
            <html><head><meta charset=utf-8><title>Mirror</title></head><body style="margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#000;color:#fff;font:16px -apple-system,BlinkMacSystemFont,sans-serif;text-align:center">
            <div><div style="width:72px;height:72px;margin:0 auto 24px;border-radius:50%;background:\(good ? "#1db954" : "#444");font-size:36px;line-height:72px">\(mark)</div>
            <div style="font-size:22px;font-weight:600;margin-bottom:8px">\(title)</div><div style="opacity:.6">\(text)</div></div></body></html>
            """
            let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n" + page
            connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            guard path.hasPrefix("/callback") else { return }
            self?.listener?.cancel(); self?.listener = nil
            if good, let code = value("code") { self?.exchange(code) } else { self?.fail("Spotify a refusé la connexion.") }
        }
    }

    private func exchange(_ code: String) {
        token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "code_verifier": verifier]) { [weak self] ok in
            self?.connecting = false
            if !ok { self?.failure = "Spotify n'a pas donné l'accès." }
        }
    }

    private func token(_ form: [String: String], then: @escaping (Bool) -> Void) {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = form; body["client_id"] = Self.clientID
        request.httpBody = body.map { "\($0.key)=\(Self.encode($0.value))" }.joined(separator: "&").data(using: .utf8)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            DispatchQueue.main.async {
                if let token = json?["access_token"] as? String {
                    self.access = token
                    self.expires = Date().addingTimeInterval((json?["expires_in"] as? Double ?? 3600) - 60)
                    if let renewed = json?["refresh_token"] as? String { self.refresh = renewed; Self.keychain(set: renewed); self.onChange?(renewed) }
                    self.connected = true
                    return then(true)
                }
                // Refus définitif (accès retiré) : on se déconnecte ; une panne réseau ne coupe rien.
                if (response as? HTTPURLResponse)?.statusCode == 400, json?["error"] as? String == "invalid_grant" { self.disconnect() }
                then(false)
            }
        }.resume()
    }

    // MARK: Requêtes

    /// `method` GET / POST / PUT ; `cacheFor` : secondes pendant lesquelles on réutilise la réponse d'un GET.
    func call(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil,
              cacheFor: Double = 0, then: @escaping (Any?) -> Void) {
        guard connected else { return then(nil) }
        guard blockedUntil < Date() else { return then(nil) }
        var url = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty { url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        let id = method + (url.url?.absoluteString ?? "")
        if method == "GET", cacheFor > 0, let hit = cache[id], Date().timeIntervalSince(hit.date) < cacheFor { return then(hit.data) }
        authorized { [weak self] ok in
            guard let self, ok else { return then(nil) }
            var request = URLRequest(url: url.url!, timeoutInterval: 6)
            request.httpMethod = method
            request.setValue("Bearer \(self.access)", forHTTPHeaderField: "Authorization")
            if let body { request.httpBody = try? JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            URLSession.shared.dataTask(with: request) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = data.flatMap { $0.isEmpty ? nil : try? JSONSerialization.jsonObject(with: $0) }
                DispatchQueue.main.async {
                    if status == 429 {
                        let wait = Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
                        let quota = ((json as? [String: Any])?["error"] as? [String: Any])?["reason"] as? String == "QUOTA_EXCEEDED"
                        self.blockedUntil = Date().addingTimeInterval(quota ? 3600 : wait)
                        OneAtATime.log("Spotify : trop de requêtes, pause de \(Int(quota ? 3600 : wait)) s")
                        return then(nil)
                    }
                    guard (200..<300).contains(status) else { OneAtATime.log("Spotify : \(method) \(path) → \(status) \((json as? [String: Any])?["error"] ?? "")"); return then(nil) }
                    let value: Any = json ?? [String: Any]()
                    if method == "GET", cacheFor > 0 { self.cache[id] = (Date(), value) }
                    if method != "GET" { self.cache = [:] }
                    then(value)
                }
            }.resume()
        }
    }

    private func authorized(_ then: @escaping (Bool) -> Void) {
        if !access.isEmpty, expires > Date() { return then(true) }
        guard !refresh.isEmpty else { return then(false) }
        token(["grant_type": "refresh_token", "refresh_token": refresh], then: then)
    }

    // MARK: Ce que l'îlot demande

    /// La file : le titre en cours, puis la suite.
    func queue(then: @escaping (NowQueue.State?) -> Void) {
        call("GET", "/me/player/queue", cacheFor: 2) { json in
            guard let root = json as? [String: Any] else { return then(nil) }
            let rows = ([root["currently_playing"]] as [Any?]).compactMap { $0 } + (root["queue"] as? [Any] ?? [])
            // Une clé par place (« 3:spotify:track:… ») : le même titre deux fois dans la file reste deux lignes distinctes.
            let items = rows.compactMap { Self.item($0 as? [String: Any]) }.enumerated().map { place, item in
                NowQueue.Item(key: "\(place):" + item.key, title: item.title, artist: item.artist, art: nil, manual: false, artURL: item.artURL, album: item.album)
            }
            OneAtATime.log("Spotify : file lue (\(items.count)) : " + items.prefix(8).map { $0.title }.joined(separator: " | "))
            then(NowQueue.State(items: items, canMove: false, canPlay: true))
        }
    }

    /// Titres, albums et artistes en une seule requête (10 résultats par sorte : le maximum de Spotify).
    func search(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        call("GET", "/search", query: ["q": query, "type": "track,album,artist,playlist", "limit": "10"], cacheFor: 60) { json in
            guard let root = json as? [String: Any] else { return then([]) }
            func rows(_ kind: String) -> [[String: Any]] { ((root[kind] as? [String: Any])?["items"] as? [Any] ?? []).compactMap { $0 as? [String: Any] } }      // Spotify met parfois des « null » dans la liste
            func art(_ row: [String: Any]) -> String { ((row["images"] as? [[String: Any]])?.last?["url"] as? String) ?? "" }
            let albums = rows("albums").compactMap { row -> Search.Hit? in
                guard let uri = row["uri"] as? String, let name = row["name"] as? String, row["album_type"] as? String != "single" else { return nil }
                return Search.Hit(storeID: "album:" + uri, title: name, artist: "Album · " + Self.artists(row), art: art(row))
            }
            let people = rows("artists").prefix(2).compactMap { row -> Search.Hit? in
                guard let uri = row["uri"] as? String, let name = row["name"] as? String else { return nil }
                return Search.Hit(storeID: "album:a" + uri, title: name, artist: "Artiste", art: art(row))
            }
            let tracks = rows("tracks").compactMap { row -> Search.Hit? in
                guard let uri = row["uri"] as? String, let name = row["name"] as? String else { return nil }
                let album = row["album"] as? [String: Any] ?? [:]
                return Search.Hit(storeID: uri, title: name, artist: Self.artists(row), art: art(album), album: album["name"] as? String ?? "")
            }
            let lists = rows("playlists").prefix(4).compactMap { row -> Search.Hit? in
                guard let uri = row["uri"] as? String, let name = row["name"] as? String else { return nil }
                let owner = (row["owner"] as? [String: Any])?["display_name"] as? String ?? ""
                return Search.Hit(storeID: "album:" + uri, title: name, artist: "Playlist" + (owner.isEmpty ? "" : " · " + owner), art: art(row))
            }
            then(albums + Array(people) + Array(lists) + tracks)
        }
    }

    /// Joue un titre, un album ou un artiste (`id` : un « spotify:… »).
    func play(_ id: String, album: Bool = false, then: @escaping (Bool) -> Void) {
        // « Lancer l'album » depuis un titre : on cherche l'album du titre, et on le joue à partir de lui.
        if album, id.hasPrefix("spotify:track:") {
            return call("GET", "/tracks/" + id.components(separatedBy: ":").last!, cacheFor: 600) { [weak self] json in
                guard let uri = ((json as? [String: Any])?["album"] as? [String: Any])?["uri"] as? String else { return self?.play(id, then: then) ?? () }
                self?.start(["context_uri": uri, "offset": ["uri": id]], then: then)
            }
        }
        let body: [String: Any] = id.hasPrefix("spotify:track:") ? ["uris": [id]] : ["context_uri": id]
        start(body, then: then)
    }

    /// Lance la lecture ; si aucun appareil n'est actif (Spotify au repos : « 404 »), on la lance sur le Mac.
    private func start(_ body: [String: Any], then: @escaping (Bool) -> Void) {
        call("PUT", "/me/player/play", body: body) { [weak self] json in
            if json != nil { return then(true) }
            self?.call("GET", "/me/player/devices") { list in
                let devices = (list as? [String: Any])?["devices"] as? [[String: Any]] ?? []
                guard let id = (devices.first { $0["type"] as? String == "Computer" } ?? devices.first)?["id"] as? String else { return then(false) }
                self?.call("PUT", "/me/player/play", query: ["device_id": id], body: body) { then($0 != nil) }
            }
        }
    }

    /// Passe `count` titres (Spotify ne sait pas jouer un titre de sa file : on le rejoint en les sautant).
    func skip(_ count: Int, then: @escaping () -> Void) {
        guard count > 0 else { return then() }
        call("POST", "/me/player/next") { [weak self] ok in
            guard ok != nil else { return then() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.skip(count - 1, then: then) }
        }
    }

    /// Spotify Connect : la lecture passe à l'autre appareil (même titre, même seconde, rien à chercher).
    func transfer(toPhone: Bool, play: Bool, then: @escaping (Bool) -> Void) {
        call("GET", "/me/player/devices") { [weak self] json in
            let devices = (json as? [String: Any])?["devices"] as? [[String: Any]] ?? []
            OneAtATime.log("Spotify Connect : appareils vus : " + devices.map { "\($0["name"] ?? "?") (\($0["type"] ?? "?"), actif \($0["is_active"] ?? "?"))" }.joined(separator: " ; "))
            guard let id = devices.first(where: { $0["type"] as? String == (toPhone ? "Smartphone" : "Computer") })?["id"] as? String else { return then(false) }
            self?.call("PUT", "/me/player", body: ["device_ids": [id], "play": play]) { [weak self] json in
                if json != nil { self?.activeType = toPhone ? "Smartphone" : "Computer" }
                then(json != nil)
            }
        }
    }

    func add(_ uri: String, then: @escaping (Bool) -> Void) {
        OneAtATime.log("Spotify : ajout à la file \(uri)")
        call("POST", "/me/player/queue", query: ["uri": uri]) { OneAtATime.log("Spotify : ajout \($0 != nil ? "accepté" : "refusé")"); then($0 != nil) }
    }

    /// « album:spotify:album:x » → « spotify:album:x » ; « album:aspotify:artist:x » → « spotify:artist:x ».
    static func uri(of key: String) -> String {
        var key = key
        if key.hasPrefix("album:a") { key.removeFirst(7) } else if key.hasPrefix("album:") { key.removeFirst(6) }
        return key
    }

    private static func artists(_ row: [String: Any]) -> String {
        (row["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: ", ")
    }
    private static func item(_ row: [String: Any]?) -> NowQueue.Item? {
        guard let row, let uri = row["uri"] as? String, let name = row["name"] as? String else { return nil }
        let album = row["album"] as? [String: Any] ?? [:]
        let cover = (album["images"] as? [[String: Any]])?.last?["url"] as? String ?? ""
        return NowQueue.Item(key: uri, title: name, artist: artists(row), art: nil, manual: false, artURL: cover, album: album["name"] as? String ?? "")
    }

    // MARK: Outils

    private static func random(_ count: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<count).map { _ in chars.randomElement()! })
    }
    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? text
    }

    private static func forget() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.aurare.mirror.spotify", kSecAttrAccount as String: "refresh"] as CFDictionary)
    }

    @discardableResult
    private static func keychain(set value: String? = nil) -> String? {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.aurare.mirror.spotify", kSecAttrAccount as String: "refresh"]
        if let value {
            SecItemDelete(base as CFDictionary)
            SecItemAdd(base.merging([kSecValueData as String: Data(value.utf8)]) { $1 } as CFDictionary, nil)
            return value
        }
        var out: CFTypeRef?
        let query = base.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data { return String(data: data, encoding: .utf8) }
        return nil
    }
}
