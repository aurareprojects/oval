import AppKit
import Network

// Transfert de fichiers dans les deux sens (voir PROTOCOL.md, « Transfert de fichiers »).

extension RemoteServer {
    /// Taille maximale d'un fichier (1 Go).
    static let maxFileSize: Int64 = 1_000_000_000

    // MARK: - Mac → téléphone

    /// Des fichiers (ou dossiers) lâchés sur la pilule. Un seul téléphone branché : c'est lui. Plusieurs : celui
    /// qui était sous le fichier (`phoneIndex`, voir la carte « déposer »). Un dossier part en .zip.
    func sendFiles(_ urls: [URL], phoneIndex: Int?) {
        let phones = model.phones
        guard !phones.isEmpty else { model.fileNote = tr("Aucun téléphone branché"); clearNote(); return }
        var targets = phones
        if phones.count > 1 {
            guard let i = phoneIndex, phones.indices.contains(i) else { model.fileNote = tr("Dépose sur un téléphone"); clearNote(); return }
            targets = [phones[i]]
        }
        let ids = Set(targets.map(\.id))
        let label = targets.map(\.name).joined(separator: ", ")
        for url in urls where url.isFileURL {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true {
                zip(folder: url, label: label) { [weak self] zipped in self?.offer(zipped, to: ids, label: label, temporary: true) }
            } else if values?.isRegularFile == true {
                offer(url, to: ids, label: label, temporary: false)
            }
        }
    }

