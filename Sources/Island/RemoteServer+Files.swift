import AppKit
import Network

// Transfert de fichiers dans les deux sens (voir PROTOCOL.md, « Transfert de fichiers »).

extension RemoteServer {
    /// Taille maximale d'un fichier (1 Go).
    static let maxFileSize: Int64 = 1_000_000_000

    // MARK: - Mac → téléphone

    /// Des fichiers lâchés sur la pilule : on les propose à tous les téléphones branchés.
    func sendFiles(_ urls: [URL]) {
        guard !clients.isEmpty else { model.fileNote = "Aucun téléphone branché"; clearNote(); return }
        var sent = 0
        for url in urls where url.isFileURL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey])
            guard values?.isRegularFile == true, let size = values?.fileSize else { continue }   // pas de dossiers
            guard Int64(size) <= Self.maxFileSize else { model.fileNote = "« \(url.lastPathComponent) » dépasse 1 Go"; clearNote(); continue }
            let id = UUID().uuidString
            offered[id] = url
            offeredSize[id] = Int64(size)
            offerOrder.append(id)
            if offerOrder.count > 5 { let old = offerOrder.removeFirst(); offered[old] = nil; offeredSize[old] = nil }
            let message: [String: Any] = ["type": "file_offer", "id": id, "name": url.lastPathComponent, "size": size,
                                          "mime": values?.contentType?.preferredMIMEType ?? "application/octet-stream"]
            clients.values.forEach { send(message, to: $0) }
            model.fileNote = nil
            model.transfer = Transfer(name: url.lastPathComponent, phone: model.phones.map(\.name).joined(separator: ", "),
                                      direction: .out, url: url)
            sent += 1
        }
        if sent > 0 { model.mode = .files }
    }

    /// Un téléphone dit où il en est.
    func fileStatus(_ message: [String: Any], from connection: NWConnection) {
        guard let id = message["id"] as? String, let url = offered[id], var t = model.transfer, t.url == url else { return }
        t.phone = names[ObjectIdentifier(connection)] ?? t.phone
        switch message["state"] as? String {
        case "done": t.state = .done; t.fraction = 1; finishTransfer()
        case "failed": t.state = .failed; finishTransfer()
        default:
            let size = Double(offeredSize[id] ?? 0), bytes = message["bytes"] as? Double ?? 0
            t.fraction = size > 0 ? min(bytes / size, 1) : 0
        }
        model.transfer = t
        showProgress(t)
    }

    /// Après un moment, la pilule redevient un lecteur.
    private func finishTransfer() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.model.transfer?.state != .active else { return }
            self.model.mode = .player
            self.model.transfer = nil
        }
    }

    private func clearNote() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.model.fileNote = nil }
    }

    /// Replié, l'îlot montre l'avancement dans une alerte brève (nom, jauge, pourcentage).
    func showProgress(_ t: Transfer) {
        let verb = t.direction == .out ? "Envoyé" : "Reçu"
        let notice = Notice(symbol: t.direction == .out ? "arrow.up.doc" : "arrow.down.doc", title: t.name,
                            detail: t.state == .done ? verb : t.state == .failed ? "Échec" : "\(Int(t.fraction * 100)) %",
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
        let phone = owners.first { $0.value == digest(token) }.flatMap { names[$0.key] } ?? "Téléphone"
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
