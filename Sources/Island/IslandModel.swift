import SwiftUI

/// Ce qui joue, tel que le lecteur le donne. `nil` = l'app ne propose pas ce réglage.
struct NowPlaying {
    enum Repeat: String { case off, all, one }

    /// Music ou Spotify ; `nil` pour les autres sources (commandes par le système).
    var player: Player?
    var sourceName: String
    var bundleID = ""
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval = 0
    var isPlaying = false
    /// Position (s) au moment `updatedAt` : on calcule la suite, sans minuterie.
    var position: TimeInterval = 0
    var updatedAt = Date()
    var shuffle: Bool?
    var repeatMode: Repeat?
    var favorite: Bool?
    var quality: String?
    var badge: String?          // « lossless » ou « hires »
    var artwork: NSImage?
    var tint: NSColor?

    /// Rien de visible n'a changé : inutile de redessiner.
    func looksLike(_ o: NowPlaying) -> Bool {
        title == o.title && artist == o.artist && sourceName == o.sourceName && isPlaying == o.isPlaying
            && duration == o.duration && shuffle == o.shuffle && repeatMode == o.repeatMode
            && favorite == o.favorite && quality == o.quality && badge == o.badge && artwork === o.artwork
            && abs(position(at: Date()) - o.position(at: Date())) < 1.5
    }

    /// Miniature de vidéo (16:9) plutôt que pochette carrée.
    var isWide: Bool { artwork.map { $0.size.width > $0.size.height * 1.3 } ?? false }

    func position(at date: Date) -> TimeInterval {
        let p = isPlaying ? position + date.timeIntervalSince(updatedAt) : position
        return min(max(p, 0), duration)
    }
}

final class IslandModel: ObservableObject {
    @Published var expanded = false
    @Published var hovering = false
    @Published var track: NowPlaying? { didSet { trackChanged(from: oldValue) } }
    /// En pause depuis plus longtemps que le délai réglé.
    @Published private(set) var idle = false
    /// Aperçu du titre au changement de morceau.
    @Published private(set) var peeking = false
    /// L'app qui joue est au premier plan.
    @Published var sourceIsFront = false
    private var idleWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?

    private func trackChanged(from old: NowPlaying?) {
        let settings = Settings.shared
        if old?.isPlaying != track?.isPlaying {
            idleWork?.cancel()
            idle = false
            if track?.isPlaying == false {
                let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.idle = true } }
                idleWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + settings.idleDuration, execute: work)
            }
        }
        if let old, let track, old.title != track.title, settings.quickPeek, settings.nowPlaying {
            peekWork?.cancel()
            DispatchQueue.main.async { withAnimation(Theme.open) { self.peeking = true } }
            let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.peeking = false } }
            peekWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + settings.peekDuration, execute: work)
        }
    }

    /// La pochette et les barres dépassent-elles de l'encoche ?
    var showsWings: Bool {
        let settings = Settings.shared
        guard settings.nowPlaying, let track else { return false }
        if settings.hideWhenSourceActive && sourceIsFront { return false }
        return track.isPlaying || settings.idleActivity == "playing" || !idle
    }

    /// Encoche corrigée par le réglage fin.
    var adjustedNotch: CGSize {
        CGSize(width: notch.width + Settings.shared.notchWidth, height: notch.height + Settings.shared.notchHeight)
    }
    /// Taille de l'encoche (vraie ou dessinée).
    @Published var notch = CGSize(width: 185, height: 32)
    /// Vrai pendant qu'on fait glisser la barre de progression.
    var scrubbing = false
    lazy var players = MediaPlayers(model: self)
    /// La file d'attente d'Island (quand un titre a été lancé depuis le téléphone).
    var queue: PlayQueue?

    /// Taille de l'îlot dans son état actuel (coins évasés compris).
    var size: CGSize {
        let notch = adjustedNotch
        if expanded {
            return CGSize(width: Theme.expandedWidth, height: notch.height + Theme.expandedExtraHeight)
        }
        // Sans musique, pas d'« ailes » : l'îlot se cache derrière l'encoche.
        let wing = showsWings ? Theme.wing : 0
        var size = CGSize(width: notch.width + 2 * (wing + Theme.collapsedCorners.top), height: notch.height)
        if peeking && showsWings {
            size.width += 40
            size.height += 26
        }
        if hovering {
            size.width += Theme.hoverGrow.width
            size.height += Theme.hoverGrow.height
        }
        return size
    }

    // MARK: - Commandes

    /// Change l'affichage tout de suite, puis envoie la commande : par script à
    /// Music / Spotify, sinon par le système (`code` : voir SystemSource).
    private func command(_ script: String, code: Int? = nil, _ change: (inout NowPlaying) -> Void = { _ in }) {
        guard var t = track else { return }
        t.position = t.position(at: Date())
        t.updatedAt = Date()
        change(&t)
        track = t
        if let player = t.player { players.send(script, to: player) }
        else if let code { players.system.send(code) }
    }

    func togglePlay() { command("playpause", code: 2) { $0.isPlaying.toggle() } }
    private var ownQueue: PlayQueue? { track?.player == .music && queue?.active == true ? queue : nil }

    func next() {
        if let ownQueue { ownQueue.next() } else { command("next track", code: 4) }
    }

    func previous() {
        // Comme partout : au début du morceau, on recule ; sinon on le recommence.
        if let ownQueue, let t = track, t.position(at: Date()) < 4 { return ownQueue.previous() }
        command(track?.player == .music ? "back track" : "previous track", code: 5)
    }

    // Shuffle, répétition et favori : seulement Music et Spotify.

    func toggleShuffle() {
        guard let t = track, let on = t.shuffle else { return }
        let word = t.player == .music ? "shuffle enabled" : "shuffling"
        command("set \(word) to \(!on)") { $0.shuffle = !on }
    }

    func cycleRepeat() {
        guard let t = track, let mode = t.repeatMode else { return }
        if t.player == .spotify {
            let on = mode == .off
            command("set repeating to \(on)") { $0.repeatMode = on ? .all : .off }
        } else {
            let next: NowPlaying.Repeat = mode == .off ? .all : mode == .all ? .one : .off
            command("set song repeat to \(next.rawValue)") { $0.repeatMode = next }
        }
    }

    func toggleFavorite() {
        guard let on = track?.favorite else { return }
        command("set favorited of current track to \(!on)") { $0.favorite = !on }
    }

    /// Pendant le glissement : affichage seul.
    func scrub(to time: TimeInterval) {
        scrubbing = true
        track?.position = min(max(time, 0), track?.duration ?? 0)
        track?.updatedAt = Date()
    }

    /// Au relâchement : on envoie la position.
    func endScrub() {
        scrubbing = false
        guard let t = track else { return }
        if let player = t.player { players.send("set player position to \(Int(t.position))", to: player) }
        else { players.system.seek(to: t.position) }
    }
}
