import CryptoKit
import Foundation
import Security

/// Le certificat qui chiffre la télécommande (HTTPS / WSS), créé sur ce Mac.
///
/// Sécurité : l'autorité créée ne peut signer que des adresses du réseau local,
/// et sa clé privée est EFFACÉE juste après avoir signé le certificat du Mac.
/// Personne ne peut donc fabriquer un autre certificat que ton téléphone croirait.
/// Contrepartie : si l'adresse du Mac change, il faut réinstaller sur le téléphone.
enum Certificate {
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Island/tls", isDirectory: true)
    static var authority: Data? { try? Data(contentsOf: folder.appendingPathComponent("authority.crt")) }

    /// L'empreinte du Mac : SHA-256 de sa clé publique (au format standard « SPKI »).
    /// Le téléphone la retient à l'appairage et n'accepte ensuite que ce Mac.
    static func fingerprint(of identity: SecIdentity) -> String? {
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
              let key = SecCertificateCopyKey(certificate),
              let bytes = SecKeyCopyExternalRepresentation(key, nil) as Data? else { return nil }
        // En-tête fixe d'une clé RSA de 2048 bits.
        let header: [UInt8] = [0x30, 0x82, 0x01, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d,
                               0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0f, 0x00]
        return SHA256.hash(data: Data(header) + bytes).map { String(format: "%02x", $0) }.joined()
    }

    static func identity(for address: String) -> SecIdentity? {
        if read("address") != address || load() == nil { create(address) }
        return load()
    }

    private static func read(_ name: String) -> String? {
        try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    private static func load() -> SecIdentity? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("mac.p12")),
              let password = read("password") else { return nil }
        var options: [String: Any] = [kSecImportExportPassphrase as String: password]
        if #available(macOS 15, *) { options[kSecImportToMemoryOnly as String] = true }
        var items: CFArray?
        guard SecPKCS12Import(data as CFData, options as CFDictionary, &items) == errSecSuccess,
              let item = (items as? [[String: Any]])?.first,
              let identity = item[kSecImportItemIdentity as String] else { return nil }
        return (identity as! SecIdentity)
    }

    /// La clé du Mac déjà créée, à garder (lisible par toi seul).
    private static func key() -> String? {
        if let kept = read("mac.key") { return kept }
        // Installation d'avant : elle n'est que dans le paquet p12.
        guard read("mac.p12") != nil || load() != nil else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = ["pkcs12", "-in", "mac.p12", "-nocerts", "-nodes", "-passin", "file:password"]
        process.currentDirectoryURL = folder
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0, let start = text.range(of: "-----BEGIN") else { return nil }
        return String(text[start.lowerBound...])
    }

    private static func create(_ address: String) {
        let files = FileManager.default
        let kept = key()
        try? files.removeItem(at: folder)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        func write(_ name: String, _ text: String) {
            files.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data(text.utf8),
                             attributes: [.posixPermissions: 0o600])
        }
        let password = (0..<24).map { _ in String(format: "%x", Int.random(in: 0...15)) }.joined()
        write("password", password)
        if let kept { write("mac.key", kept) }
        write("ca.cnf", """
        [req]
        distinguished_name = dn
        x509_extensions = ext
        prompt = no
        [dn]
        CN = Island (\(Host.current().localizedName ?? "Mac"))
        [ext]
        basicConstraints = critical,CA:TRUE,pathlen:0
        keyUsage = critical,keyCertSign
        nameConstraints = critical,permitted;IP:192.168.0.0/255.255.0.0,permitted;IP:10.0.0.0/255.0.0.0,permitted;IP:172.16.0.0/255.240.0.0
        """)
        write("mac.cnf", """
        basicConstraints = CA:FALSE
        keyUsage = critical,digitalSignature,keyEncipherment
        extendedKeyUsage = serverAuth
        subjectAltName = IP:\(address)
        """)
        let steps = [
            ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "825",
             "-config", "ca.cnf", "-keyout", "ca.key", "-out", "authority.crt"],
            kept == nil ? ["req", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=Island", "-keyout", "mac.key", "-out", "mac.csr"]
                : ["req", "-new", "-key", "mac.key", "-subj", "/CN=Island", "-out", "mac.csr"],
            ["x509", "-req", "-sha256", "-days", "825", "-in", "mac.csr", "-CA", "authority.crt", "-CAkey", "ca.key",
             "-set_serial", "\(Int.random(in: 1...Int(Int32.max)))", "-extfile", "mac.cnf", "-out", "mac.crt"],
            ["pkcs12", "-export", "-inkey", "mac.key", "-in", "mac.crt", "-passout", "file:password", "-out", "mac.p12"],
        ]
        var ok = true
        for arguments in steps where ok {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            process.arguments = arguments
            process.currentDirectoryURL = folder
            process.standardError = FileHandle.nullDevice
            ok = (try? process.run()) != nil
            process.waitUntilExit()
            ok = ok && process.terminationStatus == 0
        }
        // La clé de l'autorité (et les intermédiaires) disparaissent.
        for name in ["ca.key", "mac.csr", "ca.cnf", "mac.cnf"] {
            try? files.removeItem(at: folder.appendingPathComponent(name))
        }
        if ok { write("address", address) }
    }
}
