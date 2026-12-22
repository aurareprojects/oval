import AppKit
import Combine
import CryptoKit
import Network

// WebSocket : messages du téléphone de la télécommande (voir RemoteServer.swift pour l'ensemble et PROTOCOL.md pour le protocole).

extension RemoteServer {
    // MARK: - WebSocket

    /// La liste des téléphones a changé : le modèle la garde (pour « envoyer à… »), chaque télécommande la reçoit.
    func phonesChanged() {
        let phones = clients.keys.compactMap { key in names[key].map { Phone(id: key.hashValue, name: $0) } }.sorted { $0.name < $1.name }
        model.phones = phones
        let message: [String: Any] = ["type": "phones", "phones": phones.map { ["name": $0.name] }]
        clients.values.forEach { send(message, to: $0) }
    }

    /// La recherche en cours, la même partout.
    func tellSearch(_ q: String, except: ObjectIdentifier? = nil) {
        for (id, connection) in clients where id != except { send(["type": "search_text", "q": q], to: connection) }
    }

    /// Le mode de l'îlot a changé : on prévient les télécommandes.
    func sendMode() {
        let message: [String: Any] = ["type": "mode", "mode": model.mode.rawValue]
        clients.values.forEach { send(message, to: $0) }
    }

    /// Un téléphone ouvre ou ferme son micro (ou se débranche, ce qui le ferme).
    func phoneMic(_ on: Bool, from id: ObjectIdentifier) {
        if on { micPhones.insert(id) } else { micPhones.remove(id) }
        model.players.phoneMic = !micPhones.isEmpty
    }