    /// Un dossier devient un .zip temporaire (la carte montre « Préparation » pendant ce temps).
    private func zip(folder: URL, label: String, done: @escaping (URL) -> Void) {
        let name = folder.lastPathComponent + ".zip"
        model.fileNote = nil
        model.mode = .files
        model.transfer = Transfer(name: name, phone: label, direction: .out, preparing: true)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MirrorSend", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = Self.unique(dir.appendingPathComponent(name))
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--keepParent", "--norsrc", "--noextattr", "--noqtn", folder.path, target.path]
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async {
                if process.terminationStatus == 0 { done(target) }
                else { self.model.transfer = nil; self.model.fileNote = tr("Impossible de compresser ") + "« \(folder.lastPathComponent) »"; self.clearNote() }
            }
        }
    }

    /// Propose un fichier aux téléphones choisis (leurs identifiants).
    private func offer(_ url: URL, to ids: Set<Int>, label: String, temporary: Bool) {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        guard let size = values?.fileSize else { return }
        guard Int64(size) <= Self.maxFileSize else {
            model.transfer = nil
            model.fileNote = "« \(url.lastPathComponent) » " + tr("dépasse 1 Go")
            clearNote()
            return
        }
        let id = UUID().uuidString
        offered[id] = url
        offeredSize[id] = Int64(size)
        offerOrder.append(id)
        if offerOrder.count > 5 {
            let old = offerOrder.removeFirst()
            if let u = offered[old], u.path.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(at: u) }
            offered[old] = nil
            offeredSize[old] = nil
        }
        let message: [String: Any] = ["type": "file_offer", "id": id, "name": url.lastPathComponent, "size": size,
                                      "mime": values?.contentType?.preferredMIMEType ?? "application/octet-stream"]
        for (key, client) in clients where ids.contains(key.hashValue) { send(message, to: client) }
        model.fileNote = nil
        model.mode = .files
        model.transfer = Transfer(name: url.lastPathComponent, phone: label, direction: .out, url: url)
        watchStall(url.lastPathComponent)
    }

    /// « Reprendre sur le Mac » : le téléphone passe un titre ; Music le cherche, le joue juste après le titre en cours,
    /// saute dessus et se cale sur la même seconde. Un titre de la bibliothèque se lance directement.
    /// Vrai si une bascule dans ce sens vient déjà de partir (double clic) : la seconde est ignorée.
    private func handoffBusy(_ way: String) -> Bool {
        if let last = handoffAt[way], Date().timeIntervalSince(last) < 3 { return true }
        handoffAt[way] = Date()
        return false
    }

    /// Une bascule n'a pas abouti : on le dit, plutôt que de ne rien faire en silence.
    func handoffFailed(_ title: String, _ why: String) {
        OneAtATime.log("bascule ratée : « \(title) », \(why)")
        model.show(Notice(symbol: "exclamationmark.triangle", title: title.isEmpty ? "Mirror" : title, detail: why, tint: .red), for: 4, sound: false)
    }

    func handoffToMac(title: String, artist: String, position: Double, app: String = "") {
        guard !handoffBusy("mac") else { return }
        OneAtATime.log("reprise sur le Mac : « \(title) »")
        if app == "youtube" {       // la même vidéo, dans le navigateur, à la même seconde
            return YouTubeCover.find(title: title, channel: artist) { [weak self] id in
                guard let id, let url = URL(string: "https://www.youtube.com/watch?v=\(id)&t=\(Int(position))s") else {
                    self?.handoffFailed(title, tr("Introuvable sur YouTube")); return
                }
                NSWorkspace.shared.open(url)
            }
        }
        // Ça jouait dans Deezer sur le téléphone : on reprend dans Deezer sur le Mac, en l'ouvrant au besoin.
        // Apple Music seulement si Deezer n'est pas installé (ou sa liaison coupée dans les réglages).
        if app == "deezer", Settings.shared.deezerLink,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DeezerPilot.bundle) {
            if NSRunningApplication.runningApplications(withBundleIdentifier: DeezerPilot.bundle).isEmpty {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
            return deezerWhenReady(left: 25) { [weak self] in
                guard let self else { return }
                let landing = self.land(DeezerPilot.bundle, title: title, position: position)
                self.model.players.deezer.handoff(title: title, artist: artist, duration: 0) { ok, why in
                    DispatchQueue.main.async {
                        guard !ok else { return }
                        OneAtATime.log("reprise dans Deezer ratée : \(why)")
                        landing.cancel()
                        self.handoffFailed(title, tr("Introuvable dans Deezer"))
                    }
                }
            }
        }
        Search.match(title: title, artist: artist, duration: 0) { [weak self] id in
            guard let self else { return }
            DispatchQueue.main.async {
                let music = Player.music.rawValue
                // Introuvable : on ne lance rien, surtout pas un autre morceau.
                guard let id else { return self.handoffFailed(title, tr("Introuvable dans Apple Music")) }
                if self.model.track?.bundleID == music,
                   !NSRunningApplication.runningApplications(withBundleIdentifier: music).isEmpty {
                    self.musicPlay(id, title: title, position: position)
                } else {
                    self.musicWake(id, title: title, position: position)
                }
            }
        }
    }

    /// Music est fermé, ou macOS met une autre app en avant (les commandes de file iraient à elle) : on l'ouvre
    /// au besoin et on le fait jouer une seconde en sourdine, le temps qu'il redevienne « l'app qui joue ».
    private func musicWake(_ id: String, title: String, position: Double) {
        let music = Player.music.rawValue
        func running() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: music).isEmpty }
        func wake(after: Double) {
            let audio = AppVolume.shared
            audio.mute(music, true)
            audio.holding.insert(music)
            AppleScript.run(#"tell application id "com.apple.Music" to play"#)
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                AppleScript.run(#"tell application id "com.apple.Music" to return name of current track"#) { name in
                    guard let self else { return }
                    // C'était déjà ce morceau dans Music : il n'y a qu'à le caler.
                    if let name, Text_.plain(name) == Text_.plain(title) { _ = self.land(music, title: title, position: position) }
                    else { self.musicPlay(id, title: title, position: position) }
                }
            }
        }
        if running() { return wake(after: 2) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: music) else {
            return handoffFailed(title, tr("Apple Music n'a pas pris le titre"))
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { wake(after: 3) }
    }

    /// Met le titre juste après celui en cours dans Music, y saute, et cale.
    private func musicPlay(_ id: String, title: String, position: Double) {
        let music = Player.music.rawValue
        func start(skip: Bool) {
            _ = land(music, title: title, position: position)
            guard skip else { return }
            AppleScript.run("""
            tell application id "com.apple.Music"
              next track
              play
            end tell
            return "ok"
            """)
        }
        let wanted = Text_.plain(title)
        func has(_ state: NowQueue.State) -> Bool {
            state.items.contains {
                let name = Text_.plain($0.title)
                return name == wanted || name.hasPrefix(wanted) || wanted.hasPrefix(name)
            }
        }
        NowQueue.run("add", item: id, after: "0") { state in
            DispatchQueue.main.async {
                if has(state) { return start(skip: true) }
                // Music n'avait pas de file où l'ajouter : on lui en donne une, avec ce titre seul.
                NowQueue.run("album", item: id, after: "0") { state in
                    DispatchQueue.main.async {
                        if has(state) { return start(skip: false) }
                        // Il n'a pas pris le titre : « suivant » lancerait n'importe quoi.
                        AppleScript.run(#"tell application id "com.apple.Music" to pause"#) { _ in
                            AppVolume.shared.holding.remove(music)
                            AppVolume.shared.mute(music, false)
                        }
                        self.handoffFailed(title, tr("Apple Music n'a pas pris le titre"))
                    }
                }
            }
        }
    }

    /// Le morceau se charge en sourdine, se cale sur la bonne seconde, et le son n'arrive qu'après : sans ça
    /// on entend son début, puis le saut. Quoi qu'il arrive, le son revient (au plus tard après 12 s).
    private func land(_ bundle: String, title: String, position: Double) -> DispatchWorkItem {
        let audio = AppVolume.shared
        audio.holding.remove(bundle)
        audio.mute(bundle, true)
        audio.holding.insert(bundle)
        let landing = DispatchWorkItem {}
        let wanted = Text_.plain(title), started = Date()
        var sought: Date?
        func step() {
            let now = Date()
            if sought == nil, let t = model.track, t.bundleID == bundle, t.isPlaying, t.duration > 0 {
                let name = Text_.plain(t.title)
                if name == wanted || name.hasPrefix(wanted) || wanted.hasPrefix(name) {
                    if position > 1.5 || t.position(at: now) > 3 { model.scrub(to: position); model.endScrub() }
                    sought = now
                    OneAtATime.log(String(format: "reprise sur le Mac : en place après %.1f s, calé à %.0f s", now.timeIntervalSince(started), position))
                }
            }
            let settled = sought.map { now.timeIntervalSince($0) > 0.6 } ?? false
            if landing.isCancelled || settled || now.timeIntervalSince(started) > 12 {
                audio.holding.remove(bundle)
                return audio.fadeIn(bundle, over: 0.25)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { step() }
        }
        step()
        return landing
    }

    /// Deezer met une dizaine de secondes à s'ouvrir et à se relier : on attend, une seconde à la fois.
    private func deezerWhenReady(left: Int, then: @escaping () -> Void) {
        let deezer = model.players.deezer
        if deezer.connected { return then() }
        guard left > 0 else { return OneAtATime.log("reprise dans Deezer ratée : pas relié") }
        deezer.refresh()        // retente la liaison
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.deezerWhenReady(left: left - 1, then: then) }
    }

    /// « Continuer sur le téléphone ». Le Mac se tait d'abord : Apple Music et Deezer n'autorisent qu'un
    /// appareil par compte, et lancer là-bas pendant que ça joue ici donne « compte utilisé ailleurs ».
    /// Puis il dit au téléphone quoi jouer et à quelle seconde. Si ça rate (`handoff_result`), il reprend.
    func handoffToPhone(_ phone: Phone) {
        for (key, client) in clients where key.hashValue == phone.id { handoffToPhone(client) }
    }

    func handoffToPhone(_ client: NWConnection) {
        guard let track = model.track, !track.title.isEmpty, !handoffBusy("phone") else { return }
        let deezer = track.bundleID == DeezerPilot.bundle
        // Une vidéo YouTube dans un navigateur : le téléphone l'ouvre dans YouTube, à la même seconde.
        let video = deezer || track.bundleID == Player.music.rawValue ? nil : YouTubeCover.video(title: track.title, channel: track.artist)
        let position = track.position(at: Date())
        handoffResume = track.isPlaying
        if track.isPlaying { model.togglePlay() }
        OneAtATime.log("reprise sur le téléphone : « \(track.title) »")
        let group = DispatchGroup()
        var id = video ?? ""
        if !deezer, video == nil {        // le numéro du morceau chez Apple : le téléphone n'a plus à le deviner
            group.enter()
            Search.match(title: track.title, artist: track.artist, duration: track.duration) { found in
                DispatchQueue.main.async { id = found ?? ""; group.leave() }
            }
        }
        group.enter()       // le temps que le service voie que le Mac ne joue plus
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { group.leave() }
        group.notify(queue: .main) { [weak self] in
            self?.send(["type": "handoff_to_phone", "title": track.title, "artist": track.artist, "id": id,
                        "position": position, "playing": false, "app": video != nil ? "youtube" : deezer ? "deezer" : "apple"], to: client)
        }
    }

    /// Un bouton du lecteur du Mac, alors qu'il montre ce que joue un téléphone.
    func commandPhone(_ action: String, _ value: Double) {
        guard let id = phoneShown, let client = clients[id] else { return }
        send(["type": "phone_command", "action": action, "value": value], to: client)
    }

    /// La liste « À suivre » du Mac, quand elle montre celle du téléphone.
    func queuePhone(_ op: String, _ fields: [String: Any]) {
        guard let id = phoneShown, let client = clients[id] else { return }
        send(["type": "phone_queue", "op": op].merging(fields) { first, _ in first }, to: client)
    }

    /// Fait venir sur le Mac ce que joue ce téléphone : c'est lui qui répond par `handoff_to_mac`.
    func pullFromPhone(named name: String) {
        for (key, client) in clients where names[key] == name { send(["type": "handoff_pull"], to: client) }
    }

    /// Un téléphone dit où il en est.
    func fileStatus(_ message: [String: Any], from connection: NWConnection) {
        guard let id = message["id"] as? String, let url = offered[id], var t = model.transfer, t.url == url else { return }
        t.phone = names[ObjectIdentifier(connection)] ?? t.phone
        switch message["state"] as? String {
        case "done": t.state = .done; t.fraction = 1; finishTransfer()
        case "failed": t.state = .failed; finishTransfer()
        case "cancelled": model.transfer = nil; model.mode = .player; return
        default:
            let size = Double(offeredSize[id] ?? 0), bytes = message["bytes"] as? Double ?? 0
            t.fraction = size > 0 ? min(bytes / size, 1) : 0
        }
        model.transfer = t
        showProgress(t)
    }

    /// « Annuler » sur la carte : on retire l'offre, on prévient les téléphones, la pilule redevient un lecteur.
    func cancelTransfer() {
        guard let t = model.transfer else { model.fileNote = nil; return }
        if t.direction == .out {
            for (id, url) in offered where url == t.url { offered[id] = nil; clients.values.forEach { send(["type": "file_cancel", "id": id], to: $0) } }
        } else {
            uploadCancel?()
        }
        model.transfer = nil
        model.fileNote = nil
        model.mode = .player
    }

    /// Plus rien n'avance depuis 25 s (téléphone parti, Wi-Fi coupé) : le transfert est déclaré raté, jamais coincé.
    func watchStall(_ name: String, last: Double = -1) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self, var t = self.model.transfer, t.name == name, t.state == .active, !t.preparing else { return }
            if t.fraction == last {
                t.state = .failed
                self.model.transfer = t
                self.showProgress(t)
                self.finishTransfer()
            } else {
                self.watchStall(name, last: t.fraction)
            }
        }
    }

    /// Après un moment, la pilule redevient un lecteur.
    private func finishTransfer() {
        // Envoyé : on a juste à le lire. Reçu : le temps de cliquer sur « Afficher dans le Finder ».
        let stay: Double = model.transfer?.direction == .incoming ? 6 : 4
        let end = Date().addingTimeInterval(stay)
        // Après l'appelant, qui est peut-être encore en train d'écrire `transfer`.
        DispatchQueue.main.async { [weak self] in
            if self?.model.transfer?.state != .active { self?.model.transfer?.closesAt = end }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + stay) { [weak self] in
            guard let self, let t = self.model.transfer, t.state != .active, t.closesAt.map({ $0 <= Date() }) ?? true else { return }
            self.model.mode = .player
            self.model.transfer = nil
        }
    }

    private func clearNote() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.model.fileNote = nil }
    }

    /// Replié, l'îlot montre l'avancement dans une alerte brève (nom, jauge, pourcentage).
    func showProgress(_ t: Transfer) {
        let verb = t.direction == .out ? tr("Envoyé") : tr("Reçu")
        let notice = Notice(symbol: t.direction == .out ? "arrow.up.doc" : "arrow.down.doc", title: t.name,
                            detail: t.state == .done ? verb : t.state == .failed ? tr("Échec") : "\(Int(t.fraction * 100)) %",
                            level: t.state == .active ? t.fraction : nil, tint: t.state == .failed ? .red : .white)
        model.show(notice, for: t.state == .active ? 2 : 4, sound: t.state == .done && t.direction == .incoming)
    }

    /// `/file/<id>?k=<jeton>` : réservé aux téléphones appairés, seulement les fichiers proposés.
    func fileData(_ path: String) -> Data? {
        let parts = path.dropFirst(6).components(separatedBy: "?k=")
        guard parts.count == 2, let url = offered[String(parts[0])],
              let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
        else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    // MARK: - Téléphone → Mac

    /// `POST /upload?k=<jeton>` : les octets arrivent par morceaux, écrits tout de suite dans Téléchargements.
    func receiveUpload(_ connection: NWConnection, first data: Data, path: String) {
        func reply(_ status: String) {
            let body = status.hasPrefix("200") ? "ok" : "refusé"
            let head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return reply("400 Bad Request") }
        let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let query = path.components(separatedBy: "?k=")
        guard query.count == 2, let token = query[1].removingPercentEncoding, tokens.contains(digest(token)) else { return reply("401 Unauthorized") }
        guard let length = Int64(headers["content-length"] ?? ""), length > 0 else { return reply("400 Bad Request") }
        guard length <= Self.maxFileSize else { return reply("413 Payload Too Large") }
        let phone = owners.filter { $0.value == digest(token) }.compactMap { names[$0.key] }.first ?? tr("Téléphone")
        let rawName = (headers["x-name"]?.removingPercentEncoding ?? "fichier")
        let name = Self.safeName(rawName)
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let dest = Self.unique(folder.appendingPathComponent(name))
        guard FileManager.default.createFile(atPath: dest.path, contents: nil), let handle = try? FileHandle(forWritingTo: dest) else {
            return reply("500 Internal Server Error")
        }

        model.fileNote = nil
        model.mode = .files
        var transfer = Transfer(name: dest.lastPathComponent, phone: phone, direction: .incoming, url: dest)
        model.transfer = transfer
        var received: Int64 = 0
        uploadCancel = {
            try? handle.close()
            try? FileManager.default.removeItem(at: dest)
            connection.cancel()
        }
        watchStall(dest.lastPathComponent)
        var lastShown = Date.distantPast
        func fail() {
            try? handle.close()
            try? FileManager.default.removeItem(at: dest)
            transfer.state = .failed
            model.transfer = transfer
            showProgress(transfer)
            finishTransfer()
            reply("400 Bad Request")
        }
        func take(_ chunk: Data) -> Bool {
            let allowed = Int(min(Int64(chunk.count), length - received))      // jamais plus que annoncé
            do { try handle.write(contentsOf: chunk.prefix(allowed)) } catch { return false }
            received += Int64(allowed)
            if Date().timeIntervalSince(lastShown) > 0.2 {
                lastShown = Date()
                transfer.fraction = Double(received) / Double(length)
                model.transfer = transfer
                showProgress(transfer)
            }
            return true
        }
        func next() {
            if received >= length {
                try? handle.close()
                transfer.state = .done
                transfer.fraction = 1
                model.transfer = transfer
                showProgress(transfer)
                finishTransfer()
                return reply("200 OK")
            }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { chunk, _, _, error in
                guard error == nil, let chunk, !chunk.isEmpty, take(chunk) else { return fail() }
                next()
            }
        }
        guard take(data[split.upperBound...]) else { return fail() }
        next()
    }

    /// Un nom de fichier sans chemin ni point de tête.
    static func safeName(_ name: String) -> String {
        var n = (name as NSString).lastPathComponent.replacingOccurrences(of: ":", with: "_")
        while n.hasPrefix(".") { n.removeFirst() }
        return n.isEmpty ? "fichier" : String(n.prefix(120))
    }

    /// « photo.jpg » existe déjà : « photo 2.jpg ».
    static func unique(_ url: URL) -> URL {
        var candidate = url, i = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let ext = url.pathExtension
            let base = url.deletingPathExtension().lastPathComponent + " \(i)"
            candidate = url.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? base : base + "." + ext)
            i += 1
        }
        return candidate
    }
}
