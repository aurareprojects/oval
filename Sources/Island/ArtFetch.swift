import AppKit

/// Pochettes de la liste données par une adresse (Deezer) : téléchargées une fois, gardées, puis on prévient
/// l'îlot et les téléphones pour qu'ils se redessinent.
enum ArtFetch {
    private static var cache: [String: Data] = [:]
    private static var pending: Set<String> = []
    private static var attempts: [String: Int] = [:]      // essais ratés par adresse (trois au plus)
    /// Posé au démarrage : redessiner l'îlot et renvoyer la liste aux téléphones.
    static var onLoad: () -> Void = {}

    /// Les octets de l'image si on les a déjà ; sinon lance le téléchargement et rend `nil`.
    static func data(_ address: String) -> Data? {
        guard let host = URL(string: address)?.host, host.hasSuffix("dzcdn.net") || host.hasSuffix("mzstatic.com") else { return nil }
        if let data = cache[address] { return data }
        guard !pending.contains(address), attempts[address, default: 0] < 3, let url = URL(string: address) else { return nil }
        pending.insert(address)
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { data, _, _ in
            DispatchQueue.main.async {
                pending.remove(address)
                guard let data, NSImage(data: data) != nil else {
                    // Raté (réseau, trop de demandes d'un coup) : on réessaie dans deux secondes, trois fois au plus.
                    attempts[address, default: 0] += 1
                    if attempts[address]! < 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { onLoad() } }
                    return
                }
                if cache.count > 300 { cache = [:] }
                cache[address] = data
                onLoad()
            }
        }.resume()
        return nil
    }
}
