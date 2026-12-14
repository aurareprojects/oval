import Foundation

/// Lit et réordonne la file de l'app qui joue (voir queue/QueueBridge.m).
enum NowQueue {
    struct Item { let key, title, artist: String; let art: Data?; let manual: Bool }
    struct State { var items: [Item] = [], canMove = false, canPlay = false }

    private static let queue = DispatchQueue(label: "island.nowqueue")
    private static let loader = """
    my $h = DynaLoader::dl_load_file($ARGV[0], 0) or die;
    my $s = DynaLoader::dl_find_symbol($h, "island_queue") or die;
    DynaLoader::dl_install_xsub("main::run", $s); run();
    """

    /// `action` : "list", "play" (`item`) ou "move" (`item` placé après `after`).
    /// Répond toujours avec la file telle qu'elle est ensuite.
    static func run(_ action: String, item: String = "", after: String = "", pictures: Bool = true,
                    then: @escaping (State) -> Void) {
        guard let library = Bundle.main.url(forResource: "IslandQueue", withExtension: "dylib") else { return }
        queue.async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = ["-MDynaLoader", "-e", loader, library.path]
            process.environment = ["ISLAND_ACTION": action, "ISLAND_ITEM": item, "ISLAND_AFTER": after,
                                   "ISLAND_ART": pictures ? "1" : "0"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var state = State()
            if (try? process.run()) != nil {
                // Jamais bloqué : on coupe au bout de 15 s.
                let limit = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: limit)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                limit.cancel()
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    state.canMove = json["canMove"] as? Bool ?? false
                    state.canPlay = json["canPlay"] as? Bool ?? false
                    state.items = (json["items"] as? [[String: Any]] ?? []).compactMap {
                        guard let key = $0["key"] as? String, let title = $0["title"] as? String else { return nil }
                        let art = Data(base64Encoded: $0["art"] as? String ?? "") ?? Data()
                        return Item(key: key, title: title, artist: $0["artist"] as? String ?? "",
                                    art: art.isEmpty ? nil : art,
                                    manual: $0["manual"] as? Bool ?? false)
                    }
                }
            }
            DispatchQueue.main.async { then(state) }
        }
    }
}