    func accept(_ connection: NWConnection) {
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
                if let name = self?.names[id], self?.model.phoneNow?.phone == name { self?.model.phoneNow = nil }
                if self?.phoneShown == id { self?.model.phoneTrack = nil; self?.phoneShown = nil }
                self?.names[id] = nil
                self?.phoneMic(false, from: id)
                self?.connected = self?.clients.count ?? 0
                self?.phonesChanged()
            default: break
            }
        }
        // 10 s pour s'identifier.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            if self?.clients[id] == nil { connection.cancel() }
        }
        receive(connection, done)
    }

    func receive(_ connection: NWConnection, _ done: @escaping () -> Void) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, error == nil, let data,
                  let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return connection.cancel() }
            handle(message, from: connection, done)
            receive(connection, done)
        }
    }

    func handle(_ message: [String: Any], from connection: NWConnection, _ done: () -> Void) {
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
                guard let pin, Date() < pinExpires, pinAttempts < 5 else {
                    OneAtATime.log("appairage refusé : \(self.pin == nil ? "aucun code ouvert" : Date() >= pinExpires ? "code expiré" : "trop d'essais")")
                    return refuse("bad_pin")
                }
                pinAttempts += 1
                guard message["pin"] as? String == pin else {
                    OneAtATime.log("appairage refusé : code reçu « \(message["pin"] as? String ?? "?") », attendu « \(pin) » (essai \(pinAttempts))")
                    return refuse("bad_pin")
                }
                OneAtATime.log("appairage accepté : \(message["name"] as? String ?? "?")")
                // SystemRandomNumberGenerator : aléa de qualité cryptographique sur macOS.
                if let name = message["name"] as? String, !name.isEmpty { dropPhones(named: String(name.prefix(40))) }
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
            // Seule la connexion qui donne un nom est un téléphone à qui envoyer (la page de réglages, dans l'appli, se branche aussi, sans nom).
            if let name = message["name"] as? String, !name.isEmpty {
                names[id] = String(name.prefix(40))
                phoneNames[owner] = String(name.prefix(40))
            }
            connected = clients.count
            NotificationCenter.default.post(name: .phonesListChanged, object: nil)
            var welcome: [String: Any] = ["type": "welcome", "version": Updates.current,
                                          "host": ["name": Host.current().localizedName ?? "Mac", "os": "macOS"]]
            welcome["token"] = newToken
            send(welcome, to: connection)
            phonesChanged()        // après « welcome » : le téléphone qui s'appaire attend cette réponse-là en premier
            send(["type": "mode", "mode": model.mode.rawValue], to: connection)
            // Le volume d'abord : sans téléphone branché on ne le suivait pas, et celui d'il y a une heure partait avec
            // l'état (le premier « baisser » du téléphone faisait monter le Mac à 90).
            readVolume()
            // Personne n'écoutait : la file gardée peut avoir des heures (elle est relue juste après), et l'agenda être celui d'hier.
            if clients.count == 1 {
                upNext = NowQueue.State()
                if !model.demoCalendar, let today = model.agenda?.today() { model.events = today }
            }
            send(state(), to: connection)
            send(agendaMessage(), to: connection)
            send(queueMessage(), to: connection)
            // Un seul compte Spotify pour les deux appareils : on donne le nôtre au téléphone qui se branche.
            if SpotifyAPI.shared.connected { send(["type": "spotify_auth", "refresh": SpotifyAPI.shared.shared], to: connection) }
            if model.searching, -(model.searchLeft ?? Date()).timeIntervalSinceNow < 600 {
                send(["type": "search_text", "q": model.searchText], to: connection)
            }
            readQueue()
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
        case "queue_get": readQueue()
        case "file_status": fileStatus(message, from: connection)
        case "prefs_get": send(prefsMessage(), to: connection)
        case "prefs_set":
            setPref(message["key"] as? String ?? "", message["value"] as? Bool)
            send(prefsMessage(), to: connection)
        case "phone_notif": showNotification(message)
        case "notif_remove": model.notifsGone(Set((message["keys"] as? [String] ?? []).prefix(100)))
        case "phone_mic": phoneMic(message["on"] as? Bool ?? false, from: ObjectIdentifier(connection))
        case "update_check":
            Updates.check { [weak self] answer in self?.send(["type": "update", "message": answer], to: connection) }
        case "forget":
            // Ce téléphone, et lui seul : sa page et son service ont le même jeton.
            guard let owner = owners[id] else { return }
            forgetPhone(owner)
        case "source_play":
            guard let bundle = message["bundle"] as? String, model.others.contains(where: { $0.bundle == bundle }) else { return }
            model.players.play(bundle)
        case "phone_state":
            let title = String((message["title"] as? String ?? "").prefix(200))
            let name = names[id] ?? tr("Téléphone")
            let playing = message["playing"] as? Bool == true
            let artist = String((message["artist"] as? String ?? "").prefix(200))
            let position = message["position"] as? Double ?? 0
            if playing, !title.isEmpty {
                model.phoneNow = .init(phone: name, title: title, artist: artist, position: position)
            } else if model.phoneNow?.phone == name { model.phoneNow = nil }
            // Le lecteur du Mac suit : ce morceau s'il joue, et il y reste en pause (pour le relancer d'ici).
            guard !title.isEmpty else { if phoneShown == id { model.phoneTrack = nil; phoneShown = nil }; return }
            guard playing || (phoneShown == id && model.phoneTrack != nil) else { return }
            if playing, model.track?.isPlaying == true { return }
            phoneShown = id
            var t = NowPlaying(sourceName: name, bundleID: "phone:" + String((message["app"] as? String ?? "").prefix(100)),
                               title: title, artist: artist, album: "", duration: message["duration"] as? Double ?? 0,
                               isPlaying: playing, position: position)
            let badge = message["badge"] as? String ?? ""
            t.badge = ["lossless", "hires", "atmos", "hifi"].contains(badge) ? badge : nil
            t.output = (message["output"] as? String).map { String($0.prefix(60)) }.flatMap { $0.isEmpty ? nil : $0 }
            if let art = phoneArt, art.title == title { t.artwork = art.image }
            else if let old = model.phoneTrack { t.artwork = old.artwork; t.coverOf = old.title == title ? old.coverOf : (old.coverOf ?? old.title) }
            t.tint = t.artwork?.tint      // sans ça, les barres du Mac restaient blanches pour un morceau du téléphone
            model.phoneTrack = t
        case "phone_volume":
            guard phoneShown == id, model.showsPhone, let value = message["value"] as? Double, value.isFinite else { return }
            let level = min(max(value, 0), 1)
            model.phoneVolume = (level, Date())
            if Settings.shared.sound { model.audio?.showVolume(level, phone: true) }
        case "search_text":
            let q = String((message["q"] as? String ?? "").prefix(200))
            model.searchArrived(q)
            tellSearch(q, except: id)
        case "phone_art":
            guard let title = message["title"] as? String, let base64 = message["data"] as? String, base64.count < 2_000_000,
                  let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { return }
            phoneArt = (title, image)
            if phoneShown == id, model.phoneTrack?.title == title {
                model.phoneTrack?.artwork = image
                model.phoneTrack?.tint = image.tint
                model.phoneTrack?.coverOf = nil
            }
        case "phone_queue_state":
            guard phoneShown == id else { return }
            model.phoneQueueArrived(message["items"] as? [[String: Any]] ?? [],
                                    canPlay: message["canPlay"] as? Bool ?? false, canMove: message["canMove"] as? Bool ?? false)
        case "phone_search":
            guard phoneShown == id else { return }
            model.phoneSearchArrived(message["q"] as? String ?? "", message["items"] as? [[String: Any]] ?? [])
        case "handoff_to_mac":
            guard let title = message["title"] as? String, !title.isEmpty else { return }
            handoffToMac(title: String(title.prefix(200)), artist: String((message["artist"] as? String ?? "").prefix(200)),
                         position: message["position"] as? Double ?? 0, app: message["app"] as? String ?? "")
        case "handoff_result":
            if message["ok"] as? Bool != true {
                handoffFailed(model.track?.title ?? "", tr("Introuvable sur le téléphone"))
                if handoffResume, model.track?.isPlaying == false { model.togglePlay() }
            }
            handoffResume = false
        case "handoff_ask":
            handoffToPhone(connection)
        case "search":
            let query = String((message["q"] as? String ?? "").prefix(100)).trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty, canAdd else { return }
            search(query, for: connection)
        case "spotify_auth":
            // Relié sur le téléphone : le Mac prend ce compte s'il n'a pas le sien (ou si le téléphone vient de le changer).
            let token = message["refresh"] as? String ?? ""
            if message["force"] as? Bool == true || (!SpotifyAPI.shared.connected && !token.isEmpty) { SpotifyAPI.shared.adopt(token) }
        case "queue_add":
            // Spotify : une ligne de la file peut être remise à la fin.
            if canAdd, model.spotified, let key = message["key"] as? String, let row = upNext.items.first(where: { $0.key == key }) {
                return add(Search.Hit(storeID: row.track, title: row.title, artist: row.artist, art: row.artURL), last: true, for: connection)
            }
            guard canAdd, hitsFrom == model.searchService, let key = message["key"] as? String, !Search.isAlbum(key), let hit = hits[key] else { return }
            add(hit, last: message["last"] as? Bool ?? false, for: connection)
        case "queue_launch":
            // Un résultat de recherche, ou une ligne de la file (repère « place:numéro »).
            guard canAdd, let key = message["key"] as? String, let kind = message["kind"] as? String,
                  kind == "mix" || kind == "album" else { return }
            let row = upNext.items.first { $0.key == key }
            let done: (Bool) -> Void = { [weak self] _ in
                for delay in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.readQueue() } }
            }
            if let row { model.launch(row, kind: kind, then: done) }
            else if let hit = hits[key], hitsFrom == model.searchService { model.launch(hit, kind: kind, then: done) }
        case "queue_remove":
            guard canAdd, !model.spotified, let key = message["key"] as? String, upNext.items.contains(where: { $0.key == key }) else { return }
            if piloted { return model.players.deezer.remove(key) { [weak self] in self?.readQueue() } }
            NowQueue.run("remove", item: key) { [weak self] _ in self?.readQueue() }
        case "queue_clear":
            guard canAdd, !model.spotified else { return }
            // D'abord les titres ajoutés ou remontés ; s'il n'y en a plus, toute la suite.
            let next = NowQueue.upcoming(upNext.items, current: model.track?.title)
            let marked = next.filter { model.isMarked($0) || $0.manual || movedKeys.contains($0.key) }
            let ours = (marked.isEmpty ? next : marked).map(\.key)
            if piloted { return model.players.deezer.clear(all: marked.isEmpty) { [weak self] in self?.readQueue() } }
            guard !ours.isEmpty else { return }
            NowQueue.run("clear", item: ours.joined(separator: ",")) { [weak self] _ in self?.readQueue() }
        case "queue_play", "queue_move":
            // On n'accepte que des repères de la file qu'on vient d'envoyer.
            let keys = Set(upNext.items.map(\.key))
            guard let key = message["key"] as? String, keys.contains(key) else { return }
            if model.spotified {
                guard type == "queue_play" else { return }
                let index = (NowQueue.upcoming(upNext.items, current: model.track?.title).firstIndex { $0.key == key } ?? 0) + 1
                SpotifyAPI.shared.skip(index) { [weak self] in self?.readQueue() }
            } else if piloted {
                if type == "queue_play" {
                    model.players.deezer.play(key)
                } else {
                    guard let after = message["after"] as? String, keys.contains(after) else { return }
                    model.players.deezer.move(key, after: after) { [weak self] in self?.readQueue() }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.readQueue() }
            } else if type == "queue_play" {
                NowQueue.run("play", item: key) { [weak self] in self?.show($0) }
            } else {
                guard let after = message["after"] as? String, keys.contains(after) else { return }
                movedKeys.insert(key)
                model.mark(key)
                NowQueue.run("move", item: key, after: after) { [weak self] state in
                    self?.show(state)
                    // Music met un instant à ranger sa file.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.readQueue() }
                }
            }
        default: send(["type": "error", "code": "bad_message"], to: connection)
        }
    }

    func send(_ message: [String: Any], to connection: NWConnection, then: @escaping () -> Void = {}) {
        var message = message
        message["v"] = 1
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        let context = NWConnection.ContentContext(identifier: "text",
                                                  metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: data, contentContext: context, isComplete: true,
                        completion: .contentProcessed { _ in then() })
    }
}
