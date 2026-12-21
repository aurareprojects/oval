import AppKit
import CryptoKit

/// Parle au Deezer du Mac : file d'attente, ajout, aléatoire, répétition, favori, que
/// macOS ne donne pas. La liaison (`DeezerLink`) se pose sur l'app déjà ouverte ; sans elle,
/// il reste les boutons de son lecteur (`DeezerButtons`).
final class DeezerPilot {
    static let bundle = "com.deezer.deezer-desktop"
    struct State: Equatable { var shuffle = false, repeatMode = 0, favorite = false, title = "", picture = "", hifi = false, quality = ""
        /// D'où vient la lecture (playlist, album, artiste).
        var from: NowPlaying.Origin?
        /// Les pages du titre en cours : « album/123 », « artist/456 ».
        var album = "", artist = "" }

    /// Celui qui est branché, pour les clics vers une page (`OpenSource`).
    private(set) static weak var current: DeezerPilot?

    var onChange: () -> Void = {}
    private(set) var state: State?
    /// La pochette du titre en cours, en grand : macOS n'en reçoit qu'une de 150 pixels.
    private(set) var cover: (picture: String, image: NSImage)?
    var connected: Bool { link >= 0 }

    private var link: Int32 = -1                    // la prise posée dans Deezer
    private var connecting = false
    private var tried = Date.distantPast
    private var next = 0
    private var waiting: [Int: (Any?) -> Void] = [:]
    private let writer = DispatchQueue(label: "island.deezer")

