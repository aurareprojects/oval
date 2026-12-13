import AppKit
import Combine
import CryptoKit
import Network

// La télécommande (voir PROTOCOL.md) : un petit serveur sur le réseau local.
//   - port 8765 : sert la page web du téléphone (web/remote.html)
//   - port 8766 : WebSocket (état en direct et commandes)
// Il ne répond qu'aux adresses du réseau local et aux téléphones appairés.
// Tout tourne sur le fil principal (très peu de trafic).

final class RemoteServer: ObservableObject {
    static let port: UInt16 = 8765

    /// Code d'appairage affiché à l'écran (`nil` : pas d'appairage en cours).
    @Published private(set) var pin: String?
    @Published private(set) var connected = 0

    private let model: IslandModel
    private var web: NWListener?
    private var socket: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]   // appairés seulement
    private var pending = 0
    private var pinExpires = Date.distantPast
    private var pinAttempts = 0
    private var watch: AnyCancellable?
    private var timer: Timer?
    private var volume: Double?
    private var artworks: [String: Data] = [:]

    // On ne garde que l'empreinte des jetons.
    private var tokens: [String] {
        get { UserDefaults.standard.stringArray(forKey: "phones") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "phones") }
    }

    init(model: IslandModel) {
        self.model = model
        if !tokens.isEmpty { start() }
    }

    func start() {
        guard web == nil else { return }
        web = listen(Self.port, NWParameters.tcp) { [weak self] in self?.servePage($0) }

        let parameters = NWParameters.tcp
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.maximumMessageSize = 4096
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        socket = listen(Self.port + 1, parameters) { [weak self] in self?.accept($0) }
        socket?.service = NWListener.Service(type: "_island._tcp")

        watch = model.$track.sink { [weak self] track in
            DispatchQueue.main.async { self?.broadcast() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            guard let self, !clients.isEmpty else { return }
            readVolume()
        }
        readVolume()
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

    // MARK: - Page web

    private func servePage(_ connection: NWConnection) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self)
            let page = Bundle.main.url(forResource: "remote", withExtension: "html").flatMap { try? Data(contentsOf: $0) }
            let found = request.hasPrefix("GET / ") ? page : nil
            let body = found ?? Data("Introuvable".utf8)
            let head = "HTTP/1.1 \(found == nil ? "404 Not Found" : "200 OK")\r\n"
                + "Content-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\n"
                + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    // MARK: - Appairage

    func startPairing() {
        start()
        pin = String(format: "%06d", Int.random(in: 0...999_999))
        pinExpires = Date().addingTimeInterval(120)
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
            var welcome: [String: Any] = ["type": "welcome", "host": ["name": Host.current().localizedName ?? "Mac", "os": "macOS"]]
            welcome["token"] = newToken
            send(welcome, to: connection)
            send(state(), to: connection)
            readVolume()
            return
        }

        switch type {
        case "ping": send(["type": "pong"], to: connection)
        case "artwork_get":
            if let key = message["artworkId"] as? String, let data = artworks[key] {
                send(["type": "artwork", "artworkId": key, "mime": "image/jpeg", "data": data.base64EncodedString()], to: connection)
            }
        case "command":
            let ok = perform(message["action"] as? String ?? "", message["value"] as? Double)
            send(["type": "ack", "id": message["id"] ?? 0, "ok": ok], to: connection)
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

    // MARK: - État et commandes

    private func broadcast() {
        guard !clients.isEmpty else { return }
        let message = state()
        clients.values.forEach { send(message, to: $0) }
    }

    private func state() -> [String: Any] {
        var message: [String: Any] = ["type": "state", "media": NSNull(), "volume": volume ?? NSNull()]
        var can: [String] = volume == nil ? [] : ["volume"]
        if let t = model.track {
            var media: [String: Any] = [
                "title": t.title, "artist": t.artist, "album": t.album,
                "duration": t.duration > 0 ? t.duration : NSNull(),
                "position": t.position(at: Date()), "rate": t.isPlaying ? 1 : 0,
                "app": ["name": t.sourceName], "wide": t.isWide,
            ]
            media["quality"] = t.quality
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

    /// Réduit la pochette (600 px) et lui donne un identifiant.
    private func artworkID(_ image: NSImage?) -> String? {
        if image === lastArtwork.image { return lastArtwork.id }
        var id: String?
        if let image, image.size.width > 0 {
            let scale = min(1, 600 / image.size.width)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let small = NSImage(size: size, flipped: false) { image.draw(in: $0); return true }
            if let tiff = small.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                id = SHA256.hash(data: jpeg).prefix(6).map { String(format: "%02x", $0) }.joined()
                artworks = [id!: jpeg]
            }
        }
        lastArtwork = (image, id)
        return id
    }

    private func perform(_ action: String, _ value: Double?) -> Bool {
        if action == "volume", let value {
            volume = min(max(value, 0), 1)
            _ = runScript("set volume output volume \(Int(volume! * 100))")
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

    private func readVolume() {
        runScript("output volume of (get volume settings)") { [weak self] output in
            // « missing value » : sortie dont le volume ne se règle pas (certaines cartes son).
            self?.volume = Double(output).map { $0 / 100 }
            self?.broadcast()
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
