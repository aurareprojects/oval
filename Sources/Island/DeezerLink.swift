import AppKit

/// Branche Oval sur le Deezer qui tourne, sans le relancer ni toucher à la lecture.
///
/// L'app Deezer (Electron) accepte qu'on ouvre son inspecteur en marche (signal SIGUSR1).
/// On l'ouvre le temps de poser `deezer-bridge.js`, puis on le referme : il reste une prise
/// locale dans un fichier que seul ton compte peut utiliser.
enum DeezerLink {
    static let socketPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Island/deezer.sock").path
    private static let inspector = "http://127.0.0.1:9229/json/list"

    /// La prise déjà posée, s'il y en a une.
    static func open() -> Int32? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        let failed = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if failed != 0 {
            close(fd)
            return nil
        }
        return fd
    }

    /// Un Deezer qui n'accepte plus l'inspecteur pourrait se fermer en recevant le signal :
    /// on lit d'abord l'interrupteur dans son moteur (le 4e « fusible » d'Electron).
    private static func allowsInspector(_ app: NSRunningApplication) -> Bool {
        let engine = "Contents/Frameworks/Electron Framework.framework/Versions/A/Electron Framework"
        guard let url = app.bundleURL?.appendingPathComponent(engine),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let mark = data.range(of: Data("dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX".utf8)) else { return false }
        let at = mark.upperBound + 2 + 3
        return at < data.endIndex && data[at] == UInt8(ascii: "1")
    }

    private static func target() async -> URL? {
        guard let url = URL(string: inspector),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 1)),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return (list.first?["webSocketDebuggerUrl"] as? String).flatMap(URL.init(string:))
    }

    private static func evaluate(_ expression: String, on socket: URLSessionWebSocketTask) async -> String? {
        let message: [String: Any] = ["id": 1, "method": "Runtime.evaluate",
                                      "params": ["expression": expression, "returnByValue": true]]
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return nil }
        let limit = Task {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            socket.cancel()
        }
        defer { limit.cancel() }
        guard (try? await socket.send(.string(String(decoding: data, as: UTF8.self)))) != nil,
              case .string(let text) = try? await socket.receive(),
              let answer = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        return ((answer["result"] as? [String: Any])?["result"] as? [String: Any])?["value"] as? String
    }

    /// Pose la prise. `bridge` et `page` sont les deux scripts, `stamp` leur empreinte.
    static func install(into app: NSRunningApplication, bridge: String, page: String, stamp: String) async -> Bool {
        let pid = app.processIdentifier
        guard allowsInspector(app) else {
            OneAtATime.log("Deezer : son inspecteur est fermé, pas de file ni de source")
            return false
        }
        // Le port est déjà pris par un autre programme : on n'y touche pas.
        guard await target() == nil else {
            OneAtATime.log("Deezer : le port 9229 est occupé par un autre programme")
            return false
        }
        guard !app.isTerminated, kill(pid, SIGUSR1) == 0 else { return false }
        var found: URL?
        for _ in 0..<30 where found == nil {
            try? await Task.sleep(nanoseconds: 100_000_000)
            found = await target()
        }
        guard let found, let json = try? JSONSerialization.data(withJSONObject: [socketPath, page, stamp]) else { return false }
        let socket = URLSession.shared.webSocketTask(with: found)
        socket.resume()
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        let arguments = String(decoding: json, as: UTF8.self)
        let result = await evaluate("(\(bridge))(...\(arguments), \(pid))", on: socket)
        // Refermé dans tous les cas, sauf si ce n'est pas Deezer qui a répondu.
        if result != "autre programme" {
            _ = await evaluate("process.pid === \(pid) && setTimeout(() => process.mainModule.require('inspector').close(), 100); 'ok'", on: socket)
        }
        return result == "posé"
    }
}