    func start() {
        signal(SIGPIPE, SIG_IGN)
        Self.current = self
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.bundle else { return }
            self?.tried = .distantPast
            self?.connect()
        }
        connect()
    }

    // MARK: - La liaison (une ligne de JSON par message)

    private lazy var bridge = Self.script("deezer-bridge")
    private lazy var page = Self.script("deezer-page")
    /// Change quand les scripts changent : la prise est alors reposée.
    private lazy var stamp = SHA256.hash(data: Data((bridge + page).utf8)).prefix(8)
        .map { String(format: "%02x", $0) }.joined()

    private static func script(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private func connect() {
        guard Settings.shared.deezerLink, link < 0, !connecting, Date().timeIntervalSince(tried) > 30,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first else { return }
        connecting = true
        tried = Date()
        let (bridge, page, stamp) = (bridge, page, stamp)
        Task { @MainActor in
            defer { connecting = false }
            // Trop tôt après son lancement, Deezer n'attend pas encore le signal.
            let age = -(app.launchDate?.timeIntervalSinceNow ?? -60)
            if age < 8 { try? await Task.sleep(nanoseconds: UInt64((8 - age) * 1e9)) }
            if let fd = DeezerLink.open() {
                listen(fd)
                if await ask("stamp") as? String == stamp { return joined() }
                drop(fd)
            }
            guard await DeezerLink.install(into: app, bridge: bridge, page: page, stamp: stamp) else { return }
            for _ in 0..<10 {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if let fd = DeezerLink.open() {
                    listen(fd)
                    return joined()
                }
            }
        }
    }

    private func joined() {
        OneAtATime.log("Deezer : branché")
        refresh()
        onChange()
    }

    private func listen(_ fd: Int32) {
        link = fd
        Thread.detachNewThread { [weak self] in
            var buffer = Data(), chunk = [UInt8](repeating: 0, count: 65536)
            while true {
                let count = Darwin.read(fd, &chunk, chunk.count)
                if count <= 0 { break }
                buffer.append(chunk, count: count)
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer.subdata(in: buffer.startIndex..<end)
                    buffer.removeSubrange(buffer.startIndex...end)
                    guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                          let id = message["id"] as? Int else { continue }
                    DispatchQueue.main.async { self?.waiting.removeValue(forKey: id)?(message["value"]) }
                }
            }
            DispatchQueue.main.async {
                close(fd)
                self?.closed(fd)
            }
        }
    }

    /// Coupe la prise ; le fil de lecture finit et la referme.
    private func drop(_ fd: Int32) {
        shutdown(fd, SHUT_RDWR)
        closed(fd)
    }

    private func closed(_ fd: Int32) {
        guard fd == link else { return }
        link = -1
        state = nil
        waiting.values.forEach { $0(nil) }
        waiting = [:]
        onChange()
    }

    /// Appelle une fonction de la page (voir web/deezer-page.js).
    private func call(_ name: String, _ args: [Any] = [], then: @escaping (Any?) -> Void = { _ in }) {
        guard link >= 0 else { return then(nil) }       // pas de liaison : « rien », plutôt que pas de réponse du tout
        next += 1
        waiting[next] = then
        guard var data = try? JSONSerialization.data(withJSONObject: ["id": next, "call": name, "args": args]) else { return }
        data.append(10)
        let fd = link
        writer.async { data.withUnsafeBytes { _ = write(fd, $0.baseAddress, $0.count) } }
    }

    /// Comme `call`, mais on attend la réponse (3 secondes au plus).
    @MainActor private func ask(_ name: String) async -> Any? {
        await withCheckedContinuation { done in
            var answered = false
            let answer: (Any?) -> Void = { value in
                if !answered { done.resume(returning: value) }
                answered = true
            }
            call(name, then: answer)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { answer(nil) }
        }
    }

    private let reading = DispatchQueue(label: "island.deezer.buttons")

    func refresh() {
        // Sans la liaison : ce que disent les boutons du lecteur.
        guard connected else {
            connect()
            return reading.async { [weak self] in
                let found = DeezerButtons.find()
                DispatchQueue.main.async {
                    guard let self, !self.connected else { return }
                    let new = found.map { State(shuffle: $0.isShuffled, repeatMode: $0.repeating, favorite: $0.isFavorite) }
                    guard new != self.state else { return }
                    self.state = new
                    self.onChange()
                }
            }
        }
        call("state") { [weak self] value in
            guard let self, let value = value as? [String: Any] else { return }
            var new = State(shuffle: value["shuffle"] as? Bool ?? false, repeatMode: value["repeat"] as? Int ?? 0,
                            favorite: value["favorite"] as? Bool ?? false, title: value["title"] as? String ?? "",
                            picture: value["picture"] as? String ?? "", hifi: value["hifi"] as? Bool ?? false, quality: value["quality"] as? String ?? "")
            if let from = value["from"] as? [String: Any], let kind = from["kind"] as? String,
               let name = from["name"] as? String, !name.isEmpty {
                new.from = .init(kind: kind, name: name, path: from["path"] as? String ?? "")
            }
            new.album = value["album"] as? String ?? ""
            new.artist = value["artist"] as? String ?? ""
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
        if connected {
            call("press", [button.rawValue])
        } else {
            reading.async {
                let found = DeezerButtons.find()
                let element = button == .shuffle ? found?.shuffle : button == .favorite ? found?.favorite : found?.repeatMode
                _ = DeezerButtons.press(element)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }

    /// Affiche une page (« album/123 ») dans Deezer, sans toucher à la lecture.
    func go(_ path: String) {
        if !path.isEmpty { call("go", [path]) }
    }

    /// Le titre en cours et les 39 suivants. Repère : « place:numéro ».
    func queue(failed: @escaping () -> Void = {}, then: @escaping (NowQueue.State) -> Void) {
        call("queue") { value in
            guard let list = value as? [[String: Any]] else { return failed() }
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
        call("play", [song.at, song.id])
    }

    /// « Mode ordinateur » : joue ici le titre que le téléphone vient de lancer. Faux : introuvable.
    func handoff(title: String, artist: String, duration: Double, then: @escaping (Bool, String) -> Void) {
        guard connected else { return then(false, "Deezer du Mac pas relié") }
        call("handoff", [title, artist, duration]) { value in
            if value as? Bool == true { then(true, "") } else { then(false, value as? String ?? "pas de réponse") }
        }
    }

    /// Faux : rien n'a pu être fait.
    @discardableResult func pause() -> Bool {
        if connected { call("pause"); return true }
        guard let found = DeezerButtons.find(), found.isPlaying else { return false }
        return DeezerButtons.press(found.play)
    }
    func resume() {
        if connected { call("resume") }
        else if let found = DeezerButtons.find(), !found.isPlaying { _ = DeezerButtons.press(found.play) }
    }

    /// Place `key` juste après `after`.
    func move(_ key: String, after: String, then: @escaping () -> Void) {
        guard let song = parse(key), let target = parse(after) else { return }
        call("move", [song.at, song.id, target.at, target.id]) { _ in then() }
    }

    func remove(_ key: String, then: @escaping () -> Void) {
        guard let song = parse(key) else { return }
        call("remove", [song.at, song.id]) { _ in then() }
    }

    /// Vide la suite de la file.
    /// `all` : toute la suite, pas seulement les titres ajoutés à la main.
    func clear(all: Bool = false, then: @escaping () -> Void) {
        call("clear", [all]) { _ in then() }
    }

    func add(_ id: String, last: Bool, then: @escaping (Bool) -> Void) {
        guard let number = Int(id) else { return then(false) }
        call("add", ["\(number)", last]) { then($0 as? Bool ?? false) }
    }

    /// Lance tout de suite le mix d'un titre (« mix ») ou son album (« album »).
    func launch(_ id: String, kind: String, then: @escaping (Bool) -> Void) {
        // « album:p123 » : une playlist trouvée par la recherche, lancée depuis son début.
        if id.hasPrefix("album:p"), let number = Int(id.dropFirst(7)) {
            return call("launch", ["\(number)", "playlist"]) { then($0 as? Bool ?? false) }
        }
        // « album:a123 » : un artiste, sa station = le mix de son titre le plus écouté.
        if Search.isArtist(id) {
            return Search.topDeezerTrack(ofArtist: id) { [weak self] track in
                if let self, let track { self.launch(track, kind: "mix", then: then) } else { then(false) }
            }
        }
        if Search.isAlbum(id) {
            return Search.firstDeezerTrack(ofAlbum: id) { [weak self] track, single in
                if let self, let track { self.launch(track, kind: single ? "mix" : "album", then: then) } else { then(false) }
            }
        }
        guard let number = Int(id), ["mix", "album"].contains(kind) else { return then(false) }
        call("launch", ["\(number)", kind]) { then($0 as? Bool ?? false) }
    }

    /// Tes likes qui contiennent les mots tapés, puis la recherche de l'app Deezer elle-même
    /// (ordre libre, fautes pardonnées) : les titres qui ont tous les mots passent devant.
    func search(_ query: String, then: @escaping ([Search.Hit]) -> Void) {
        func hits(_ value: Any?) -> [Search.Hit] {
            (value as? [[String: Any]] ?? []).compactMap { track in
                guard let id = track["id"] as? String, let title = track["title"] as? String else { return nil }
                return Search.Hit(storeID: id, title: title, artist: track["artist"] as? String ?? "",
                                  art: Self.address(track["picture"] as? String ?? "", size: 250),
                                  liked: track["liked"] as? Bool ?? true)
            }
        }
        call("mine", [query]) { [weak self] value in
            let mine = hits(value)
            self?.call("find", [query]) { value in
                let seen = Set(mine.map(\.storeID))
                let found = hits(value).filter { !seen.contains($0.storeID) }
                let close = found.filter { Self.matches($0, query) }
                let others = found.filter { !Self.matches($0, query) }
                let all = close + others
                then(mine + all.filter(\.liked) + all.filter { !$0.liked })
            }
        }
    }

    /// Chaque mot tapé est-il le début d'un mot du titre ou de l'artiste, à une lettre près ?
    private static func matches(_ hit: Search.Hit, _ query: String) -> Bool {
        func words(_ text: String) -> [[Character]] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(Array.init)
        }
        /// Une lettre de trop, en moins ou changée ; les mots courts doivent être exacts.
        func near(_ a: [Character], _ b: [Character]) -> Bool {
            if b.starts(with: a) { return true }
            guard a.count >= 4, abs(a.count - b.count) <= 1 else { return false }
            let start = zip(a, b).prefix { $0 == $1 }.count
            let end = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
            return start + end >= max(a.count, b.count) - 1
        }
        let there = words("\(hit.title) \(hit.artist)")
        return words(query).allSatisfy { typed in there.contains { near(typed, $0) } }
    }
}
