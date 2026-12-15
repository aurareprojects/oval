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
        clients.values.forEach { $0.cancel() }
        clients = [:]
        connected = 0
    }

    func digest(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
