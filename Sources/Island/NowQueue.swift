import Foundation

/// Lit et réordonne la file de l'app qui joue (voir queue/QueueBridge.m).
enum NowQueue {
    struct Item {
        let key, title, artist: String; let art: Data?; var manual: Bool; var artURL: String = ""; var album = ""
        /// La clé sans la place dans la file (Deezer envoie « place:numéro » ; Music, une clé déjà stable).
        var track: String { key.replacingOccurrences(of: "^[0-9]+:", with: "", options: .regularExpression) }
    }
    struct State { var items: [Item] = [], canMove = false, canPlay = false }

    private static let queue = DispatchQueue(label: "island.nowqueue")
    private static let loader = """
    my $h = DynaLoader::dl_load_file($ARGV[0], 0) or die;
    my $s = DynaLoader::dl_find_symbol($h, "island_queue") or die;
    DynaLoader::dl_install_xsub("main::run", $s); run();
    """

    /// Lance le pont avec ces variables et rend sa réponse (vide s'il échoue).
    static func launch(_ environment: [String: String], on queue: DispatchQueue,
                       timeout: Double = 15, prepare: @escaping () -> [String: String] = { [:] },
                       finished: @escaping ([String: Any]) -> Void = { _ in },
                       then: @escaping ([String: Any]) -> Void) {
        guard let library = Bundle.main.url(forResource: "IslandQueue", withExtension: "dylib") else { return }
        queue.async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = ["-MDynaLoader", "-e", loader, library.path]
            process.environment = environment.merging(prepare()) { $1 }
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var answer: [String: Any] = [:]
            if (try? process.run()) != nil {
                // Jamais bloqué : on coupe au bout de `timeout` secondes.
                let limit = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                limit.cancel()
                answer = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            }
            if answer.isEmpty { let action = environment["ISLAND_ACTION"] ?? "?"; OneAtATime.log("pont de la file : réponse vide (\(action))") }
            finished(answer)
            DispatchQueue.main.async { then(answer) }
        }
    }

    /// `action` : "list", "play" (`item`), "move" (`item` placé après `after`), "remove" (`item`), "clear" (`item` : les repères à retirer, avec des virgules),
    /// ou "album" (`item` : des numéros Apple Music séparés par des virgules, `after` : l'indice de celui à jouer).
    /// Répond toujours avec la file telle qu'elle est ensuite.
    static func run(_ action: String, item: String = "", after: String = "", pictures: Bool = true,
                    then: @escaping (State) -> Void) {
        var environment = ["ISLAND_ACTION": action, "ISLAND_ITEM": item, "ISLAND_AFTER": after,
                           "ISLAND_ART": pictures ? "1" : "0"]
        // Lu au moment où la demande part vraiment, pas quand elle se met en attente : une lecture mise en
        // attente derrière un album en cours de lancement prenait ses titres pour des ajouts à la main (pastilles).
        let prepare = { ["ISLAND_AUTO": UserDefaults.standard.string(forKey: "queueLaunched") ?? ""] }
        let finished: ([String: Any]) -> Void = { json in
            guard action == "album", let items = json["items"] as? [[String: Any]], !items.isEmpty else { return }
            UserDefaults.standard.set(items.compactMap { $0["key"] as? String }.joined(separator: ","), forKey: "queueLaunched")
        }
        // Ces gestes ne doivent jamais tomber sur une autre app, même si macOS vient d'en mettre une en avant.
        let music = ["remove", "clear", "album"].contains(action)
        if music { environment["ISLAND_APP"] = "com.apple.Music" }
        launch(environment, on: queue, timeout: music ? 40 : 15, prepare: prepare, finished: finished) { json in
            var state = State()
            state.canMove = json["canMove"] as? Bool ?? false
            state.canPlay = json["canPlay"] as? Bool ?? false
            state.items = (json["items"] as? [[String: Any]] ?? []).compactMap {
                guard let key = $0["key"] as? String, let title = $0["title"] as? String else { return nil }
                let art = Data(base64Encoded: $0["art"] as? String ?? "") ?? Data()
                return Item(key: key, title: title, artist: $0["artist"] as? String ?? "",
                            art: art.isEmpty ? nil : art, manual: $0["manual"] as? Bool ?? false, album: $0["album"] as? String ?? "")
            }
            if action == "album", !state.items.isEmpty {
                // Ce que l'album ou le mix vient de mettre dans la file n'a pas été « ajouté à la main ».
                state.items = state.items.map { var item = $0; item.manual = false; return item }
            }
            then(state)
        }
    }

    /// La suite, sans le titre en cours. Le premier de la liste est normalement le titre en cours, mais juste après
    /// un changement (une station qui démarre) il peut être encore l'ancien : on retire tout ce qui précède le
    /// titre en cours s'il est dans les trois premiers, sinon seulement le premier.
    static func upcoming(_ items: [Item], current: String?) -> [Item] {
        Array(items.dropFirst(playing(items, current: current) + 1))
    }

    /// La place du titre en cours dans la liste. C'est après lui qu'on range un titre « en premier ».
    static func playing(_ items: [Item], current: String?) -> Int {
        guard let current else { return 0 }
        return items.prefix(3).firstIndex { $0.title.lowercased() == current.lowercased() } ?? 0
    }

    /// Toutes les apps qui ont une lecture en cours ou en pause.
    struct Source { let bundle, title, artist, album: String; let duration, elapsed, rate, stamp: Double }
    private static let others = DispatchQueue(label: "island.sources")

    static func sources(then: @escaping ([Source]) -> Void) {
        launch(["ISLAND_ACTION": "sources"], on: others) { json in
            then((json["sources"] as? [[String: Any]] ?? []).compactMap {
                guard let bundle = $0["bundle"] as? String, let title = $0["title"] as? String else { return nil }
                func number(_ entry: [String: Any], _ key: String) -> Double { (entry[key] as? NSNumber)?.doubleValue ?? 0 }
                return Source(bundle: bundle, title: title, artist: $0["artist"] as? String ?? "",
                              album: $0["album"] as? String ?? "", duration: number($0, "duration"),
                              elapsed: number($0, "elapsed"), rate: number($0, "rate"), stamp: number($0, "stamp"))
            })
        }
    }
}
