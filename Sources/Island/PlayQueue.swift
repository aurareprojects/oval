import Foundation

/// La file d'attente d'Island. Celle de l'app Music n'est pas lisible : quand on
/// lance un titre depuis le téléphone, c'est Island qui enchaîne les morceaux
/// (« play … once » : Music s'arrête à la fin, et on lance le suivant).
final class PlayQueue {
    private(set) var current: Song?
    private(set) var upcoming: [Song] = []
    private var history: [Song] = []
    var onChange: () -> Void = {}
    var active: Bool { current != nil }

    private var timer: Timer?
    private var endsAt = Date.distantFuture
    private var listening = false
    private var nearEnd = false
    private var ignoreUntil = Date.distantPast

    // MARK: - Commandes

    func play(_ songs: [Song], from index: Int, shuffled: Bool = false) {
        var songs = songs, index = index
        if shuffled { songs.shuffle(); index = 0 }
        guard songs.indices.contains(index) else { return }
        history = Array(songs[..<index])
        upcoming = Array(songs[(index + 1)...])
        start(songs[index])
    }

    func next() {
        guard !upcoming.isEmpty else { return stop() }
        if let current { history.append(current) }
        start(upcoming.removeFirst())
    }

    func previous() {
        guard let last = history.popLast() else {
            if let current { start(current) }
            return
        }
        if let current { upcoming.insert(current, at: 0) }
        start(last)
    }

    /// `following` : la suite déjà prévue sur le Mac, à garder. `done` reçoit la
    /// place du titre dans la file (0 : lancé tout de suite).
    func add(_ song: Song, first: Bool, following: [Song], mayStart: Bool, done: @escaping (Int) -> Void) {
        if current != nil {
            upcoming.insert(song, at: first ? 0 : upcoming.count)
            onChange()
            return done(first ? 1 : upcoming.count)
        }
        adopt(song, first: first, following: following, mayStart: mayStart, done: done)
    }

    func remove(_ index: Int) {
        guard upcoming.indices.contains(index) else { return }
        upcoming.remove(at: index)
        onChange()
    }

    func move(_ from: Int, to: Int) {
        guard upcoming.indices.contains(from), upcoming.indices.contains(to) else { return }
        upcoming.insert(upcoming.remove(at: from), at: to)
        onChange()
    }

    /// La suite vient de Music : Island la reprend à son compte, sans rien relancer.
    func takeOver(_ following: [Song], then: @escaping () -> Void) {
        currentOfMusic { [self] song in
            guard let song, current == nil else { return }
            current = song
            upcoming = following
            ignoreUntil = Date()
            watch()
            then()
        }
    }

    func add(_ songs: [Song], first: Bool) {
        upcoming.insert(contentsOf: songs, at: first ? 0 : upcoming.count)
        onChange()
    }

    func moveToTop(_ index: Int) {
        guard upcoming.indices.contains(index) else { return }
        upcoming.insert(upcoming.remove(at: index), at: 0)
        onChange()
    }

    func jump(_ index: Int) {
        guard upcoming.indices.contains(index) else { return }
        if let current { history.append(current) }
        history += upcoming[..<index]
        let song = upcoming[index]
        upcoming.removeSubrange(...index)
        start(song)
    }

    func clear() {
        upcoming = []
        onChange()
    }

    /// Quelque chose d'autre a pris la main : on oublie la file.
    func stop() {
        current = nil
        upcoming = []
        history = []
        timer?.invalidate()
        timer = nil
        onChange()
    }

    // MARK: - Enchaînement

    private func start(_ song: Song) {
        current = song
        nearEnd = false
        endsAt = .distantFuture
        ignoreUntil = Date().addingTimeInterval(2.5)
        // D'abord la bibliothèque ; sinon la playlist d'origine (titres non ajoutés).
        AppleScript.run("""
        on run argv
          set k to (item 1 of argv) as integer
          tell application id "com.apple.Music"
            try
              play (first track of library playlist 1 whose database ID is k) once true
            on error
              play track ((item 3 of argv) as integer) of (first playlist whose persistent ID is (item 2 of argv)) once true
            end try
          end tell
        end run
        """, ["\(song.id)", song.playlist ?? "", "\(song.index)"])
        watch()
        onChange()
    }

    /// Ajout alors qu'Island ne pilote pas : on suit le morceau en cours (même en
    /// pause) et on prend la suite à sa fin. Si Music est arrêtée, on démarre.
    private func adopt(_ song: Song, first: Bool, following: [Song], mayStart: Bool, done: @escaping (Int) -> Void) {
        currentOfMusic { [self] playing in
            guard let playing else {
                // Autre chose joue (YouTube…) : on garde le titre sans rien couper.
                guard mayStart else {
                    upcoming.insert(song, at: first ? 0 : upcoming.count)
                    onChange()
                    return done(-1)
                }
                start(song)
                return done(0)
            }
            current = playing
            upcoming = following
            upcoming.insert(song, at: first ? 0 : upcoming.count)
            ignoreUntil = Date()
            watch()
            onChange()
            done(first ? 1 : upcoming.count)
        }
    }

    /// Le titre en cours dans Music, même en pause (`nil` : rien).
    private func currentOfMusic(then: @escaping (Song?) -> Void) {
        AppleScript.run("""
        tell application id "com.apple.Music"
          if player state is stopped then return ""
          set t to current track
          set s to character id 31
          set k to database ID of t
          set a to name of t
          set b to artist of t
          set c to album of t
          return (k as text) & s & a & s & b & s & c
        end tell
        """) { output in
            let f = (output ?? "").components(separatedBy: "\u{1F}")
            guard f.count == 4, let id = Int(f[0]) else { return then(nil) }
            then(Song(id: id, title: f[1], artist: f[2], album: f[3]))
        }
    }

    private func watch() {
        if !listening {
            listening = true
            // Fin de morceau, pause, changement : Music l'annonce.
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(Player.music.notification), object: nil, queue: .main
            ) { [weak self] _ in self?.check() }
        }
        schedule(3)
    }

    private func schedule(_ delay: TimeInterval) {
        timer?.invalidate()
        guard active else { return }
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.check() }
        timer?.tolerance = min(0.5, delay / 4)
    }

    private func check() {
        guard active else { return }
        schedule(10)      // au cas où la réponse manque
        guard Date() > ignoreUntil, Player.music.isRunning else { return schedule(1) }
        AppleScript.run("""
        tell application id "com.apple.Music"
          if player state is stopped then return "stopped|0|0|0"
          set k to database ID of current track
          set a to player position
          set b to duration of current track
          return (player state as text) & "|" & (k as text) & "|" & ((round a) as text) & "|" & ((round b) as text)
        end tell
        """) { [self] output in
            let f = (output ?? "").components(separatedBy: "|")
            guard f.count == 4, let current, Date() > ignoreUntil,
                  let id = Int(f[1]), let position = Int(f[2]), let duration = Int(f[3]) else { return }
            if id == current.id, f[0] == "playing" {
                nearEnd = duration - position <= 3
                endsAt = Date().addingTimeInterval(TimeInterval(duration - position))
                // Le prochain contrôle tombe juste avant la fin.
                schedule(max(1, min(10, TimeInterval(duration - position - 2))))
            } else if f[0] == "stopped" || (f[0] == "paused" && position < 1) {
                if Date() > endsAt.addingTimeInterval(-3) { nearEnd = true }
                if nearEnd { next() } else if f[0] == "stopped" { stop() }
            } else if id != current.id {
                if nearEnd { next() } else { stop() }
            }
        }
    }
}
