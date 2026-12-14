import AppKit

/// Pilote la vraie app Deezer du Mac (une page web dans une enveloppe) : file
/// d'attente, aléatoire, répétition, favori, que macOS ne donne pas.
///
/// Island lance Deezer lui-même avec un canal privé (« remote debugging pipe ») :
/// aucune porte réseau n'est ouverte. Contrepartie : si Island s'arrête, Deezer
/// se ferme avec lui.
final class DeezerPilot {
    static let bundle = "com.deezer.deezer-desktop"
    struct State: Equatable { var shuffle = false, repeatMode = 0, favorite = false, title = "", picture = "" }

    var onChange: () -> Void = {}
    private(set) var state: State?
    /// La pochette du titre en cours, en grand : macOS n'en reçoit qu'une de 150 pixels.
    private(set) var cover: (picture: String, image: NSImage)?
    var connected: Bool { session != nil }

    private var child: pid_t = 0
    private var input: Int32 = -1                   // vers Deezer
    private var session: String?
    private var next = 0
    private var waiting: [Int: ([String: Any]) -> Void] = [:]
    private let writer = DispatchQueue(label: "island.deezer")

    /// `playing` : Deezer sort-il du son ? On ne le coupe jamais en pleine écoute.
    func start(playing: @escaping () -> Bool) {
        signal(SIGPIPE, SIG_IGN)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let app, app.bundleIdentifier == Self.bundle { self?.takeOver(app) }
        }
        let running = { NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first }
        // Oval vient de redémarrer (mise à jour, réinstallation) et Deezer s'était fermé avec lui.
        let closed = UserDefaults.standard.object(forKey: Self.reopen) as? Date
        UserDefaults.standard.removeObject(forKey: Self.reopen)
        if let closed, Date().timeIntervalSince(closed) < 600, Settings.shared.pilotDeezer,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundle) {
            // L'ancien finit peut-être encore de se fermer.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                if let app = running() { if !playing() { self?.takeOver(app) } }
                else { self?.launch(url, hidden: true) }
            }
        } else if let app = running(), !playing() {
            takeOver(app)
        }
    }

    private static let reopen = "reopenDeezer"

    /// Oval s'arrête, et Deezer avec lui : on le note pour le rouvrir au retour.
    func remember() {
        if child != 0 { UserDefaults.standard.set(Date(), forKey: Self.reopen) }
    }

    /// Deezer ouvert sans le canal : on le referme et on le rouvre avec.
    private func takeOver(_ app: NSRunningApplication) {
        guard Settings.shared.pilotDeezer, app.processIdentifier != child, let url = app.bundleURL else { return }
        app.terminate()
        relaunch(app, url, tries: 40)
    }

    private func relaunch(_ app: NSRunningApplication, _ url: URL, tries: Int) {
        if app.isTerminated { return launch(url) }
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.relaunch(app, url, tries: tries - 1)
        }
    }

    /// `hidden` : rouvert de notre propre chef, il ne passe pas devant ce que tu fais.
    private func launch(_ url: URL, hidden: Bool = false) {
        guard let path = Bundle(url: url)?.executablePath else { return }
        var toChild: [Int32] = [0, 0], fromChild: [Int32] = [0, 0]
        guard pipe(&toChild) == 0, pipe(&fromChild) == 0 else { return }
        // Hors des numéros 0 à 9, pour que les copies vers 3 et 4 ne se marchent pas dessus.
        let read = fcntl(toChild[0], F_DUPFD_CLOEXEC, 10), write = fcntl(fromChild[1], F_DUPFD_CLOEXEC, 10)
        let mine = (input: fcntl(toChild[1], F_DUPFD_CLOEXEC, 10), output: fcntl(fromChild[0], F_DUPFD_CLOEXEC, 10))
        (toChild + fromChild).forEach { close($0) }

        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        for fd: Int32 in 0...2 { posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", O_RDWR, 0) }
        posix_spawn_file_actions_adddup2(&actions, read, 3)
        posix_spawn_file_actions_adddup2(&actions, write, 4)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        // Deezer reste responsable de lui-même : son et autorisations ne passent pas pour ceux d'Island.
        typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") {
            _ = unsafeBitCast(symbol, to: Disclaim.self)(&attributes, 1)
        }

        let arguments = [path, "--remote-debugging-pipe"].map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        var pid: pid_t = 0
        let failed = posix_spawn(&pid, path, &actions, &attributes, arguments, environ)
        close(read)
        close(write)
        guard failed == 0 else {
            close(mine.input)
            close(mine.output)
            return
        }
        child = pid
        input = mine.input
        listen(mine.output, pid: pid)
        attach(tries: 40)
        // La fenêtre arrive en plusieurs temps : on la cache plusieurs fois.
        if hidden {
            for delay in [0.5, 1.5, 3] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    NSRunningApplication(processIdentifier: pid)?.hide()
                }
            }
        }
    }

    // MARK: - Le canal (des messages JSON séparés par un octet nul)

    private func listen(_ output: Int32, pid: pid_t) {
        Thread.detachNewThread { [weak self] in
            var buffer = Data(), chunk = [UInt8](repeating: 0, count: 65536)
            while true {
                let count = Darwin.read(output, &chunk, chunk.count)
                if count <= 0 { break }
                buffer.append(chunk, count: count)
                while let end = buffer.firstIndex(of: 0) {
                    let line = buffer.subdata(in: buffer.startIndex..<end)
                    buffer.removeSubrange(buffer.startIndex...end)
                    guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                          let id = message["id"] as? Int else { continue }
                    DispatchQueue.main.async { self?.waiting.removeValue(forKey: id)?(message) }
                }
            }
            close(output)
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            DispatchQueue.main.async { self?.closed(pid) }
        }
    }

    private func closed(_ pid: pid_t) {
        guard pid == child else { return }
        close(input)
        input = -1
        child = 0
        session = nil
        state = nil
        waiting = [:]
        onChange()
    }

    private func call(_ method: String, _ params: [String: Any] = [:], session: String? = nil,
                      then: @escaping ([String: Any]) -> Void) {
        guard input >= 0 else { return }
        next += 1
        waiting[next] = then
        var message: [String: Any] = ["id": next, "method": method, "params": params]
        message["sessionId"] = session
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0)
        let fd = input
        writer.async { data.withUnsafeBytes { _ = write(fd, $0.baseAddress, $0.count) } }
    }

    /// Attend que la page de Deezer soit là, puis s'y branche.
    private func attach(tries: Int) {
        guard tries > 0, input >= 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard self?.session == nil else { return }
            self?.call("Target.getTargets") { answer in
                let targets = (answer["result"] as? [String: Any])?["targetInfos"] as? [[String: Any]] ?? []
                let page = targets.first {
                    $0["type"] as? String == "page" && (URL(string: $0["url"] as? String ?? "")?.host ?? "").hasSuffix("deezer.com")
                }
                guard let id = page?["targetId"] as? String else { return }
                self?.call("Target.attachToTarget", ["targetId": id, "flatten": true]) { answer in
                    self?.session = (answer["result"] as? [String: Any])?["sessionId"] as? String
                    self?.onChange()
                    // Pour le journal : la file est-elle bien lisible ?
                    DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                        self?.refresh()
                        self?.queue { OneAtATime.log("Deezer piloté : file de \($0.items.count) titres") }
                    }
                }
            }
            if self?.session == nil { self?.attach(tries: tries - 1) }
        }
    }

    /// Exécute `script` dans la page ; il doit rendre du JSON (ou rien).
    private func run(_ script: String, then: @escaping (Any?) -> Void = { _ in }) {
        guard let session else { return }
        call("Runtime.evaluate", ["expression": script, "returnByValue": true, "awaitPromise": true], session: session) { answer in
            let result = ((answer["result"] as? [String: Any])?["result"] as? [String: Any])?["value"] as? String
            then(result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) })
        }
    }

    // MARK: - Ce que fait Deezer (voir web/deezer-page.js, posé dans la page)

    private lazy var page = Bundle.main.url(forResource: "deezer-page", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    /// Appelle une fonction de `__island`, en posant le script s'il n'y est pas encore.
    private func island(_ call: String, then: @escaping (Any?) -> Void = { _ in }) {
        run("window.__island ? 1 : 0") { [weak self] present in
            guard let self else { return }
            let ask = "Promise.resolve(window.__island.\(call)).then(v => JSON.stringify(v === undefined ? null : v))"
            if present as? Int == 1 { run(ask, then: then) }
            else { run(page) { _ in self.run(ask, then: then) } }
        }
    }

    private let reading = DispatchQueue(label: "island.deezer.buttons")

    func refresh() {
        // Sans le canal : ce que disent les boutons du lecteur.
        guard session != nil else {
            return reading.async { [weak self] in
                let found = DeezerButtons.find()
                DispatchQueue.main.async {
                    guard let self, self.session == nil else { return }
                    let new = found.map { State(shuffle: $0.isShuffled, repeatMode: $0.repeating, favorite: $0.isFavorite) }
                    guard new != self.state else { return }
                    self.state = new
                    self.onChange()
                }
            }
        }
        island("state()") { [weak self] value in
            guard let self, let value = value as? [String: Any] else { return }
            let new = State(shuffle: value["shuffle"] as? Bool ?? false, repeatMode: value["repeat"] as? Int ?? 0,
                            favorite: value["favorite"] as? Bool ?? false, title: value["title"] as? String ?? "",
                            picture: value["picture"] as? String ?? "")
            load(new.picture)
            if new != state {
                state = new
                onChange()
            }
        }
    }

    private var loading = ""

    private static func address(_ picture: String, size: Int) -> String {
        !picture.isEmpty && picture.allSatisfy(\.isHexDigit)
            ? "https://cdn-images.dzcdn.net/images/cover/\(picture)/\(size)x\(size)-000000-80-0-0.jpg" : ""
    }

    private func load(_ picture: String) {
        guard picture != cover?.picture, picture != loading,
              let url = URL(string: Self.address(picture, size: 1000)) else { return }
        loading = picture
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self, self.loading == picture else { return }
                self.loading = ""
                if let image = data.flatMap(NSImage.init(data:)) {
                    self.cover = (picture, image)
                    self.onChange()
                }
            }
        }.resume()
    }

    enum Button: String { case shuffle = "shuffle_play_button", repeatMode = "repeat_button", favorite = "add_to_favorite_button" }

    /// Appuie sur le vrai bouton du lecteur de Deezer.
    func press(_ button: Button) {
        if session == nil {
            reading.async {
                let found = DeezerButtons.find()
                let element = button == .shuffle ? found?.shuffle : button == .favorite ? found?.favorite : found?.repeatMode
                _ = DeezerButtons.press(element)
            }
        }
        run("document.querySelector('[data-testid^=\"\(button.rawValue)\"]')?.click()")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }

    /// Le titre en cours et les 39 suivants. Repère : « place:numéro ».
    func queue(then: @escaping (NowQueue.State) -> Void) {
        island("queue()") { value in
            guard let list = value as? [[String: Any]] else { return }
            var state = NowQueue.State()
            state.canMove = true
            state.canPlay = true
            state.items = list.compactMap {
                guard let key = $0["key"] as? String, let title = $0["title"] as? String else { return nil }
                return NowQueue.Item(key: key, title: title, artist: $0["artist"] as? String ?? "", art: nil,
                                     manual: $0["manual"] as? Bool ?? false,
                                     artURL: Self.address($0["picture"] as? String ?? "", size: 250))
            }
            then(state)
        }
    }

    // Les numéros sont vérifiés avant d'entrer dans la page.
    private func parse(_ key: String) -> (at: Int, id: String)? {
        let parts = key.components(separatedBy: ":")
        guard parts.count == 2, let at = Int(parts[0]), at >= 0, let number = Int(parts[1]) else { return nil }
        return (at, "\(number)")
    }

    func play(_ key: String) {
        guard let song = parse(key) else { return }
        island("play(\(song.at), \"\(song.id)\")")
    }

    /// Faux : rien n'a pu être fait.
    @discardableResult func pause() -> Bool {
        if session != nil { island("pause()"); return true }
        guard let found = DeezerButtons.find(), found.isPlaying else { return false }
        return DeezerButtons.press(found.play)
    }
    func resume() {
        if session != nil { island("resume()") }
        else if let found = DeezerButtons.find(), !found.isPlaying { _ = DeezerButtons.press(found.play) }
    }

    /// Place `key` juste après `after`.
    func move(_ key: String, after: String, then: @escaping () -> Void) {
        guard let song = parse(key), let target = parse(after) else { return }
        island("move(\(song.at), \"\(song.id)\", \(target.at), \"\(target.id)\")") { _ in then() }
    }

    func add(_ id: String, last: Bool, then: @escaping (Bool) -> Void) {
        guard let number = Int(id) else { return then(false) }
        island("add(\"\(number)\", \(last))") { then($0 as? Bool ?? false) }
    }

    /// Tout le catalogue Deezer, les likes marqués et remontés en premier.
    /// Tous les likes qui correspondent d'abord, puis la recherche publique de Deezer.
    func search(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        let typed = (try? JSONEncoder().encode(query)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        island("mine(\(typed))") { value in
            let mine = (value as? [[String: Any]] ?? []).compactMap { track -> Search.Hit? in
                guard let id = track["id"] as? String, let title = track["title"] as? String else { return nil }
                let picture = track["picture"] as? String ?? ""
                return Search.Hit(storeID: id, title: title, artist: track["artist"] as? String ?? "",
                                  art: picture.isEmpty ? "" : "https://cdn-images.dzcdn.net/images/cover/\(picture)/250x250-000000-80-0-0.jpg",
                                  liked: true)
            }
            let liked = Set(mine.map(\.storeID))
            var url = URLComponents(string: "https://api.deezer.com/search")!
            url.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "50")]
            URLSession.shared.dataTask(with: URLRequest(url: url.url!, timeoutInterval: 8)) { data, _, _ in
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                let hits = (json?["data"] as? [[String: Any]] ?? []).compactMap { result -> Search.Hit? in
                    guard let id = result["id"] as? Int, let title = result["title"] as? String,
                          !liked.contains("\(id)") else { return nil }
                    let art = (result["album"] as? [String: Any])?["cover_medium"] as? String ?? ""
                    return Search.Hit(storeID: "\(id)", title: title,
                                      artist: (result["artist"] as? [String: Any])?["name"] as? String ?? "",
                                      art: art.hasPrefix("https://") ? art : "")
                }
                DispatchQueue.main.async { then(mine + hits) }
            }.resume()
        }
    }
}
