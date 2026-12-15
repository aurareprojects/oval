import AppKit
import Network

// Transfert de fichiers Mac → téléphone (voir PROTOCOL.md, « Transfert de fichiers »).

extension RemoteServer {
    /// Taille maximale d'un fichier envoyé (il est servi d'un bloc, projeté en mémoire).
    static let maxFileSize: Int64 = 1_000_000_000

    /// Des fichiers lâchés sur la pilule : on les propose à tous les téléphones branchés.
    func sendFiles(_ urls: [URL]) {
        guard !clients.isEmpty else { model.fileNote = "Aucun téléphone branché"; return }
        var sent = 0
        for url in urls where url.isFileURL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey])
            guard values?.isRegularFile == true, let size = values?.fileSize else { continue }   // pas de dossiers
            guard Int64(size) <= Self.maxFileSize else { model.fileNote = "« \(url.lastPathComponent) » dépasse 1 Go"; continue }
            let id = UUID().uuidString
            offered[id] = url
            offerOrder.append(id)
            if offerOrder.count > 5 { offered[offerOrder.removeFirst()] = nil }   // 5 offres gardées
            let message: [String: Any] = ["type": "file_offer", "id": id, "name": url.lastPathComponent, "size": size,
                                          "mime": values?.contentType?.preferredMIMEType ?? "application/octet-stream"]
            clients.values.forEach { send(message, to: $0) }
            sent += 1
        }
        guard sent > 0 else { return }
        model.mode = .files
        model.fileNote = sent == 1 ? "Envoi de « \(urls[0].lastPathComponent) »…" : "Envoi de \(sent) fichiers…"
    }

    /// Un téléphone dit où il en est.
    func fileStatus(_ message: [String: Any], from connection: NWConnection) {
        guard let id = message["id"] as? String, let url = offered[id] else { return }
        let phone = names[ObjectIdentifier(connection)] ?? "Téléphone"
        switch message["state"] as? String {
        case "done": model.fileNote = "« \(url.lastPathComponent) » est arrivé sur \(phone)"; finishTransfer()
        case "failed": model.fileNote = "« \(url.lastPathComponent) » n'est pas arrivé sur \(phone)"; finishTransfer()
        default: model.fileNote = "\(phone) reçoit « \(url.lastPathComponent) »…"
        }
    }

    /// Après un moment, la pilule redevient un lecteur.
    private func finishTransfer() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.model.mode = .player
            self?.model.fileNote = nil
        }
    }

    /// `/file/<id>?k=<jeton>` : réservé aux téléphones appairés, seulement les fichiers proposés.
    func fileData(_ path: String) -> Data? {
        let parts = path.dropFirst(6).components(separatedBy: "?k=")
        guard parts.count == 2, let url = offered[String(parts[0])],
              let token = parts[1].removingPercentEncoding, tokens.contains(digest(token))
        else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }
}
