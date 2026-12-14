import AppKit
import Combine
import CryptoKit
import Network

// La télécommande (voir PROTOCOL.md) : un petit serveur sur le réseau local.
//   - port 8765 (http)  : page d'installation et certificat, rien d'autre
//   - port 8766 (https) : l'application du téléphone
//   - port 8767 (wss)   : état en direct et commandes, chiffrés
// Il ne répond qu'aux adresses du réseau local et aux téléphones appairés.
// Tout tourne sur le fil principal (très peu de trafic).

final class RemoteServer: ObservableObject {
    static let port: UInt16 = 8765

    /// Code d'appairage affiché à l'écran (`nil` : pas d'appairage en cours).
    @Published private(set) var pin: String?
    @Published private(set) var connected = 0

    private let model: IslandModel
    private var setup: NWListener?
    private var web: NWListener?
    private var socket: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]   // appairés seulement
    private var pending = 0
    private var pinExpires = Date.distantPast
    private var pinAttempts = 0
    private var watch: AnyCancellable?
    private var timer: Timer?
    private var volume: Double?
    /// Music ou Spotify quand le volume réglé est le leur ; `nil` : celui du Mac.
    private var volumeOwner: Player?
    private var volumeSet = Date.distantPast
    private var artworks: [String: Data] = [:]
    private let queue = PlayQueue()
    /// Les dernières listes envoyées, par numéro (« joue le 3e titre de la liste n° 12 »,
    /// même après un retour en arrière ou une reconnexion).
    private var lists: [Int: [Song]] = [:]
    private var listNumber = 0
    /// Change à chaque lancement : le téléphone sait alors que ses numéros ne valent plus.
    private let boot = UUID().uuidString
    private let covers = Covers()
    private var known: [Int: Song] = [:]
    private var macUpNext: [Song] = []
    private var lastTitle = ""
    private let network = NWPathMonitor()
    private var servedAddress: String?
    private var wanted = false

    // On ne garde que l'empreinte des jetons.
    private var tokens: [String] {
        get { UserDefaults.standard.stringArray(forKey: "phones") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "phones") }
    }

    init(model: IslandModel) {
        self.model = model
        wanted = !tokens.isEmpty
        // Au démarrage du Mac le Wi-Fi peut arriver après nous, et l'adresse
        // peut changer : on (re)lance le serveur à chaque changement de réseau.
        network.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.networkChanged() }
        }
        network.start(queue: .main)
    }

    private func networkChanged() {
        guard wanted, Self.address != servedAddress else { return }
        stop()
        start()
    }

    private func stop() {
        setup?.cancel(); web?.cancel(); socket?.cancel()
        setup = nil; web = nil; socket = nil
        clients.values.forEach { $0.cancel() }
        clients = [:]
        connected = 0
        timer?.invalidate()
        watch = nil
        servedAddress = nil
    }

    func start() {
        wanted = true
        guard web == nil, let address = Self.address,
              let identity = Certificate.identity(for: address),
              let secIdentity = sec_identity_create(identity) else { return }

        servedAddress = address
        setup = listen(Self.port, NWParameters.tcp) { [weak self] in self?.serve($0, secure: false) }
        web = listen(Self.port + 1, NWParameters(tls: Self.tls(secIdentity))) { [weak self] in self?.serve($0, secure: true) }

        let parameters = NWParameters(tls: Self.tls(secIdentity))
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.maximumMessageSize = 4096
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        socket = listen(Self.port + 2, parameters) { [weak self] in self?.accept($0) }
        socket?.service = NWListener.Service(type: "_island._tcp")

        watch = model.$track.sink { [weak self] track in
            DispatchQueue.main.async { self?.trackChanged() }
        }
        queue.onChange = { [weak self] in self?.sendQueue() }
        model.queue = queue
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self, !clients.isEmpty else { return }
            readVolume()
        }
        readVolume()
    }

    private static func tls(_ identity: sec_identity_t) -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(options.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
        return options
    }

    private func listen(_ port: UInt16, _ parameters: NWParameters,
                        _ handler: @escaping (NWConnection) -> Void) -> NWListener? {
        parameters.allowLocalEndpointReuse = true
        let listener = try? NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        listener?.newConnectionHandler = { connection in
            guard Self.isLocal(connection.endpoint) else { return connection.cancel() }
            connection.start(queue: .main)
            handler(connection)
        }
        listener?.start(queue: .main)
        return listener
    }

    /// Adresses du réseau local uniquement (jamais depuis internet).
    private static func isLocal(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address):
            let b = [UInt8](address.rawValue)
            return b[0] == 10 || b[0] == 127 || (b[0] == 192 && b[1] == 168)
                || (b[0] == 172 && (16...31).contains(b[1])) || (b[0] == 169 && b[1] == 254)
        case .ipv6(let address):
            if let v4 = address.asIPv4 { return isLocal(.hostPort(host: .ipv4(v4), port: 1)) }
            return address.isLoopback || address.isLinkLocal || address.rawValue.first.map { $0 & 0xFE == 0xFC } == true
        default: return false
        }
    }

    /// Adresse du Mac sur le Wi-Fi ou le câble.
    static var address: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        var item = list
        while let i = item {
            defer { item = i.pointee.ifa_next }
            let name = String(cString: i.pointee.ifa_name)
            guard name.hasPrefix("en"), let addr = i.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            found[name] = String(cString: host)
        }
        return found.sorted { $0.key < $1.key }.first?.value
    }

    // MARK: - Pages

    /// Liste fermée de fichiers : aucun chemin demandé n'est lu sur le disque.
    /// La connexion reste ouverte pour les demandes suivantes (images).
    private func serve(_ connection: NWConnection, secure: Bool) {
        let idle = DispatchWorkItem { connection.cancel() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: idle)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, error in
            idle.cancel()
            guard let self, error == nil, let data, !data.isEmpty else { return connection.cancel() }
            let words = String(decoding: data, as: UTF8.self).split(separator: " ", maxSplits: 2)
            let path = words.count > 1 && words[0] == "GET" ? String(words[1]) : ""
            route(path, secure: secure) { body, type, cache in
                let status = body == nil ? "404 Not Found" : "200 OK"
                let content = body ?? Data("Introuvable".utf8)
                let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(content.count)\r\n"
                    + "Cache-Control: \(cache)\r\nReferrer-Policy: no-referrer\r\n\r\n"
                connection.send(content: Data(head.utf8) + content, completion: .contentProcessed { error in
                    if error == nil { self.serve(connection, secure: secure) } else { connection.cancel() }
                })
            }
        }
    }

    private func route(_ path: String, secure: Bool, _ reply: @escaping (Data?, String, String) -> Void) {
        func file(_ name: String, _ type: String) {
            reply(Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? Data(contentsOf: $0) },
                  type, "no-store")
        }
        let apk = "application/vnd.android.package-archive"
        switch (secure, path) {
        case (false, "/"): file("setup.html", "text/html; charset=utf-8")
        case (false, "/island.apk"), (true, "/island.apk"): file("island.apk", apk)
        case (false, "/island.crt"): reply(Certificate.authority, "application/x-x509-ca-cert", "no-store")
        case (true, "/"): file("remote.html", "text/html; charset=utf-8")
        case (true, "/remote.css"): file("remote.css", "text/css; charset=utf-8")
        case (true, "/remote.js"): file("remote.js", "text/javascript; charset=utf-8")
        case (true, "/android.version"): file("android.version", "text/plain")
        case (true, "/ping"): reply(Data("ok".utf8), "text/plain", "no-store")
        case (true, "/manifest.webmanifest"): file("manifest.webmanifest", "application/manifest+json")
        case (true, "/icon-192.png"), (true, "/icon-512.png"): file(String(path.dropFirst()), "image/png")
        case (true, _) where path.hasPrefix("/art/p/"):
            let parts = path.dropFirst(7).components(separatedBy: "?k=")
            guard parts.count == 2, !parts[0].isEmpty, parts[0].allSatisfy(\.isHexDigit),
                  let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
            else { return reply(nil, "text/plain", "no-store") }
            covers.playlist(parts[0], first: Library.firstOfPlaylist[parts[0]]) { reply($0, "image/jpeg", "private, max-age=86400") }
        case (true, _) where path.hasPrefix("/art/"):
            // « /art/<titre>?k=<jeton> » : réservé aux téléphones appairés.
            let parts = path.dropFirst(5).components(separatedBy: "?k=")
            guard parts.count == 2, let id = Int(parts[0]), let song = known[id],
                  let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
            else { return reply(nil, "text/plain", "no-store") }
            covers.jpeg(song) { reply($0, "image/jpeg", "private, max-age=86400") }
        default: reply(nil, "text/plain", "no-store")
        }
    }

    // MARK: - Appairage

    func startPairing() {
        start()
        pin = String(format: "%06d", Int.random(in: 0...999_999))
        pinExpires = Date().addingTimeInterval(600)   // le temps d'installer le certificat
        pinAttempts = 0
    }

    func stopPairing() { pin = nil }

    func forgetPhones() {
        tokens = []
        clients.values.forEach { $0.cancel() }
        clients = [:]
        connected = 0
    }

    private func digest(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - WebSocket

    private func accept(_ connection: NWConnection) {
        guard pending < 8 else { return connection.cancel() }
        pending += 1
        var waiting = true
        let id = ObjectIdentifier(connection)
        let done = { [weak self] in if waiting { waiting = false; self?.pending -= 1 } }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                done()
                self?.clients[id] = nil
                self?.connected = self?.clients.count ?? 0
            default: break
            }
        }
        // 10 s pour s'identifier.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            if self?.clients[id] == nil { connection.cancel() }
        }
        receive(connection, done)
    }

    private func receive(_ connection: NWConnection, _ done: @escaping () -> Void) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, error == nil, let data,
                  let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return connection.cancel() }
            handle(message, from: connection, done)
            receive(connection, done)
        }
    }

    private func handle(_ message: [String: Any], from connection: NWConnection, _ done: () -> Void) {
        func refuse(_ code: String) {
            send(["type": "error", "code": code], to: connection) { connection.cancel() }
        }
        guard message["v"] as? Int == 1 else { return refuse("bad_version") }
        let type = message["type"] as? String
        let id = ObjectIdentifier(connection)

        if clients[id] == nil {
            var newToken: String?
            if type == "pair" {
                guard let pin, Date() < pinExpires, pinAttempts < 5 else { return refuse("bad_pin") }
                pinAttempts += 1
                guard message["pin"] as? String == pin else { return refuse("bad_pin") }
                // SystemRandomNumberGenerator : aléa de qualité cryptographique sur macOS.
                newToken = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
                tokens = Array((tokens + [digest(newToken!)]).suffix(5))
                self.pin = nil                       // un code ne sert qu'une fois
            } else if type == "auth", let token = message["token"] as? String, tokens.contains(digest(token)) {
                // connu
            } else {
                return refuse("unauthorized")
            }
            done()
            clients[id] = connection
            connected = clients.count
            var welcome: [String: Any] = ["type": "welcome", "boot": boot,
                                          "host": ["name": Host.current().localizedName ?? "Mac", "os": "macOS"]]
            Library.preload()
            welcome["token"] = newToken
            send(welcome, to: connection)
            send(state(), to: connection)
            send(queueMessage(), to: connection)
            readUpNext()
            readVolume()
            return
        }

        // La bibliothèque a besoin de Music : on l'ouvre en arrière-plan puis on répond.
        if ["playlists", "albums", "artists", "recent", "search", "group", "playlist", "share"].contains(type), !Player.music.isRunning,
           type == "search" || type == "share" || !Library.isLoaded {
            openMusic { [weak self] in self?.handle(message, from: connection, {}) }
            return
        }

        switch type {
        case "ping": send(["type": "pong"], to: connection)
        case "volume_get":                 // le lecteur est à l'écran : valeurs fraîches
            readVolume()
            model.players.refresh()
        case "artwork_get":
            if let key = message["artworkId"] as? String, let data = artworks[key] {
                send(["type": "artwork", "artworkId": key, "mime": "image/jpeg", "data": data.base64EncodedString()], to: connection)
            }
        case "command":
            let ok = perform(message["action"] as? String ?? "", message["value"] as? Double)
            send(["type": "ack", "id": message["id"] ?? 0, "ok": ok], to: connection)
        case "playlists":
            Library.playlists { [weak self] items in
                self?.remember(items)
                self?.send(["type": "playlists", "items": items], to: connection)
            }
        case "playlist":
            let reverse = message["reverse"] as? Bool ?? false
            Library.songs(inPlaylist: message["playlist"] as? String ?? "") { [weak self] songs in
                self?.sendSongs(reverse ? songs.reversed() : songs, context: "playlist", to: connection)
                self?.covers.prepare(songs)
            }
        case "search":
            Library.search(message["query"] as? String ?? "") { [weak self] songs in
                self?.sendSongs(songs, context: "search", to: connection)
            }
        case "albums", "artists":
            let kind = type == "albums" ? Library.Kind.album : .artist
            Library.groups(kind) { [weak self] items in
                self?.remember(items)
                self?.send(["type": "groups", "kind": kind.rawValue, "items": items], to: connection)
            }
        case "recent":
            Library.recentAlbums { [weak self] items in
                self?.remember(items)
                self?.send(["type": "recent", "items": items], to: connection)
            }
        case "queue_list":
            guard let number = message["list"] as? Int, let songs = lists[number], !songs.isEmpty else { return }
            let first = message["first"] as? Bool ?? false
            let text = first ? "\(songs.count) titres juste après" : "\(songs.count) titres ajoutés à la fin"
            let added = { [weak self] in
                self?.queue.add(songs, first: first)
                self?.send(["type": "notice", "text": text], to: connection)
            }
            if queue.active || !queue.upcoming.isEmpty { return added() }
            // Rien dans la file d'Island : on reprend d'abord ce que Music joue.
            if model.track?.player == .music { queue.takeOver(macUpNext, then: added) }
            else if model.track?.isPlaying == true { added() }     // ne rien couper
            else { queue.play(songs, from: 0) }
        case "queue_move":
            guard let from = message["from"] as? Int, let to = message["to"] as? Int else { return }
            if queue.active || !queue.upcoming.isEmpty { queue.move(from, to: to) }
            else { queue.takeOver(macUpNext) { [weak self] in self?.queue.move(from, to: to) } }
        case "group":
            guard let kind = Library.Kind(rawValue: message["kind"] as? String ?? "") else { return }
            Library.songs(kind, message["key"] as? String ?? "") { [weak self] songs in
                self?.sendSongs(songs, context: "playlist", to: connection)
            }
        case "play_list":
            guard let number = message["list"] as? Int, let songs = lists[number],
                  let index = message["index"] as? Int else { return }
            pauseOthers()
            queue.play(songs, from: index, shuffled: message["shuffle"] as? Bool ?? false)
        case "queue_add":
            guard let song = (message["song"] as? Int).flatMap({ known[$0] }) else { return }
            let first = message["first"] as? Bool ?? false
            // Ajouter à la file ne coupe jamais ce qui joue.
            let elsewhere = model.track.map { $0.player != .music && $0.isPlaying } ?? false
            queue.add(song, first: first, following: macUpNext, mayStart: !elsewhere) { [weak self] place in
                let text = place < 0 ? "en attente dans « À suivre »" : place == 0 ? "lecture lancée"
                    : place == 1 ? "sera joué juste après" : "ajouté à la file, en \(place)e position"
                self?.send(["type": "notice", "text": "\(song.title) : \(text)"], to: connection)
            }
        case "queue_jump", "queue_remove", "queue_top":
            guard let index = message["index"] as? Int else { return }
            // File d'Island : on agit dedans. Sinon la liste affichée est celle du Mac.
            if queue.active || !queue.upcoming.isEmpty {
                if type == "queue_jump" { pauseOthers(); queue.jump(index) }
                if type == "queue_remove" { queue.remove(index) }
                if type == "queue_top" { queue.moveToTop(index) }
            } else if type == "queue_jump" {
                queue.play(macUpNext, from: index)
            }
        case "queue_clear": queue.clear()
        case "share":
            SharedLink.open(String((message["url"] as? String ?? "").prefix(500))) { [weak self] songs, text in
                guard let self else { return }
                if !songs.isEmpty {
                    songs.forEach { self.known[$0.id] = $0 }
                    pauseOthers()
                    queue.play(songs, from: 0)
                }
                send(["type": "shared", "text": text], to: connection)
            }
        default: send(["type": "error", "code": "bad_message"], to: connection)
        }
    }

    private func send(_ message: [String: Any], to connection: NWConnection, then: @escaping () -> Void = {}) {
        var message = message
        message["v"] = 1
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        let context = NWConnection.ContentContext(identifier: "text",
                                                  metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: data, contentContext: context, isComplete: true,
                        completion: .contentProcessed { _ in then() })
    }

    // MARK: - Bibliothèque et file d'attente

    private func openMusic(then: @escaping () -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Player.music.rawValue) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, _ in
            // Si l'ouverture échoue, on ne réessaie pas en boucle.
            guard app != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: then)
        }
    }

    /// Les images demandées ensuite doivent correspondre à des titres connus.
    private func remember(_ items: [[String: Any]]) {
        for item in items {
            guard let id = item["art"] as? Int, id > 0, known[id] == nil else { continue }
            Library.song(id) { [weak self] song in self?.known[id] = song }
        }
    }

    private func sendSongs(_ songs: [Song], context: String, to connection: NWConnection) {
        guard clients[ObjectIdentifier(connection)] != nil else { return }
        listNumber += 1
        lists[listNumber] = songs
        lists[listNumber - 100] = nil      // les 100 dernières
        songs.forEach { known[$0.id] = $0 }
        send(["type": "tracks", "context": context, "list": listNumber, "items": songs.map(\.json)], to: connection)
    }

    /// Évite deux sons en même temps (YouTube qui continue pendant que Music démarre).
    private func pauseOthers() {
        if let t = model.track, t.player == nil, t.isPlaying { model.togglePlay() }
    }

    private func queueMessage() -> [String: Any] {
        let mine = queue.active || !queue.upcoming.isEmpty
        let songs = mine ? queue.upcoming : macUpNext
        songs.forEach { known[$0.id] = $0 }
        return ["type": "queue", "source": mine ? "island" : "mac", "items": songs.prefix(100).map(\.json)]
    }

    private func sendQueue() {
        let message = queueMessage()
        clients.values.forEach { send(message, to: $0) }
    }

    private func readUpNext() {
        guard !queue.active, model.track?.player == .music else {
            macUpNext = []
            return sendQueue()
        }
        Library.upNextOnMac { [weak self] songs in
            self?.macUpNext = songs
            self?.sendQueue()
        }
    }

    private func trackChanged() {
        guard !clients.isEmpty else { return }
        broadcast()
        let title = (model.track?.sourceName ?? "") + (model.track?.title ?? "")
        if volumeTarget != volumeOwner { readVolume() }
        if title != lastTitle {
            lastTitle = title
            readUpNext()
        }
    }

    // MARK: - État et commandes

    private func broadcast() {
        guard !clients.isEmpty else { return }
        let message = state()
        clients.values.forEach { send(message, to: $0) }
    }

    private func state() -> [String: Any] {
        var message: [String: Any] = ["type": "state", "media": NSNull(), "volume": volume ?? NSNull(),
                                      "volumeOf": volumeOwner?.name ?? "Mac"]
        var can: [String] = volume == nil ? [] : ["volume"]
        if let t = model.track {
            var media: [String: Any] = [
                "title": t.title, "artist": t.artist, "album": t.album,
                "duration": t.duration > 0 ? t.duration : NSNull(),
                "position": t.position(at: Date()), "rate": t.isPlaying ? 1 : 0,
                "app": ["name": t.sourceName], "wide": t.isWide,
            ]
            media["quality"] = t.quality
            media["badge"] = t.badge
            media["shuffle"] = t.shuffle
            media["repeat"] = t.repeatMode?.rawValue
            media["favorite"] = t.favorite
            media["artworkId"] = artworkID(t.artwork)
            message["media"] = media
            can += ["toggle", "next", "previous", "seek"]
            if t.shuffle != nil { can.append("shuffle") }
            if t.repeatMode != nil { can.append("repeat") }
            if t.favorite != nil { can.append("favorite") }
        }
        message["can"] = can
        return message
    }

    private var lastArtwork: (image: NSImage?, id: String?) = (nil, nil)

    /// Prépare la pochette (1280 px au plus) et lui donne un identifiant.
    private func artworkID(_ image: NSImage?) -> String? {
        if image === lastArtwork.image { return lastArtwork.id }
        var id: String?
        if let jpeg = image?.jpeg(width: 1280, quality: 0.88) {
            id = SHA256.hash(data: jpeg).prefix(6).map { String(format: "%02x", $0) }.joined()
            artworks = [id!: jpeg]
        }
        lastArtwork = (image, id)
        return id
    }

    private func perform(_ action: String, _ value: Double?) -> Bool {
        if action == "volume", let value {
            volume = min(max(value, 0), 1)
            volumeSet = Date()
            let level = Int((volume! * 100).rounded())
            if let player = volumeTarget {
                runScript("tell application id \"\(player.rawValue)\" to set sound volume to \(level)")
            } else {
                runScript("set volume output volume \(level)")
            }
            broadcast()      // tous les affichages suivent tout de suite
            return true
        }
        guard let t = model.track else { return false }
        switch action {
        case "toggle": model.togglePlay()
        case "play": if !t.isPlaying { model.togglePlay() }
        case "pause": if t.isPlaying { model.togglePlay() }
        case "next": model.next()
        case "previous": model.previous()
        case "shuffle": model.toggleShuffle()
        case "repeat": model.cycleRepeat()
        case "favorite": model.toggleFavorite()
        case "seek":
            guard let value else { return false }
            model.scrub(to: value)
            model.endScrub()
        default: return false
        }
        return true
    }

    /// L'application qui joue a son propre volume (Music, Spotify) : c'est lui qu'on
    /// règle. Les autres (YouTube dans un navigateur…) n'en donnent pas : volume du Mac.
    private var volumeTarget: Player? {
        guard let player = model.track?.player, player.isRunning else { return nil }
        return player
    }

    private func readVolume() {
        let player = volumeTarget
        let script = player.map { "tell application id \"\($0.rawValue)\" to get sound volume" }
            ?? "output volume of (get volume settings)"
        let asked = Date()
        runScript(script) { [weak self] output in
            // Une valeur lue avant le dernier réglage est périmée.
            guard let self, volumeSet < asked else { return }
            // « missing value » : sortie dont le volume ne se règle pas (certaines cartes son).
            volumeOwner = player
            volume = Double(output).map { $0 / 100 }
            broadcast()
        }
    }

    private func runScript(_ script: String, _ result: @escaping (String) -> Void = { _ in }) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.terminationHandler = { _ in
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            DispatchQueue.main.async { result(output.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        try? process.run()
    }
}
