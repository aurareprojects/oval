import AppKit
import Combine
import CryptoKit
import Network

// Appairage de la télécommande (voir RemoteServer.swift pour l'ensemble et PROTOCOL.md pour le protocole).

extension RemoteServer {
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
        phoneNames = [:]
        clients.values.forEach { $0.cancel() }
        clients = [:]
        connected = 0
    }

    /// Le nom de chaque téléphone appairé, gardé avec son jeton (haché) pour pouvoir les lister et les oublier un par un.
    var phoneNames: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "phoneNames") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "phoneNames") }
    }

    /// Les téléphones appairés : (empreinte du jeton, nom, branché maintenant).
    func pairedPhones() -> [(id: String, name: String, online: Bool)] {
        let online = Set(owners.values)
        return tokens.enumerated().map { index, id in
            (id, phoneNames[id] ?? tr("Téléphone") + " \(index + 1)", online.contains(id))
        }
    }

    /// Oublier ce téléphone-là, et lui seul.
    func forgetPhone(_ id: String) {
        tokens = tokens.filter { $0 != id }
        phoneNames[id] = nil
        for (other, client) in clients where owners[other] == id { client.cancel() }
        connected = clients.count
        objectWillChange.send()
    }

    func digest(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
