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
    @Published var pin: String?
    @Published var connected = 0 { didSet { NotificationCenter.default.post(name: .phonesListChanged, object: nil) } }
    var pairingOpen = false          // la fenêtre « Connecter mon téléphone » est ouverte : un code frais doit y rester affiché

    let model: IslandModel
    var setup: NWListener?
    var web: NWListener?
    var socket: NWListener?
    var clients: [ObjectIdentifier: NWConnection] = [:]   // appairés seulement
    var names: [ObjectIdentifier: String] = [:]           // nom de chaque téléphone (pair / auth)
    var phoneShown: ObjectIdentifier?                     // le téléphone dont le lecteur du Mac montre le morceau
    var phoneArt: (title: String, image: NSImage)?        // la dernière pochette reçue d'un téléphone
    var handoffAt: [String: Date] = [:]     // dernière bascule dans chaque sens : un double clic n'en fait qu'une
    var handoffResume = false       // on a coupé le Mac pour passer au téléphone : à relancer si ça rate
    var micPhones: Set<ObjectIdentifier> = []             // ceux dont le micro est ouvert
    var modeWatch: AnyCancellable?
    var outputWatch: AnyCancellable?
    var agendaWatch: AnyCancellable?
    var calendarWatch: AnyCancellable?
    var offered: [String: URL] = [:]                      // fichiers proposés aux téléphones (id → fichier)
    var offerOrder: [String] = []
    var offeredSize: [String: Int64] = [:]
    var uploadCancel: (() -> Void)?
    var lastShuffle: Bool?
    var looks: AnyCancellable?
    var owners: [ObjectIdentifier: String] = [:]          // empreinte du jeton de chacun
    var pending = 0
    var pinExpires = Date.distantPast
    var pinAttempts = 0
    var watch: AnyCancellable?
    var others: AnyCancellable?
    var marks: AnyCancellable?
    var timer: Timer?
    /// Le dernier état envoyé (sans la position) : on ne renvoie rien si rien n'a changé (moins de trafic, moins de batterie côté téléphone).
    var lastSent: (signature: String, position: Double, at: Date)?
    var volume: Double?
    var volumeSet = Date.distantPast
    var volumeWork: DispatchWorkItem?
    var artworks: [String: Data] = [:]
    /// Les dernières listes envoyées, par numéro (« joue le 3e titre de la liste n° 12 »,
    /// même après un retour en arrière ou une reconnexion).
    /// Pochettes de la dernière file envoyée, par numéro.
    var queueArt: [String: Data] = [:]
    /// Pochettes des résultats de recherche (adresse → octets), servies comme celles de la liste.
    var hitArt: [String: Data] = [:]
    var lastSearch: (query: String, hits: [Search.Hit], connection: NWConnection)?
    var upNext = NowQueue.State()
    var movedKeys = Set<String>()     // titres déplacés depuis le téléphone
    private(set) var fingerprint: String?          // voir Certificate.fingerprint
    var checkingQueue = false
    var queuePoll: Timer?
    var masterWatch: NSObjectProtocol?
    var hitsFrom = ""                        // Deezer ou Apple Music : qui a donné `hits`
    var hits: [String: Search.Hit] = [:]     // résultats envoyés, les seuls qu'on accepte d'ajouter
    var lastTitle = ""
    /// Le titre en cours et ceux d'avant : macOS ne donne que la suite de la file.
    struct Played { let bundle, title, artist: String; let art: NSImage? }
    var nowPlayed: Played?
    var history: [Played] = []
    let network = NWPathMonitor()
    var servedAddress: String?
    var wanted = false
    var lastArtwork: (image: NSImage?, id: String?) = (nil, nil)

    // On ne garde que l'empreinte des jetons.
    var tokens: [String] {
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

    func networkChanged() {
        guard wanted, Self.address != servedAddress else { return }
        stop()
        start()
    }

    func stop() {
        setup?.cancel(); web?.cancel(); socket?.cancel()
        setup = nil; web = nil; socket = nil
        clients.values.forEach { $0.cancel() }
        clients = [:]
        connected = 0
        timer?.invalidate()
        queuePoll?.invalidate()
        queuePoll = nil
        masterWatch.map(NotificationCenter.default.removeObserver)
        masterWatch = nil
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
        options.maximumMessageSize = 1_048_576  // le téléphone envoie des pochettes : celle du titre, celles de sa file
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        socket = listen(Self.port + 2, parameters) { [weak self] in self?.accept($0) }
        socket?.service = NWListener.Service(type: "_island._tcp")

        watch = model.$track.sink { [weak self] track in
            DispatchQueue.main.async { self?.trackChanged() }
        }
        others = model.$others.sink { [weak self] _ in DispatchQueue.main.async { self?.broadcast() } }
        // Une pastille posée sur le Mac doit aussi apparaître sur le téléphone : on renvoie la file.
        // Un réglage d'apparence change sur le Mac : les téléphones le reçoivent tout de suite, sans attendre un titre.
        looks = Settings.shared.objectWillChange.debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.broadcast() }
        model.onCancel = { [weak self] in self?.cancelTransfer() }
        model.onBanner = { [weak self] banner in self?.sendNotification(banner) }
        model.onNotifRemove = { [weak self] keys in
            guard let self else { return }
            clients.values.forEach { self.send(["type": "notif_remove", "keys": keys], to: $0) }
        }
        model.onNotifReply = { [weak self] key, text in
            guard let self else { return }
            clients.values.forEach { self.send(["type": "notif_reply", "key": key, "text": text], to: $0) }
        }
        model.onDrop = { [weak self] urls, index in self?.sendFiles(urls, phoneIndex: index) }
        agendaWatch = model.$events.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; let message = self.agendaMessage(); self.clients.values.forEach { self.send(message, to: $0) } }
        }
        // Le calendrier allumé ou éteint : la page « Agenda » du téléphone apparaît ou disparaît.
        calendarWatch = Settings.shared.$calendar.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; let message = self.agendaMessage(); self.clients.values.forEach { self.send(message, to: $0) } }
        }
        outputWatch = model.$outputName.dropFirst().sink { [weak self] _ in self?.broadcast() }
        modeWatch = model.$mode.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.sendMode() }
        }
        marks = model.$queueMarked.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.clients.isEmpty else { return }
                self.clients.values.forEach { self.send(self.queueMessage(), to: $0) }
            }
        }
        // Deezer ne prévient pas quand sa file change (un titre ajouté dans son app) : les téléphones branchés la relisent toutes les 1,5 s.
        queuePoll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, !clients.isEmpty, piloted else { return }
            checkQueue()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self, !clients.isEmpty else { return }
            readVolume()
        }
        timer?.tolerance = 10
        // Le volume changé sur le Mac part tout de suite vers les téléphones (le minuteur ne sert que de filet).
        model.audio?.onChange = { [weak self] in
            guard let self, !clients.isEmpty else { return }
            volumeWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.readVolume() }
            volumeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        // Pareil pour notre volume général (carte son à molette), que macOS ne connaît pas.
        SpotifyAPI.shared.onChange = { [weak self] token in
            guard let self else { return }
            let message: [String: Any] = ["type": "spotify_auth", "refresh": token]
            self.clients.values.forEach { self.send(message, to: $0) }
        }
        masterWatch = NotificationCenter.default.addObserver(forName: AppVolume.masterChanged, object: nil, queue: .main) { [weak self] _ in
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

    func listen(_ port: UInt16, _ parameters: NWParameters,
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
    func serve(_ connection: NWConnection, secure: Bool) {
        let idle = DispatchWorkItem { connection.cancel() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: idle)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, error in
            idle.cancel()
            guard let self, error == nil, let data, !data.isEmpty else { return connection.cancel() }
            let words = String(decoding: data.prefix(300), as: UTF8.self).split(separator: " ", maxSplits: 2)
            if secure, words.count > 1, words[0] == "POST", words[1].hasPrefix("/upload?") {
                return receiveUpload(connection, first: data, path: String(words[1]))
            }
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

    func route(_ path: String, secure: Bool, _ reply: @escaping (Data?, String, String) -> Void) {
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
            guard parts.count == 2, let art = queueArt[String(parts[0])] ?? hitArt[String(parts[0])],
                  let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
            else { return reply(nil, "text/plain", "no-store") }
            reply(art, "image/jpeg", "private, max-age=86400")
        case (true, _) where path.hasPrefix("/file/"):
            reply(fileData(path), "application/octet-stream", "no-store")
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
}

extension Notification.Name {
    /// La liste des téléphones appairés (ou leur état en ligne) a changé : la page Réglages › Téléphone se redessine.
    static let phonesListChanged = Notification.Name("phonesListChanged")
}
