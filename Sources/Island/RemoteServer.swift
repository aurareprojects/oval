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
    private var owners: [ObjectIdentifier: String] = [:]          // empreinte du jeton de chacun
    private var pending = 0
    private var pinExpires = Date.distantPast
    private var pinAttempts = 0
    private var watch: AnyCancellable?
    private var others: AnyCancellable?
    private var timer: Timer?
    private var volume: Double?
    private var volumeSet = Date.distantPast
    private var artworks: [String: Data] = [:]
    /// Les dernières listes envoyées, par numéro (« joue le 3e titre de la liste n° 12 »,
    /// même après un retour en arrière ou une reconnexion).
    /// Pochettes de la dernière file envoyée, par numéro.
    private var queueArt: [String: Data] = [:]
    private var upNext = NowQueue.State()
    private var movedKeys = Set<String>()     // titres déplacés depuis le téléphone
    private(set) var fingerprint: String?          // voir Certificate.fingerprint
    private var checkingQueue = false
    private var hits: [String: Search.Hit] = [:]     // résultats envoyés, les seuls qu'on accepte d'ajouter
    private var lastTitle = ""
    /// Le titre en cours et ceux d'avant : macOS ne donne que la suite de la file.
    private struct Played { let bundle, title, artist: String; let art: NSImage? }
    private var nowPlayed: Played?
    private var history: [Played] = []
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
        others = nil
        servedAddress = nil
    }

    func start() {
        wanted = true
        guard web == nil, let address = Self.address,
              let identity = Certificate.identity(for: address),
              let secIdentity = sec_identity_create(identity) else { return }

        servedAddress = address
        fingerprint = Certificate.fingerprint(of: identity)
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
        others = model.$others.sink { [weak self] _ in DispatchQueue.main.async { self?.broadcast() } }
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
        case (false, "/wordmark.png"), (true, "/wordmark.png"), (false, "/halo.png"): file(String(path.dropFirst()), "image/png")
        case (false, "/island.crt"): reply(Certificate.authority, "application/x-x509-ca-cert", "no-store")
        case (true, "/"): file("remote.html", "text/html; charset=utf-8")
        case (true, "/remote.css"): file("remote.css", "text/css; charset=utf-8")
        case (true, "/remote.js"): file("remote.js", "text/javascript; charset=utf-8")
        case (true, "/android.version"): file("android.version", "text/plain")
        case (true, "/ping"): reply(Data("ok".utf8), "text/plain", "no-store")
        case (true, "/manifest.webmanifest"): file("manifest.webmanifest", "application/manifest+json")
        case (true, "/icon-192.png"), (true, "/icon-512.png"): file(String(path.dropFirst()), "image/png")
        case (true, _) where path.hasPrefix("/art/"):
            // « /art/<pochette>?k=<jeton> » : réservé aux téléphones appairés.
            let parts = path.dropFirst(5).components(separatedBy: "?k=")
            guard parts.count == 2, let art = queueArt[String(parts[0])],
                  let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
            else { return reply(nil, "text/plain", "no-store") }
            reply(art, "image/jpeg", "private, max-age=86400")
        case (true, _) where path.hasPrefix("/appicon/"):
            // Seulement les apps montrées en ce moment, et pour un téléphone appairé.
            let parts = path.dropFirst(9).components(separatedBy: "?k=")
            let shown = [model.track?.bundleID ?? ""] + model.others.map(\.bundle)
            guard parts.count == 2, shown.contains(String(parts[0])),
                  let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
            else { return reply(nil, "text/plain", "no-store") }
            reply(Self.icon(String(parts[0])), "image/png", "private, max-age=86400")
        default: reply(nil, "text/plain", "no-store")
        }
    }

    private static func icon(_ bundle: String) -> Data? {
        guard let icon = AppIcons.of(bundle),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 144, pixelsHigh: 144, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: 144, height: 144))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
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
            var owner = ""
            if type == "pair" {
                guard let pin, Date() < pinExpires, pinAttempts < 5 else { return refuse("bad_pin") }
                pinAttempts += 1
                guard message["pin"] as? String == pin else { return refuse("bad_pin") }
                // SystemRandomNumberGenerator : aléa de qualité cryptographique sur macOS.
                newToken = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
                owner = digest(newToken!)
                tokens = Array((tokens + [owner]).suffix(5))
                self.pin = nil                       // un code ne sert qu'une fois
            } else if type == "auth", let token = message["token"] as? String, tokens.contains(digest(token)) {
                owner = digest(token)
            } else {
                return refuse("unauthorized")
            }
            done()
            clients[id] = connection
            owners[id] = owner
            connected = clients.count
            var welcome: [String: Any] = ["type": "welcome", "version": Updates.current,
                                          "host": ["name": Host.current().localizedName ?? "Mac", "os": "macOS"]]
            welcome["token"] = newToken
            send(welcome, to: connection)
            send(state(), to: connection)
            send(queueMessage(), to: connection)
            readQueue()
            readVolume()
            return
        }

        switch type {
        case "ping": send(["type": "pong"], to: connection)
        case "volume_get":                 // le lecteur est à l'écran : valeurs fraîches
            readVolume()
            model.players.refresh()
            model.players.refreshOthers()
            checkQueue()
        case "artwork_get":
            if let key = message["artworkId"] as? String, let data = artworks[key] {
                send(["type": "artwork", "artworkId": key, "mime": "image/jpeg", "data": data.base64EncodedString()], to: connection)
            }
        case "command":
            let ok = perform(message["action"] as? String ?? "", message["value"] as? Double)
            send(["type": "ack", "id": message["id"] ?? 0, "ok": ok], to: connection)
        case "phone_debug" where !Self.handoffEnabled, "phone_play" where !Self.handoffEnabled:
            break                                            // mode ordinateur mis de côté
        case "phone_debug": OneAtATime.log("Téléphone : " + String((message["text"] as? String ?? "").prefix(200)))
        case "phone_play":
            if message["app"] as? String == "apple" { musicPlay(message, for: connection) }
            else { phonePlay(message, for: connection) }
        case "queue_get": readQueue()
        case "update_check":
            Updates.check { [weak self] answer in self?.send(["type": "update", "message": answer], to: connection) }
        case "forget":
            // Ce téléphone, et lui seul : sa page et son service ont le même jeton.
            guard let owner = owners[id] else { return }
            tokens = tokens.filter { $0 != owner }
            for (other, client) in clients where owners[other] == owner { client.cancel() }
        case "source_play":
            guard let bundle = message["bundle"] as? String, model.others.contains(where: { $0.bundle == bundle }) else { return }
            model.players.play(bundle)
        case "search":
            let query = String((message["q"] as? String ?? "").prefix(100)).trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty, canAdd else { return }
            search(query, for: connection)
        case "queue_add":
            guard canAdd, let key = message["key"] as? String, let hit = hits[key] else { return }
            add(hit, last: message["last"] as? Bool ?? false, for: connection)
        case "queue_play", "queue_move":
            // On n'accepte que des repères de la file qu'on vient d'envoyer.
            let keys = Set(upNext.items.map(\.key))
            guard let key = message["key"] as? String, keys.contains(key) else { return }
            if piloted {
                if type == "queue_play" {
                    model.players.deezer.play(key)
                } else {
                    guard let after = message["after"] as? String, keys.contains(after) else { return }
                    model.players.deezer.move(key, after: after) { [weak self] in self?.readQueue() }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.readQueue() }
            } else if type == "queue_play" {
                NowQueue.run("play", item: key) { [weak self] in self?.show($0) }
            } else {
                guard let after = message["after"] as? String, keys.contains(after) else { return }
                movedKeys.insert(key)
                NowQueue.run("move", item: key, after: after) { [weak self] state in
                    self?.show(state)
                    // Music met un instant à ranger sa file.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.readQueue() }
                }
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

    // MARK: - Mode ordinateur

    /// Le « mode ordinateur » (le Mac joue ce que le téléphone lance dans Deezer ou Apple Music) est
    /// mis de côté depuis le 15/12 : ces apps n'aiment pas être pilotées par-derrière. Le code reste.
    static let handoffEnabled = false
    private var lastHandoff = ""
    private var lastHandoffAt = Date.distantPast

    /// Le téléphone a lancé un titre Deezer : on le joue ici, à la même seconde. La réponse dit si
    /// ça a marché ; sinon le téléphone reprend la lecture.
    private func phonePlay(_ message: [String: Any], for connection: NWConnection) {
        let title = String((message["title"] as? String ?? "").prefix(200))
        let artist = String((message["artist"] as? String ?? "").prefix(200))
        let duration = min(max(message["duration"] as? Double ?? 0, 0), 36000)
        let position = min(max(message["position"] as? Double ?? 0, 0), 36000)
        let reply = { [weak self] (ok: Bool, why: String) in
            self?.send(["type": "phone_play_result", "ok": ok], to: connection)
            OneAtATime.log("Mode ordinateur : \(title) → \(ok ? "joué" : "échec : " + why)")
        }
        guard !title.isEmpty else { return reply(false, "titre vide") }
        // Le même titre redemandé tout de suite (deux alertes d'un seul démarrage) : déjà en route.
        let key = title + "|" + artist
        if key == lastHandoff, Date().timeIntervalSince(lastHandoffAt) < 0.5 { return reply(true, "") }
        lastHandoff = key
        lastHandoffAt = Date()
        // Le titre est déjà celui du Mac : un appui sur « lecture » dans Deezer sur le téléphone
        // remet le Mac en lecture. La pause depuis le téléphone n'existe pas : Deezer n'accepte
        // qu'un appareil à la fois et relance le Mac de lui-même (essayé le 15/12). La pause se
        // fait depuis la télécommande d'Oval ou le Mac.
        if let t = model.track, t.bundleID == DeezerPilot.bundle,
           t.title.caseInsensitiveCompare(title) == .orderedSame {
            // On laisse Deezer finir de couper le Mac, puis on relance (un second essai au besoin).
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.model.players.deezer.resume()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if self?.model.track?.isPlaying != true { self?.model.players.deezer.resume() }
                }
            }
            return reply(true, "")
        }
        // Une demi-seconde de calme : Deezer affiche « quelqu'un écoute en même temps » sur le
        // téléphone si le Mac démarre avant qu'il ait fini de s'arrêter.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.model.players.deezer.handoff(title: title, artist: artist, duration: duration) { [weak self] ok, why in
                reply(ok, why)
                // Une fois lancé, on se place où en était le téléphone (si c'est plus qu'un début).
                guard ok, position > 3 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { _ = self?.perform("seek", position) }
            }
        }
    }

    /// Pareil pour Apple Music : le téléphone annonce un titre, on le met dans la file de Music,
    /// juste après le titre en cours, et on le joue.
    private func musicPlay(_ message: [String: Any], for connection: NWConnection) {
        let title = String((message["title"] as? String ?? "").prefix(200))
        let artist = String((message["artist"] as? String ?? "").prefix(200))
        let duration = min(max(message["duration"] as? Double ?? 0, 0), 36000)
        let position = min(max(message["position"] as? Double ?? 0, 0), 36000)
        let reply = { [weak self] (ok: Bool, why: String) in
            self?.send(["type": "phone_play_result", "ok": ok], to: connection)
            OneAtATime.log("Mode ordinateur (Apple Music) : \(title) → \(ok ? "joué" : "échec : " + why)")
        }
        guard !title.isEmpty else { return reply(false, "titre vide") }
        let key = "apple|" + title + "|" + artist
        if key == lastHandoff, Date().timeIntervalSince(lastHandoffAt) < 0.5 { return reply(true, "") }
        lastHandoff = key
        lastHandoffAt = Date()
        let music = Player.music.rawValue
        // Le même titre est déjà dans Music : un appui sur lecture le relance.
        if let t = model.track, t.bundleID == music, t.title.caseInsensitiveCompare(title) == .orderedSame {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                AppleScript.run("tell application id \"com.apple.Music\" to play")
                _ = self
            }
            return reply(true, "")
        }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: music).isEmpty else {
            return reply(false, "Music n'est pas ouvert")
        }
        Search.match(title: title, artist: artist, duration: duration) { [weak self] id in
            guard let self, let id else { return reply(false, "titre introuvable chez Apple (cherché « \(title) » de « \(artist) », \(Int(duration)) s)") }
            // La file n'est pilotable que sur l'app que macOS tient pour « en cours » : on met Music
            // en tête (son coupé le temps de l'opération) s'il ne l'est pas.
            let proceed = { [weak self] in
                NowQueue.run("list", pictures: false) { before in
                    let known = Set(before.items.map(\.key))
                    NowQueue.run("add", item: id, after: "0", pictures: false) { after in
                        guard let added = after.items.first(where: { !known.contains($0.key) && $0.manual }) else {
                            return reply(false, "ajout dans la file de Music impossible")
                        }
                        NowQueue.run("play", item: added.key, pictures: false) { _ in
                            AppleScript.run("tell application id \"com.apple.Music\" to play") { _ in
                                reply(true, "")
                                guard position > 3 else { return }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { _ = self?.perform("seek", position) }
                            }
                        }
                    }
                }
            }
            // On laisse une seconde à Apple pour comprendre que le téléphone s'est arrêté : sinon
            // il affiche son message « compte utilisé sur deux appareils ».
            let ready = { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { proceed() } }
            if self.model.players.elected == music { return ready() }
            AppleScript.run("""
            tell application id "com.apple.Music"
              set v to sound volume
              set sound volume to 0
              play
              delay 0.6
              pause
              set sound volume to v
            end tell
            """) { _ in ready() }
        }
    }

    // MARK: - File d'attente

    // MARK: - Recherche

    /// Seul Music sait recevoir un titre.
    private var spotifyShown: Bool { model.track?.bundleID == Player.spotify.rawValue }

    private var canAdd: Bool {
        piloted || (model.track?.bundleID == "com.apple.Music" && model.players.elected == "com.apple.Music")
    }

    private func search(_ query: String, for connection: NWConnection) {
        let answer = { [weak self] (found: [Search.Hit]) in
            guard let self else { return }
            if hits.count > 300 { hits = [:] }
            found.forEach { self.hits[$0.key] = $0 }
            send(["type": "search", "q": query, "items": found.map {
                ["key": $0.key, "title": $0.title, "artist": $0.artist, "art": $0.art, "liked": $0.liked]
            }], to: connection)
        }
        if piloted { model.players.deezer.search(query, then: answer) } else { Search.run(query, then: answer) }
    }

    private func add(_ hit: Search.Hit, last: Bool, for connection: NWConnection) {
        let answer = { [weak self] (ok: Bool) in
            self?.send(["type": "added", "title": hit.title, "last": last, "ok": ok], to: connection)
        }
        if piloted {
            return model.players.deezer.add(hit.storeID, last: last) { [weak self] ok in
                answer(ok)
                self?.readQueue()
            }
        }
        let insert = { [weak self] (id: String) in
            let before = Set(self?.upNext.items.map(\.key) ?? [])
            NowQueue.run("add", item: id, after: last ? "1" : "0") { state in
                self?.show(state)
                answer(state.items.contains { !before.contains($0.key) && $0.manual })
            }
        }
        if !hit.storeID.isEmpty { return insert(hit.storeID) }
        Search.storeID(of: hit) { id in
            if let id { insert(id) } else { answer(false) }
        }
    }

    /// Deezer a sa propre file, lue et rangée par son pilote.
    private var piloted: Bool { model.track?.bundleID == DeezerPilot.bundle && model.players.deezer.connected }

    private func readQueue() {
        guard !clients.isEmpty else { return }
        if piloted { return model.players.deezer.queue { [weak self] in self?.show($0) } }
        // Spotify ne donne pas la suite : liste vide (la télécommande la cache).
        if spotifyShown { return show(NowQueue.State()) }
        NowQueue.run("list") { [weak self] in self?.show($0) }
    }

    /// Un titre ajouté ou déplacé sur le Mac ne prévient personne : tant qu'un
    /// téléphone regarde, on relit sans les pochettes et on ne renvoie que si ça a bougé.
    private func checkQueue() {
        guard !clients.isEmpty, !checkingQueue else { return }
        if piloted {
            return model.players.deezer.queue { [weak self] state in
                if state.items.map(\.key) != self?.upNext.items.map(\.key) { self?.show(state) }
            }
        }
        if spotifyShown { return }
        checkingQueue = true
        NowQueue.run("list", pictures: false) { [weak self] state in
            guard let self else { return }
            checkingQueue = false
            if state.items.map(\.key) != upNext.items.map(\.key) { readQueue() }
        }
    }

    private func show(_ state: NowQueue.State) {
        upNext = state
        clients.values.forEach { send(queueMessage(), to: $0) }
    }

    /// Le premier élément est le titre en cours : la suite est ce qui vient après.
    private func queueMessage() -> [String: Any] {
        queueArt = [:]
        let mine = model.track.map { $0.bundleID == model.players.elected } ?? false
        let items: [[String: Any]] = (mine ? Array(upNext.items.dropFirst()) : []).map { item in
            var art = item.artURL
            if let data = item.art {
                art = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
                queueArt[art] = data
            }
            return ["key": item.key, "title": item.title, "artist": item.artist, "art": art,
                    "manual": item.manual || movedKeys.contains(item.key)]
        }
        var previous: Any = NSNull()
        if let last = history.last, last.bundle == model.track?.bundleID {
            var art = ""
            if let data = last.art?.jpeg(width: 480) {
                art = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
                queueArt[art] = data
            }
            previous = ["title": last.title, "artist": last.artist, "art": art]
        }
        return ["type": "queue", "previous": previous, "current": upNext.items.first?.key ?? "", "items": items,
                "app": model.track?.sourceName ?? "", "canAdd": canAdd, "canMove": upNext.canMove, "canPlay": upNext.canPlay]
    }

    private func remember() {
        guard let t = model.track, !t.placeholder else { return }
        let new = Played(bundle: t.bundleID, title: t.title, artist: t.artist, art: t.artwork)
        if let old = nowPlayed, old.bundle != new.bundle {
            history = []
        } else if let old = nowPlayed, old.title != new.title {
            // Revenu en arrière : on dépile. Sinon on empile celui qu'on quitte.
            if history.last?.title == new.title { history.removeLast() } else { history.append(old) }
            if history.count > 30 { history.removeFirst() }
        }
        nowPlayed = new
    }

    private func trackChanged() {
        remember()
        guard !clients.isEmpty else { return }
        broadcast()
        let title = (model.track?.sourceName ?? "") + (model.track?.title ?? "")
        if title != lastTitle {
            lastTitle = title
            // L'app met un instant à préparer la suite.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.readQueue() }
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
                                      "volumeOf": "Mac"]
        var can: [String] = volume == nil ? [] : ["volume"]
        if let t = model.track {
            var media: [String: Any] = [
                "title": t.title, "artist": t.artist, "album": t.album,
                "duration": t.duration > 0 ? t.duration : NSNull(),
                "position": t.position(at: Date()), "rate": t.isPlaying ? 1 : 0,
                "app": ["name": t.sourceName, "bundle": t.bundleID], "wide": t.isWide,
            ]
            media["quality"] = t.quality
            media["badge"] = t.badge
            media["shuffle"] = t.shuffle
            media["repeat"] = t.repeatMode?.rawValue
            media["favorite"] = t.favorite
            if t.favoritePending { media["favoritePending"] = true }
            media["artworkId"] = artworkID(t.artwork)
            message["media"] = media
            if !t.detached || t.bundleID == DeezerPilot.bundle { can += ["toggle", "next", "previous", "seek"] }
            if t.shuffle != nil { can.append("shuffle") }
            if t.repeatMode != nil { can.append("repeat") }
            if t.favorite != nil { can.append("favorite") }
        }
        message["can"] = can
        // L'apparence réglée sur le Mac : l'îlot du téléphone la reprend.
        let look = Settings.shared
        message["look"] = ["bars": look.barStyle, "favorite": look.showFavorite, "shuffle": look.showShuffle,
                           "repeat": look.showRepeat, "copy": look.showCopy, "wave": !look.noCompactWaveform]
        message["sources"] = model.others.map { ["bundle": $0.bundle, "name": $0.name] }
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
            if AppVolume.macHasVolume { runScript("set volume output volume \(level)") }
            else {
                AppVolume.shared.master = volume!
                // macOS ne prévient pas pour notre volume : on montre la jauge nous-mêmes.
                if Settings.shared.sound { model.audio?.showVolume(volume!) }
            }
            if let app = model.track?.bundleID { model.hudKeys?.volumeReached(level, app) }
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
        case "back":
            if let player = t.player { model.players.send("previous track", to: player) } else { model.previous() }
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

    /// La carte son à molette : notre volume général. Sinon celui du Mac.
    private func readVolume() {
        guard AppVolume.macHasVolume else {
            volume = AppVolume.shared.master
            return broadcast()
        }
        let asked = Date()
        runScript("output volume of (get volume settings)") { [weak self] output in
            // Une valeur lue avant le dernier réglage est périmée.
            guard let self, volumeSet < asked else { return }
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
